#if DEBUG
import Foundation

/// `Clawdio --task-start-selftest`: when the turn timer starts (`AgentSession.taskStart`), on made-up transcripts
/// written to a temp folder laid out like ~/.claude/projects/<project>/<session>.jsonl and read by a `SessionScanner`
/// pointed at it. None of your transcripts is read. One line per check; the run fails if any check does.
@MainActor enum TaskStartSelftest {
    static func run() async -> (lines: [String], passed: Bool) {
        let base = FileManager.default.temporaryDirectory.appending(path: "clawdio-task-start-selftest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        var out = Report()
        do {
            try await staticCases(root: base.appending(path: "static/projects"), &out)
            try await incremental(root: base.appending(path: "incremental/projects"), &out)
            try await halfWritten(root: base.appending(path: "half/projects"), &out)
            try await rewritten(root: base.appending(path: "rewritten/projects"), &out)
            try await timing(root: base.appending(path: "timing/projects"), &out)
            try await budget(root: base.appending(path: "budget/projects"), &out)
            try await modes(root: base.appending(path: "modes/projects"), &out)
            try await quit(base: base.appending(path: "quit"), &out)
            storeCheck(&out)
            storeTasks(&out)
        } catch {
            out.check("writing the transcripts", false, "\(error)")
        }
        out.lines.append(out.failures == 0 ? "all \(out.count) checks passed" : "\(out.failures) of \(out.count) checks FAILED")
        return (out.lines, out.failures == 0)
    }

    // MARK: Cases

    /// Each in its own transcript, all read by one first scan (every deep search starts from scratch).
    private static func staticCases(root: URL, _ out: inout Report) async throws {
        var expected: [(name: String, file: Transcript, want: String?)] = []
        func add(_ name: String, _ file: Transcript, _ want: String?) throws {
            try file.flush()
            expected.append((name, file, want))
        }

        // The reported bug: a prompt, a long multi-step task, then agents and workflows reporting back (each one a
        // turn of its own, after the conversation ended its turn to wait for them).
        do {
            let t = Transcript(root: root)
            t.title()
            t.human("first question")
            t.tools(totalling: 80_000)
            t.answer()
            let want = t.human("refactor the scanner, run the agents in parallel")
            t.tools(totalling: 2_400_000)
            t.answer()
            var lastTurn = ""
            for _ in 0..<3 {
                lastTurn = t.notification()
                t.tools(totalling: 30_000)
                t.answer()
            }
            t.lastTurn = lastTurn
            try add("long task, agents report back (prompt 2.5 MB back)", t, want)
        }
        // A compaction summary (marked "human" too) after the prompt: still the prompt.
        do {
            let t = Transcript(root: root)
            let want = t.human("long job")
            t.tools(totalling: 1_500_000)
            t.compaction()
            t.tools(totalling: 120_000)
            try add("compaction after the prompt (deep search)", t, want)
        }
        do {
            let t = Transcript(root: root)
            t.human("older")
            t.tools(totalling: 20_000)
            let want = t.human("job")
            t.tools(totalling: 40_000)
            t.compaction()
            t.tools(totalling: 40_000)
            try add("compaction after the prompt (both in the tail)", t, want)
        }
        do {
            let t = Transcript(root: root)
            t.human("older")
            t.tools(totalling: 600_000)
            let want = t.human("job")
            t.tools(totalling: 900_000)
            t.compaction()
            t.notification()
            t.tools(totalling: 500_000)
            t.compaction()
            t.tools(totalling: 20_000)
            try add("two compactions and an agent after the prompt", t, want)
        }
        // Messages from other sessions start turns too.
        do {
            let t = Transcript(root: root)
            let want = t.human("coordinate with the other session")
            t.tools(totalling: 1_100_000)
            t.peer()
            t.tools(totalling: 300_000)
            t.answer()
            t.lastTurn = t.peer()
            t.tools(totalling: 50_000)
            try add("peer turns (deep search)", t, want)
        }
        do {
            let t = Transcript(root: root)
            let want = t.human("short")
            t.tools(totalling: 20_000)
            t.answer()
            t.lastTurn = t.peer()
            t.tools(totalling: 20_000)
            try add("peer turn (in the tail)", t, want)
        }
        // A new prompt of yours starts a new task.
        do {
            let t = Transcript(root: root)
            t.human("task one")
            t.tools(totalling: 1_500_000)
            t.notification()
            t.tools(totalling: 200_000)
            t.answer()
            let want = t.human("task two")
            t.tools(totalling: 1_200_000)
            t.notification()
            t.tools(totalling: 10_000)
            try add("second prompt, out of the tail", t, want)
        }
        do {
            let t = Transcript(root: root)
            t.human("task one")
            t.tools(totalling: 1_500_000)
            t.answer()
            let want = t.human("task two")
            t.tools(totalling: 30_000)
            try add("second prompt, in the tail", t, want)
        }
        // Big prompts: a ~300 KB paste, images.
        do {
            let t = Transcript(root: root)
            t.human("before")
            t.tools(totalling: 50_000)
            let want = t.human("look at this log:\n" + Filler.text(300_000))
            t.tools(totalling: 1_500_000)
            t.notification()
            t.tools(totalling: 40_000)
            try add("300 KB pasted prompt, 1.5 MB back", t, want)
        }
        do {
            let t = Transcript(root: root)
            t.human("before")
            t.tools(totalling: 500_000)
            t.answer()
            let want = t.human("look at this log:\n" + Filler.text(300_000))
            try add("300 KB pasted prompt, last line", t, want)
        }
        do {
            let t = Transcript(root: root)
            t.human("before")
            t.tools(totalling: 50_000)
            let want = t.human("what's wrong in this screenshot?", imageBytes: 3_000_000)
            t.tools(totalling: 1_200_000)
            try add("3 MB image prompt, 1.2 MB back", t, want)
        }
        do {
            let t = Transcript(root: root)
            t.human("before")
            t.tools(totalling: 500_000)
            t.answer()
            let want = t.human("and this one?", imageBytes: 3_000_000)
            try add("3 MB image prompt, last line", t, want)
        }
        // No prompt of yours: nil (SessionStore then counts from when it first saw the session working).
        do {
            let t = Transcript(root: root)
            t.peer()
            t.tools(totalling: 300_000)
            t.compaction()
            t.tools(totalling: 300_000, quoting: Quote.escapedKeys)
            t.notification()
            t.tools(totalling: 300_000)
            try add("no human prompt (peer, compaction, agents)", t, nil)
        }
        do {
            let t = Transcript(root: root)
            t.legacyPrompt("an older Claude Code doesn't mark turns")
            t.tools(totalling: 900_000)
            try add("older Claude Code, no turnOrigin", t, nil)
        }
        // The keys as words in what you, a tool or Claude wrote: JSON-escaped in the file, never keys.
        do {
            let t = Transcript(root: root)
            t.human("older")
            t.tools(totalling: 200_000)
            let want = t.human(Quote.promptWithKeys)
            t.tools(totalling: 300_000)
            t.tools(totalling: 200_000, quoting: Quote.escapedKeys) // e.g. grep over transcripts
            t.answer(Quote.promptWithKeys)
            t.tools(totalling: 900_000)
            t.tools(totalling: 60_000, quoting: Quote.escapedKeys) // in the tail too
            try add("keys as words in the prompt, tool output and answer", t, want)
        }
        // An MCP tool's structured result is stored as a raw object (mcpMeta.structuredContent): keys in there are
        // not the entry's.
        do {
            let t = Transcript(root: root)
            let want = t.human("list my sessions' events")
            t.tools(totalling: 300_000)
            t.mcpStructured(withStamp: true)
            t.tools(totalling: 700_000)
            t.mcpStructured(withStamp: false)
            t.tools(totalling: 700_000)
            try add("raw turnOrigin key in an MCP structured result", t, want)
        }
        // The deep search reads 1 MB chunks from the end: markers on and around their boundaries. Older prompt at the top,
        // so a missed marker shows as a wrong time, not nil.
        let boundaries: [(chunks: Int, delta: Int, what: String)] = [
            (1, -10, "\"turnOrigin\" straddles the 1st boundary"),
            (1, -1, "only its first quote below the 1st boundary"),
            (2, -19, "straddles the 2nd boundary, 1 byte above"),
            (3, -5, "straddles the 3rd boundary"),
            (1, 0, "starts exactly on the 1st boundary"),
            (1, -20, "ends exactly on the 1st boundary"),
            (1, 60, "60 bytes above the 1st boundary (its timestamp below)"),
            (1, 2_000, "2000 bytes above the 1st boundary"),
            (1, -1_000, "1000 bytes below the 1st boundary"),
            (1, -2_078, "just below a 2048-byte overlap"),
            (2, 2_047, "2047 bytes above the 2nd boundary"),
        ]
        for b in boundaries {
            let t = Transcript(root: root)
            t.human("older")
            t.tools(totalling: 150_000)
            t.answer()
            let want = t.human("on the boundary")
            let marker = t.lastMarkerOffset
            // The deep search's chunk boundaries sit at size - k MiB: size = marker - delta + k MiB.
            t.pad(toSize: marker - b.delta + b.chunks << 20)
            try add("marker \(b.what)", t, want)
            if t.size != marker - b.delta + b.chunks << 20 { out.check("boundary file size \(b.what)", false, "\(t.size)") }
        }
        // Same with a compaction summary on the boundary, the prompt further back.
        do {
            let t = Transcript(root: root)
            let want = t.human("job")
            t.tools(totalling: 200_000)
            t.compaction()
            let marker = t.lastMarkerOffset
            t.pad(toSize: marker + 10 + 1 << 20)
            try add("compaction marker straddling the 1st boundary", t, want)
        }

        let scanner = SessionScanner(roots: [root])
        let start = Date.now
        let found = await scanner.scan(limit: 500)
        let ms = Date.now.timeIntervalSince(start) * 1000
        for e in expected {
            let session = found.first { $0.id == e.file.session }
            let got = session?.taskStart.map(Stamp.string)
            out.check(e.name, session != nil && got == e.want, "want \(e.want ?? "nil"), got \(got ?? "nil")\(session == nil ? " (session not found)" : "")")
            if let turn = e.file.lastTurn {
                // The old timer: the newest turn (an agent's report, another session's message). The task must count from
                // the prompt instead.
                let gotTurn = session?.turnStart.map(Stamp.string)
                out.check("  turnStart there is the newest turn (what the timer showed before)", gotTurn == turn, "want \(turn), got \(gotTurn ?? "nil")")
            }
        }
        out.info("first scan of \(expected.count) transcripts (\(expected.reduce(0) { $0 + $1.file.size } >> 20) MB): \(Int(ms)) ms")
    }

    /// One transcript growing between scans by the same scanner: only bytes added since the last search are read.
    private static func incremental(root: URL, _ out: inout Report) async throws {
        let scanner = SessionScanner(roots: [root])
        let t = Transcript(root: root)
        func expect(_ name: String, _ want: String?) async {
            let got = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
            out.check("incremental: " + name, got == want, "want \(want ?? "nil"), got \(got ?? "nil")")
        }
        t.human("older")
        t.tools(totalling: 50_000)
        t.answer()
        let first = t.human("the task")
        let firstMarker = t.lastMarkerOffset
        t.tools(totalling: 2_200_000)
        t.notification()
        t.tools(totalling: 30_000)
        try t.flush()
        await expect("scanned once, prompt 2.2 MB back", first)

        t.notification()
        t.tools(totalling: 500_000)
        try t.flush()
        await expect("agent report appended", first)

        // Below what was searched, nothing is read again: hide the prompt's marker in place (same size), the
        // remembered time stands; then put it back.
        try t.overwrite(at: firstMarker, with: Data("\"turnOrigin\":\"humaX\"".utf8))
        await expect("searched bytes not read again", first)
        try t.overwrite(at: firstMarker, with: Data("\"turnOrigin\":\"human\"".utf8))

        let second = t.human("next task")
        t.tools(totalling: 20_000)
        try t.flush()
        await expect("new prompt appended (in the tail)", second)

        t.tools(totalling: 700_000)
        try t.flush()
        await expect("700 KB more: that prompt out of the tail, above what was searched", second)

        t.notification()
        t.tools(totalling: 700_000)
        try t.flush()
        await expect("agent report + 700 KB", second)

        t.peer()
        t.compaction()
        t.tools(totalling: 700_000)
        try t.flush()
        await expect("peer + compaction + 700 KB", second)

        let third = t.human("third task")
        t.tools(totalling: 700_000)
        try t.flush()
        await expect("prompt + 700 KB appended at once", third)

        t.tools(totalling: 10_000)
        try t.flush()
        await expect("small append", third)
    }

    /// A prompt line caught half-written by a scan (a big line: its write isn't atomic for a reader), then finished.
    private static func halfWritten(root: URL, _ out: inout Report) async throws {
        let scanner = SessionScanner(roots: [root])
        // Cut at: inside "turnOrigin", between the timestamp and it, inside the message, just before its newline.
        let cuts: [(what: String, offset: (_ line: Data, _ marker: Int) -> Int)] = [
            ("inside the marker", { _, m in m + 7 }),
            ("between its timestamp and the marker", { _, m in m - 30 }),
            ("inside its timestamp", { line, _ in line.range(of: Data("\"timestamp\":\"".utf8))!.upperBound + 6 }),
            ("inside the message", { _, _ in 400 }),
            ("before its newline", { line, _ in line.count - 1 }),
        ]
        for cut in cuts {
            let t = Transcript(root: root)
            let older = t.human("older")
            t.tools(totalling: 1_200_000)
            let want = t.human("the new one " + Filler.text(2_000))
            let line = t.lastLine
            let marker = t.lastMarkerOffset - (t.size - line.count)
            let keep = cut.offset(line, marker)
            let rest = t.takeTail(line.count - keep)
            try t.flush()
            let mid = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
            // Half a line isn't a prompt yet: the older one, or (marker and stamp both there) the new one.
            out.check("half-written prompt, cut \(cut.what): meanwhile", mid == older || mid == want, "got \(mid ?? "nil")")
            t.append(rest)
            t.tools(totalling: 600_000)
            try t.flush()
            let got = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
            out.check("half-written prompt, cut \(cut.what): once written", got == want, "want \(want), got \(got ?? "nil")")
        }
    }

    /// A transcript rewritten shorter than what was searched: searched again from scratch.
    private static func rewritten(root: URL, _ out: inout Report) async throws {
        let scanner = SessionScanner(roots: [root])
        let t = Transcript(root: root)
        t.human("first")
        t.tools(totalling: 2_000_000)
        let old = t.human("old")
        t.tools(totalling: 600_000)
        try t.flush()
        let before = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
        out.check("rewritten: before", before == old, "got \(before ?? "nil")")
        try t.truncate()
        let want = t.human("after the rewrite")
        t.tools(totalling: 600_000)
        try t.flush()
        let got = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
        out.check("rewritten shorter than searched", got == want, "want \(want), got \(got ?? "nil")")

        // Replaced by another, longer file (restored, synced over): searched again from scratch too, not only past the
        // old size.
        let r = Transcript(root: root)
        let first = r.human("first", mode: "plan")
        r.tools(totalling: 1_000_000)
        try r.flush()
        let seen = await scanner.scan(limit: 50).first { $0.id == r.session }?.taskStart.map(Stamp.string)
        let seenMode = await scanner.mode(ofSession: r.session)
        out.check("replaced: before", seen == first && seenMode == "plan", "got \(seen ?? "nil"), \(seenMode ?? "nil")")
        r.startOver()
        let other = r.human("another file", mode: "acceptEdits")
        r.tools(totalling: 1_500_000)
        try r.replace()
        let now = await scanner.scan(limit: 50).first { $0.id == r.session }?.taskStart.map(Stamp.string)
        out.check("replaced by a longer file: its prompt", now == other, "want \(other), got \(now ?? "nil")")
        let nowMode = await scanner.mode(ofSession: r.session)
        out.check("replaced by a longer file: its mode", nowMode == "acceptEdits", "got \(nowMode ?? "nil")")
    }

    /// The deep search reads at most 64 MB a scan: a prompt further back is found at the next scans, never given up on.
    private static func budget(root: URL, _ out: inout Report) async throws {
        let scanner = SessionScanner(roots: [root])
        let t = Transcript(root: root)
        func taskStart() async -> String? {
            await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
        }
        let older = t.human("older")
        t.tools(totalling: 40_000)
        let want = t.human("browse and screenshot every page")
        while t.size < 70 << 20 {
            t.tools(totalling: 5_000_000, each: 120_000)
            t.notification()
            try t.flush()
        }
        var got = await taskStart()
        out.check("prompt 70 MB back, first scan: not the older one", got != older, "got \(got ?? "nil")")
        t.tools(totalling: 20_000)
        try t.flush()
        got = await taskStart()
        out.check("prompt 70 MB back, next scan: found", got == want, "want \(want), got \(got ?? "nil")")
        // More than 64 MB at once after a new prompt: found by the next scans too.
        let next = t.human("now the other site")
        while t.size < 138 << 20 {
            t.tools(totalling: 5_000_000, each: 120_000)
            t.notification()
            try t.flush()
        }
        got = await taskStart()
        out.check("new prompt then 68 MB at once, first scan: one of the two", got == want || got == next, "got \(got ?? "nil")")
        t.tools(totalling: 20_000)
        try t.flush()
        got = await taskStart()
        out.check("new prompt then 68 MB at once, next scan: the new one", got == next, "want \(next), got \(got ?? "nil")")
    }

    /// The permission mode, searched backwards like the prompt: a mode line caught half-written, a file rewritten shorter.
    /// A turn cut short because its Claude Code went away (a message taken back, the terminal closed) leaves a transcript
    /// that reads as at work: it isn't, unless a process still holds the conversation or can't be expected to say so.
    private static func quit(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "projects"), folder = base.appending(path: "sessions", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scanner = SessionScanner(roots: [root], statusFolders: [folder])
        var expected: [(String, String, AgentState)] = []
        func add(_ name: String, version: String = "2.1.355", entrypoint: String = "claude-desktop", age: TimeInterval = 60, answered: Bool = false,
                 held: Bool = false, _ want: AgentState) throws {
            let t = Transcript(root: root)
            t.version = version
            t.entrypoint = entrypoint
            t.human("hello")
            if answered { t.answer() }
            try t.flush()
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: t.url.path)
            if held {
                let pid = ProcessInfo.processInfo.processIdentifier
                let file = #"{"pid":\#(pid),"sessionId":"\#(t.session)","status":"something new","startedAt":\#(Int(Date.now.timeIntervalSince1970 * 1000))}"#
                try Data(file.utf8).write(to: folder.appending(path: "\(pid).json"))
            }
            expected.append((name, t.session, want))
        }
        try add("the app's Claude Code gone in mid-turn: not at work", .idle)
        try add("the terminal's too", entrypoint: "cli", .idle)
        try add("gone after its answer: the answer still waits", answered: true, .waitingReply)
        try add("only just started: at work", age: 2, .working)
        try add("still running, a status unknown here: at work", held: true, .working)
        try add("an older version, without status files: at work", version: "2.1.120", .working)
        try add("a script's Claude Code: at work", entrypoint: "sdk-cli", .working)
        let found = Dictionary(uniqueKeysWithValues: await scanner.scan(limit: 50).map { ($0.id, $0.state) })
        for (name, id, want) in expected { out.check("quit: " + name, found[id] == want, "got \(found[id].map { "\($0)" } ?? "nil")") }
    }

