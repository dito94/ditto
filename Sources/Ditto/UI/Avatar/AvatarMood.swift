/// Avatar timings shared by Clawd and Clippy.
enum AvatarTiming {
    /// Idle this long (seconds, nothing going on) and he falls asleep.
    static let sleepAfter: Double = 180
}

/// Ce que l'avatar "ressent", déduit de l'état des agents. Pilote ses animations.
enum AvatarMood: Hashable {
    case idle                       // rien à signaler
    case working(AvatarActivity)    // l'agent travaille, avec tel outil
    case waiting                    // l'agent a répondu, il attend ta réponse
    case worried                    // replied, but the turn went badly ("done, but…", `TurnVerdict.trouble`)
    case attention                  // besoin d'une autorisation
    case pushing                    // naissance de la pastille : il pousse les bords (voir `birthSequence`)

    init(_ state: AgentState, tool: String? = nil, verdict: TurnVerdict? = nil) {
        switch state {
        case .idle: self = .idle
        case .working: self = .working(AvatarActivity(tool: tool))
        case .waitingReply: self = verdict?.trouble == nil ? .waiting : .worried
        case .needsApproval: self = .attention
        }
    }

    /// Toutes les humeurs, chaque activité comprise (planche contact, page de visualisation).
    static let gallery: [AvatarMood] = [.idle] + AvatarActivity.allCases.map { .working($0) } + [.waiting, .worried, .attention, .pushing]

    /// Nom court, pour les planches de debug.
    var label: String {
        switch self {
        case .working(let activity): "working.\(activity)"
        default: "\(self)"
        }
    }
}
