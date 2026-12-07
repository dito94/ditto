import Foundation

/// Reads and replaces the address of the front tab through AppleScript. macOS asks once per browser
/// (System Settings → Privacy & Security → Automation). Firefox has no scripting for its tabs, so it isn't covered.
@MainActor
final class CooldownBrowsers {
    /// Bundle id → what the browser calls its current tab.
    private static let tabNames: [String: String] = [
        "com.apple.Safari": "current tab",
        "com.google.Chrome": "active tab",
        "com.google.Chrome.beta": "active tab",
        "com.brave.Browser": "active tab",
        "com.microsoft.edgemac": "active tab",
        "company.thebrowser.Browser": "active tab", // Arc
        "com.vivaldi.Vivaldi": "active tab",
    ]

    static let names: [String: String] = [
        "com.apple.Safari": "Safari", "com.google.Chrome": "Chrome", "com.google.Chrome.beta": "Chrome Beta",
        "com.brave.Browser": "Brave", "com.microsoft.edgemac": "Edge", "company.thebrowser.Browser": "Arc",
        "com.vivaldi.Vivaldi": "Vivaldi",
    ]

    static func supports(_ bundleId: String) -> Bool { tabNames[bundleId] != nil }

    /// Browsers that refused access (AppleScript error -1743).
    private(set) var denied = Set<String>()
    private var readScripts: [String: NSAppleScript] = [:]

    /// The front tab's address, or nil (no window, no access).
    func currentURL(_ bundleId: String) -> String? {
        guard let tab = Self.tabNames[bundleId] else { return nil }
        let script = readScripts[bundleId] ?? NSAppleScript(source: """
            with timeout of 2 seconds
                tell application id "\(bundleId)"
                    if (count of windows) is 0 then return ""
                    return URL of \(tab) of front window
                end tell
            end timeout
            """)
        readScripts[bundleId] = script
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        if let code = error?[NSAppleScript.errorNumber] as? Int {
            if code == -1743 { denied.insert(bundleId) }
            return nil
        }
        denied.remove(bundleId)
        return result?.stringValue
    }

    /// Points the front tab at a blank page, so the browser stays open and usable.
    func blank(_ bundleId: String) {
        guard let tab = Self.tabNames[bundleId] else { return }
        var error: NSDictionary?
        NSAppleScript(source: """
            with timeout of 2 seconds
                tell application id "\(bundleId)" to set URL of \(tab) of front window to "about:blank"
            end timeout
            """)?.executeAndReturnError(&error)
    }
}