    private static func modes(root: URL, _ out: inout Report) async throws {
        let scanner = SessionScanner(roots: [root])
        func mode(_ t: Transcript) async -> String? {
            _ = await scanner.scan(limit: 50)
            return await scanner.mode(ofSession: t.session)
        }
        // Cut inside its key, inside its value.
        for (what, cut) in [("inside the key", 9), ("inside the value", 22)] {
            let t = Transcript(root: root)
            t.human("first", mode: "default")
            t.tools(totalling: 1_000_000)
            t.modeChange("bypassPermissions")
            let line = t.lastLine
            let key = line.range(of: Data("\"permissionMode\"".utf8))!.lowerBound
            let rest = t.takeTail(line.count - (key + cut))
            try t.flush()
            let mid = await mode(t)
            out.check("mode line half-written, cut \(what): meanwhile", mid == "default", "got \(mid ?? "nil")")
            t.append(rest)
            t.tools(totalling: 600_000)
            try t.flush()
            let got = await mode(t)
            out.check("mode line half-written, cut \(what): once written", got == "bypassPermissions", "got \(got ?? "nil")")
        }
        let t = Transcript(root: root)
        t.human("first", mode: "plan")
        t.tools(totalling: 2_000_000)
        try t.flush()
        let before = await mode(t)
        out.check("mode, rewritten: before", before == "plan", "got \(before ?? "nil")")
        try t.truncate()
        t.human("after the rewrite", mode: "acceptEdits")
        t.tools(totalling: 1_000_000)
        try t.flush()
        let got = await mode(t)
        out.check("mode, rewritten shorter than searched", got == "acceptEdits", "got \(got ?? "nil")")
    }

