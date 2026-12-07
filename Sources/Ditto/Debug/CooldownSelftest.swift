import CoreGraphics
import Foundation
import Vision

/// `Clawdio --cooldown-selftest`: Cooldown's pairing code, keys and message layout against SYNC.md's test vector, and
/// its schedule and group rules on made-up times (nothing read, saved or sent).
@MainActor
enum CooldownSelftest {
    /// What a camera would read from the QR code: drawn 8× with a white margin, then read with Vision.
    private static func readQR(_ image: CGImage) -> String? {
        let scale = 8, margin = 32
        let width = image.width * scale + 2 * margin, height = image.height * scale + 2 * margin
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: margin, y: margin, width: image.width * scale, height: image.height * scale))
        guard let padded = context.makeImage() else { return nil }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: padded).perform([request])
        return request.results?.first?.payloadStringValue
    }

    static func run() -> (lines: [String], passed: Bool) {
        var lines: [String] = []
        var passed = true
        func check(_ name: String, _ ok: Bool, _ got: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(got.isEmpty ? "" : ": \(got)")")
            if !ok { passed = false }
        }

        // SYNC.md test vector: secret = bytes 00 01 … 0e.
        let secret = Data(0..<15)
        let code = CooldownPairing.code(for: secret)
        check("pairing code", code == "000G-40R4-0M30-E209-185G-R38E", code)
        check("code parses back", CooldownPairing.secret(from: code.lowercased().replacingOccurrences(of: "-", with: " ")) == secret)
        check("O, I and L read as digits", CooldownPairing.secret(from: "OOOG-4OR4-OM3O-E2O9-I85G-R38E") == CooldownPairing.secret(from: "000G-40R4-0M30-E209-185G-R38E"))
        check("bad code refused", CooldownPairing.secret(from: "000G-40R4") == nil && CooldownPairing.secret(from: "UUUU-UUUU-UUUU-UUUU-UUUU-UUUU") == nil)
        // The phone's "Scan QR code" reads the QR code back as the code itself.
        let scanned = CooldownPairing.qrImage(for: code).flatMap(readQR)
        check("QR code reads back", scanned == code, scanned ?? "nothing read")
        // The breather covers the screen, centred (an empty backdrop once stretched it to twice the screen).
        let problem = CooldownBreather.layoutProblem()
        check("breather fills the screen", problem == nil, problem ?? "")
        // The quote deck: every quote once before any repeats, kept in the defaults (so a restart doesn't start it
        // over), the next deck opening with quotes not shown lately, and an author not twice within a few quotes.
        if let defaults = UserDefaults(suiteName: "cooldown-selftest-quotes") {
            defaults.removePersistentDomain(forName: "cooldown-selftest-quotes")
            let first = (0..<CooldownQuotes.all.count).map { _ in CooldownQuotes.next(in: defaults).text }
            check("quotes: each once per deck", Set(first).count == CooldownQuotes.all.count, "\(Set(first).count) different")
            let authors = first.map { text in CooldownQuotes.all.first { $0.text == text }!.author }
            let close = (4..<200).filter { authors[($0 - 4)..<$0].contains(authors[$0]) }.count
            check("quotes: authors kept apart", close == 0, "\(close) too close")
            let next = (0..<100).map { _ in CooldownQuotes.next(in: defaults).text }
            check("quotes: new deck skips recent ones", Set(next).isDisjoint(with: first.suffix(60)))
            defaults.removePersistentDomain(forName: "cooldown-selftest-quotes")
        }
        let keys = CooldownKeys(secret: secret)
        check("topic", keys.topic == "cooldown-b3a01aeb029a9923f0ad1b1d5b8df684", keys.topic)
        check("key", keys.keyHex == "531b285101d170abeb94eb3519aebd1029b04c290c5f1625716299b8b7a22f88", keys.keyHex)

        // A message survives the round trip; another key can't open it.
        let envelope = CooldownEnvelope(device: "selftest", kind: "state", sent: 0,
                                        data: CooldownStateData(groups: [CooldownGroup(id: "a1b2c3d4", name: "Doom", colorSlot: 0)]))
        if let json = try? JSONEncoder().encode(envelope), let sealed = try? keys.seal(json) {
            let opened = keys.open(sealed).flatMap { try? JSONDecoder().decode(CooldownEnvelope<CooldownStateData>.self, from: $0) }
            check("seal and open", opened?.data.groups.first?.name == "Doom")
            check("other key refused", CooldownKeys(secret: Data(1...15)).open(sealed) == nil)
            check("schedule null when off", String(data: json, encoding: .utf8)?.contains("\"schedule\":null") == true)
            // For checking the phone app's codec against this one (its SyncCodecTest opens a message like this).
            if CommandLine.arguments.contains("--print-sample") { lines.append("sample \(sealed)") }
        } else {
            check("seal", false)
        }

        // A message sealed by the phone app's codec (its SyncCodecTest) with the same key.
        let fromPhone = "I0trTDWuocSWwjd2iYVtZ2etoGBHe2r24hjIlCkg/PMrYZdQJMCgxeWALaE9ToX4L5VyJ9k667A5oiheAcGp/joFS3RtaaUsD5+bSLWZfok5V2j9kD7SXoxFN9EV4P3PIdGG94/mxtCfVt7pZ9ZOgQ=="
        let phoneMessage = keys.open(fromPhone).flatMap { try? JSONDecoder().decode(CooldownEnvelope<CooldownStateData>.self, from: $0) }
        check("opens the phone's message", phoneMessage?.device == "phone" && phoneMessage?.data.groups.first?.name == "YouTube")

        // The phone's JSON (fields it may not send yet take their defaults; an older phone's pause is ignored).
        let phone = #"{"id":"g1","name":"YouTube","sites":["youtube.com"],"sessionSeconds":900,"cooldownSeconds":3600,"pausedUntil":9223372036854775807,"schedule":{"days":[1,2,3,4,5],"start":540,"end":1080},"updatedAt":5}"#
        let group = try? JSONDecoder().decode(CooldownGroup.self, from: Data(phone.utf8))
        check("phone group reads", group?.sessionSeconds == 900 && group?.schedule?.days == [1, 2, 3, 4, 5] && group?.deleted == false
              && group?.emergencyUnlocks == 1)
        let generous = try? JSONDecoder().decode(CooldownGroup.self, from: Data(#"{"id":"g2","emergencyUnlocks":9}"#.utf8))
        check("emergency unlocks capped at 5", generous?.emergencyUnlocks == 5)

        // Schedule: Monday 2026-10-26, weekdays 09:00–18:00, and overnight 22:00–07:00.
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> CooldownMillis {
            calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!.cooldownMillis
        }
        let work = CooldownSchedule(days: [1, 2, 3, 4, 5], start: 9 * 60, end: 18 * 60)
        check("Monday 10:00 inside", work.window(at: at(26, 10)) != nil)
        check("Monday 19:00 outside", work.window(at: at(26, 19)) == nil)
        let nextMonday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 9))!.cooldownMillis
        check("Saturday outside, next start Monday 09:00", work.window(at: at(31, 12)) == nil && work.nextStart(after: at(31, 12)) == nextMonday)
        let night = CooldownSchedule(days: [5], start: 22 * 60, end: 7 * 60)
        check("Friday 23:00 inside overnight", night.window(at: at(30, 23)) != nil)
        check("Saturday 06:00 still inside", night.window(at: at(31, 6)) != nil)
        check("Saturday 08:00 outside", night.window(at: at(31, 8)) == nil)

        // Group phases.
        var timed = CooldownGroup(id: "x", name: "X", colorSlot: 0)
        timed.sessionEndsAt = at(26, 10, 2)
        timed.cooldownEndsAt = at(26, 10, 22)
        check("session", timed.phase(at: at(26, 10, 1)) == .session(endsAt: timed.sessionEndsAt, cooldownEndsAt: timed.cooldownEndsAt))
        check("cooldown", timed.phase(at: at(26, 10, 10)) == .cooldown(endsAt: timed.cooldownEndsAt))
        check("ready after", timed.phase(at: at(26, 10, 30)) == .ready)
        // An emergency unlock at 10:10, mid-cooldown (until 10:22): a session now, and the cooldown keeps its end.
        var rescued = timed
        rescued.sessionEndsAt = at(26, 10, 12)
        check("emergency session", rescued.phase(at: at(26, 10, 11)) == .session(endsAt: at(26, 10, 12), cooldownEndsAt: at(26, 10, 22)))
        check("then the same cooldown", rescued.phase(at: at(26, 10, 13)) == .cooldown(endsAt: at(26, 10, 22)))
        check("unlocked at the usual time", rescued.phase(at: at(26, 10, 22)) == .ready)
        // One at 10:21: the cooldown runs out during the session, so it is simply unlocked afterwards.
        rescued.sessionEndsAt = at(26, 10, 23)
        check("no cooldown after a late emergency session", rescued.phase(at: at(26, 10, 24)) == .ready)
        check("an old phone's pause is ignored", group?.phase(at: at(26, 10)) == .ready)
        timed.schedule = work
        check("off schedule frees it", { if case .offSchedule = timed.phase(at: at(26, 19)) { true } else { false } }())

        // Websites.
        check("host of a URL", CooldownStore.host(of: "https://www.youtube.com/watch?v=1") == "youtube.com")
        check("about:blank has none", CooldownStore.host(of: "about:blank") == nil)
        check("domain typed loosely", CooldownStore.normalizeDomain(" HTTPS://www.Instagram.com/explore ") == "instagram.com")
        return (lines, passed)
    }
}
