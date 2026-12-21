import CryptoKit
import Darwin
import Foundation

// MARK: - Modèles

/// Un message assistant tel que loggé par Claude Code (`~/.claude/projects/**/*.jsonl`).
struct TokenRecord {
    let key: String        // message.id + requestId
    let date: Date
    let day: Date          // début du jour local, calculé une seule fois au parsing (Calendar coûte cher)
    let modelID: String
    var project = ""       // dossier du projet sous `projects/` (clé stable), renseigné par le scanner
    var input = 0
    var output = 0
    var cacheRead = 0
    var write5m = 0
    var write1h = 0

    /// Claude Code répète un même message une fois par bloc de contenu, avec un usage
    /// identique ou de plus en plus complet → on garde le max champ par champ.
    mutating func absorb(_ other: TokenRecord) {
        input = max(input, other.input)
        output = max(output, other.output)
        cacheRead = max(cacheRead, other.cacheRead)
        write5m = max(write5m, other.write5m)
        write1h = max(write1h, other.write1h)
    }
}

/// Fixed-width 128-bit deterministic key digest (SHA-256 prefix) so cached records hold zero heap strings.
struct KeyDigest: Hashable {
    let lo: UInt64
    let hi: UInt64

    static func hash(_ string: String) -> KeyDigest {
        var s = string
        return s.withUTF8 { buf in
            var hasher = SHA256()
            hasher.update(bufferPointer: UnsafeRawBufferPointer(buf))
            let digest = hasher.finalize()
            return digest.withUnsafeBytes { raw in
                var lo: UInt64 = 0
                var hi: UInt64 = 0
                if let base = raw.baseAddress {
                    memcpy(&lo, base, 8)
                    memcpy(&hi, base + 8, 8)
                }
                return KeyDigest(lo: lo, hi: hi)
            }
        }
    }
}

/// Compact value-type token call stored in `LogScanner`'s cache (no heap pointers / no Strings).
struct CompactRecord {
    let key: KeyDigest
    let timestamp: Double
    let dayStart: Double
    let modelIndex: UInt16
    var input: Int64
    var output: Int64
    var cacheRead: Int64
    var write5m: Int64
    var write1h: Int64

    mutating func absorb(_ other: CompactRecord) {
        input = max(input, other.input)
        output = max(output, other.output)
        cacheRead = max(cacheRead, other.cacheRead)
        write5m = max(write5m, other.write5m)
        write1h = max(write1h, other.write1h)
    }
}

struct UsagePoint: Identifiable, Equatable {
    let day: Date
    let model: String
    let family: String
    var cost: Double
    var tokens: Int        // total, cache inclus
    var id: String { "\(day.timeIntervalSinceReferenceDate)|\(model)" }
}

struct DayTotal: Identifiable, Equatable {
    let day: Date
    var cost = 0.0
    var input = 0          // tokens "neufs" : entrée + écriture de cache
    var output = 0
    var cacheRead = 0
    var totalTokens: Int { input + output + cacheRead }
    var id: Date { day }
}

struct ModelTotal: Identifiable, Equatable {
    let model: String
    let family: String
    let isPriced: Bool
    var cost = 0.0
    var tokens = 0
    var output = 0
    var id: String { model }
}

struct ProjectTotal: Identifiable, Equatable {
    let key: String        // dossier sous `projects/`
    let name: String       // nom lisible (dernier composant du cwd)
    var cost = 0.0
    var tokens = 0
    var todayCost = 0.0
    var lastActive = Date.distantPast
    var id: String { key }
}

struct UsageStats: Equatable {
    let dayTotals: [DayTotal]     // toujours `days` entrées, jours vides inclus
    let points: [UsagePoint]      // coût/tokens par jour × modèle
    let models: [ModelTotal]      // triés par coût décroissant
    let projects: [ProjectTotal]  // triés par coût décroissant

    var isEmpty: Bool { models.isEmpty }
    var topModel: ModelTotal? { models.first }
    var hasUnpricedModels: Bool { models.contains { !$0.isPriced } }
    var todayCost: Double { dayTotals.last?.cost ?? 0 }
    var todayTokens: Int { dayTotals.last?.totalTokens ?? 0 }
    var periodCost: Double { dayTotals.reduce(0) { $0 + $1.cost } }
    var periodTokens: Int { dayTotals.reduce(0) { $0 + $1.totalTokens } }

#if DEBUG
    /// Données d'exemple pour les captures du README (voir `DemoData`). Debug uniquement.
    init(dayTotals: [DayTotal], points: [UsagePoint], models: [ModelTotal], projects: [ProjectTotal]) {
        self.dayTotals = dayTotals
        self.points = points
        self.models = models
        self.projects = projects
    }
#endif

    private struct Accumulator {
        let today: Date
        let dayList: [Date]
        let projectNames: [String: String]
        var perDay: [Date: DayTotal]
        var perPoint: [String: UsagePoint] = [:]
        var perModel: [String: ModelTotal] = [:]
        var perProject: [String: ProjectTotal] = [:]

