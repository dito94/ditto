import Foundation
import SQLite3

// Token use of the other agents, for the panel's token and cost figures (2026-10-15): the same `TokenRecord`s as
// Claude Code's logs give (`LogScanner`), one per model call, on the day it was made. Only numbers are read: token
// counts, model names, times and the working folder.

/// Aggregated token usage per (day, modelID, project) for external agents (Codex, Antigravity).
struct UsageBucket: Equatable {
    var day: Date
    var latestDate: Date
    var modelID: String
    var project: String
    var input: Int
    var output: Int
    var cacheRead: Int
    var write5m: Int
    var write1h: Int
}

/// The project key Claude Code gives a folder ("/Users/me/app" → "-Users-me-app"), so the same project from any agent
/// adds up in one row.
func claudeProjectKey(forFolder path: String) -> String {
    String(path.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "-" })
}

/// How many bytes of `data` are complete lines: up to and including its last newline (0 when it has none).
func completeLines(_ data: Data) -> Int {
    data.withUnsafeBytes { raw -> Int in
        guard let bytes = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        var index = raw.count
        while index > 0 {
            index -= 1
            if bytes[index] == 0x0A { return index + 1 }
        }
        return 0
    }
}

// MARK: - Codex

/// Codex's rollouts: each `token_count` event's growth of `total_token_usage` (its `last_token_usage` when the total
/// starts over; a repeated total is the same call reported again), on the model of the turn it came in
/// (`turn_context.model`), in the turn's folder (`cwd`). A live rollout (.jsonl) is read from where the last pass
/// stopped. A compressed one (.jsonl.zst: Codex packs threads it is done with, and never writes them again) is read
/// once, through zstd when it is installed (Homebrew's; macOS has none) — without it those are left out.
struct CodexUsageReader {
    struct Snapshot {
        let url: URL
        let modified: Date
        let size: Int
        let readTo: Int
        let file: UInt64
        let cwd: String?
        let stateModel: String?
        let stateCwd: String?
        let total: Usage?
        let buckets: [UsageBucket]
    }

    private struct Cached {
        let modified: Date
        let size: Int
        var readTo = 0
        var file: UInt64 = 0
        var buckets: [UsageBucket] = []
        var cwd: String?
        var state = Running()

        mutating func add(day: Date, date: Date, modelID: String, project: String, input: Int, output: Int, cacheRead: Int) {
            if let idx = buckets.firstIndex(where: { $0.day == day && $0.modelID == modelID && $0.project == project }) {
                if date > buckets[idx].latestDate { buckets[idx].latestDate = date }
                buckets[idx].input += input
                buckets[idx].output += output
                buckets[idx].cacheRead += cacheRead
            } else {
                buckets.append(UsageBucket(day: day, latestDate: date, modelID: modelID, project: project,
                                           input: input, output: output, cacheRead: cacheRead, write5m: 0, write1h: 0))
            }
        }
    }

    /// Where a rollout's reading had got to: the last total seen, the turn's model and folder.
    private struct Running {
        var total: Usage?
        var model: String?
        var cwd: String?
    }

    struct Usage: Decodable, Equatable {
        var input_tokens: Int = 0
        var cached_input_tokens: Int? = 0
        var output_tokens: Int = 0

        func covers(_ other: Usage) -> Bool {
            input_tokens >= other.input_tokens && (cached_input_tokens ?? 0) >= (other.cached_input_tokens ?? 0)
                && output_tokens >= other.output_tokens
        }

        static func - (a: Usage, b: Usage) -> Usage {
            Usage(input_tokens: a.input_tokens - b.input_tokens,
                  cached_input_tokens: (a.cached_input_tokens ?? 0) - (b.cached_input_tokens ?? 0),
                  output_tokens: a.output_tokens - b.output_tokens)
        }
    }

