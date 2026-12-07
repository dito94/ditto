import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation
import Observation

/// Shares Cooldown's groups, timers and stats with the phone app through ntfy.sh, a free public relay. Everything is
/// encrypted here first: the relay only sees the topic and scrambled bytes. The format is SYNC.md's (kept next to
/// the phone app's source); `--cooldown-selftest` checks it against that file's test vector.
@MainActor @Observable
final class CooldownSync {
    private(set) var secret: Data?
    private(set) var connected = false
    private(set) var lastReceived: Date?

    var isPaired: Bool { secret != nil }
    var code: String? { secret.map(CooldownPairing.code(for:)) }

    @ObservationIgnored private unowned let store: CooldownStore
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var republish: Task<Void, Never>?
    @ObservationIgnored private var statePublish: Task<Void, Never>?
    @ObservationIgnored private var statsPublish: Task<Void, Never>?
    @ObservationIgnored let deviceId: String

    private enum Key {
        static let secret = "clawdio.cooldown.syncSecret"
        static let since = "clawdio.cooldown.syncSince"
        static let adopt = "clawdio.cooldown.syncAdopt"
        static let lastReceived = "clawdio.cooldown.syncLastReceived"
        static let device = "clawdio.cooldown.device"
    }

    init(store: CooldownStore) {
        self.store = store
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: Key.device) {
            deviceId = id
        } else {
            deviceId = UUID().uuidString.lowercased()
            defaults.set(deviceId, forKey: Key.device)
        }
        secret = defaults.data(forKey: Key.secret)
        lastReceived = defaults.object(forKey: Key.lastReceived) as? Date
    }

    func start() {
        if isPaired { connect() }
    }

    /// Makes a new code for the other device to scan or type.
    @discardableResult
    func createCode() -> String {
        var bytes = Data(count: 15)
        _ = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 15, $0.baseAddress!) }
        pair(with: bytes, adopt: !store.limitsSomething)
        return CooldownPairing.code(for: bytes)
    }

    /// Joins the code shown on the other device.
    func join(_ text: String) -> Bool {
        guard let parsed = CooldownPairing.secret(from: text) else { return false }
        pair(with: parsed, adopt: !store.limitsSomething)
        return true
    }

    func stop() {
        disconnect()
        secret = nil
        lastReceived = nil
        let defaults = UserDefaults.standard
        for key in [Key.secret, Key.since, Key.adopt, Key.lastReceived] { defaults.removeObject(forKey: key) }
        store.clearRemoteStats()
    }

    /// A synced field of a group changed here: publish soon.
    func stateChanged() {
        // Groups made here while waiting for the others' are worth sharing after all.
        UserDefaults.standard.set(false, forKey: Key.adopt)
        statePublish?.cancel()
        statePublish = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.publishState()
        }
    }

    func statsChanged() {
        guard statsPublish == nil else { return }
        statsPublish = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            self?.statsPublish = nil
            await self?.publishStats()
        }
    }

    // MARK: Connection

    /// `adopt` when this Mac has nothing to keep: it takes the other devices' groups from the first `state` that
    /// arrives, whichever side showed the code. Otherwise the two sides' groups are merged.
    private func pair(with secret: Data, adopt: Bool) {
        disconnect()
        self.secret = secret
        lastReceived = nil
        let defaults = UserDefaults.standard
        defaults.set(secret, forKey: Key.secret)
        defaults.set(adopt, forKey: Key.adopt)
        defaults.removeObject(forKey: Key.since)
        defaults.removeObject(forKey: Key.lastReceived)
        connect()
    }

    private func disconnect() {
        loop?.cancel()
        republish?.cancel()
        statePublish?.cancel()
        statsPublish?.cancel()
        statsPublish = nil
        connected = false
    }

    private func connect() {
        guard let secret else { return }
        let keys = CooldownKeys(secret: secret)
        loop = Task { [weak self] in await self?.listen(keys) }
        republish = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6 * 3600))
                guard !Task.isCancelled else { return }
                await self?.publishState()
                await self?.publishStats()
            }
        }
    }

    /// Follows the topic, picking up where it left off after a reconnect. The relay pings every 45 s, so 2 minutes
    /// of silence means a dead connection.
    private func listen(_ keys: CooldownKeys) async {
        var delay = 2.0
        while !Task.isCancelled {
            let since = UserDefaults.standard.string(forKey: Key.since) ?? "all"
            var request = URLRequest(url: URL(string: "https://ntfy.sh/\(keys.topic)/json?since=\(since)")!)
            request.timeoutInterval = 120
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                connected = true
                delay = 2
                await publishState()
                await publishStats()
                for try await line in bytes.lines {
                    receive(line, keys)
                }
            } catch {
                if !Task.isCancelled { UsageModel.diag("cooldown sync: connection ended (\(error.localizedDescription))") }
            }
            connected = false
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 300)
        }
    }

    private func receive(_ line: String, _ keys: CooldownKeys) {
        guard let data = line.data(using: .utf8),
              let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              event["event"] as? String == "message",
              let id = event["id"] as? String, let text = event["message"] as? String else { return }
        UserDefaults.standard.set(id, forKey: Key.since)
        guard let plain = keys.open(text),
              let header = try? JSONDecoder().decode(CooldownEnvelopeHeader.self, from: plain),
              header.v == 1, header.device != deviceId else { return }
        lastReceived = .now
        UserDefaults.standard.set(lastReceived, forKey: Key.lastReceived)
        switch header.kind {
        case "state":
            guard let envelope = try? JSONDecoder().decode(CooldownEnvelope<CooldownStateData>.self, from: plain) else { return }
            let adopt = UserDefaults.standard.bool(forKey: Key.adopt)
            let ours = store.merge(remote: envelope.data.groups, adopt: adopt)
            if adopt {
                UserDefaults.standard.set(false, forKey: Key.adopt)
                UsageModel.diag("cooldown sync: took the other device's \(envelope.data.groups.count) groups")
            }
            if ours { stateChanged() }
        case "stats":
            guard let envelope = try? JSONDecoder().decode(CooldownEnvelope<CooldownStatsData>.self, from: plain) else { return }
            store.setRemoteStats(device: header.device, days: envelope.data.days)
        default:
            break
        }
    }

    private func publishState() async {
        // A device with nothing to keep publishes no state until it has taken the other device's groups (SYNC.md).
        guard let secret, !UserDefaults.standard.bool(forKey: Key.adopt) else { return }
        await post(CooldownEnvelope(device: deviceId, kind: "state", sent: Date.now.cooldownMillis,
                                    data: CooldownStateData(groups: store.allGroups)), CooldownKeys(secret: secret))
    }

    private func publishStats() async {
        guard let secret else { return }
        await post(CooldownEnvelope(device: deviceId, kind: "stats", sent: Date.now.cooldownMillis,
                                    data: CooldownStatsData(days: store.ownStats(lastDays: 30))), CooldownKeys(secret: secret))
    }

    private func post(_ envelope: some Encodable, _ keys: CooldownKeys) async {
        guard let json = try? JSONEncoder().encode(envelope), let text = try? keys.seal(json) else { return }
        var request = URLRequest(url: URL(string: "https://ntfy.sh/\(keys.topic)")!)
        request.httpMethod = "POST"
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(text.utf8)
        do {
            _ = try await URLSession.shared.data(for: request)
        } catch {
            UsageModel.diag("cooldown sync: publish failed (\(error.localizedDescription))")
        }
    }
}

