import Foundation
import SwiftUI

/// The interface's words, by key (`Strings`). Ditto speaks English only.
enum L10n: String, CaseIterable {
    // Général
    case quit, history, back, loading, soundHelp, open, openHelp
    // Paramètres
    case fontTitle, soundToggle, launchToggle, launchError
    case popupStyle, styleGlass, styleBlack
    case hoverStyle, hoverOff, hoverSubtle, hoverBouncy
    case haloToggle
    case avatarTitle, mascotCount, done, shelfAI, shelfDesktop, shelfMovies, shelfTV, shelfGames
    case fontSystem, fontMono, fontMinecraft
    // Stats
    case today, tokensToday, period30, tokens30, topModel, analyzing, noActivity, partialCost
    case metricCost, metricTokens, tokensWord, projects
    // Quotas
    case quotaSession, quotaWeekly, quotaOpus, quotaSonnet, resetFmt
    case inDaysHours, inHoursMinutes, inMinutes
    // Âge / dates
    case ageNow, ageMinutes, ageHours, ageDays
    // Pied de page
    case updatedFmt, planUpdatedFmt, rateLimitFooter, retrySoon, genericError
    // Erreurs
    case errNoCredentials, errUnreadable, errKeychain, errUnauthorized, errRateLimited
    case errHTTP, errNetwork, errBadResponse, rateLimitedFull
    // Agents
    case statusNone, statusWorking, statusWaiting, statusApprovalTool, statusApprovalAction
    case noConversations, untitled
    // Codex
    case agentsTitle, agentsBoth, notchBarTitle, codexLimit, windowHours, windowDays, windowMonthly, codexNoReading
    case statusWorkingCodex, statusWorkingAntigravity, noRecentConversations
    // Task timer, launch animation
    case timerToggle, launchTitle, launchBurst, launchPush
    // Limits: rings or bars
    case limitsTitle, limitsRings, limitsBars, ringLeadTitle, timerOnHover
    // Extra brightness
    case brightnessToggle, brightnessOff, brightnessNow, brightnessHeld, brightnessStarting, brightnessUnsupported
    // Ping guard (AWDL)
    case awdlTitle, awdlToggle, awdlOff, awdlStarting, awdlActive, awdlFailed, awdlUnsupported, awdlPrompt
}

/// The words for the keys, passed down SwiftUI's environment (`t`).
struct Strings {
    /// Words, dates and numbers alike: "Fri 3:00 PM", "3.8B".
    static let locale = Locale(identifier: "en_US")
    var locale: Locale { Self.locale }

    /// `t(.key)` or `t(.key, arg1, arg2)`: `%@`, `%d`, `%02d` in the templates.
    func callAsFunction(_ key: L10n, _ args: CVarArg...) -> String {
        let template = Self.table[key] ?? key.rawValue
        return args.isEmpty ? template : String(format: template, locale: locale, arguments: args)
    }

    func quotaTitle(id: String, fallback: String) -> String {
        switch id {
        case "session": self(.quotaSession)
        case "weekly": self(.quotaWeekly)
        case "opus": self(.quotaOpus)
        case "sonnet": self(.quotaSonnet)
        default: fallback
        }
    }