    private struct Line: Decodable {
        struct Payload: Decodable {
            struct Info: Decodable {
                let total_token_usage: Usage?
                let last_token_usage: Usage?
            }
            let type: String?
            let model: String?
            let cwd: String?
            let info: Info?
        }
        let timestamp: String?
        let type: String?
        let payload: Payload?
    }

    private var cache: [URL: Cached] = [:]
    private let decoder = JSONDecoder()
    private let root: URL
    /// What a line is shows in its first bytes (`{"timestamp":…,"ordinal":…,"type":…,"payload":{"type":…`): only those
    /// lines are decoded — never a tool's output that happens to mention them (it can be megabytes).
    private static let markers = ["\"payload\":{\"type\":\"token_count\"", "\"type\":\"turn_context\""].map { Array($0.utf8) }
    private static let head = 160
    private static let zstd = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    init(root: URL = CodexPaths.sessionsRoot) { self.root = root }

    /// Every call made since `cutoff`, with each record's project key and the folder names they stand for.
    mutating func records(since cutoff: Date, calendar: Calendar) -> (records: [TokenRecord], projects: [String: String]) {
        let result = buckets(since: cutoff, calendar: calendar)
        var out: [TokenRecord] = []
        out.reserveCapacity(result.buckets.count)
        for (idx, b) in result.buckets.enumerated() {
            var r = TokenRecord(key: "codex|\(idx)", date: b.latestDate, day: b.day, modelID: b.modelID)
            r.project = b.project
            r.input = b.input
            r.output = b.output
            r.cacheRead = b.cacheRead
            r.write5m = b.write5m
            r.write1h = b.write1h
            out.append(r)
        }
        return (out, result.projects)
    }