        init(now: Date, days: Int, calendar: Calendar, projectNames: [String: String]) {
            let today = calendar.startOfDay(for: now)
            let dayList = (0..<days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
            self.today = today
            self.dayList = dayList
            self.projectNames = projectNames
            self.perDay = Dictionary(uniqueKeysWithValues: dayList.map { ($0, DayTotal(day: $0)) })
        }

        /// `oneCall`: these are one model call's tokens, so its prompt's length is known (some prices depend on it), not
        /// a day's or a turn's added up.
        mutating func add(day: Date, date: Date, info: ModelInfo, projectKey: String, oneCall: Bool,
                          input: Int, output: Int, cacheRead: Int, write5m: Int, write1h: Int) {
            guard perDay[day] != nil else { return }
            let fresh = input + write5m + write1h
            let rates = oneCall ? info.rates(forPrompt: fresh + cacheRead) : info.rates
            let cost = rates.cost(input: input, output: output, cacheRead: cacheRead, write5m: write5m, write1h: write1h)
            let total = fresh + output + cacheRead

            perDay[day]?.cost += cost
            perDay[day]?.input += fresh
            perDay[day]?.output += output
            perDay[day]?.cacheRead += cacheRead

            let point = UsagePoint(day: day, model: info.displayName, family: info.family, cost: 0, tokens: 0)
            perPoint[point.id, default: point].cost += cost
            perPoint[point.id]?.tokens += total

            var model = perModel[info.displayName]
                ?? ModelTotal(model: info.displayName, family: info.family, isPriced: info.isPriced)
            model.cost += cost
            model.tokens += total
            model.output += output
            perModel[info.displayName] = model

            var project = perProject[projectKey]
                ?? ProjectTotal(key: projectKey, name: projectNames[projectKey] ?? ClaudePaths.projectName(fromDirectory: projectKey))
            project.cost += cost
            project.tokens += total
            if day == today { project.todayCost += cost }
            project.lastActive = max(project.lastActive, date)
            perProject[projectKey] = project
        }

        func finish() -> (dayTotals: [DayTotal], points: [UsagePoint], models: [ModelTotal], projects: [ProjectTotal]) {
            let dayTotals = dayList.compactMap { perDay[$0] }
            let models = perModel.values.sorted { $0.cost > $1.cost }
            let projects = perProject.values.sorted { $0.cost > $1.cost }

            // Un point à 0 pour les jours vides, sinon l'axe X du graphique saute ces jours.
            var points = Array(perPoint.values)
            if let first = models.first {
                let covered = Set(points.map(\.day))
                for day in dayList where !covered.contains(day) {
                    points.append(UsagePoint(day: day, model: first.model, family: first.family, cost: 0, tokens: 0))
                }
            }
            return (dayTotals, points.sorted { ($0.day, $0.model) < ($1.day, $1.model) }, models, projects)
        }
    }

    init(records: [TokenRecord], projectNames: [String: String] = [:], now: Date, days: Int, calendar: Calendar) {
        var acc = Accumulator(now: now, days: days, calendar: calendar, projectNames: projectNames)
        var modelInfos: [String: ModelInfo] = [:]
        for record in records {
            let info = modelInfos[record.modelID] ?? {
                let resolved = Pricing.info(for: record.modelID)
                modelInfos[record.modelID] = resolved
                return resolved
            }()
            acc.add(day: record.day, date: record.date, info: info, projectKey: record.project, oneCall: false,
                    input: record.input, output: record.output, cacheRead: record.cacheRead,
                    write5m: record.write5m, write1h: record.write1h)
        }
        let result = acc.finish()
        dayTotals = result.dayTotals
        points = result.points
        models = result.models
        projects = result.projects
    }

