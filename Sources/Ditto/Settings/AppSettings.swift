import CoreText
import Foundation
import Observation
import os
import ServiceManagement
import SwiftUI

/// Police de l'heure de reset affichée à droite du donut.
enum TimeFont: String, CaseIterable, Identifiable {
    case minecraft, system, mono

    var id: String { rawValue }

    func label(_ t: Strings) -> String {
        switch self {
        case .minecraft: t(.fontMinecraft)
        case .system: t(.fontSystem)
        case .mono: t(.fontMono)
        }
    }

    func font(size: CGFloat) -> Font {
        switch self {
        case .minecraft:
            FontRegistry.registerBundledFonts()
            return .custom("Monocraft-Bold", size: size)
        case .system: return .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
        case .mono: return .system(size: size, weight: .semibold, design: .monospaced)
        }
    }
}

/// Which wing of the notch Clawd lives in; the limit bars take the other one.
/// `.right` is the original Clawdio layout.
enum ClawdSide: String, CaseIterable, Identifiable {
    case left, right
    var id: String { rawValue }
}

/// Comportement de la pastille au survol.
enum HoverStyle: String, CaseIterable, Identifiable {
    case off      // la pastille ne bouge pas (Clawd fait juste un petit saut)
    case subtle   // léger grossissement, sans rebond
    case bouncy   // grossissement marqué avec rebond

    var id: String { rawValue }

    var grow: CGSize {
        switch self {
        case .off: .zero
        case .subtle: CGSize(width: 10, height: 2)
        case .bouncy: NotchGeometry.maxHoverGrow
        }
    }
}

/// Matière du fond du popup.
enum PopupStyle: String, CaseIterable, Identifiable {
    case glass, black
    var id: String { rawValue }
}

/// Préférences de l'app (UserDefaults).
@MainActor @Observable
final class AppSettings {
    private(set) var timeFont: TimeFont
    private(set) var popupStyle: PopupStyle
    private(set) var hoverStyle: HoverStyle
    private(set) var clawdSide: ClawdSide
    /// Personnage de l'avatar (notch et popup).
    private(set) var avatar: AvatarCharacter
    /// Halo autour du notch (au lancement et tant qu'un agent attend).
    private(set) var haloEnabled: Bool
    /// The task timer in the notch's second row (Settings): how long the working session's task has been running.
    private(set) var taskTimer: Bool
    /// How the pill appears when Ditto starts (Settings → Launch animation).
    private(set) var launchStyle: LaunchStyle
    private(set) var launchAtLogin: Bool
    private(set) var launchError: String?
    /// Which agents to follow (Settings → Agents: Claude, Codex, Antigravity, any of them); until chosen, whichever
    /// is installed.
    private(set) var agents: AgentChoice
    /// The limit the notch's bar shows (Settings → Notch bar): "session" (Claude's 5 hours) or a Codex row id
    /// (`CodexLimits`). With both agents followed, the other one's bar goes under it.
    private(set) var notchBar: String
    /// How the limits are drawn: rings round each agent's logo, or bars (`LimitStyle`).
    private(set) var limitStyle: LimitStyle
    /// Rings: the window of the outer one (`RingLead`).
    private(set) var ringLead: RingLead
    /// Told when `agents` changes (`NotchController` passes it on to the sessions and the limits).
    @ObservationIgnored var onAgentsChange: ((AgentChoice) -> Void)?

    init() {
        let stored = UserDefaults.standard.string(forKey: "clawdio.timeFont")
        timeFont = stored.flatMap(TimeFont.init(rawValue:)) ?? .system
        popupStyle = UserDefaults.standard.string(forKey: "clawdio.popupStyle").flatMap(PopupStyle.init(rawValue:)) ?? .glass
        hoverStyle = UserDefaults.standard.string(forKey: "clawdio.hoverStyle").flatMap(HoverStyle.init(rawValue:)) ?? .off
        clawdSide = UserDefaults.standard.string(forKey: "clawdio.clawdSide").flatMap(ClawdSide.init(rawValue:)) ?? .left
        avatar = UserDefaults.standard.string(forKey: "clawdio.avatar").flatMap(AvatarCharacter.init(rawValue:)) ?? .clawd
        haloEnabled = UserDefaults.standard.object(forKey: "clawdio.halo") as? Bool ?? true
        taskTimer = UserDefaults.standard.object(forKey: "clawdio.taskTimer") as? Bool ?? true
        launchStyle = UserDefaults.standard.string(forKey: "clawdio.launchStyle").flatMap(LaunchStyle.init(rawValue:)) ?? .burst
        launchAtLogin = SMAppService.mainApp.status == .enabled
        agents = UserDefaults.standard.string(forKey: "clawdio.agents").flatMap(AgentChoice.init(rawValue:)) ?? .installed
        notchBar = UserDefaults.standard.string(forKey: "clawdio.notchBar") ?? "session"
        limitStyle = UserDefaults.standard.string(forKey: "clawdio.limitStyle").flatMap(LimitStyle.init(rawValue:)) ?? .rings
        ringLead = UserDefaults.standard.string(forKey: "clawdio.ringLead").flatMap(RingLead.init(rawValue:)) ?? .short
        UserDefaults.standard.removeObject(forKey: "clawdio.language") // the language choice, until 2026-12-22
    }

