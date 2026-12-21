import Foundation
import os
import Security

/// Token OAuth que Claude Code range dans le Keychain (`Claude Code-credentials`).
/// Lecture seule : on ne rafraîchit jamais le token nous-mêmes, sinon on invaliderait
/// le refresh token de Claude Code. Claude Code le renouvelle tout seul quand il tourne.
struct ClaudeCredentials {
    /// Last login summary written to the log (expiry, scopes, plan — never the token), to log changes only.
    /// (Locked: the usage and the cloud readers load the credentials from their own threads.)
    private static let lastLoginSummary = OSAllocatedUnfairLock(initialState: "")

    let accessToken: String
    /// End of the short-lived access token (about 8 hours). Claude Code renews it itself when it runs.
    let expiresAt: Date?
    /// End of the sign-in itself: past this date only a new sign-in in the browser helps.
    let signInExpiresAt: Date?
    let subscriptionType: String?

    /// The access token has run out: Claude Code has to renew it before Anthropic accepts it again.
    var isExpired: Bool { expiresAt.map { $0 <= .now } ?? false }

    static func load() throws -> ClaudeCredentials {
        var data = try readKeychainItem()
        // `security -w` prints the item as hex when it contains non-printable bytes.
        if let decoded = hexDecoded(data) { data = decoded }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            UsageModel.diag("credentials: not JSON")
            throw UsageError.unreadableCredentials
        }
        // Only Claude Code's own claude.ai login. The same entry also holds logins to MCP servers (`mcpOAuth`):
        // those tokens belong to other services and must never be sent to Anthropic.
        guard
            let oauth = root["claudeAiOauth"] as? [String: Any],
            let token = oauth["accessToken"] as? String, !token.isEmpty
        else {
            UsageModel.diag("credentials: no Claude login in the entry (sections: \(root.keys.sorted().joined(separator: ", ")))")
            throw UsageError.noCredentials
        }

        // expiresAt = millisecondes depuis epoch
        let expiry = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        let signInExpiry = (oauth["refreshTokenExpiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        let scopes = (oauth["scopes"] as? [String])?.joined(separator: " ") ?? "?"
        let summary = "login: access token expires \(expiry.map { "\($0)" } ?? "?"), sign-in valid until \(signInExpiry.map { "\($0)" } ?? "not stated"), scopes: \(scopes), plan: \(oauth["subscriptionType"] as? String ?? "?")"
        let isNew = lastLoginSummary.withLock { last in
            defer { last = summary }
            return last != summary
        }
        if isNew { UsageModel.diag(summary) }
        return ClaudeCredentials(
            accessToken: token,
            expiresAt: expiry,
            signInExpiresAt: signInExpiry,
            subscriptionType: oauth["subscriptionType"] as? String
        )
    }

    private static func hexDecoded(_ data: Data) -> Data? {
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.count >= 2, text.count % 2 == 0,
              text.allSatisfy(\.isHexDigit) else { return nil }
        var bytes = [UInt8](); bytes.reserveCapacity(text.count / 2)
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
            bytes.append(byte); index = next
        }
        return Data(bytes)
    }

    /// Lecture via `/usr/bin/security` plutôt que `SecItemCopyMatching`.
    ///
    /// Le Trousseau lie l'autorisation "Toujours autoriser" à la *signature* de l'app demandeuse. Or un
    /// build signé ad-hoc change de signature (cdhash) à chaque compilation : macOS redemandait donc
    /// l'autorisation à chaque nouvelle version. `security` est un binaire Apple à signature stable, déjà
    /// autorisé par l'entrée : lecture silencieuse, sans élargir aucun droit d'accès.
    private static func readKeychainItem() throws -> Data {
        if let viaTool = readViaSecurityTool() { return viaTool }
        return try readViaSecItem() // repli : accès direct (peut afficher l'invite du Trousseau)
    }

    private static func readViaSecurityTool() -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty else { return nil }
        return data
    }

    private static func readViaSecItem() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess: break
        case errSecItemNotFound: throw UsageError.noCredentials
        default: throw UsageError.keychainDenied(status)
        }
        guard let data = item as? Data else { throw UsageError.unreadableCredentials }
        return data
    }
}