    fileprivate init(merged: [KeyDigest: LogScanner.MergedEntry], modelTable: [String], projectKeys: [String],
                     extraBuckets: [UsageBucket], projectNames: [String: String], now: Date, days: Int, calendar: Calendar) {
        var acc = Accumulator(now: now, days: days, calendar: calendar, projectNames: projectNames)
        let modelInfos = modelTable.map { Pricing.info(for: $0) }
        var extraModelInfos: [String: ModelInfo] = [:]

        for entry in merged.values {
            let rec = entry.record
            let info = modelInfos[Int(rec.modelIndex)]
            let day = Date(timeIntervalSinceReferenceDate: rec.dayStart)
            let date = Date(timeIntervalSinceReferenceDate: rec.timestamp)
            acc.add(day: day, date: date, info: info, projectKey: projectKeys[Int(entry.projectIndex)], oneCall: !entry.isCloud,
                    input: Int(rec.input), output: Int(rec.output), cacheRead: Int(rec.cacheRead),
                    write5m: Int(rec.write5m), write1h: Int(rec.write1h))
        }

        for bucket in extraBuckets {
            let info = extraModelInfos[bucket.modelID] ?? {
                let resolved = Pricing.info(for: bucket.modelID)
                extraModelInfos[bucket.modelID] = resolved
                return resolved
            }()
            acc.add(day: bucket.day, date: bucket.latestDate, info: info, projectKey: bucket.project, oneCall: false,
                    input: bucket.input, output: bucket.output, cacheRead: bucket.cacheRead,
                    write5m: bucket.write5m, write1h: bucket.write1h)
        }

        let result = acc.finish()
        dayTotals = result.dayTotals
        points = result.points
        models = result.models
        projects = result.projects
    }
}

// MARK: - Scanner de logs

/// Parcourt les JSONL de Claude Code. Les fichiers non modifiés depuis le dernier passage
/// ne sont pas relus (cache par chemin + date de modif + taille).
/// A transcript that only grew (Claude Code appends to it) is read from where the last pass stopped: re-parsing a busy
/// 30 MB conversation every minute cost ~0.5–1 s of CPU in one go (2026-10-15).
actor LogScanner {
    fileprivate struct MergedEntry {
        var record: CompactRecord
        var projectIndex: UInt16
        var isCloud: Bool
    }

    private struct Cached {
        let modified: Date
        let size: Int
        let records: [CompactRecord]
        let cwd: String?   // premier `cwd` rencontré : donne le nom lisible du projet
        /// Read up to here: the end of the last complete line (one still being written is read again next time).
        var readTo = 0
        /// The file that was read (its inode): another one in its place is read from the start.
        var file: UInt64 = 0
    }

    private struct ScanKey: Equatable {
        let days: Int
        let todayStart: Date
        let agents: AgentChoice
        let extraDigest: KeyDigest
        let extraProjects: [String: String]
    }

    private var cache: [URL: Cached] = [:]
    private var modelTable: [String] = []
    private var modelLookup: [String: UInt16] = [:]
    private var codex = CodexUsageReader()
    private var antigravity = AntigravityUsageReader()
    private let roots: [URL]
    private let cacheFile: URL?
    private var loadedDiskCache = false
    private var lastScanKey: ScanKey?
    private var lastStats: UsageStats?
    private let decoder = JSONDecoder()
    /// The calendar the cached days were cut with (`followTimeZone`).
    private var calendar = Calendar.current
    /// Read since the disk cache was last written, and when that was.
    private var unsaved = false
    private var lastSave = Date.distantPast
    private let isoFraction: ISO8601DateFormatter
    private let isoPlain = ISO8601DateFormatter()

    private static let streamChunk = 1 << 20
    private static let cacheMagic: [UInt8] = Array("DITTOUC1".utf8)
    private static let cacheVersion: UInt32 = 1

    static var defaultCacheFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Clawdio/usage-scan-cache.bin")
    }

    init(roots: [URL] = ClaudePaths.projectRoots, cacheFile: URL? = nil) {
        self.roots = roots
        self.cacheFile = cacheFile
        isoFraction = ISO8601DateFormatter()
        isoFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    /// Everything read so far is filed under the day it fell on in the Mac's time zone. Another zone (you travelled),
    /// other days: read again, as a relaunch would, or those calls match no day of the chart and drop out.
    private func followTimeZone() {
        let current = Calendar.current
        guard current.timeZone.identifier != calendar.timeZone.identifier else { return }
        calendar = current
        cache = [:]
        codex = CodexUsageReader()
        antigravity = AntigravityUsageReader()
        lastStats = nil
    }

    private func internModel(_ id: String) -> UInt16 {
        if let idx = modelLookup[id] { return idx }
        let idx = UInt16(clamping: modelTable.count)
        if Int(idx) == modelTable.count {
            modelTable.append(id)
            modelLookup[id] = idx
        }
        return idx
    }

    /// The first moment counted: the start of the day `days - 1` days ago.
    static func cutoff(days: Int, now: Date) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
    }