    /// Aggregated buckets since `cutoff`, with project folder names and whether the cache changed.
    mutating func buckets(since cutoff: Date, calendar: Calendar) -> (buckets: [UsageBucket], projects: [String: String], dirty: Bool) {
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                                          options: [.skipsHiddenFiles]) else { return ([], [:], false) }
        var seen = Set<URL>()
        var out: [UsageBucket] = []
        var projects: [String: String] = [:]
        var dirty = false
        for case let url as URL in walker where url.lastPathComponent.hasPrefix("rollout-") {
            let packed = url.pathExtension == "zst"
            guard packed || url.pathExtension == "jsonl", !packed || Self.zstd != nil,
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let modified = values.contentModificationDate, modified >= cutoff else { continue }
            let size = values.fileSize ?? 0
            seen.insert(url)
            var entry = cache[url] ?? Cached(modified: modified, size: size)
            if cache[url] == nil || entry.modified != modified || entry.size != size || entry.readTo == 0 && entry.buckets.isEmpty && size > 0 {
                entry = packed ? readPacked(url, modified: modified, size: size) : readLive(url, modified: modified, size: size, after: cache[url])
                cache[url] = entry
                dirty = true
            }
            if let cwd = entry.cwd { projects[claudeProjectKey(forFolder: cwd)] = URL(fileURLWithPath: cwd).lastPathComponent }
            out += entry.buckets.filter { $0.latestDate >= cutoff }
        }
        let beforeCount = cache.count
        cache = cache.filter { seen.contains($0.key) }
        if cache.count != beforeCount { dirty = true }
        return (out, projects, dirty)
    }

    func exportCache() -> [Snapshot] {
        cache.map { url, c in
            Snapshot(url: url, modified: c.modified, size: c.size, readTo: c.readTo, file: c.file,
                     cwd: c.cwd, stateModel: c.state.model, stateCwd: c.state.cwd, total: c.state.total, buckets: c.buckets)
        }
    }

    mutating func importCache(_ snapshots: [Snapshot]) {
        cache.removeAll(keepingCapacity: true)
        for s in snapshots {
            cache[s.url] = Cached(modified: s.modified, size: s.size, readTo: s.readTo, file: s.file,
                                  buckets: s.buckets, cwd: s.cwd,
                                  state: Running(total: s.total, model: s.stateModel, cwd: s.stateCwd))
        }
    }

    private mutating func readLive(_ url: URL, modified: Date, size: Int, after known: Cached?) -> Cached {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Cached(modified: modified, size: size) }
        defer { try? handle.close() }
        var info = stat()
        let file = fstat(handle.fileDescriptor, &info) == 0 ? UInt64(info.st_ino) : 0
        let resume = known.flatMap { $0.file == file && $0.readTo <= Int(info.st_size) ? $0 : nil }
        var entry = resume ?? Cached(modified: modified, size: size)
        entry = Cached(modified: modified, size: size, readTo: entry.readTo, file: file, buckets: entry.buckets, cwd: entry.cwd, state: entry.state)
        try? handle.seek(toOffset: UInt64(entry.readTo))
        // Complete lines only: one still being written is read next time.
        entry.readTo += stream({ try? handle.read(upToCount: Self.chunk) }, into: &entry, file: url.lastPathComponent,
                               base: entry.readTo, lastLine: false)
        return entry
    }

    private mutating func readPacked(_ url: URL, modified: Date, size: Int) -> Cached {
        var entry = Cached(modified: modified, size: size)
        guard let zstd = Self.zstd else { return entry }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: zstd)
        process.arguments = ["-dcq", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return entry }
        let output = pipe.fileHandleForReading
        let read = stream({ output.readData(ofLength: Self.chunk) }, into: &entry, file: url.lastPathComponent, base: 0, lastLine: true)
        process.waitUntilExit()
        entry.readTo = max(1, read) // read: not again until it changes
        return entry
    }

    /// 1 MB at a time: a rollout can be hundreds of MB once unpacked (pictures), and only a few small lines count.
    private static let chunk = 1 << 20

    /// Feeds the chunks `next` gives through `parse`, line by line, holding only the line under way. Returns how many
    /// bytes were complete lines; `lastLine`: also the end without a newline (a finished file).
    private mutating func stream(_ next: () -> Data?, into entry: inout Cached, file: String, base: Int, lastLine: Bool) -> Int {
        var pending = Data()
        var consumed = 0
        var done = false
        while !done {
            // The chunk itself inside the pool: pipe reads hand back autoreleased buffers, which otherwise pile up until
            // the scan ends (~1 GB for a month of Codex rollouts).
            autoreleasepool {
                guard let chunk = next(), !chunk.isEmpty else { done = true; return }
                let complete = completeLines(chunk)
                guard complete > 0 else { pending.append(chunk); return }
                let end = chunk.index(chunk.startIndex, offsetBy: complete)
                if pending.isEmpty {
                    parse(chunk[..<end], into: &entry, file: file, base: base + consumed)
                    consumed += chunk.distance(from: chunk.startIndex, to: end)
                } else {
                    pending.append(chunk[..<end])
                    parse(pending, into: &entry, file: file, base: base + consumed)
                    consumed += pending.count
                }
                pending = Data(chunk[end...])
            }
        }
        if lastLine, !pending.isEmpty {
            parse(pending, into: &entry, file: file, base: base + consumed)
            consumed += pending.count
        }
        return consumed
    }

    private mutating func parse(_ data: Data, into entry: inout Cached, file: String, base: Int) {
        let calendar = Calendar.current
        var cachedDayStart = Date.distantFuture
        var cachedDayEnd = Date.distantPast
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let start = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let line = start + offset
                let remaining = raw.count - offset
                let length = memchr(line, 0x0A, remaining).map { UnsafeRawPointer($0) - line } ?? remaining
                defer { offset += length + 1 }
                guard length > 0, Self.markers.contains(where: { memmem(line, min(length, Self.head), $0, $0.count) != nil }) else { continue }
                let slice = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: line), count: length, deallocator: .none)
                guard let decoded = try? decoder.decode(Line.self, from: slice),
                      let payload = decoded.payload else { continue }
                if decoded.type == "turn_context" {
                    if let model = payload.model { entry.state.model = model }
                    if let cwd = payload.cwd, !cwd.isEmpty {
                        entry.state.cwd = cwd
                        if entry.cwd == nil { entry.cwd = cwd }
                    }
                    continue
                }
                guard payload.type == "token_count", let info = payload.info, let stamp = decoded.timestamp,
                      let date = Self.date(stamp) else { continue }
                var used: Usage?
                if let total = info.total_token_usage {
                    if total == entry.state.total { continue } // the same call reported again
                    used = entry.state.total.map { total.covers($0) ? total - $0 : info.last_token_usage ?? total } ?? info.last_token_usage ?? total
                    entry.state.total = total
                } else {
                    used = info.last_token_usage
                }
                guard let used, used.input_tokens + used.output_tokens > 0 else { continue }
                let cached = min(max(0, used.cached_input_tokens ?? 0), used.input_tokens)
                if !(date >= cachedDayStart && date < cachedDayEnd) {
                    cachedDayStart = calendar.startOfDay(for: date)
                    cachedDayEnd = calendar.date(byAdding: .day, value: 1, to: cachedDayStart) ?? cachedDayStart.addingTimeInterval(86400)
                }
                let project = entry.state.cwd.map(claudeProjectKey(forFolder:)) ?? ""
                entry.add(day: cachedDayStart, date: date, modelID: entry.state.model ?? "gpt", project: project,
                          input: used.input_tokens - cached, output: used.output_tokens, cacheRead: cached)
            }
        }
    }

    private static let isoFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let isoPlain = ISO8601DateFormatter()

    private static func date(_ stamp: String) -> Date? {
        isoFraction.date(from: stamp) ?? isoPlain.date(from: stamp)
    }
}