    /// "8:00 PM".
    func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(locale))
    }

    /// A time that can be days away: "3:40 PM" within the next 18 hours, else the day too ("Fri 3 PM", "Fri 3:40 PM").
    func moment(_ date: Date, now: Date = .now) -> String { Self.moment(date, now: now) }

    static func moment(_ date: Date, now: Date = .now) -> String {
        guard date.timeIntervalSince(now) > 18 * 3600 else { return date.formatted(.dateTime.hour().minute().locale(locale)) }
        // To the nearest minute: the resets come as 11:59:59.
        let minute = Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded() * 60)
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).hour().locale(locale)
        return minute.formatted(Calendar.current.component(.minute, from: minute) == 0 ? style : style.minute())
    }

    // MARK: Table

    static let table: [L10n: String] = [
        .agentsTitle: "Agents", .agentsBoth: "Both", .notchBarTitle: "Notch bar", .limitsTitle: "Limits", .limitsRings: "Rings", .limitsBars: "Bars", .ringLeadTitle: "Percentage in the notch", .timerOnHover: "With several rings, the timer shows when you hover over the notch",
        .codexLimit: "Codex · %@", .windowHours: "%d h", .windowDays: "%d d", .windowMonthly: "Monthly",
        .codexNoReading: "Codex limits show up after your next Codex turn",
        .statusWorkingCodex: "Codex is working… %@", .statusWorkingAntigravity: "Antigravity is working… %@", .noRecentConversations: "No recent conversation",
        .haloToggle: "Notch glow", .avatarTitle: "Character", .timerToggle: "Task timer in the notch", .launchTitle: "Launch animation", .launchBurst: "Burst", .launchPush: "Push",
        .brightnessToggle: "Extra brightness", .brightnessOff: "Up to 2× brighter on the XDR display",
        .brightnessNow: "Now %@× · never past 1,000 nits",
        .brightnessHeld: "Now %@× · held at 1,000 nits, the most the screen sustains",
        .brightnessStarting: "Starting…", .brightnessUnsupported: "Needs an XDR display (14″ or 16″ MacBook Pro, Pro Display XDR)",
        .awdlTitle: "Ping guard",
        .awdlToggle: "Ping guard: turn off the AirDrop/AirPlay radio (AWDL) to stop Wi-Fi lag spikes while cloud gaming",
        .awdlOff: "Turns off AirDrop/AirPlay (AWDL) to stop ping spikes · the first time asks for your password once to install a small helper",
        .awdlStarting: "Starting…", .awdlActive: "AWDL off · AirDrop, AirPlay and Handoff paused",
        .awdlFailed: "The helper couldn't be installed · try again", .awdlUnsupported: "No AWDL interface on this Mac",
        .awdlPrompt: "Ditto needs to install its ping-guard helper, which turns off the AirDrop radio (AWDL) while the toggle is on.",
        .mascotCount: "%d to choose from", .done: "Done", .shelfAI: "AI", .shelfDesktop: "Desktop", .shelfMovies: "Movies",
        .shelfTV: "TV", .shelfGames: "Games",
        .hoverStyle: "Notch hover", .hoverOff: "Still", .hoverSubtle: "Subtle", .hoverBouncy: "Bouncy",
        .popupStyle: "Popup background", .styleGlass: "Glass", .styleBlack: "Black",
        .quit: "Quit", .history: "History", .back: "Back", .loading: "Loading…", .open: "Open", .openHelp: "Open it where it runs",
        .soundHelp: "Mute sounds and mascot bubbles",
        .fontTitle: "Time font", .soundToggle: "Agent notification sound",
        .launchToggle: "Launch Ditto at login", .launchError: "Couldn't change launch at login",
        
        .fontSystem: "System", .fontMono: "Mono", .fontMinecraft: "Minecraft",
        .today: "Today", .tokensToday: "Tokens today", .period30: "30 days", .tokens30: "Tokens 30 d",
        .topModel: "Top model", .analyzing: "Analyzing logs…", .noActivity: "No activity in 30 days",
        .partialCost: "Some models lack pricing — cost is partial",
        .metricCost: "Cost", .metricTokens: "Tokens", .tokensWord: "tokens", .projects: "Projects",
        .quotaSession: "Session", .quotaWeekly: "Weekly", .quotaOpus: "Opus", .quotaSonnet: "Sonnet",
        .resetFmt: "resets %@",
        .inDaysHours: "in %dd %dh", .inHoursMinutes: "in %dh %02d", .inMinutes: "in %d min",
        .ageNow: "just now", .ageMinutes: "%d min ago", .ageHours: "%dh %02d ago", .ageDays: "%dd ago",
        .updatedFmt: "updated %@", .planUpdatedFmt: "%@ · updated %@",
        .rateLimitFooter: "last values: %@ · usage API rate limit, retry %@",
        .retrySoon: "soon", .genericError: "Error",
        .errNoCredentials: "Claude Code is signed out — use Sign in below",
        .errUnreadable: "Unreadable Claude Code credentials", .errKeychain: "Keychain access denied",
        .errUnauthorized: "Claude Code login needs renewing — retrying by itself",
        .errRateLimited: "The usage API is rate-limiting requests", .errHTTP: "HTTP error %d", .errNetwork: "Network: %@",
        .errBadResponse: "unexpected response",
        .rateLimitedFull: "The usage API is rate-limiting requests (your Claude limit is not reached). Retrying at %@.",
        .statusNone: "No agent waiting", .statusWorking: "Claude is working… %@",
        .statusWaiting: "%@ · waiting for your reply", .statusApprovalTool: "%@ · permission required",
        .statusApprovalAction: "%@ · action required",
        .noConversations: "No recent Claude Code conversation", .untitled: "Conversation",
    ]
}

// MARK: - Environnement SwiftUI

private struct StringsKey: EnvironmentKey {
    static let defaultValue = Strings()
}

extension EnvironmentValues {
    /// `@Environment(\.t) var t` puis `t(.quit)`.
    var t: Strings {
        get { self[StringsKey.self] }
        set { self[StringsKey.self] = newValue }
    }
}