    /// The last `days` of token use by the agents followed (Settings → Agents): Claude Code's logs, Codex's rollouts,
    /// Antigravity's conversations (`AgentUsage.swift`), plus `extra` (Claude Code's cloud sessions, `CloudUsage`), one
    /// list of model calls. A call found twice (a cloud session's message also in a local transcript) counts once.
    func scan(days: Int = 30, now: Date = .now, agents: AgentChoice = AgentChoice(claude: true, codex: false),
              extra: (records: [TokenRecord], projects: [String: String]) = ([], [:])) -> UsageStats {
        if !loadedDiskCache {
            loadedDiskCache = true
            loadDiskCache()
        }

        followTimeZone()

        let todayStart = calendar.startOfDay(for: now)
        let cutoff = Self.cutoff(days: days, now: now)

        var seen = Set<URL>()
        var projectNames: [String: String] = [:]
        var extraBuckets: [UsageBucket] = []
        var dirty = false
        var parsedFiles = 0

        if agents.codex {
            let read = Probe.time("logscan.codex") { codex.buckets(since: cutoff, calendar: calendar) }
            extraBuckets += read.buckets
            projectNames.merge(read.projects) { old, _ in old }
            if read.dirty { dirty = true }
        }
        if agents.antigravity {
            let read = Probe.time("logscan.antigravity") { antigravity.buckets(since: cutoff) }
            extraBuckets += read.buckets
            projectNames.merge(read.projects) { old, _ in old }
            if read.dirty { dirty = true }
        }

        // First collect file-level changes for Claude so we can short-circuit when nothing changed.
        struct ClaudeFile {
            let url: URL
            let project: String
            let entry: Cached
        }
        var claudeFiles: [ClaudeFile] = []
        for root in roots where agents.claude {
            guard let walker = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            let rootDepth = root.standardizedFileURL.pathComponents.count
            for case let url as URL in walker where url.pathExtension == "jsonl" {
                guard
                    let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                    let modified = values.contentModificationDate,
                    modified >= cutoff // un fichier pas touché depuis la fenêtre ne contient rien de récent
                else { continue }
                let size = values.fileSize ?? 0
                seen.insert(url)

                let components = url.standardizedFileURL.pathComponents
                let project = components.count > rootDepth + 1 ? components[rootDepth] : ""

                let entry: Cached
                if let hit = cache[url], hit.modified == modified, hit.size == size {
                    entry = hit
                } else {
                    entry = autoreleasepool { read(url, modified: modified, after: cache[url]) }
                    cache[url] = entry
                    dirty = true
                    parsedFiles += 1
                }
                if projectNames[project] == nil, let cwd = entry.cwd, !cwd.isEmpty {
                    projectNames[project] = URL(fileURLWithPath: cwd).lastPathComponent
                }
                claudeFiles.append(ClaudeFile(url: url, project: project, entry: entry))
            }
        }

        if agents.claude {
            let beforeCount = cache.count
            cache = cache.filter { seen.contains($0.key) }
            if cache.count != beforeCount { dirty = true }
        }

        // A few MB, written whole: at most every 5 minutes, not at each scan while a conversation grows. What a quit loses
        // is read again from the logs at the next launch.
        if dirty { unsaved = true }
        if unsaved, abs(Date.now.timeIntervalSince(lastSave)) > 300 {
            saveDiskCache()
            unsaved = false
            lastSave = .now
        }
        if parsedFiles > 5 { malloc_zone_pressure_relief(nil, 0) }

        let key = ScanKey(days: days, todayStart: todayStart, agents: agents,
                          extraDigest: Self.digest(extra.records), extraProjects: extra.projects)
        if !dirty, let lastStats, lastScanKey == key {
            return lastStats
        }

        projectNames.merge(extra.projects) { old, _ in old }

        var projectKeys: [String] = []
        var projectLookup: [String: UInt16] = [:]
        func internProject(_ key: String) -> UInt16 {
            if let idx = projectLookup[key] { return idx }
            let idx = UInt16(clamping: projectKeys.count)
            if Int(idx) == projectKeys.count {
                projectKeys.append(key)
                projectLookup[key] = idx
            }
            return idx
        }

        var merged: [KeyDigest: MergedEntry] = [:]
        // The cloud's first: a local transcript's line of the same call then merges into it (and names its project).
        for record in extra.records where record.date >= cutoff {
            let digest = KeyDigest.hash(record.key)
            let pIdx = internProject(record.project)
            let mIdx = internModel(record.modelID)
            let compact = CompactRecord(
                key: digest,
                timestamp: record.date.timeIntervalSinceReferenceDate,
                dayStart: record.day.timeIntervalSinceReferenceDate,
                modelIndex: mIdx,
                input: Int64(record.input),
                output: Int64(record.output),
                cacheRead: Int64(record.cacheRead),
                write5m: Int64(record.write5m),
                write1h: Int64(record.write1h)
            )
            merged[digest] = MergedEntry(record: compact, projectIndex: pIdx, isCloud: record.project.hasPrefix("cloud:"))
        }

        for file in claudeFiles {
            let pIdx = internProject(file.project)
            for rec in file.entry.records {
                if var existing = merged[rec.key] {
                    existing.record.absorb(rec)
                    // A cloud session's call that is in a local transcript too: the local project names it.
                    if existing.isCloud {
                        existing.projectIndex = pIdx
                        existing.isCloud = false
                    }
                    merged[rec.key] = existing
                } else {
                    merged[rec.key] = MergedEntry(record: rec, projectIndex: pIdx, isCloud: false)
                }
            }
        }

        let stats = UsageStats(merged: merged, modelTable: modelTable, projectKeys: projectKeys,
                               extraBuckets: extraBuckets, projectNames: projectNames,
                               now: now, days: days, calendar: calendar)
        lastScanKey = key
        lastStats = stats
        return stats
    }

    private static func digest(_ records: [TokenRecord]) -> KeyDigest {
        var hasher = SHA256()
        var count = UInt64(records.count)
        withUnsafeBytes(of: &count) { hasher.update(bufferPointer: $0) }
        for r in records {
            var s = r.key
            s.withUTF8 { hasher.update(bufferPointer: UnsafeRawBufferPointer($0)) }
            var m = r.modelID
            m.withUTF8 { hasher.update(bufferPointer: UnsafeRawBufferPointer($0)) }
            var p = r.project
            p.withUTF8 { hasher.update(bufferPointer: UnsafeRawBufferPointer($0)) }
            var vals = (r.date.timeIntervalSinceReferenceDate, r.input, r.output, r.cacheRead, r.write5m, r.write1h)
            withUnsafeBytes(of: &vals) { hasher.update(bufferPointer: $0) }
        }
        let d = hasher.finalize()
        return d.withUnsafeBytes { raw in
            var lo: UInt64 = 0, hi: UInt64 = 0
            if let base = raw.baseAddress { memcpy(&lo, base, 8); memcpy(&hi, base + 8, 8) }
            return KeyDigest(lo: lo, hi: hi)
        }
    }