// MARK: - Antigravity

/// Antigravity's conversations: each step's `ModelUsageStats` (step metadata field 9: model, input, output, cache
/// write, cache read, thinking tokens) on the day the step was made (field 1). Recent models are numbered
/// placeholders in that record; the conversation's generation metadata pairs each number with the model's name
/// ("claude-opus-4-6-thinking", "gemini-3.1-pro"…). A conversation is read again only when its database changes.
struct AntigravityUsageReader {
    struct Snapshot {
        let url: URL
        let modified: Date
        let size: Int
        let buckets: [UsageBucket]
    }

    private struct Cached {
        let modified: Date
        let size: Int
        let buckets: [UsageBucket]
    }

    private struct BucketKey: Hashable {
        let day: Date
        let modelID: String
    }

    private var cache: [URL: Cached] = [:]
    private let root: URL
    private let summaries: URL

    init(root: URL = AntigravityPaths.conversations, summaries: URL = AntigravityPaths.summaries) {
        self.root = root
        self.summaries = summaries
    }

    /// Every call made since `cutoff`, with each record's project key and the folder names they stand for.
    mutating func records(since cutoff: Date) -> (records: [TokenRecord], projects: [String: String]) {
        let result = buckets(since: cutoff)
        var out: [TokenRecord] = []
        out.reserveCapacity(result.buckets.count)
        for (idx, b) in result.buckets.enumerated() {
            var r = TokenRecord(key: "antigravity|\(idx)", date: b.latestDate, day: b.day, modelID: b.modelID)
            r.project = b.project
            r.input = b.input
            r.output = b.output
            r.cacheRead = b.cacheRead
            r.write5m = b.write5m
            r.write1h = b.write1h
            out.append(r)
        }
        return (out, result.projects)
    }

