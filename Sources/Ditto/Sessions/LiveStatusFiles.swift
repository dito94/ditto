import Darwin
import Foundation

/// Claude Code's status files. Every running Claude Code (the CLI, the desktop app's Code tab, background jobs) keeps
/// <config>/sessions/<pid>.json up to date: its conversation (`sessionId`) and whether it is busy, idle or waiting on
/// you (`status`, and `waitingFor`: "permission prompt", "input needed", "sandbox request", "worker request",
/// "goal proposal", "dialog open"). The CLI also writes "shell": idle, with a background shell task still running
/// (read as idle). Exact where the transcript only allows guesses: a long think writes nothing, and a quiet tool call
/// may be running or waiting for your OK.
/// Only the <pid>.json files are opened: the .key files and sockets beside them are never touched.
struct LiveStatusFiles {
    /// What one running process says of its conversation.
    struct Record {
        let status: LiveStatus
        /// Why it waits on you, when `status` is waiting.
        let waitingFor: String?
        /// When the status last changed (`statusUpdatedAt`).
        let since: Date?
        /// The process, and the Claude app's id for the session when it runs there.
        var host: SessionHost?
    }

    /// The fields read; the file has more (cwd, name, version…).
    private struct File: Decodable {
        let pid: Int32
        let sessionId: String?
        let status: String?
        let waitingFor: String?
        /// The process's start as `LC_ALL=C TZ=UTC ps -o lstart=` prints it: "Wed Oct 14 10:47:35 2026".
        let procStart: String?
        /// When the process registered, ms since 1970.
        let startedAt: Double?
        let statusUpdatedAt: Double?
        /// A process started ahead of time, not given a conversation yet.
        let spare: Bool?
        /// Parked by a background job: no longer the one holding the conversation.
        let parkedJobId: String?
        /// "cli", "claude-desktop" (the Claude app's Code tab), "claude-vscode"…, and the Claude app's own id for it.
        let entrypoint: String?
        let hostSessionId: String?
    }

    private let folders: [URL]
    /// Conversations a running Claude Code holds, as of the last `read()`, whatever status it gives (one not known here
    /// has no record).
    private(set) var held: Set<String> = []

    init(folders: [URL] = ClaudePaths.statusFolders) { self.folders = folders }

    private let decoder = JSONDecoder()
    /// Each file as last decoded, with its mtime and size: a poll only reads the ones that changed (a status change,
    /// a rename), a few hundred bytes each.
    private var decoded: [URL: (modified: Date, size: Int, file: File)] = [:]

    /// The status of every conversation whose Claude Code is running, by session id (= its transcript's name). Two
    /// processes on one conversation (resumed in a second terminal): the more urgent wins, waiting › busy › idle.
    mutating func read() -> [String: Record] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        var listed: Set<URL> = []
        var records: [String: Record] = [:]
        held = []
        for folder in folders {
            // Older Claude Code versions have no such folder: a single failed listing.
            guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else { continue }
            for url in items {
                let name = url.lastPathComponent
                guard name.hasSuffix(".json"), let pid = Int32(name.dropLast(5)),
                      let v = try? url.resourceValues(forKeys: Set(keys)), let modified = v.contentModificationDate else { continue }
                listed.insert(url)
                let size = v.fileSize ?? 0
                // Claude Code rewrites the file in place: a read can catch it half-written. The last good copy then
                // stands, and the next poll reads it again (its mtime/size still differ from the cached ones).
                let hit = decoded[url]
                if hit?.modified != modified || hit?.size != size, size <= 64 << 10,
                   let data = try? Data(contentsOf: url), let file = try? decoder.decode(File.self, from: data) {
                    decoded[url] = (modified, size, file)
                }
                guard let file = decoded[url]?.file, file.pid == pid, let id = file.sessionId,
                      file.spare != true, file.parkedJobId == nil, Self.isRunning(file) else { continue }
                held.insert(id)
                guard let status = file.status.flatMap({ $0 == "shell" ? .idle : LiveStatus(rawValue: $0) }) else { continue }
                let record = Record(status: status, waitingFor: status == .waiting ? file.waitingFor : nil,
                                    since: file.statusUpdatedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
                                    host: SessionHost(pid: pid, appSession: file.entrypoint == "claude-desktop" ? file.hostSessionId : nil))
                if let other = records[id], !Self.outranks(record, other) { continue }
                records[id] = record
            }
        }
        decoded = decoded.filter { listed.contains($0.key) }
        return records
    }

    /// Its process still runs and is the one that wrote the file: a Claude Code that crashed leaves its file behind,
    /// and its pid goes to some other process sooner or later. One suspended with Ctrl-Z doesn't count either: it
    /// leaves its last status standing (busy, waiting) for as long as it stays stopped.
    private static func isRunning(_ file: File) -> Bool {
        guard file.pid > 0, kill(file.pid, 0) == 0 || errno == EPERM, let started = processStart(file.pid) else { return false }
        if let stamp = file.procStart, let recorded = lstart.date(from: stamp.split(separator: " ").joined(separator: " ")) {
            return abs(started.timeIntervalSince(recorded)) < 2 // `ps` prints whole seconds
        }
        // No start stamp: the process must at least have been running when the file was made.
        return file.startedAt.map { started.timeIntervalSince1970 <= $0 / 1000 + 2 } ?? true
    }

    /// `ps -o lstart` in the C locale and UTC, as Claude Code runs it ("Wed Oct  4 …": spaces are collapsed first).
    private static let lstart: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return format
    }()

    /// When process `pid` started; nil when there is none (or only its zombie), or it is stopped (`ps` state T).
    private static func processStart(_ pid: Int32) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0,
              info.kp_proc.p_stat != SZOMB, info.kp_proc.p_stat != SSTOP else { return nil }
        let time = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000)
    }

    private static func outranks(_ a: Record, _ b: Record) -> Bool {
        let rank: (LiveStatus) -> Int = { $0 == .waiting ? 2 : $0 == .busy ? 1 : 0 }
        guard rank(a.status) == rank(b.status) else { return rank(a.status) > rank(b.status) }
        return (a.since ?? .distantPast) > (b.since ?? .distantPast)
    }
}

extension ClaudePaths {
    /// Where Claude Code keeps a status file per running process: <config dir>/sessions/.
    static var statusFolders: [URL] {
        var dirs: [URL] = []
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            dirs += custom.split(separator: ",").map { URL(fileURLWithPath: String($0)).appending(path: "sessions", directoryHint: .isDirectory) }
        }
        dirs.append(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/sessions", directoryHint: .isDirectory))
        return distinct(dirs)
    }
}