    // MARK: Parsing

    private struct LogLine: Decodable {
        struct Message: Decodable {
            let id: String?
            let model: String?
            let usage: Usage?
        }
        struct Usage: Decodable {
            struct CacheSplit: Decodable {
                let fiveMinutes: Int?
                let oneHour: Int?
                enum CodingKeys: String, CodingKey {
                    case fiveMinutes = "ephemeral_5m_input_tokens"
                    case oneHour = "ephemeral_1h_input_tokens"
                }
            }
            let input: Int?
            let output: Int?
            let cacheRead: Int?
            let cacheCreation: Int?
            let cacheSplit: CacheSplit?
            enum CodingKeys: String, CodingKey {
                case input = "input_tokens"
                case output = "output_tokens"
                case cacheRead = "cache_read_input_tokens"
                case cacheCreation = "cache_creation_input_tokens"
                case cacheSplit = "cache_creation"
            }
        }
        let requestId: String?
        let timestamp: String?
        let cwd: String?
        let message: Message?
    }

    private static let needle = Array("\"output_tokens\"".utf8)

    /// The file's records: when it only grew since `known` was read, the lines added since (appended to `known`'s);
    /// otherwise (new, shorter, or another file in its place) all of it. Streams in 1 MB chunks inside `autoreleasepool`
    /// and deduplicates within the file on the fly.
    private func read(_ url: URL, modified: Date, after known: Cached?) -> Cached {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Cached(modified: modified, size: 0, records: [], cwd: nil) }
        defer { try? handle.close() }
        var info = stat()
        let file = fstat(handle.fileDescriptor, &info) == 0 ? UInt64(info.st_ino) : 0
        let size = Int(info.st_size)
        let resume = known.flatMap { $0.file == file && $0.readTo <= size ? $0 : nil }
        let from = resume?.readTo ?? 0
        if from > 0 { try? handle.seek(toOffset: UInt64(from)) }

        var records = resume?.records ?? []
        var indexByKey: [KeyDigest: Int] = Dictionary(minimumCapacity: records.count)
        for (i, rec) in records.enumerated() { indexByKey[rec.key] = i }
        var cwd = resume?.cwd

        var cachedDayStart = Date.distantFuture
        var cachedDayEnd = Date.distantPast
        var pending = Data()
        var consumed = 0
        var done = false

        while !done {
            autoreleasepool {
                guard let chunk = try? handle.read(upToCount: Self.streamChunk), !chunk.isEmpty else {
                    done = true
                    return
                }
                let complete = completeLines(chunk)
                guard complete > 0 else {
                    pending.append(chunk)
                    return
                }
                let end = chunk.index(chunk.startIndex, offsetBy: complete)
                if pending.isEmpty {
                    parse(chunk[..<end], into: &records, indexByKey: &indexByKey, cwd: &cwd,
                          cachedDayStart: &cachedDayStart, cachedDayEnd: &cachedDayEnd)
                    consumed += complete
                } else {
                    pending.append(chunk[..<end])
                    parse(pending, into: &records, indexByKey: &indexByKey, cwd: &cwd,
                          cachedDayStart: &cachedDayStart, cachedDayEnd: &cachedDayEnd)
                    consumed += pending.count
                }
                pending = end < chunk.endIndex ? Data(chunk[end...]) : Data()
            }
        }
        if !pending.isEmpty {
            parse(pending, into: &records, indexByKey: &indexByKey, cwd: &cwd,
                  cachedDayStart: &cachedDayStart, cachedDayEnd: &cachedDayEnd)
        }