    /// Aggregated buckets since `cutoff`, with project folder names and whether the cache changed.
    mutating func buckets(since cutoff: Date) -> (buckets: [UsageBucket], projects: [String: String], dirty: Bool) {
        guard let items = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                                                       options: .skipsHiddenFiles)
        else { return ([], [:], false) }
        let folders = workspaces()
        var seen = Set<URL>()
        var out: [UsageBucket] = []
        var projects: [String: String] = [:]
        var dirty = false
        for url in items where url.pathExtension == "db" {
            // With its write-ahead log: a conversation under way is written there, its database only now and then.
            guard let stamp = AntigravityScanner.fileStamp(for: url), stamp.modified >= cutoff else { continue }
            let modified = stamp.modified
            let size = stamp.dbSize + max(0, stamp.walSize)
            seen.insert(url)
            let id = url.deletingPathExtension().lastPathComponent
            var entryBuckets: [UsageBucket]
            if let hit = cache[url], hit.modified == modified, hit.size == size {
                entryBuckets = hit.buckets
            } else if let read = autoreleasepool(invoking: { Self.read(url, id: id) }) {
                entryBuckets = read
                cache[url] = Cached(modified: modified, size: size, buckets: read)
                dirty = true
            } else {
                entryBuckets = cache[url]?.buckets ?? []
            }
            if let folder = folders[id], !folder.isEmpty {
                let key = claudeProjectKey(forFolder: folder)
                projects[key] = URL(fileURLWithPath: folder).lastPathComponent
                for index in entryBuckets.indices { entryBuckets[index].project = key }
            }
            out += entryBuckets.filter { $0.latestDate >= cutoff }
        }
        let beforeCount = cache.count
        cache = cache.filter { seen.contains($0.key) }
        if cache.count != beforeCount { dirty = true }
        return (out, projects, dirty)
    }

    func exportCache() -> [Snapshot] {
        cache.map { Snapshot(url: $0.key, modified: $0.value.modified, size: $0.value.size, buckets: $0.value.buckets) }
    }

    mutating func importCache(_ snapshots: [Snapshot]) {
        cache.removeAll(keepingCapacity: true)
        for s in snapshots {
            cache[s.url] = Cached(modified: s.modified, size: s.size, buckets: s.buckets)
        }
    }

    /// Each conversation's first workspace folder (conversation_summaries.db).
    private func workspaces() -> [String: String] {
        var folders: [String: String] = [:]
        guard let db = SQLiteReader.open(summaries) else { return folders }
        defer { sqlite3_close(db) }
        SQLiteReader.query(db, "SELECT conversation_id, workspace_uris FROM conversation_summaries") { stmt in
            let uris = SQLiteReader.text(stmt, 1)
            let first = uris.split(whereSeparator: { ",[]\" \n".contains($0) }).first.map(String.init) ?? ""
            folders[SQLiteReader.text(stmt, 0)] = URL(string: first)?.path(percentEncoded: false) ?? first
        }
        return folders
    }

    private static func read(_ url: URL, id: String) -> [UsageBucket]? {
        guard let db = SQLiteReader.open(url) else { return nil }
        defer { sqlite3_close(db) }
        // Model numbers → names, from the generation metadata (any message holding both).
        var names: [UInt64: String] = [:]
        SQLiteReader.query(db, "SELECT data FROM gen_metadata") { stmt in
            SQLiteReader.withBlob(stmt, 0) { blob in
                for field in [1, 3] {
                    guard let message = ProtoReader.message(field: field, in: blob) else { continue }
                    let number = ProtoReader.message(field: 4, in: message).flatMap { ProtoReader.varint(field: 1, in: $0) }
                        ?? ProtoReader.varint(field: 1, in: message)
                    let name = [19, 28].lazy.compactMap { ProtoReader.message(field: $0, in: message) }
                        .compactMap { String(bytes: $0, encoding: .utf8) }.first { Self.looksLikeModel($0) }
                    if let number, let name { names[number] = name }
                }
            }
        }
        let calendar = Calendar.current
        var cachedDayStart = Date.distantFuture
        var cachedDayEnd = Date.distantPast
        var buckets: [BucketKey: UsageBucket] = [:]
        let ok = SQLiteReader.query(db, "SELECT idx, metadata FROM steps") { stmt in
            SQLiteReader.withBlob(stmt, 1) { blob in
                guard let usage = ProtoReader.message(field: 9, in: blob),
                      let date = AntigravityScanner.createdAt(blob) else { return }
                // (Bounded: a garbled number must neither overflow an Int nor the sums below.)
                func n(_ field: Int) -> Int { Int(min(ProtoReader.varint(field: field, in: usage) ?? 0, 1 << 40)) }
                let output = max(n(3), n(9) + n(10))
                guard n(2) + n(5) + output > 0 else { return }
                let model = ProtoReader.varint(field: 1, in: usage).map { names[$0] ?? Self.knownModel($0) } ?? "antigravity"
                if !(date >= cachedDayStart && date < cachedDayEnd) {
                    cachedDayStart = calendar.startOfDay(for: date)
                    cachedDayEnd = calendar.date(byAdding: .day, value: 1, to: cachedDayStart) ?? cachedDayStart.addingTimeInterval(86400)
                }
                let key = BucketKey(day: cachedDayStart, modelID: model)
                if var existing = buckets[key] {
                    if date > existing.latestDate { existing.latestDate = date }
                    existing.input += n(2)
                    existing.output += output
                    existing.cacheRead += n(5)
                    existing.write5m += n(4)
                    buckets[key] = existing
                } else {
                    buckets[key] = UsageBucket(day: cachedDayStart, latestDate: date, modelID: model, project: "",
                                               input: n(2), output: output, cacheRead: n(5), write5m: n(4), write1h: 0)
                }
            }
        }
        return ok ? Array(buckets.values) : nil
    }

    private static func looksLikeModel(_ name: String) -> Bool {
        name.count < 48 && name.range(of: "^(claude|gemini|gpt|o[0-9])[a-z0-9._-]*$", options: .regularExpression) != nil
    }

    /// Antigravity's older fixed model numbers.
    private static func knownModel(_ number: UInt64) -> String {
        switch number {
        case 281, 282: "claude-sonnet-4"
        case 290, 291: "claude-opus-4"
        case 333, 334: "claude-sonnet-4-5"
        case 340, 341: "claude-haiku-4-5"
        case 342: "gpt-oss-120b"
        default: "antigravity"
        }
    }
}

