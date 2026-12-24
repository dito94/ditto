import SwiftUI

/// Personnage de l'avatar, choisi dans les Paramètres. All drawn in vector on the same 16 × 16 grid: Clawd and
/// Clippy have their own views (`ClawdView`, `ClippyView`), the pop-culture homages share `MascotView` (drawings in
/// MascotFigures.swift and Cast/, one file per newer character with its voice). Personal build: the homages belong to
/// their studios and stay out of anything published.
enum AvatarCharacter: String, CaseIterable, Identifiable {
    case clawd  // la mascotte de Claude Code
    case clippy // the paper-clip assistant
    case hal    // HAL 9000 — 2001: A Space Odyssey
    case wallE  // WALL-E
    case r2d2   // R2-D2 — Star Wars
    case pacMan // Pac-Man
    case marvin // Marvin — The Hitchhiker's Guide to the Galaxy
    case soot   // soot sprites — Spirited Away / My Neighbor Totoro
    case bender     // Bender — Futurama
    case c3po       // C-3PO — Star Wars
    case johnny5    // Johnny 5 — Short Circuit
    case claptrap   // Claptrap — Borderlands
    case mrHandy    // Mr. Handy — Fallout
    case glados     // GLaDOS — Portal
    case turret     // the turret — Portal
    case tars       // TARS — Interstellar
    case maxHeadroom// Max Headroom
    case dalek      // a Dalek — Doctor Who
    case k9         // K-9 — Doctor Who
    case happyMac   // the Happy Mac — classic Mac OS
    case clarus     // Clarus the dogcow — classic Mac OS
    case pokemonDitto // Ditto — Pokémon (raw value kept clear of a possible mascot of the app's own robot, `DittoFigure`)
    case grok       // Grok Bot — xAI's agents (the round head with two eyes, 2026)
    case metaMuse   // Jolly — the mascot of Meta's agent Muse (2026)
    case rocky      // Rocky the Eridian — Project Hail Mary (the old pixel Rockys left no saved value to migrate)

    case quiver     // Quiver — the app's own: a timid whippet in a big jumper

    var id: String { rawValue }

    /// Nom propre : identique dans toutes les langues.
    var name: String {
        switch self {
        case .clawd: "Clawd"
        case .clippy: "Clippy"
        case .hal: "HAL 9000"
        case .wallE: "WALL-E"
        case .r2d2: "R2-D2"
        case .pacMan: "Pac-Man"
        case .marvin: "Marvin"
        case .soot: "Soot sprites"
        case .bender: "Bender"
        case .c3po: "C-3PO"
        case .johnny5: "Johnny 5"
        case .claptrap: "Claptrap"
        case .mrHandy: "Mr. Handy"
        case .glados: "GLaDOS"
        case .turret: "Turret"
        case .tars: "TARS"
        case .maxHeadroom: "Max Headroom"
        case .dalek: "Dalek"
        case .k9: "K-9"
        case .happyMac: "Happy Mac"
        case .clarus: "Clarus"
        case .pokemonDitto: "Ditto"
        case .grok: "Grok Bot"
        case .metaMuse: "Meta Muse"
        case .rocky: "Rocky"
        case .quiver: "Quiver"
        }
    }
}

extension AvatarCharacter {
    /// Its shelf in the mascot picker (`MascotGroup`).
    var group: MascotGroup {
        switch self {
        case .clawd, .clippy, .grok, .metaMuse: .ai
        case .happyMac, .clarus, .quiver: .desktop
        case .wallE, .r2d2, .c3po, .johnny5, .tars, .hal, .rocky, .soot: .movies
        // Marvin made room for Rocky: the Guide was a TV series too (BBC, 1981).
        case .bender, .k9, .dalek, .maxHeadroom, .marvin: .tv
        case .pacMan, .glados, .turret, .claptrap, .mrHandy, .pokemonDitto: .games
        }
    }
}

/// Shelves of the mascot picker, so the growing cast never crowds Settings: one shelf shows at a time, and none holds
/// more than two rows (eight).
enum MascotGroup: String, CaseIterable, Identifiable {
    case ai, desktop, movies, tv, games

    var id: String { rawValue }

    /// Its tab label, translated through `t(…)`.
    var title: L10n {
        switch self {
        case .ai: .shelfAI
        case .desktop: .shelfDesktop
        case .movies: .shelfMovies
        case .tv: .shelfTV
        case .games: .shelfGames
        }
    }

    var members: [AvatarCharacter] { AvatarCharacter.allCases.filter { $0.group == self } }
}

// MARK: - Environnement SwiftUI

private struct AvatarCharacterKey: EnvironmentKey {
    static let defaultValue = AvatarCharacter.clawd
}

extension EnvironmentValues {
    /// Personnage joué par toutes les `AvatarView` du notch et du popup (réglage `AppSettings.avatar`).
    var avatarCharacter: AvatarCharacter {
        get { self[AvatarCharacterKey.self] }
        set { self[AvatarCharacterKey.self] = newValue }
    }
}
