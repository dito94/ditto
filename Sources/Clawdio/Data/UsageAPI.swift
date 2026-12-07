import Foundation

enum UsageError: LocalizedError {
    case noCredentials
    case unreadableCredentials
    case keychainDenied(OSStatus)
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case http(Int)
    case network(String)
    case badResponse

    /// Message dans la langue choisie.
    func message(_ t: Strings) -> String {
        switch self {
        case .noCredentials: t(.errNoCredentials)
        case .unreadableCredentials: t(.errUnreadable)
        case .keychainDenied: t(.errKeychain)
        case .unauthorized: t(.errUnauthorized)
        case .rateLimited: t(.errRateLimited)
        case .http(let code): t(.errHTTP, code)
        case .network(let detail): t(.errNetwork, detail)
        case .badResponse: t(.errNetwork, t(.errBadResponse))
        }
    }

    /// Anglais par défaut (journaux / `LocalizedError`) ; l'UI utilise `message(_:)`.
    var errorDescription: String? { message(Strings(.en)) }

    /// Délai avant la prochaine tentative après cette erreur.
    var retryDelay: Duration {
        switch self {
        case .rateLimited(let after): .seconds(max(after ?? 0, 300)) // le recul exponentiel est géré par UsageModel
        case .unauthorized, .network: .seconds(30)
        default: .seconds(120)
        }
    }
}

struct UsageResponse: Decodable {
    struct Window: Decodable {
        let utilization: Double?   // 0…100
        let resetsAt: Date?
        /// The API's own verdict on this window, when it gives one (see `LimitLevel(severity:)`).
        let severity: String?

        private enum CodingKeys: String, CodingKey { case utilization, resetsAt, severity }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            utilization = try container.decodeIfPresent(Double.self, forKey: .utilization)
            resetsAt = try container.decodeIfPresent(Date.self, forKey: .resetsAt)
            severity = container.lenientString(.severity)
        }
    }

    /// An entry of `limits`, the newer list of every limit that applies (e.g. `weekly_scoped` to one model on Team
    /// plans: `scope.model.display_name` = "Fable").
    struct Limit: Decodable {
        struct Scope: Decodable {
            struct Model: Decodable { let displayName: String? }
            let model: Model?
        }
        let kind: String?
        let percent: Double?   // 0…100
        let resetsAt: Date?
        let scope: Scope?
        /// "normal", "warning"… (undocumented; see `LimitLevel(severity:)`).
        let severity: String?

        private enum CodingKeys: String, CodingKey { case kind, percent, resetsAt, scope, severity }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decodeIfPresent(String.self, forKey: .kind)
            percent = try container.decodeIfPresent(Double.self, forKey: .percent)
            resetsAt = try container.decodeIfPresent(Date.self, forKey: .resetsAt)
            scope = try container.decodeIfPresent(Scope.self, forKey: .scope)
            severity = container.lenientString(.severity)
        }
    }

    let fiveHour: Window?
    let sevenDay: Window?
    let sevenDayOpus: Window?
    let sevenDaySonnet: Window?
    let limits: [Limit]

    /// The 5-hour window in `limits`, for its severity. Its `kind` isn't documented: the first one scoped to no model
    /// that names five hours or a session.
    var sessionLimit: Limit? {
        limits.first { limit in
            guard limit.scope?.model == nil, let kind = limit.kind?.lowercased() else { return false }
            return kind.contains("five") || kind.contains("5h") || kind.contains("session")
        }
    }

    /// The overall 7-day limit in `limits` ("weekly_all"), for its severity: the first scoped to no model that names a
    /// week.
    var weeklyLimit: Limit? {
        limits.first { limit in
            guard limit.scope?.model == nil, let kind = limit.kind?.lowercased() else { return false }
            return kind.contains("week") || kind.contains("seven") || kind.contains("7d")
        }
    }

    /// The limit scoped to one model, by its display name ("Fable").
    func modelLimit(_ name: String) -> Limit? {
        limits.first { $0.scope?.model?.displayName?.caseInsensitiveCompare(name) == .orderedSame }
    }

    private enum CodingKeys: String, CodingKey {
        case fiveHour, sevenDay, sevenDayOpus, sevenDaySonnet, limits
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try container.decodeIfPresent(Window.self, forKey: .fiveHour)
        sevenDay = try container.decodeIfPresent(Window.self, forKey: .sevenDay)
        sevenDayOpus = try container.decodeIfPresent(Window.self, forKey: .sevenDayOpus)
        sevenDaySonnet = try container.decodeIfPresent(Window.self, forKey: .sevenDaySonnet)
        // Newer and undocumented: a shape change here must never cost the 5h number.
        limits = (try? container.decodeIfPresent([Limit].self, forKey: .limits)) ?? []
    }
}

private extension KeyedDecodingContainer {
    /// An undocumented word (`severity`): anything but a string reads as nil, so it can never cost the limit it's
    /// attached to (the 5h number, the Fable bar).
    func lenientString(_ key: Key) -> String? { try? decodeIfPresent(String.self, forKey: key) }
}

enum UsageAPI {
    private static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    static func fetch(token: String) async throws -> UsageResponse {
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("Clawdio/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UsageError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw UsageError.http(-1) }
        switch http.statusCode {
        case 200: break
        case 401, 403: throw UsageError.unauthorized
        case 429:
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw UsageError.rateLimited(retryAfter: retry)
        default: throw UsageError.http(http.statusCode)
        }

        #if DEBUG
        if ProcessInfo.processInfo.environment["CLAWDIO_DUMP_USAGE"] != nil, let body = String(data: data, encoding: .utf8) {
            print("usage API response:", body)
        }
        #endif
        do {
            return try decode(data)
        } catch {
            throw UsageError.badResponse
        }
    }

    /// The response's JSON: snake_case keys, ISO 8601 dates with or without fractions of a second.
    static func decode(_ data: Data) throws -> UsageResponse {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            // "2026-09-21T18:00:00.464516+00:00" — avec ou sans fractions
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: raw) { return date }
            if let date = ISO8601DateFormatter().date(from: raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
        }
        return try decoder.decode(UsageResponse.self, from: data)
    }
}