// MARK: - Format (SYNC.md)

struct CooldownEnvelopeHeader: Decodable {
    let v: Int
    let device: String
    let kind: String
}

struct CooldownEnvelope<Payload: Codable>: Codable {
    var v = 1
    var device: String
    var kind: String
    var sent: CooldownMillis
    var data: Payload
}

struct CooldownStateData: Codable {
    var groups: [CooldownGroup]
}

struct CooldownStatsData: Codable {
    var days: [String: [String: [Int]]]
}

/// The pairing code: 15 random bytes as 24 Crockford base32 characters, in six groups of four.
enum CooldownPairing {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    static func code(for secret: Data) -> String {
        var symbols: [Character] = []
        var buffer = 0, bits = 0
        for byte in secret {
            buffer = (buffer << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                symbols.append(alphabet[(buffer >> bits) & 31])
            }
            buffer &= (1 << bits) - 1
        }
        return stride(from: 0, to: symbols.count, by: 4).map { String(symbols[$0..<min($0 + 4, symbols.count)]) }.joined(separator: "-")
    }

    /// Forgiving: any case, dashes and spaces ignored, O read as 0 and I or L as 1.
    static func secret(from text: String) -> Data? {
        let cleaned = text.uppercased().filter { $0 != "-" && !$0.isWhitespace }.map { char -> Character in
            switch char {
            case "O": "0"
            case "I", "L": "1"
            default: char
            }
        }
        guard cleaned.count == 24 else { return nil }
        var out = Data()
        var buffer = 0, bits = 0
        for char in cleaned {
            guard let value = alphabet.firstIndex(of: char) else { return nil }
            buffer = (buffer << 5) | value
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((buffer >> bits) & 0xFF))
                buffer &= (1 << bits) - 1
            }
        }
        return out.count == 15 ? out : nil
    }

    /// The code as a QR code holding the same text, for the phone's "Scan QR code": one pixel per module, no margin.
    static func qrImage(for code: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage else { return nil }
        return CIContext().createCGImage(image, from: image.extent)
    }
}

/// The topic and key a pairing code stands for, and the message layout: base64(nonce ‖ AES-GCM ciphertext ‖ tag) of
/// the raw-DEFLATE-compressed JSON.
struct CooldownKeys {
    let topic: String
    let key: SymmetricKey

    init(secret: Data) {
        let topicHash = SHA256.hash(data: Data("cooldown-topic:".utf8) + secret)
        topic = "cooldown-" + topicHash.map { String(format: "%02x", $0) }.joined().prefix(32)
        key = SymmetricKey(data: Data(SHA256.hash(data: Data("cooldown-key:".utf8) + secret)))
    }

    var keyHex: String { key.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() } }

    func seal(_ plaintext: Data) throws -> String {
        let compressed = try (plaintext as NSData).compressed(using: .zlib) as Data
        guard let combined = try AES.GCM.seal(compressed, using: key).combined else { throw CocoaError(.coderInvalidValue) }
        return combined.base64EncodedString()
    }

    func open(_ text: String) -> Data? {
        guard let data = Data(base64Encoded: text),
              let box = try? AES.GCM.SealedBox(combined: data),
              let compressed = try? AES.GCM.open(box, using: key) else { return nil }
        return try? (compressed as NSData).decompressed(using: .zlib) as Data
    }
}