/// Read-only SQLite helpers (Antigravity's databases).
enum SQLiteReader {
    /// Read-only; a database being written at that moment is left for the next pass (no waiting). Antigravity's are in
    /// WAL mode, which SQLite can't open read-only while their writer is closed (the shared files it needs are gone):
    /// then nothing writes them, and they are read as they lie on disk (`immutable`).
    static func open(_ url: URL) -> OpaquePointer? {
        var uri = URLComponents()
        uri.scheme = "file"
        uri.path = url.path
        uri.query = FileManager.default.fileExists(atPath: url.path + "-wal") ? "mode=ro" : "immutable=1"
        var db: OpaquePointer?
        guard let location = uri.string,
              sqlite3_open_v2(location, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        sqlite3_busy_timeout(db, 50)
        sqlite3_exec(db, "PRAGMA cache_size = -256;", nil, nil, nil)
        return db
    }

    @discardableResult
    static func query(_ db: OpaquePointer, _ sql: String, _ row: (OpaquePointer) -> Void) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row(stmt)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }

    static func text(_ stmt: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
    }

    static func blob(_ stmt: OpaquePointer, _ column: Int32) -> [UInt8] {
        guard let bytes = sqlite3_column_blob(stmt, column) else { return [] }
        return Array(UnsafeRawBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(stmt, column))))
    }

    static func withBlob<T>(_ stmt: OpaquePointer, _ column: Int32, _ body: (UnsafeBufferPointer<UInt8>) -> T) -> T {
        let count = Int(sqlite3_column_bytes(stmt, column))
        guard count > 0, let raw = sqlite3_column_blob(stmt, column) else {
            return body(UnsafeBufferPointer(start: nil, count: 0))
        }
        return body(UnsafeBufferPointer(start: raw.assumingMemoryBound(to: UInt8.self), count: count))
    }
}
