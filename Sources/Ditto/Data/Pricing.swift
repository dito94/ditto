import Foundation

/// Tarifs API en $ par million de tokens.
/// Les logs de Claude Code ne contiennent pas de prix : le coût affiché est une *estimation
/// au tarif API* (ce qu'aurait coûté le même usage en pay-as-you-go), pas ta facture d'abonnement.
struct Rates {
    let input: Double
    let output: Double
    let cacheRead: Double
    let cacheWrite5m: Double
    let cacheWrite1h: Double

    /// Multiplicateurs standards : écriture cache 5 min = 1,25×, 1 h = 2×, lecture = 0,1×.
    init(input: Double, output: Double, cacheRead: Double? = nil) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead ?? input * 0.1
        self.cacheWrite5m = input * 1.25
        self.cacheWrite1h = input * 2
    }

    func cost(_ r: TokenRecord) -> Double {
        cost(input: r.input, output: r.output, cacheRead: r.cacheRead, write5m: r.write5m, write1h: r.write1h)
    }

    func cost(input: Int, output: Int, cacheRead: Int, write5m: Int, write1h: Int) -> Double {
        (Double(input) * self.input
            + Double(output) * self.output
            + Double(cacheRead) * self.cacheRead
            + Double(write5m) * cacheWrite5m
            + Double(write1h) * cacheWrite1h) / 1_000_000
    }
}

struct ModelInfo {
    let family: String       // "sonnet", "opus", "fable", "haiku"…
    let displayName: String  // "Sonnet 5", "Fable 5.1"
    let rates: Rates
    /// false = famille inconnue, tarif de repli → le coût affiché est partiel.
    let isPriced: Bool
}

enum Pricing {
    /// "claude-fable-5-1" → Fable 5.1 · "claude-opus-4-5-20251101" → Opus 4.5 · "claude-3-5-sonnet-…" → Sonnet 3.5;
    /// Codex's and Antigravity's models: "gpt-5.6-luna" → GPT-5.6 Luna, "gemini-3.1-pro-high" → Gemini 3.1 Pro.
    static func info(for modelID: String) -> ModelInfo {
        if let other = otherInfo(for: modelID) { return other }
        let base = modelID.components(separatedBy: "[")[0]
        var parts = base.split(separator: "-").map(String.init)
        if parts.first == "claude" { parts.removeFirst() }
        parts.removeAll { $0.count == 8 && Int($0) != nil } // suffixe de date

        let family = parts.first { Int($0) == nil } ?? base
        let numbers = parts.compactMap(Int.init)
        let version = numbers.map(String.init).joined(separator: ".")
        let versionValue = Double(numbers.first ?? 0) + Double(numbers.dropFirst().first ?? 0) / 10

        let rates: Rates
        var isPriced = true
        switch family {
        case "fable", "mythos": rates = Rates(input: 10, output: 50, cacheRead: 0.25)
        case "opus": rates = versionValue >= 4.5 ? Rates(input: 5, output: 25) : Rates(input: 15, output: 75)
        case "sonnet": rates = versionValue >= 5 ? Rates(input: 2, output: 10) : Rates(input: 3, output: 15)
        case "haiku":
            rates = versionValue >= 4.5 ? Rates(input: 1, output: 5)
                : versionValue >= 3.5 ? Rates(input: 0.8, output: 4)
                : Rates(input: 0.25, output: 1.25)
        default:
            rates = Rates(input: 3, output: 15)
            isPriced = false
        }
        let name = version.isEmpty ? family.capitalized : "\(family.capitalized) \(version)"
        return ModelInfo(family: family, displayName: name, rates: rates, isPriced: isPriced)
    }

    /// OpenAI's (Codex, Antigravity's GPT-OSS) and Google's (Antigravity) models, at their API prices as listed in
    /// October 2026 (OpenAI's model pages and third-party trackers quoting the official pages: GPT-5.6 Luna after its
    /// July cut, GPT-5.6 Sol's promotional price, GPT-6 Astra, GPT-6.1 Sol, Gemini 3.x). Cached input at a tenth of the input price, as both bill it. nil: not one of theirs.
    private static func otherInfo(for modelID: String) -> ModelInfo? {
        let id = modelID.lowercased()
        let words = id.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let head = words.first else { return nil }
        let version = words.dropFirst().first { $0.first?.isNumber == true } ?? ""
        let variant = words.dropFirst().first { $0.first?.isNumber == false } ?? ""
        func info(_ family: String, _ name: String, _ input: Double, _ output: Double, priced: Bool = true) -> ModelInfo {
            ModelInfo(family: family, displayName: name, rates: Rates(input: input, output: output), isPriced: priced)
        }
        switch head {
        case "gpt":
            if variant == "oss" { return info("gpt", "GPT-OSS", 0.15, 0.6) }
            let name = "GPT-" + version + (variant.isEmpty ? "" : " " + variant.capitalized)
            switch (version, variant) {
            case ("5.6", "luna"): return info("gpt", name, 0.2, 1.2)
            case ("5.6", "sol"): return info("gpt", name, 4, 20) // promotional, through at least 2026-11-21
            case ("6.1", "sol"), ("6", "sol"): return info("gpt", name, 2, 10)
            case ("6", "astra"): return info("gpt", name, 10, 50)
            case ("5.5", _): return info("gpt", name, 5, 30)
            case ("5.2", ""), ("5.2", "codex"): return info("gpt", name, 1.75, 14)
            case (_, "mini"): return info("gpt", name, 0.25, 2)
            case (_, "nano"): return info("gpt", name, 0.05, 0.4)
            case ("5", _), ("5.1", _): return info("gpt", name, 1.25, 10)
            default: return info("gpt", name, 2, 10, priced: false)
            }
        case "gemini":
            let tier = words.contains("flash") ? (words.contains("lite") ? "Flash-Lite" : "Flash") : words.contains("pro") ? "Pro" : variant.capitalized
            let name = "Gemini \(version) \(tier)"
            switch tier {
            case "Pro": return version.hasPrefix("2") ? info("gemini", name, 1.25, 10) : info("gemini", name, 2, 12)
            case "Flash-Lite": return info("gemini", name, 0.25, 1.5)
            case "Flash":
                if version.hasPrefix("2") { return info("gemini", name, 0.3, 2.5) }
                return version.hasPrefix("3.5") ? info("gemini", name, 1.5, 9) : info("gemini", name, 0.5, 3)
            default: return info("gemini", name, 2, 12, priced: false)
            }
        case "codex":
            // Codex's own reviewer (`codex-auto-review`): its model isn't said.
            return info("gpt", "Codex review", 2, 10, priced: false)
        case "antigravity":
            return info("other", "Antigravity", 2, 12, priced: false)
        default:
            return nil
        }
    }
}