        return Cached(modified: modified, size: size, records: records, cwd: cwd, readTo: from + consumed, file: file)
    }

    private func parse(_ data: Data, into out: inout [CompactRecord], indexByKey: inout [KeyDigest: Int], cwd: inout String?,
                       cachedDayStart: inout Date, cachedDayEnd: inout Date) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            let total = raw.count
            var start = 0
            while start < total {
                let line = base + start
                let remaining = total - start
                var length = remaining
                if let newline = memchr(line, 0x0A, remaining) {
                    length = UnsafeRawPointer(newline) - line
                }
                defer { start += length + 1 }
                guard length > 0, memmem(line, length, Self.needle, Self.needle.count) != nil else { continue }

                let slice = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: line), count: length, deallocator: .none)
                guard
                    let entry = try? decoder.decode(LogLine.self, from: slice),
                    let message = entry.message,
                    let id = message.id,
                    let model = message.model, model != "<synthetic>",
                    let usage = message.usage,
                    let stamp = entry.timestamp,
                    let date = parseDate(stamp)
                else { continue }
                if cwd == nil { cwd = entry.cwd }

                if !(date >= cachedDayStart && date < cachedDayEnd) {
                    cachedDayStart = calendar.startOfDay(for: date)
                    cachedDayEnd = calendar.date(byAdding: .day, value: 1, to: cachedDayStart) ?? cachedDayStart.addingTimeInterval(86400)
                }

                let keyDigest = KeyDigest.hash("\(id)|\(entry.requestId ?? "")")
                let mIdx = internModel(model)
                var write5m = 0
                var write1h = 0
                if let split = usage.cacheSplit {
                    write5m = split.fiveMinutes ?? 0
                    write1h = split.oneHour ?? 0
                } else {
                    write5m = usage.cacheCreation ?? 0
                }
                let record = CompactRecord(
                    key: keyDigest,
                    timestamp: date.timeIntervalSinceReferenceDate,
                    dayStart: cachedDayStart.timeIntervalSinceReferenceDate,
                    modelIndex: mIdx,
                    input: Int64(usage.input ?? 0),
                    output: Int64(usage.output ?? 0),
                    cacheRead: Int64(usage.cacheRead ?? 0),
                    write5m: Int64(write5m),
                    write1h: Int64(write1h)
                )
                if let existingIdx = indexByKey[keyDigest] {
                    out[existingIdx].absorb(record)
                } else {
                    indexByKey[keyDigest] = out.count
                    out.append(record)
                }
            }
        }
    }

    private func parseDate(_ stamp: String) -> Date? {
        if let fast = Self.fastUTCDate(stamp) { return fast }
        return isoFraction.date(from: stamp) ?? isoPlain.date(from: stamp)
    }

    /// Fast UTC ISO-8601 parser (`YYYY-MM-DDTHH:MM:SS(.fff...)Z`) via `timegm` to avoid Foundation formatter overhead.
    private static func fastUTCDate(_ stamp: String) -> Date? {
        var s = stamp
        return s.withUTF8 { buf in
            let n = buf.count
            guard n >= 20,
                  buf[4] == 0x2D, buf[7] == 0x2D, buf[10] == 0x54,
                  buf[13] == 0x3A, buf[16] == 0x3A, buf[n - 1] == 0x5A else { return nil }
            func digits(_ start: Int, _ len: Int) -> Int? {
                var val = 0
                for i in start..<(start + len) {
                    let b = buf[i]
                    guard b >= 0x30 && b <= 0x39 else { return nil }
                    val = val * 10 + Int(b - 0x30)
                }
                return val
            }
            guard let year = digits(0, 4), year >= 1970,
                  let month = digits(5, 2), (1...12).contains(month),
                  let day = digits(8, 2), (1...31).contains(day),
                  let hour = digits(11, 2), (0...23).contains(hour),
                  let minute = digits(14, 2), (0...59).contains(minute),
                  let second = digits(17, 2), (0...60).contains(second) else { return nil }
            var frac = 0.0
            if n > 20 {
                guard buf[19] == 0x2E, n > 21 else { return nil }
                var num = 0
                var div = 1.0
                for i in 20..<(n - 1) {
                    let b = buf[i]
                    guard b >= 0x30 && b <= 0x39 else { return nil }
                    if div < 1e9 {
                        num = num * 10 + Int(b - 0x30)
                        div *= 10
                    }
                }
                frac = Double(num) / div
            }
            var t = tm()
            t.tm_year = Int32(year - 1900)
            t.tm_mon = Int32(month - 1)
            t.tm_mday = Int32(day)
            t.tm_hour = Int32(hour)
            t.tm_min = Int32(minute)
            t.tm_sec = Int32(second)
            let epoch = timegm(&t)
            return Date(timeIntervalSince1970: Double(epoch) + frac)
        }
    }

    // MARK: Binary Disk Cache

    private struct BinaryWriter {
        var data = Data()

        mutating func writeBytes(_ bytes: [UInt8]) { data.append(contentsOf: bytes) }

        mutating func write<T>(_ value: T) {
            var v = value
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }

        mutating func writeString(_ string: String) {
            let utf8 = Array(string.utf8)
            write(UInt32(utf8.count))
            data.append(contentsOf: utf8)
        }

        mutating func writeOptionalString(_ string: String?) {
            if let string {
                write(UInt8(1))
                writeString(string)
            } else {
                write(UInt8(0))
            }
        }

        mutating func writeBucket(_ b: UsageBucket) {
            write(b.day.timeIntervalSinceReferenceDate)
            write(b.latestDate.timeIntervalSinceReferenceDate)
            writeString(b.modelID)
            writeString(b.project)
            write(Int64(b.input))
            write(Int64(b.output))
            write(Int64(b.cacheRead))
            write(Int64(b.write5m))
            write(Int64(b.write1h))
        }
    }

    private struct BinaryReader {
        let data: Data
        var offset = 0

        mutating func read<T>(_ type: T.Type) -> T? {
            let size = MemoryLayout<T>.size
            guard offset + size <= data.count else { return nil }
            let val: T = data.withUnsafeBytes { raw in
                raw.loadUnaligned(fromByteOffset: offset, as: T.self)
            }
            offset += size
            return val
        }

        mutating func checkBytes(_ expected: [UInt8]) -> Bool {
            guard offset + expected.count <= data.count else { return false }
            let ok = data.withUnsafeBytes { raw in
                memcmp(raw.baseAddress! + offset, expected, expected.count) == 0
            }
            if ok { offset += expected.count }
            return ok
        }

        mutating func readString() -> String? {
            guard let count = read(UInt32.self), count <= 65_536 else { return nil }
            let len = Int(count)
            guard offset + len <= data.count else { return nil }
            let str = data.withUnsafeBytes { raw in
                String(decoding: UnsafeRawBufferPointer(start: raw.baseAddress! + offset, count: len), as: UTF8.self)
            }
            offset += len
            return str
        }

        mutating func readOptionalString() -> (ok: Bool, value: String?) {
            guard let flag = read(UInt8.self) else { return (false, nil) }
            if flag == 0 { return (true, nil) }
            guard let str = readString() else { return (false, nil) }
            return (true, str)
        }

        mutating func readBucket() -> UsageBucket? {
            guard let dayT = read(Double.self),
                  let latestT = read(Double.self),
                  let modelID = readString(),
                  let project = readString(),
                  let input = read(Int64.self),
                  let output = read(Int64.self),
                  let cacheRead = read(Int64.self),
                  let write5m = read(Int64.self),
                  let write1h = read(Int64.self) else { return nil }
            return UsageBucket(
                day: Date(timeIntervalSinceReferenceDate: dayT),
                latestDate: Date(timeIntervalSinceReferenceDate: latestT),
                modelID: modelID,
                project: project,
                input: Int(input),
                output: Int(output),
                cacheRead: Int(cacheRead),
                write5m: Int(write5m),
                write1h: Int(write1h)
            )
        }
    }

    private func loadDiskCache() {
        guard let cacheFile, let data = try? Data(contentsOf: cacheFile) else { return }
        var r = BinaryReader(data: data)
        guard r.checkBytes(Self.cacheMagic),
              r.read(UInt32.self) == Self.cacheVersion,
              let tz = r.readString(), tz == TimeZone.current.identifier,
              let modelCount = r.read(UInt32.self), modelCount <= 4096 else { return }

        var loadedModels: [String] = []
        loadedModels.reserveCapacity(Int(modelCount))
        var loadedModelLookup: [String: UInt16] = [:]
        for i in 0..<Int(modelCount) {
            guard let m = r.readString() else { return }
            loadedModels.append(m)
            loadedModelLookup[m] = UInt16(i)
        }

        guard let claudeCount = r.read(UInt32.self), claudeCount <= 50_000 else { return }
        var loadedClaude: [URL: Cached] = [:]
        loadedClaude.reserveCapacity(Int(claudeCount))
        for _ in 0..<Int(claudeCount) {
            guard let path = r.readString(),
                  let modT = r.read(Double.self),
                  let size = r.read(Int64.self),
                  let inode = r.read(UInt64.self),
                  let readTo = r.read(Int64.self) else { return }
            let cwdRes = r.readOptionalString()
            guard cwdRes.ok, let recCount = r.read(UInt32.self), recCount <= 500_000 else { return }
            var recs: [CompactRecord] = []
            recs.reserveCapacity(Int(recCount))
            for _ in 0..<Int(recCount) {
                guard let lo = r.read(UInt64.self),
                      let hi = r.read(UInt64.self),
                      let ts = r.read(Double.self),
                      let dayStart = r.read(Double.self),
                      let mIdx = r.read(UInt16.self), Int(mIdx) < loadedModels.count,
                      let input = r.read(Int64.self),
                      let output = r.read(Int64.self),
                      let cacheRead = r.read(Int64.self),
                      let write5m = r.read(Int64.self),
                      let write1h = r.read(Int64.self) else { return }
                recs.append(CompactRecord(key: KeyDigest(lo: lo, hi: hi), timestamp: ts, dayStart: dayStart,
                                          modelIndex: mIdx, input: input, output: output, cacheRead: cacheRead,
                                          write5m: write5m, write1h: write1h))
            }
            let url = URL(fileURLWithPath: path)
            loadedClaude[url] = Cached(modified: Date(timeIntervalSinceReferenceDate: modT), size: Int(size),
                                       records: recs, cwd: cwdRes.value, readTo: Int(readTo), file: inode)
        }

        guard let agCount = r.read(UInt32.self), agCount <= 50_000 else { return }
        var loadedAg: [AntigravityUsageReader.Snapshot] = []
        loadedAg.reserveCapacity(Int(agCount))
        for _ in 0..<Int(agCount) {
            guard let path = r.readString(),
                  let modT = r.read(Double.self),
                  let size = r.read(Int64.self),
                  let bCount = r.read(UInt32.self), bCount <= 50_000 else { return }
            var buckets: [UsageBucket] = []
            buckets.reserveCapacity(Int(bCount))
            for _ in 0..<Int(bCount) {
                guard let b = r.readBucket() else { return }
                buckets.append(b)
            }
            loadedAg.append(AntigravityUsageReader.Snapshot(
                url: URL(fileURLWithPath: path),
                modified: Date(timeIntervalSinceReferenceDate: modT),
                size: Int(size),
                buckets: buckets
            ))
        }

        guard let codexCount = r.read(UInt32.self), codexCount <= 50_000 else { return }
        var loadedCodex: [CodexUsageReader.Snapshot] = []
        loadedCodex.reserveCapacity(Int(codexCount))
        for _ in 0..<Int(codexCount) {
            guard let path = r.readString(),
                  let modT = r.read(Double.self),
                  let size = r.read(Int64.self),
                  let readTo = r.read(Int64.self),
                  let inode = r.read(UInt64.self) else { return }
            let cwdRes = r.readOptionalString()
            let smRes = r.readOptionalString()
            let scRes = r.readOptionalString()
            guard cwdRes.ok, smRes.ok, scRes.ok, let hasTotal = r.read(UInt8.self) else { return }
            var total: CodexUsageReader.Usage?
            if hasTotal == 1 {
                guard let inp = r.read(Int64.self),
                      let cached = r.read(Int64.self),
                      let hasCached = r.read(UInt8.self),
                      let out = r.read(Int64.self) else { return }
                total = CodexUsageReader.Usage(input_tokens: Int(inp),
                                               cached_input_tokens: hasCached == 1 ? Int(cached) : nil,
                                               output_tokens: Int(out))
            }
            guard let bCount = r.read(UInt32.self), bCount <= 50_000 else { return }
            var buckets: [UsageBucket] = []
            buckets.reserveCapacity(Int(bCount))
            for _ in 0..<Int(bCount) {
                guard let b = r.readBucket() else { return }
                buckets.append(b)
            }
            loadedCodex.append(CodexUsageReader.Snapshot(
                url: URL(fileURLWithPath: path),
                modified: Date(timeIntervalSinceReferenceDate: modT),
                size: Int(size),
                readTo: Int(readTo),
                file: inode,
                cwd: cwdRes.value,
                stateModel: smRes.value,
                stateCwd: scRes.value,
                total: total,
                buckets: buckets
            ))
        }

        modelTable = loadedModels
        modelLookup = loadedModelLookup
        cache = loadedClaude
        antigravity.importCache(loadedAg)
        codex.importCache(loadedCodex)
    }

    private func saveDiskCache() {
        guard let cacheFile else { return }
        var w = BinaryWriter()
        w.writeBytes(Self.cacheMagic)
        w.write(Self.cacheVersion)
        w.writeString(calendar.timeZone.identifier)

        w.write(UInt32(modelTable.count))
        for m in modelTable { w.writeString(m) }

        w.write(UInt32(cache.count))
        for (url, entry) in cache {
            w.writeString(url.path)
            w.write(entry.modified.timeIntervalSinceReferenceDate)
            w.write(Int64(entry.size))
            w.write(entry.file)
            w.write(Int64(entry.readTo))
            w.writeOptionalString(entry.cwd)
            w.write(UInt32(entry.records.count))
            for rec in entry.records {
                w.write(rec.key.lo)
                w.write(rec.key.hi)
                w.write(rec.timestamp)
                w.write(rec.dayStart)
                w.write(rec.modelIndex)
                w.write(rec.input)
                w.write(rec.output)
                w.write(rec.cacheRead)
                w.write(rec.write5m)
                w.write(rec.write1h)
            }
        }

        let ag = antigravity.exportCache()
        w.write(UInt32(ag.count))
        for s in ag {
            w.writeString(s.url.path)
            w.write(s.modified.timeIntervalSinceReferenceDate)
            w.write(Int64(s.size))
            w.write(UInt32(s.buckets.count))
            for b in s.buckets { w.writeBucket(b) }
        }

        let cx = codex.exportCache()
        w.write(UInt32(cx.count))
        for s in cx {
            w.writeString(s.url.path)
            w.write(s.modified.timeIntervalSinceReferenceDate)
            w.write(Int64(s.size))
            w.write(Int64(s.readTo))
            w.write(s.file)
            w.writeOptionalString(s.cwd)
            w.writeOptionalString(s.stateModel)
            w.writeOptionalString(s.stateCwd)
            if let t = s.total {
                w.write(UInt8(1))
                w.write(Int64(t.input_tokens))
                w.write(Int64(t.cached_input_tokens ?? 0))
                w.write(UInt8(t.cached_input_tokens == nil ? 0 : 1))
                w.write(Int64(t.output_tokens))
            } else {
                w.write(UInt8(0))
            }
            w.write(UInt32(s.buckets.count))
            for b in s.buckets { w.writeBucket(b) }
        }

        try? FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? w.data.write(to: cacheFile, options: .atomic)
    }
}

/// Où Claude Code range ses transcripts.
enum ClaudePaths {
    static var projectRoots: [URL] {
        var dirs: [URL] = []
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            dirs += custom.split(separator: ",").map { URL(fileURLWithPath: String($0)).appending(path: "projects") }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        dirs.append(home.appending(path: ".claude/projects"))
        dirs.append(home.appending(path: ".config/claude/projects"))
        return distinct(dirs)
    }

    /// Each folder once, whatever it is called (CLAUDE_CONFIG_DIR may name the usual one, or a link to it).
    static func distinct(_ folders: [URL]) -> [URL] {
        var seen = Set<String>()
        return folders.filter { seen.insert($0.resolvingSymlinksInPath().standardizedFileURL.path).inserted }
    }

    /// Nom de repli quand aucun `cwd` n'est connu : "-Users-noah-Dev-mon-app" → "app" (le chemin encodé est ambigu).
    static func projectName(fromDirectory name: String) -> String {
        name.split(separator: "-").last.map(String.init) ?? name
    }
}
