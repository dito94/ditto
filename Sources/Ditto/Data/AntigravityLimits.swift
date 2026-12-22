import Foundation
import SwiftUI

struct AntigravityQuotaReading: Equatable, Codable {
    struct Bucket: Identifiable, Equatable, Codable {
        var id: String
        var window: String
        var remainingPercent: Double
        var resetsAt: Date?

        var usedPercent: Double {
            min(max(100 - remainingPercent, 0), 100)
        }
    }

    struct Group: Identifiable, Equatable, Codable {
        var id: String
        var name: String
        var shortName: String
        var description: String?
        var buckets: [Bucket]
    }

    var groups: [Group]
    var readAt: Date
}

enum AntigravityLimits {
    static let rowPrefix = "antigravity/"
    static let tint = Color(red: 0.70, green: 0.55, blue: 1.0)

    enum Outcome {
        case reading(AntigravityQuotaReading)
        case noCLI
        case failed(String)
    }

    static func candidates() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/opt/homebrew/bin/agy"),
            URL(fileURLWithPath: "/usr/local/bin/agy"),
            home.appendingPathComponent(".local/bin/agy"),
            home.appendingPathComponent(".antigravity/bin/agy"),
            URL(fileURLWithPath: "/Applications/Antigravity.app/Contents/Resources/app/bin/agy"),
        ].filter { fm.isExecutableFile(atPath: $0.path) }
    }

    static func readLimits(binary: URL? = nil, timeout: TimeInterval = 15) async -> Outcome {
        guard let binary = binary ?? candidates().first else { return .noCLI }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: readBlocking(binary, timeout: timeout))
            }
        }
    }

    private static func readBlocking(_ binary: URL, timeout: TimeInterval) -> Outcome {
        let process = Process()
        process.executableURL = binary
        process.arguments = ["usage", "--json"]
        process.currentDirectoryURL = ClaudeCLI.workingDirectory
        var environment = [
            "HOME": NSHomeDirectory(),
            "USER": NSUserName(),
            "LOGNAME": NSUserName(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
            "AGY_CLI_DISABLE_AUTO_UPDATE": "true",
        ]
        if let tmp = ProcessInfo.processInfo.environment["TMPDIR"], !tmp.isEmpty {
            environment["TMPDIR"] = tmp
        }
        process.environment = environment

        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try? FileManager.default.createDirectory(at: ClaudeCLI.workingDirectory, withIntermediateDirectories: true)

        do {
            try process.run()
        } catch {
            return .failed(error.localizedDescription)
        }

        let deadline = ChildProcess.stop(process, after: timeout)
        defer { deadline.cancel() }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard !data.isEmpty else {
            return .failed("no output (exit \(process.terminationStatus))")
        }
        return parse(data: data, at: .now)
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let isoFractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func parse(data: Data, at now: Date) -> Outcome {
        guard
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            (root["status"] as? String) == "SUCCESS",
            let command = root["command"] as? [String: Any],
            let dataObj = command["data"] as? [String: Any],
            let rawGroups = dataObj["groups"] as? [[String: Any]]
        else {
            return .failed("invalid JSON from agy usage")
        }

        let groups: [AntigravityQuotaReading.Group] = rawGroups.compactMap { rawGroup in
            guard let name = rawGroup["name"] as? String, !name.isEmpty,
                  let rawBuckets = rawGroup["buckets"] as? [[String: Any]] else { return nil }

            let buckets: [AntigravityQuotaReading.Bucket] = rawBuckets.compactMap { rawBucket in
                guard let id = rawBucket["id"] as? String,
                      let window = rawBucket["window"] as? String,
                      let fraction = (rawBucket["remaining_fraction"] as? NSNumber)?.doubleValue
                else { return nil }

                let clampedPercent = min(max(fraction, 0), 1) * 100
                let resetString = rawBucket["reset_time"] as? String
                let parsedReset = resetString.flatMap { isoFormatter.date(from: $0) ?? isoFractionalFormatter.date(from: $0) }
                let resetsAt = parsedReset.flatMap { $0.timeIntervalSince1970 > 1 ? $0 : nil }

                return AntigravityQuotaReading.Bucket(
                    id: id,
                    window: window,
                    remainingPercent: clampedPercent,
                    resetsAt: resetsAt
                )
            }
            .sorted { (windowOrder($0.window), $0.id) < (windowOrder($1.window), $1.id) }

            guard !buckets.isEmpty else { return nil }
            let short = shortGroupName(name)
            let id = groupID(name: name, buckets: buckets)
            return AntigravityQuotaReading.Group(
                id: id,
                name: name,
                shortName: short,
                description: rawGroup["description"] as? String,
                buckets: buckets
            )
        }

        guard !groups.isEmpty else { return .failed("no quota groups reported") }
        return .reading(AntigravityQuotaReading(groups: groups, readAt: now))
    }

    static func resolvedGroups(_ reading: AntigravityQuotaReading?, now: Date = .now) -> [AntigravityQuotaReading.Group] {
        guard let reading else { return [] }
        return reading.groups
            .filter { $0.id == "gemini" }
            .map { group in
                let resolvedBuckets = group.buckets.map { bucket in
                    if let resetsAt = bucket.resetsAt, resetsAt <= now {
                        return AntigravityQuotaReading.Bucket(
                            id: bucket.id,
                            window: bucket.window,
                            remainingPercent: 100,
                            resetsAt: nil
                        )
                    }
                    return bucket
                }
                return AntigravityQuotaReading.Group(
                    id: group.id,
                    name: group.name,
                    shortName: group.shortName,
                    description: group.description,
                    buckets: resolvedBuckets
                )
            }
    }

    static func notchRows(_ reading: AntigravityQuotaReading?, now: Date = .now) -> [UsageRow] {
        let groups = resolvedGroups(reading, now: now)
        guard let primary = groups.first(where: { $0.id == "gemini" }) ?? groups.first else { return [] }
        return primary.buckets.map { bucket in
            UsageRow(
                id: "\(rowPrefix)\(bucket.id)",
                title: bucket.window,
                percent: bucket.usedPercent,
                resetsAt: bucket.resetsAt
            )
        }
    }

    /// How long a window is; nil: one not known here, whose pace can't be told.
    static func minutes(ofWindow window: String) -> Int? {
        switch shortWindowLabel(window) {
        case "5h": 300
        case "7d": 7 * 1440
        default: nil
        }
    }

    static func shortWindowLabel(_ window: String) -> String {
        switch window.lowercased() {
        case "5h": "5h"
        case "weekly": "7d"
        default: window
        }
    }

    static func panelWindowLabel(_ window: String) -> String {
        switch window.lowercased() {
        case "5h": "5h"
        case "weekly": "Weekly"
        default: window
        }
    }

    static func isAntigravity(rowID: String) -> Bool {
        rowID.hasPrefix(rowPrefix)
    }

    private static func windowOrder(_ window: String) -> Int {
        switch window.lowercased() {
        case "5h": 0
        case "weekly": 1
        default: 2
        }
    }

    private static func shortGroupName(_ name: String) -> String {
        let lower = name.lowercased()
        if lower == "gemini models" || lower == "gemini" { return "Gemini" }
        if lower.contains("claude") && lower.contains("gpt") { return "AGY 3P" }
        if lower.hasSuffix(" models") {
            return String(name.dropLast(" models".count))
        }
        return name
    }

    private static func groupID(name: String, buckets: [AntigravityQuotaReading.Bucket]) -> String {
        let lower = name.lowercased()
        if lower.contains("gemini") { return "gemini" }
        if lower.contains("claude") && lower.contains("gpt") { return "3p" }
        if let prefix = buckets.first?.id.split(separator: "-").first {
            return String(prefix)
        }
        return lower.replacingOccurrences(of: " ", with: "-")
    }

    // MARK: Persistence

    private static let key = "clawdio.antigravityLimits"

    static func load() -> AntigravityQuotaReading? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let reading = try? JSONDecoder().decode(AntigravityQuotaReading.self, from: data) else { return nil }
        return reading
    }

    static func save(_ reading: AntigravityQuotaReading) {
        guard let data = try? JSONEncoder().encode(reading) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