    /// The deep search through ~60 MB (budget 64 MB), then an append (only the new bytes searched).
    private static func timing(root: URL, _ out: inout Report) async throws {
        let scanner = SessionScanner(roots: [root])
        let t = Transcript(root: root)
        t.human("older")
        t.tools(totalling: 40_000)
        let want = t.human("a whole day of work")
        t.compaction()
        for _ in 0..<12 {
            t.tools(totalling: 5_000_000, each: 120_000)
            t.notification()
            try t.flush()
        }
        t.tools(totalling: 50_000)
        try t.flush()
        var start = Date.now
        var got = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
        let first = Date.now.timeIntervalSince(start) * 1000
        out.check("60 MB transcript, prompt at the top", got == want, "want \(want), got \(got ?? "nil")")
        out.check("  first scan under 3 s", first < 3000, "\(Int(first)) ms for \(t.size >> 20) MB")
        t.notification()
        t.tools(totalling: 300_000)
        try t.flush()
        start = Date.now
        got = await scanner.scan(limit: 50).first { $0.id == t.session }?.taskStart.map(Stamp.string)
        let next = Date.now.timeIntervalSince(start) * 1000
        out.check("60 MB transcript, after an append", got == want, "got \(got ?? "nil")")
        out.check("  next scan under 100 ms", next < 100, "\(Int(next)) ms")
        // A prompt with big images, out of the tail: its whole line is decoded once.
        let images = Transcript(root: root)
        let wantImages = images.human("compare these", imageBytes: 20_000_000)
        images.tools(totalling: 1_000_000)
        try images.flush()
        start = Date.now
        got = await scanner.scan(limit: 50).first { $0.id == images.session }?.taskStart.map(Stamp.string)
        let decoded = Date.now.timeIntervalSince(start) * 1000
        out.check("20 MB image prompt, 1 MB back", got == wantImages, "want \(wantImages), got \(got ?? "nil")")
        out.check("  its scan under 1 s", decoded < 1000, "\(Int(decoded)) ms")
        // One line holding the raw key thousands of times (an MCP result listing a session's events): decoded once.
        let listing = Transcript(root: root)
        let wantListing = listing.human("list every event")
        listing.tools(totalling: 200_000)
        listing.mcpStructured(withStamp: true, events: 4_000)
        listing.tools(totalling: 700_000)
        try listing.flush()
        start = Date.now
        got = await scanner.scan(limit: 50).first { $0.id == listing.session }?.taskStart.map(Stamp.string)
        let listed = Date.now.timeIntervalSince(start) * 1000
        out.check("MCP result with 4000 raw turnOrigin keys on one line", got == wantListing, "want \(wantListing), got \(got ?? "nil")")
        out.check("  its scan under 300 ms", listed < 300, "\(Int(listed)) ms")
    }