    func setAgents(_ choice: AgentChoice) {
        agents = choice
        UserDefaults.standard.set(choice.rawValue, forKey: "clawdio.agents")
        onAgentsChange?(choice)
    }

    func setNotchBar(_ id: String) {
        notchBar = id
        UserDefaults.standard.set(id, forKey: "clawdio.notchBar")
    }

    func setLimitStyle(_ style: LimitStyle) {
        limitStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "clawdio.limitStyle")
    }

    func setRingLead(_ lead: RingLead) {
        ringLead = lead
        UserDefaults.standard.set(lead.rawValue, forKey: "clawdio.ringLead")
    }

    func setHaloEnabled(_ enabled: Bool) {
        haloEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "clawdio.halo")
    }

    func setLaunchStyle(_ style: LaunchStyle) {
        launchStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "clawdio.launchStyle")
    }

    func setTaskTimer(_ enabled: Bool) {
        taskTimer = enabled
        UserDefaults.standard.set(enabled, forKey: "clawdio.taskTimer")
    }

    func setAvatar(_ character: AvatarCharacter) {
        avatar = character
        UserDefaults.standard.set(character.rawValue, forKey: "clawdio.avatar")
        MascotFrames.shared.clear(except: character)
    }

    func setHoverStyle(_ style: HoverStyle) {
        hoverStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "clawdio.hoverStyle")
    }

    func setPopupStyle(_ style: PopupStyle) {
        popupStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "clawdio.popupStyle")
    }

    /// The interface's words.
    let t = Strings()

    func setTimeFont(_ font: TimeFont) {
        timeFont = font
        UserDefaults.standard.set(font.rawValue, forKey: "clawdio.timeFont")
    }

    func setClawdSide(_ side: ClawdSide) {
        clawdSide = side
        UserDefaults.standard.set(side.rawValue, forKey: "clawdio.clawdSide")
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchError = nil
        } catch {
            launchError = t(.launchError)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Enregistre les polices embarquées (Monocraft, licence OFL) pour ce processus.
enum FontRegistry {
    private static let state = OSAllocatedUnfairLock(initialState: false)

    static func registerBundledFonts() {
        let shouldRegister = state.withLock { registered -> Bool in
            if registered { return false }
            registered = true
            return true
        }
        guard shouldRegister else { return }

        var folders: [URL] = []
        if let resources = Bundle.main.resourceURL { folders.append(resources.appending(path: "Fonts")) }
        #if DEBUG
        // `swift run` / snapshots : pas de bundle .app, on lit le dossier du dépôt.
        folders.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Fonts"))
        #endif

        for folder in folders {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for url in files where ["ttf", "ttc", "otf"].contains(url.pathExtension.lowercased()) {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) // erreur "déjà enregistrée" sans conséquence
            }
        }
    }
}

/// L'app s'appelait Claudio (`dev.claudio.notch`, clés `claudio.*`). Au premier lancement de Clawdio, reprend ses
/// préférences et le dernier quota connu, une seule fois. Rien n'est supprimé côté ancienne app.
enum PreferencesMigration {
    private static let doneKey = "clawdio.migratedFromClaudio"

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }
        guard let old = UserDefaults(suiteName: "dev.claudio.notch")?.persistentDomain(forName: "dev.claudio.notch") else { return }
        for (key, value) in old where key.hasPrefix("claudio.") {
            let renamed = "clawdio." + key.dropFirst("claudio.".count)
            if defaults.object(forKey: renamed) == nil { defaults.set(value, forKey: renamed) }
        }
    }
}
