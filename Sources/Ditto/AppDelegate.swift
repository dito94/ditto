import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchController?
    private var screenWatch: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        PreferencesMigration.run() // avant toute lecture des préférences
        URLCache.shared.memoryCapacity = 0
        URLCache.shared.diskCapacity = 0
        startNotch()
        Probe.start()
    }

    /// No screen yet (opened at login with the lid closed): the notch comes with the first one, instead of never.
    private func startNotch() {
        guard notch == nil else { return }
        notch = NotchController()
        if notch != nil {
            screenWatch.map(NotificationCenter.default.removeObserver)
            screenWatch = nil
        } else if screenWatch == nil {
            UsageModel.diag("launch: no screen yet, waiting for one")
            screenWatch = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startNotch() }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AWDLGuard.shared.shutdown() // la radio AWDL revient ; le réglage reste pour le prochain lancement
    }
}