    /// The store counts from the task, not the turn; falls back when the transcript has no prompt of yours.
    private static func storeCheck(_ out: inout Report) {
        let store = SessionStore()
        let task = Date.now.addingTimeInterval(-3600), turn = Date.now.addingTimeInterval(-60)
        let session = AgentSession(id: "selftest", url: URL(fileURLWithPath: "/dev/null"), title: "", project: "", lastActivity: .now,
                                   state: .working, snippet: "", turnStart: turn, taskStart: task)
        out.check("store: working since the task, not the turn", store.workingSince(session) == task)
        var idle = session
        idle.state = .waitingReply
        out.check("store: no timer when not working", store.workingSince(idle) == nil)
    }

    /// The store across polls (`SessionStore.trackTasks`): a session working, waiting on its agents, asking you,
    /// stopping and getting back to work, on a made-up clock.
    private static func storeTasks(_ out: inout Report) {
        let t0 = Date.now.addingTimeInterval(-6 * 3600)
        func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }
        func session(_ state: AgentState, task: Date?, turn: Date? = nil, agents: Int = 0, waiting: Bool = false, wrote: Date? = nil) -> AgentSession {
            AgentSession(id: "selftest", url: URL(fileURLWithPath: "/dev/null"), title: "", project: "", lastActivity: wrote ?? t0,
                         state: state, snippet: "", turnStart: turn ?? task, taskStart: task, runningAgents: agents,
                         waitingOnAgents: waiting, ownActivity: wrote)
        }
        /// Polls `steps` (time, session) in turn; checks the timer after each one that has a `want`.
        func run(_ name: String, _ steps: [(time: Double, session: AgentSession, want: Date?)]) {
            let store = SessionStore()
            var failed: [String] = []
            for (index, step) in steps.enumerated() {
                store.trackTasks([step.session], now: at(step.time))
                let got = store.workingSince(step.session)
                if got != step.want {
                    failed.append("step \(index + 1): want \(step.want.map { "\(Int(($0.timeIntervalSince(t0) / 60).rounded()))" } ?? "nil"), got \(got.map { "\(Int(($0.timeIntervalSince(t0) / 60).rounded()))" } ?? "nil") (minutes)")
                }
            }
            out.check("store: " + name, failed.isEmpty, failed.joined(separator: "; "))
        }
        run("a prompt sent while its agents work goes on with the task", [
            (0, session(.working, task: at(0), agents: 2, waiting: true), at(0)),
            (30, session(.working, task: at(29.9), agents: 2), at(0)),
            (40, session(.working, task: at(29.9)), at(0)),
            (41, session(.needsApproval, task: at(29.9)), nil),
            (42, session(.working, task: at(29.9)), at(0)),
            (50, session(.waitingReply, task: at(29.9), wrote: at(50)), nil),
            (70, session(.working, task: at(69.9)), at(69.9)),
        ])
        run("a prompt sent with no agents at work starts a new task", [
            (0, session(.working, task: at(0)), at(0)),
            (1, session(.working, task: at(0.9)), at(0.9)),
        ])
        run("an older prompt seen first (half-written new one) doesn't stick", [
            (0, session(.working, task: at(-90)), at(-90)),
            (0.05, session(.working, task: at(0)), at(0)),
        ])
        run("back at work hours after the task ended (another session's message)", [
            (0, session(.waitingReply, task: at(-60), wrote: at(-30)), nil),
            (180, session(.working, task: at(-60), turn: at(179.9)), at(179.9)),
            (185, session(.working, task: at(-60), turn: at(184)), at(179.9)),
        ])
        run("back at work minutes after its turn ended (a hand-off within the task)", [
            (0, session(.working, task: at(-10)), at(-10)),
            (1, session(.waitingReply, task: at(-10), wrote: at(1)), nil),
            (3, session(.working, task: at(-10), turn: at(2.9)), at(-10)),
        ])
        run("back at work after a pause, no turn of its own in the transcript (/compact)", [
            (0, session(.working, task: at(-10)), at(-10)),
            (1, session(.waitingReply, task: at(-10), wrote: at(1)), nil),
            (30, session(.working, task: at(-10), turn: at(-10)), at(30)),
            (31, session(.working, task: at(-10), turn: at(30.5)), at(30)),
            (40, session(.working, task: at(39.9)), at(39.9)),
        ])
        run("no prompt found (older Claude Code): the fallback goes on across approvals", [
            (0, session(.working, task: nil), at(0)),
            (1, session(.needsApproval, task: nil), nil),
            (2, session(.working, task: nil), at(0)),
        ])
        run("the prompt found later by the deep search", [
            (0, session(.working, task: nil), at(0)),
            (1, session(.working, task: at(-20)), at(-20)),
        ])
    }

    // MARK: Report

    private struct Report {
        var lines: [String] = []
        var count = 0
        var failures = 0
        mutating func check(_ name: String, _ ok: Bool, _ info: String = "") {
            count += 1
            if !ok { failures += 1 }
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(info.isEmpty ? "" : " — \(info)")")
        }
        mutating func info(_ text: String) { lines.append("info \(text)") }
    }

    // MARK: Transcript writer

    private enum Stamp {
        nonisolated(unsafe) static let format: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f
        }()
        static func string(_ date: Date) -> String { format.string(from: date) }
    }

    /// Made-up text: plain build-log lines, JSON-escaped (newlines as \n).
    private enum Filler {
        static let unit: String = (0..<400).map { "Compiling Clawdio Sessions/SessionScanner.swift part \($0) of 400 ok\\n" }.joined()
        static let big: [UInt8] = Array(String(repeating: unit, count: 12).utf8) // ~310 KB
        static func escaped(_ bytes: Int) -> String {
            var n = min(max(bytes, 0), big.count)
            while n > 0, big[n - 1] == UInt8(ascii: "\\") { n -= 1 } // never a lone backslash before the closing quote
            return String(decoding: big[0..<n], as: UTF8.self)
        }
        /// Unescaped text for a prompt (escaped when written).
        static func text(_ bytes: Int) -> String {
            var s = ""
            let line = "2026-10-15 08:00:00.000 clawdio[123] scan pass ok, nothing to report here\n"
            while s.utf8.count < bytes { s += line }
            return String(s.prefix(bytes))
        }
    }

    /// The keys as words, the way they appear in what people and tools write.
    private enum Quote {
        static let promptWithKeys = #"why does {"type":"user","isCompactSummary":true,"timestamp":"2020-01-01T00:00:00.000Z","turnOrigin":"human"} restart the timer? and "turnOrigin":"human" alone?"#
        /// A grep over transcripts: raw JSONL lines as tool output.
        static let escapedKeys: String = {
            let raw = #"{"parentUuid":null,"type":"user","message":{"role":"user","content":"x"},"isVisibleInTranscriptOnly":true,"isCompactSummary":true,"uuid":"u","timestamp":"2021-02-03T04:05:06.789Z","turnPosition":{"promptIndex":1,"turnIndex":1},"turnOrigin":"human"}"# + "\n"
                + #"{"type":"user","uuid":"v","timestamp":"2022-02-03T04:05:06.789Z","permissionMode":"auto","origin":{"kind":"human"},"promptSource":"sdk","turnOrigin":"human","turnPosition":{"promptIndex":2,"turnIndex":5}}"#
            return Transcript.json(raw)
        }()
    }

    private final class Transcript {
        let url: URL
        let session = UUID().uuidString.lowercased()
        private var written = Data()
        private var pending = Data()
        private var clock = Date.now.addingTimeInterval(-6 * 3600)
        private var promptIndex = 0
        private var turnIndex = 0
        private var promptId = UUID().uuidString.lowercased()
        private var parent: String?
        private var toolCount = 0
        /// Absolute offset of the last `"turnOrigin":"human"` written (prompt or compaction).
        private(set) var lastMarkerOffset = 0
        private(set) var lastLine = Data()
        var lastTurn: String?
        var version = "2.1.120"
        var entrypoint = "claude-desktop"

        init(root: URL) {
            let project = root.appending(path: "-Users-test-Dev-app", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
            url = project.appending(path: session + ".jsonl")
        }

        var size: Int { written.count + pending.count }

        static func json(_ s: String) -> String {
            let data = try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            return String(decoding: data, as: UTF8.self)
        }

        private func tick(_ seconds: TimeInterval = 2.317) -> String {
            clock += seconds
            return Stamp.string(clock)
        }
        private func uuid() -> String { UUID().uuidString.lowercased() }
        private var common: String {
            #""userType":"external","entrypoint":"\#(entrypoint)","cwd":"/Users/test/Dev/app","sessionId":"\#(session)","version":"\#(version)","gitBranch":"main""#
        }
        private var position: String { #"{"promptIndex":\#(promptIndex),"turnIndex":\#(turnIndex)}"# }

        private func line(_ text: String) {
            let data = Data(text.utf8)
            if let marker = data.range(of: Data("\"turnOrigin\":\"human\"".utf8), options: .backwards) {
                lastMarkerOffset = size + marker.lowerBound
            }
            lastLine = data + Data([0x0A])
            pending.append(lastLine)
        }

        func append(_ data: Data) { pending.append(data) }

        /// Removes the last `count` bytes not yet flushed and returns them.
        func takeTail(_ count: Int) -> Data {
            let tail = pending.suffix(count)
            pending.removeLast(count)
            return Data(tail)
        }

        func title() {
            line(#"{"type":"ai-title","aiTitle":"Scanner refactor","sessionId":"\#(session)"}"#)
        }

        /// A prompt you typed; its timestamp.
        @discardableResult
        func human(_ text: String, imageBytes: Int = 0, mode: String = "auto") -> String {
            promptIndex += 1
            turnIndex += 1
            promptId = uuid()
            let id = uuid(), stamp = tick(31)
            let content: String
            if imageBytes > 0 {
                let image = String(repeating: "iVBORw0KGgoAAAANSUhEUgAA", count: imageBytes / 24)
                content = #"[{"type":"text","text":\#(Self.json(text))},{"type":"image","source":{"type":"base64","media_type":"image/png","data":"\#(image)"}}]"#
            } else {
                content = Self.json(text)
            }
            line(#"{"parentUuid":\#(parent.map(Self.json) ?? "null"),"isSidechain":false,"promptId":"\#(promptId)","type":"user","message":{"role":"user","content":\#(content)},"uuid":"\#(id)","timestamp":"\#(stamp)","permissionMode":"\#(mode)","origin":{"kind":"human"},"promptSource":"sdk","turnOrigin":"human","turnPosition":\#(position),\#(common)}"#)
            parent = id
            return stamp
        }

        /// A mode change made in the middle of the conversation (shift-tab).
        func modeChange(_ mode: String) {
            line(#"{"type":"permission-mode","permissionMode":"\#(mode)","sessionId":"\#(session)"}"#)
        }

        /// What an older Claude Code wrote for a prompt: no turnOrigin, no turnPosition.
        func legacyPrompt(_ text: String) {
            let id = uuid()
            line(#"{"parentUuid":null,"isSidechain":false,"type":"user","message":{"role":"user","content":\#(Self.json(text))},"uuid":"\#(id)","timestamp":"\#(tick())","permissionMode":"default",\#(common)}"#)
            parent = id
        }

        /// A compaction summary: marked "human" too, with the prompt's turn position.
        @discardableResult
        func compaction() -> String {
            let id = uuid(), stamp = tick(40)
            let summary = "This session is being continued from a previous conversation that ran out of context. Summary:\n" + Filler.text(12_000)
            line(#"{"parentUuid":null,"isSidechain":false,"promptId":"\#(promptId)","type":"user","message":{"role":"user","content":\#(Self.json(summary))},"isVisibleInTranscriptOnly":true,"isCompactSummary":true,"uuid":"\#(id)","timestamp":"\#(stamp)","turnPosition":\#(position),"turnOrigin":"human",\#(common),"slug":"scanner-refactor"}"#)
            parent = id
            return stamp
        }

        /// A background agent or workflow reporting back: a turn of its own.
        @discardableResult
        func notification() -> String {
            turnIndex += 1
            let id = uuid(), stamp = tick(60)
            let text = "<task-notification>\n<task-id>b\(toolCount)</task-id>\n<status>completed</status>\n<summary>Agent finished</summary>\n</task-notification>"
            line(#"{"parentUuid":\#(parent.map(Self.json) ?? "null"),"isSidechain":false,"promptId":"\#(uuid())","type":"user","message":{"role":"user","content":\#(Self.json(text))},"uuid":"\#(id)","timestamp":"\#(stamp)","permissionMode":"auto","origin":{"kind":"task-notification","producer":"session-task"},"promptSource":"system","turnOrigin":"task_notification","turnPosition":\#(position),"queueSkipAttachments":true,\#(common)}"#)
            parent = id
            return stamp
        }

        /// A message from another session.
        @discardableResult
        func peer() -> String {
            turnIndex += 1
            let id = uuid(), stamp = tick(20)
            let body = "Done on my side, over to you."
            line(#"{"parentUuid":\#(parent.map(Self.json) ?? "null"),"isSidechain":false,"promptId":"\#(uuid())","type":"user","message":{"role":"user","content":\#(Self.json("<peer-message>" + body + "</peer-message>"))},"isMeta":true,"uuid":"\#(id)","timestamp":"\#(stamp)","permissionMode":"auto","origin":{"kind":"peer","from":"session-b","senderTaskId":"t1","name":"helper","body":\#(Self.json(body)),"handback":false},"promptSource":"system","turnOrigin":"peer","turnPosition":\#(position),"queueSkipAttachments":true,\#(common)}"#)
            parent = id
            return stamp
        }

        /// Claude's answer, ending its turn.
        func answer(_ text: String = "Done: the scanner now reads less.") {
            let id = uuid()
            line(#"{"parentUuid":\#(parent.map(Self.json) ?? "null"),"isSidechain":false,"message":{"model":"claude-opus-5-5","id":"msg_\#(toolCount)","type":"message","role":"assistant","content":[{"type":"text","text":\#(Self.json(text))}],"stop_reason":"end_turn","stop_sequence":null,"usage":{"input_tokens":3,"output_tokens":90}},"requestId":"req_\#(toolCount)","type":"assistant","uuid":"\#(id)","timestamp":"\#(tick())",\#(common)}"#)
            parent = id
        }

        /// One Bash call and its result, `output` bytes of escaped text (written twice: content and toolUseResult).
        func toolPair(output: String) {
            toolCount += 1
            let call = uuid(), result = uuid(), tool = "toolu_\(toolCount)"
            line(#"{"parentUuid":\#(parent.map(Self.json) ?? "null"),"isSidechain":false,"message":{"model":"claude-opus-5-5","id":"msg_\#(toolCount)","type":"message","role":"assistant","content":[{"type":"tool_use","id":"\#(tool)","name":"Bash","input":{"command":"swift build 2>&1 | tail -400","description":"Build the app"}}],"stop_reason":"tool_use","stop_sequence":null,"usage":{"input_tokens":3,"cache_read_input_tokens":41234,"output_tokens":120}},"requestId":"req_\#(toolCount)","type":"assistant","uuid":"\#(call)","timestamp":"\#(tick())",\#(common)}"#)
            line(#"{"parentUuid":"\#(call)","isSidechain":false,"promptId":"\#(promptId)","type":"user","message":{"role":"user","content":[{"tool_use_id":"\#(tool)","type":"tool_result","content":"\#(output)","is_error":false}]},"uuid":"\#(result)","timestamp":"\#(tick())","toolUseResult":{"stdout":"\#(output)","stderr":"","interrupted":false,"isImage":false},"sourceToolAssistantUUID":"\#(call)",\#(common)}"#)
            parent = result
        }

        /// Tool calls until `totalling` more bytes are written; `quoting` goes into the first result.
        func tools(totalling bytes: Int, each: Int = 40_000, quoting: String? = nil) {
            let target = size + bytes
            var first = true
            while size < target {
                let chunk = min(each, max((target - size) / 2 - 600, 100))
                let body = Filler.escaped(chunk)
                toolPair(output: first && quoting != nil ? String(quoting!.dropFirst().dropLast()) + "\\n" + body : body)
                first = false
            }
        }

        /// An MCP tool whose structured result (a raw object in `mcpMeta`) holds the keys of a transcript entry.
        func mcpStructured(withStamp: Bool, events count: Int = 1) {
            toolCount += 1
            let call = uuid(), result = uuid(), tool = "toolu_\(toolCount)"
            line(#"{"parentUuid":\#(parent.map(Self.json) ?? "null"),"isSidechain":false,"message":{"model":"claude-opus-5-5","id":"msg_\#(toolCount)","type":"message","role":"assistant","content":[{"type":"tool_use","id":"\#(tool)","name":"mcp__sessions__list_events","input":{"limit":1}}],"stop_reason":"tool_use","stop_sequence":null,"usage":{"input_tokens":3,"output_tokens":20}},"requestId":"req_\#(toolCount)","type":"assistant","uuid":"\#(call)","timestamp":"\#(tick())",\#(common)}"#)
            let event = withStamp
                ? #"{"type":"user","uuid":"e1","timestamp":"2025-01-02T03:04:05.678Z","turnOrigin":"human","turnPosition":{"promptIndex":4,"turnIndex":9}}"#
                : #"{"session":"s1","turnOrigin":"human","promptIndex":4}"#
            line(#"{"parentUuid":"\#(call)","isSidechain":false,"promptId":"\#(promptId)","type":"user","message":{"role":"user","content":[{"tool_use_id":"\#(tool)","type":"tool_result","content":[{"type":"text","text":"1 event"}]}]},"uuid":"\#(result)","timestamp":"\#(tick())","toolUseResult":[{"type":"text","text":"1 event"}],"mcpMeta":{"structuredContent":{"events":[\#(Array(repeating: event, count: count).joined(separator: ","))]}},"sourceToolAssistantUUID":"\#(call)",\#(common)}"#)
            parent = result
        }

        /// Tool calls, then one answer padded so the file ends at exactly `target` bytes.
        func pad(toSize target: Int) {
            while target - size > 200_000 { tools(totalling: min(100_000, target - size - 150_000)) }
            let overhead = Data(answerLine("").utf8).count + 1
            let fill = target - size - overhead
            precondition(fill >= 0, "pad: \(fill)")
            line(answerLine(String(repeating: "a", count: fill)))
        }

        private func answerLine(_ text: String) -> String {
            #"{"parentUuid":"00000000-0000-0000-0000-000000000000","isSidechain":false,"message":{"model":"claude-opus-5-5","id":"msg_pad","type":"message","role":"assistant","content":[{"type":"text","text":"\#(text)"}],"stop_reason":"end_turn","stop_sequence":null},"type":"assistant","uuid":"00000000-0000-0000-0000-000000000001","timestamp":"2026-10-15T08:00:00.000Z",\#(common)}"#
        }

        /// Appends what was built since the last flush to the file.
        func flush() throws {
            if !FileManager.default.fileExists(atPath: url.path) {
                try Data().write(to: url)
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: pending)
            written.append(pending)
            pending = Data()
        }

        /// Overwrites bytes already flushed, in place (same size).
        func overwrite(at offset: Int, with bytes: Data) throws {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(offset))
            try handle.write(contentsOf: bytes)
            written.replaceSubrange(offset..<offset + bytes.count, with: bytes)
        }

        /// Forgets what was written: what follows makes up another file, put in place by `replace()`.
        func startOver() {
            written = Data()
            pending = Data()
        }

        /// Replaces the file by another one: written aside, then moved in its place (a new inode).
        func replace() throws {
            try pending.write(to: url, options: .atomic)
            written = pending
            pending = Data()
        }

        /// Empties the file (what follows is written from scratch).
        func truncate() throws {
            try Data().write(to: url)
            written = Data()
            pending = Data()
        }
    }
}
#endif
