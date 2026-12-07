import Foundation

/// How a turn ended: cleanly, or "done, but…". Read once from the end of the transcript when the turn has ended
/// (`TurnJudge`, called by `SessionScanner.summarize`), never while it works.
enum TurnVerdict: Equatable {
    case clean
    /// Its last test run or build failed, or it ended right after a failing command: "Tests failed · swift test".
    case failed(String)
    /// An action was refused near the end (auto mode, a permission rule, a hook) and nothing got it done since:
    /// "Auto mode blocked · git push".
    case blocked(String)
    /// Cut short: by you (no detail, you know), by an API error or the output limit: "API error · overloaded".
    case interrupted(String)

    /// What went wrong, in a few words; nil for a clean finish or one you stopped yourself (no "done, but…" then).
    var trouble: String? {
        switch self {
        case .clean: nil
        case .failed(let what), .blocked(let what), .interrupted(let what): what.isEmpty ? nil : what
        }
    }

    /// Short name for logs and `--scan-sessions` (no command, no title).
    var name: String {
        switch self {
        case .clean: "clean"
        case .failed: "failed"
        case .blocked: "blocked"
        case .interrupted(let what): what.isEmpty ? "interrupted" : "cut short"
        }
    }
}

/// Judges a finished turn from the tail of its transcript, newest entries first, back to the prompt that started it:
/// how the very last entry reads, refusals near the end, the newest test run or build, the last command. Decodes only
/// the few fields it needs, and runs once per turn end (the scanner only summarizes a transcript when it changed).
enum TurnJudge {
    /// A refusal counts when it is among the turn's last few tool results (otherwise Claude found another way), and
    /// so does a failing command that isn't a test run or a build.
    private static let reach = 4
    /// The newest bytes of the turn that are decoded, at most: its end is what matters.
    private static let budget = 2 << 20

    static func verdict(ofTail data: Data) -> TurnVerdict {
        let decoder = JSONDecoder()
        var results: [Result] = [] // newest first
        var calls: [String: Call] = [:]
        var newest = true
        var budget = Self.budget
        for line in data.split(separator: 0x0A).reversed() {
            budget -= line.count
            guard budget > 0 else { break }
            guard let entry = try? decoder.decode(Entry.self, from: Data(line)),
                  entry.type == "user" || entry.type == "assistant", entry.isSidechain != true, entry.isMeta != true,
                  let message = entry.message else { continue }
            if newest {
                newest = false
                // The very last entry: the API gave up, the answer hit the output limit, or you stopped it.
                if entry.isApiErrorMessage == true {
                    return .interrupted(["API error", entry.error?.replacingOccurrences(of: "_", with: " ")].compactMap { $0 }.joined(separator: " · "))
                }
                if message.stopReason == "max_tokens" { return .interrupted("Hit the output limit") }
                if entry.type == "user", message.text.hasPrefix("[Request interrupted") { return .interrupted("") }
            }
            if entry.type == "assistant" {
                for block in message.blocks where block.type == "tool_use" {
                    if let id = block.id { calls[id] = Call(name: block.name ?? "", command: block.command) }
                }
                continue
            }
            let answers = message.blocks.filter { $0.type == "tool_result" }
            if answers.isEmpty { break } // a prompt (or a <task-notification>): the turn started here
            for block in answers.reversed() {
                results.append(Result(id: block.toolUseID ?? "", isError: block.isError == true, output: block.output ?? "",
                                      refusal: refusal(entry, block)))
            }
        }
        return judge(results, calls)
    }

    private static func judge(_ results: [Result], _ calls: [String: Call]) -> TurnVerdict {
        var worked: Set<String> = [] // tools that worked later in the turn
        var checked = false          // a newer test run or build was found
        var lastCommand = true
        for (index, result) in results.enumerated() {
            let call = calls[result.id]
            let name = call?.name ?? ""
            if let refusal = result.refusal {
                if index < reach, !worked.contains(name) { return .blocked("\(refusal) · \(label(name, command: call?.command))") }
                continue
            }
            // Once the newest check is found and the last command judged, older commands only count as "worked".
            if name == "Bash", result.ran, !checked || lastCommand, let command = call?.command {
                let parts = commands(command)
                var passed: Int? // where a check that passed sits in the line: the failure came after it
                if let check = Self.check(parts) {
                    // The newest test run or build decides: an older failure was fixed since, or is beside the point.
                    if !checked {
                        if passes(check, parts, result.output) {
                            passed = check.index
                        } else if fails(check, parts, result) {
                            return .failed("\(check.kind) failed · \(check.what)")
                        }
                    }
                    checked = true
                }
                // Anything else, or a check whose status wasn't its own: only when the turn ended right after it failed,
                // named after the command that made the line fail.
                if lastCommand, result.isError, index < reach, let culprit = culprit(parts, after: passed, output: result.output) {
                    return .failed("Command failed · \(culprit)")
                }
                lastCommand = false
            }
            if !result.isError { worked.insert(name) }
        }
        return .clean
    }

    /// Who refused a tool call, from what Claude Code writes on its result's entry: `toolDenialKind`
    /// ("automode-blocked", "permission-rule") and `permissionDecision` ({"decision": "reject", "reasonType": "hook"…}).
    private static func refusal(_ entry: Entry, _ block: Entry.Block) -> String? {
        guard block.isError == true else { return nil }
        if entry.toolDenialKind == "automode-blocked" { return "Auto mode blocked" }
        if entry.permissionDecision?.reasonType == "hook" { return "A hook blocked" }
        if entry.toolDenialKind != nil || entry.permissionDecision?.decision == "reject" { return "Not allowed" }
        // No marker (older Claude Code): only its message says so.
        if block.output?.hasPrefix("Permission for this action was denied") == true { return "Not allowed" }
        return nil
    }

    // MARK: Commands

    /// Test runners, by how a command starts (after `cd …&&`, `FOO=1`, `time`…).
    private static let testRun = #"^((swift|cargo|go|mix|bun|deno) test|xcodebuild .*\btest\b|(npm|pnpm|yarn)( run)? test(:\S+)?|pytest|python3? -m (pytest|unittest)|jest|vitest|rspec|phpunit|make (test|check)|\S*gradlew? \S*test)\b"#
    private static let build = #"^(swift build|xcodebuild|(npm|pnpm|yarn|bun)( run)? build(:\S+)?|cargo (build|check|clippy)|go (build|vet)|tsc|make|\S*gradlew? \S*(build|assemble)|mvn \w+|cmake --build|ninja)\b"#
    /// What test runners and compilers print when something failed, for a run whose exit status was hidden (piped
    /// into `tail`): "error:", "** BUILD FAILED **", "3 failed", "with 1 failure", "--- FAIL", "npm ERR!"…
    private static let failureLine = #"(?im)(\berror(\[E\d+\])?:|\berror TS\d+|\b(build|test)s? failed\b|^\s*FAIL\b|--- FAIL\b|npm ERR!|\b[1-9]\d* (failed|failing|failures?|errors?)\b)"#
    /// What a build prints once when it worked: SwiftPM's "Build complete!" (also before `swift test` runs),
    /// xcodebuild's "** BUILD SUCCEEDED **", cargo's "Finished".
    private static let buildPassed = #"(?m)Build complete!|\*\* BUILD SUCCEEDED \*\*|^\s*Finished\b"#
    /// A test run's summary when all passed, and when some failed. One run can print both: XCTest's empty
    /// "Test Suite 'All tests' passed" beside Swift Testing's failures, a suite "with 0 failures" before the total.
    private static let testsPassed = #"(?im)Test Suite 'All tests' passed|\bTest run with \d+ tests?\b.*\bpassed\b|\bwith 0 failures\b|test result: ok\b|\b\d+ (passed|passing)\b"#
    private static let testsFailed = #"(?im)Test Suite '[^']*' failed|\bTest run with \d+ tests?\b.*\bfailed\b|\bwith [1-9]\d* failures?\b|test result: FAILED|^\s*FAIL\b|--- FAIL\b|\b[1-9]\d* (failed|failing)\b"#
    /// Commands after a check that only pass its output on (or end the line quietly): its failure lines still show.
    private static let filters: Set<String> = ["tail", "head", "grep", "egrep", "fgrep", "rg", "sed", "awk", "tee", "cat", "sort",
                                               "uniq", "cut", "tr", "xcpretty", "xcbeautify", "true", ":", "echo", "printf"]
    /// Commands that practically never fail: never the one blamed for a failing line when another could be.
    private static let quiet: Set<String> = ["cd", "pushd", "popd", "export", "source", ".", "set", "echo", "printf", "true", ":",
                                             "tail", "head", "cat", "tee", "sort", "uniq", "cut", "tr", "wc", "xcpretty", "xcbeautify"]
    /// Commands whose exit 1 just means "no": nothing found, a difference, a false test. Exit 2+ is still an error.
    private static let answers: Set<String> = ["grep", "egrep", "fgrep", "rg", "ag", "diff", "cmp", "test", "[", "[[", "pgrep",
                                               "pkill", "which", "command -v", "git diff", "git grep"]

    /// One command of a shell line and the operator after it: "&&", "||", "|", ";", "&", or "" at the end.
    private struct Part {
        let text: String
        let then: String
        var word: String { String(text.prefix { !$0.isWhitespace }) }
    }

    /// The newest test run or build in the line, `index` its place: ("Tests", "swift test"), ("Build", "npm run build").
    /// `swift build && swift test` is judged by its tests.
    private struct Check {
        let kind: String
        let what: String
        let index: Int
    }

    private static func check(_ parts: [Part]) -> Check? {
        for (index, part) in parts.enumerated().reversed() {
            for (kind, pattern) in [("Tests", testRun), ("Build", build)] {
                guard let range = part.text.range(of: pattern, options: .regularExpression) else { continue }
                let what = String(part.text[range])
                // "xcodebuild -scheme App -destination … test" → "xcodebuild test".
                let words = what.split(separator: " ")
                return Check(kind: kind, what: what.count > 20 && words.count > 2 ? "\(words[0]) \(words[words.count - 1])" : what, index: index)
            }
        }
        return nil
    }

    /// It says it passed: tests that all passed, or a success line for each build in the line (`swift build && swift
    /// build -c release` needs two). Then a failing exit status or an "error:" in the output is another command's.
    private static func passes(_ check: Check, _ parts: [Part], _ output: String) -> Bool {
        if check.kind == "Tests" { return matches(testsPassed, output) && !matches(testsFailed, output) }
        let builds = parts.filter { $0.text.hasPrefix("swift test") || matches(build, $0.text) }.count
        var found = 0
        var rest = output[...]
        while found < builds, let hit = rest.range(of: buildPassed, options: .regularExpression) {
            found += 1
            rest = rest[hit.upperBound...]
        }
        return found >= builds
    }

    /// It failed, by what the line lets you see of it: its exit status, when nothing but `&&` follows it (a later
    /// command only runs once it passed); its failure lines, when only filters follow (`| tail`, `|| true`, `; echo`).
    /// Anything else after it (`; ls x`, `&& ./app`) leaves it unjudged: the status and the "error:"s may be theirs.
    private static func fails(_ check: Check, _ parts: [Part], _ result: Result) -> Bool {
        let after = parts[(check.index + 1)...]
        if parts[check.index...].dropLast().allSatisfy({ $0.then == "&&" }) { return result.isError }
        return after.allSatisfy { filters.contains($0.word) } && matches(failureLine, result.output)
    }

    /// The command that made a failing line fail, in a word or two; nil when its exit 1 only means "no" (grep found
    /// nothing, diff saw a difference). The line's status is its last list's (after the last `;`, `||` or `&`), each
    /// pipeline's that of its last command; in `a && b` the first one that can fail surely ran, so it is named — past
    /// a check that passed (`after`).
    private static func culprit(_ parts: [Part], after check: Int?, output: String) -> String? {
        // A loop or `if` ending the line: its status is its body's last command's.
        var parts = parts
        while parts.count > 1, ["done", "fi", "esac", "}", ")"].contains(parts[parts.count - 1].word) { parts.removeLast() }
        guard !parts.isEmpty else { return nil }
        var start = (parts.lastIndex { [";", "||", "&"].contains($0.then) } ?? -1) + 1
        if var end = check {
            while end < parts.count - 1, parts[end].then == "|" { end += 1 } // the check's own pipeline
            start = max(start, end + 1)
        }
        let ends = parts.indices.filter { $0 >= start && parts[$0].then != "|" }.map { parts[$0] }
        let part = ends.first { !quiet.contains($0.word) } ?? parts[parts.count - 1]
        let words = part.text.split(separator: " ").map { $0.split(separator: "/").last.map(String.init) ?? String($0) }
        let main = words.first == "git" || words.first == "command" ? words.prefix(2).joined(separator: " ") : words.first ?? ""
        if answers.contains(main), output.range(of: #"^Exit code 1\b"#, options: .regularExpression) != nil { return nil }
        return brief(part.text)
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// The commands of a shell line, each with the operator after it, without their environment assignments and
    /// wrappers: `cd x && FOO=1 swift build 2>&1 | tail -5` → "cd x" &&, "swift build" |, "tail -5". Quotes are
    /// respected (`grep -E 'a|b'` is one command); a here-document's body is skipped.
    private static func commands(_ line: String) -> [Part] {
        // The "&" of a redirection (`2>&1`, `&>`) doesn't separate commands.
        let plain = withoutHereDocuments(line).replacingOccurrences(of: #"\d*>&\d*|&>"#, with: " ", options: .regularExpression)
        let wrappers: Set<String> = ["sudo", "time", "env", "exec", "command", "npx", "bunx", "nohup", "!",
                                     "if", "then", "else", "elif", "do", "while", "until"]
        var parts: [Part] = []
        var current = ""
        func end(_ op: String) {
            var words = current.split(whereSeparator: \.isWhitespace).filter { $0 != "\\" }
            while let first = words.first {
                // A group or subshell: `(cd x && make)`, `{ swift build; }`.
                if first.hasPrefix("(") || first.hasPrefix("{") {
                    let rest = first.drop { $0 == "(" || $0 == "{" }
                    if rest.isEmpty { words.removeFirst() } else { words[0] = rest }
                    continue
                }
                // `command -v x` asks a question; `command x` just runs x.
                guard first.contains("=") || wrappers.contains(String(first)),
                      first != "command" || words.dropFirst().first?.hasPrefix("-") != true else { break }
                words.removeFirst()
            }
            if !words.isEmpty { parts.append(Part(text: words.joined(separator: " "), then: op)) }
            current = ""
        }
        var quote: Character?
        var chars = plain.makeIterator()
        var pending: Character?
        while let c = pending ?? chars.next() {
            pending = nil
            if let open = quote {
                current.append(c)
                if c == open { quote = nil } else if c == "\\", open == "\"", let next = chars.next() { current.append(next) }
                continue
            }
            switch c {
            case "'", "\"":
                quote = c
                current.append(c)
            case "\\":
                current.append(c)
                if let next = chars.next() { current.append(next == "\n" ? " " : next) }
            case ";", "\n":
                end(";")
            case "&", "|":
                let next = chars.next()
                if next == c {
                    end(String([c, c]))
                } else if c == "|", next == "&" {
                    end("|") // `|&`: a pipe of both outputs
                } else {
                    end(String(c))
                    pending = next
                }
            default:
                current.append(c)
            }
        }
        end("")
        return parts
    }

    /// The line without its here-documents' bodies (`python3 - <<'PY'` … `PY`): code or text, not commands. A `<<`
    /// whose end marker never comes is left alone.
    private static func withoutHereDocuments(_ line: String) -> String {
        guard line.contains("<<") else { return line }
        let lines = line.split(separator: "\n", omittingEmptySubsequences: false)
        var kept: [Substring] = []
        var index = 0
        while index < lines.count {
            let text = lines[index]
            kept.append(text)
            index += 1
            guard let opener = text.range(of: #"(?<!<)<<-?\s*['"]?[A-Za-z_][A-Za-z0-9_]*"#, options: .regularExpression) else { continue }
            let marker = text[opener].drop { "<-'\" \t".contains($0) }
            if let close = lines[index...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == marker }) {
                index = close + 1
            }
        }
        return kept.joined(separator: "\n")
    }

    /// A command in a word or two: `cd x && git push origin main` → "git push", `.build/debug/Clawdio --x` → "Clawdio --x".
    private static func short(_ command: String) -> String {
        let parts = commands(command)
        return brief((parts.first { !quiet.contains($0.word) } ?? parts.first)?.text ?? command)
    }

    /// One command in its first two words, without their paths or quotes.
    private static func brief(_ command: String) -> String {
        let words = command.split(separator: " ").prefix(2).map { word in
            let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            return bare.split(separator: "/").last.map(String.init) ?? bare
        }
        let two = words.joined(separator: " ")
        return two.count <= 22 ? two : String(words.first?.prefix(22) ?? "")
    }

    /// What was refused: the command for Bash, the tool's own name for an MCP tool ("mcp__ccd__change_directory" →
    /// "change_directory"), else the tool.
    private static func label(_ tool: String, command: String?) -> String {
        if tool == "Bash", let command { return short(command) }
        if tool.hasPrefix("mcp__") { return tool.components(separatedBy: "__").last ?? tool }
        return tool.isEmpty ? "an action" : tool
    }

    // MARK: Decoding

    private struct Call {
        let name: String
        let command: String?
    }

    private struct Result {
        let id: String
        let isError: Bool
        let output: String
        /// Who refused it ("Auto mode blocked"…), when it was refused.
        let refusal: String?

        /// It ran: not refused, not rejected by you, not turned down for bad input.
        var ran: Bool {
            refusal == nil && !(isError && (output.hasPrefix("<tool_use_error>") || output.hasPrefix("The user doesn't want to proceed")))
        }
    }

    /// Only what judging needs from a transcript line. Each field is read on its own: one of another type (`error` is
    /// an object on system entries) leaves it nil instead of losing the line.
    private struct Entry: Decodable {
        let type: String?
        let isSidechain: Bool?
        let isMeta: Bool?
        /// An answer Claude Code wrote itself because the API failed (`"model": "<synthetic>"`), with `error` its kind
        /// ("server_error", "rate_limit"…).
        let isApiErrorMessage: Bool?
        let error: String?
        let toolDenialKind: String?
        let permissionDecision: Decision?
        let message: Message?

        enum CodingKeys: String, CodingKey {
            case type, isSidechain, isMeta, isApiErrorMessage, error, toolDenialKind, permissionDecision, message
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            isSidechain = try? c.decodeIfPresent(Bool.self, forKey: .isSidechain)
            isMeta = try? c.decodeIfPresent(Bool.self, forKey: .isMeta)
            isApiErrorMessage = try? c.decodeIfPresent(Bool.self, forKey: .isApiErrorMessage)
            error = try? c.decodeIfPresent(String.self, forKey: .error)
            toolDenialKind = try? c.decodeIfPresent(String.self, forKey: .toolDenialKind)
            permissionDecision = try? c.decodeIfPresent(Decision.self, forKey: .permissionDecision)
            message = try? c.decodeIfPresent(Message.self, forKey: .message)
        }

        struct Decision: Decodable {
            let decision: String?
            let reasonType: String?
        }

        struct Message: Decodable {
            let stopReason: String?
            let plainText: String?
            let blocks: [Block]

            enum CodingKeys: String, CodingKey {
                case content
                case stopReason = "stop_reason"
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                stopReason = try? c.decodeIfPresent(String.self, forKey: .stopReason)
                if let text = try? c.decode(String.self, forKey: .content) {
                    plainText = text
                    blocks = []
                } else {
                    plainText = nil
                    blocks = (try? c.decode([Block].self, forKey: .content)) ?? []
                }
            }

            var text: String { plainText ?? blocks.first { $0.type == "text" }?.text ?? "" }
        }

        struct Block: Decodable {
            let type: String?
            let id: String?
            let name: String?
            let text: String?
            let toolUseID: String?
            let isError: Bool?
            /// A Bash call's command.
            let command: String?
            /// A tool result's text (a string, or a list of text parts).
            let output: String?

            enum CodingKeys: String, CodingKey {
                case type, id, name, text, input, content
                case toolUseID = "tool_use_id"
                case isError = "is_error"
            }

            private struct Input: Decodable { let command: String? }
            private struct Part: Decodable { let type: String?; let text: String? }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = try? c.decodeIfPresent(String.self, forKey: .type)
                id = try? c.decodeIfPresent(String.self, forKey: .id)
                name = try? c.decodeIfPresent(String.self, forKey: .name)
                text = try? c.decodeIfPresent(String.self, forKey: .text)
                toolUseID = try? c.decodeIfPresent(String.self, forKey: .toolUseID)
                isError = try? c.decodeIfPresent(Bool.self, forKey: .isError)
                command = (try? c.decodeIfPresent(Input.self, forKey: .input))?.command
                if let string = try? c.decode(String.self, forKey: .content) {
                    output = string
                } else {
                    output = (try? c.decode([Part].self, forKey: .content))?.compactMap { $0.type == "text" ? $0.text : nil }.joined(separator: "\n")
                }
            }
        }
    }
}

#if DEBUG
extension TurnJudge {
    /// `Clawdio --verdict-selftest`: made-up turns (a prompt, shell commands with their results, the answer) judged as
    /// the scanner would. One line per case: the verdict, and whether that's what's expected.
    static func selfTest() -> [String] {
        typealias Run = (command: String, output: String, error: Bool)
        func turn(_ runs: [Run], result extra: [String: Any] = [:], stop: String = "end_turn") -> Data {
            var entries: [[String: Any]] = [["type": "user", "message": ["role": "user", "content": "go"]]]
            for (i, run) in runs.enumerated() {
                let tool: [String: Any] = ["type": "tool_use", "id": "t\(i)", "name": "Bash", "input": ["command": run.command]]
                let answer: [String: Any] = ["type": "tool_result", "tool_use_id": "t\(i)", "content": run.output, "is_error": run.error]
                entries.append(["type": "assistant", "message": ["role": "assistant", "content": [tool], "stop_reason": "tool_use"]])
                entries.append(["type": "user", "message": ["role": "user", "content": [answer]]].merging(extra) { a, _ in a })
            }
            entries.append(["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": "Done."]], "stop_reason": stop]])
            let lines = entries.compactMap { try? JSONSerialization.data(withJSONObject: $0) }
            return Data(lines.joined(separator: Data([0x0A])))
        }
        func check(_ name: String, _ data: Data, _ expected: TurnVerdict) -> String {
            let got = verdict(ofTail: data)
            return "\(got == expected ? "ok  " : "FAIL") \(name): \(got)" + (got == expected ? "" : " — expected \(expected)")
        }
        func one(_ name: String, _ command: String, _ output: String, error: Bool, _ expected: TurnVerdict) -> String {
            check(name, turn([(command, output, error)]), expected)
        }
        return [
            // The newest check in the line decides, by its own status or its own success line.
            one("build && tests, tests fail", "swift build && swift test", "Exit code 1\nBuild complete!\nExecuted 5 tests, with 2 failures", error: true, .failed("Tests failed · swift test")),
            one("npm build && test", "npm run build && npm test", "Exit code 1\n> build ok\n  3 failing", error: true, .failed("Tests failed · npm test")),
            one("make && make test", "make && make test", "Exit code 2\nmake: *** [test] Error 1\n1 failed", error: true, .failed("Tests failed · make test")),
            one("build ok, then the app fails", "swift build && .build/debug/app --selftest", "Exit code 1\nBuild complete!\nFAIL one", error: true, .failed("Command failed · app --selftest")),
            one("build ok, the app logs errors", "swift build && .build/debug/app --scan", "Build complete!\nerror: could not open thing (handled)", error: false, .clean),
            one("build | grep, no warnings", "cd x && swift build 2>&1 | grep -E 'warning: '", "Exit code 1", error: true, .clean),
            one("build | tail; ls fails", "swift build 2>&1 | tail -2; ls missing", "Exit code 1\nBuild complete!\nls: missing: No such file or directory", error: true, .failed("Command failed · ls missing")),
            one("build | tail, ok", "cd x && swift build 2>&1 | tail -3", "Compiling\nBuild complete!", error: false, .clean),
            one("build | tail, failed", "swift build 2>&1 | tail -3", "a.swift:3:1: error: expected '}'\nerror: fatalError", error: false, .failed("Build failed · swift build")),
            one("debug ok, release failed", "swift build && swift build -c release", "Exit code 1\nBuild complete!\na.swift:3:1: error: x", error: true, .failed("Build failed · swift build")),
            one("tests | grep error word", "swift test 2>&1 | grep -E 'error|passed'", "Test Suite 'All tests' passed\nTest handles error: input gracefully passed", error: false, .clean),
            one("tests | tail, 0 failures", "swift test 2>&1 | tail -20", "Executed 5 tests, with 0 failures (0 unexpected)", error: false, .clean),
            one("tests; echo, failures", "swift test; echo done", "Executed 5 tests, with 2 failures\ndone", error: false, .failed("Tests failed · swift test")),
            one("tests log error:, exit 0", "swift test 2>&1", "Test log: error: expected failure path\nExecuted 4 tests, with 0 failures", error: false, .clean),
            one("XCTest passed, Swift Testing failed", "swift test", "Exit code 1\nTest Suite 'All tests' passed\nExecuted 0 tests, with 0 failures\n✘ Test run with 3 tests failed after 0.01 seconds with 1 issue.", error: true, .failed("Tests failed · swift test")),
            // Any other last command; exit 1 of a question is an answer.
            one("push rejected", "git push", "Exit code 1\nrejected", error: true, .failed("Command failed · git push")),
            one("grep, no match", "grep -rn foo Sources", "Exit code 1", error: true, .clean),
            one("grep, no such folder", "grep -rn foo Sources", "Exit code 2\ngrep: Sources: No such file or directory", error: true, .failed("Command failed · grep -rn")),
            one("diff, a difference", "diff a b && echo same", "Exit code 1\n< x", error: true, .clean),
            one("loop ending in grep", "for f in a b; do grep -q x $f; done", "Exit code 1", error: true, .clean),
            one("here-document", "cat > t.py <<'EOF'\nswift build\nEOF\npython3 t.py", "Exit code 1\nTraceback", error: true, .failed("Command failed · python3 t.py")),
            // Older results: the newest check decides; refusals near the end; how the very last entry reads.
            check("failed build fixed since", turn([("swift build", "Exit code 1\nerror: x", true), ("swift build", "Build complete!", false)]), .clean),
            check("refused by a rule", turn([("curl example.invalid", "Permission for this action was denied", true)],
                                            result: ["permissionDecision": ["decision": "reject", "reasonType": "rule"]]), .blocked("Not allowed · curl example.invalid")),
            check("output limit", turn([("ls", "a", false)], stop: "max_tokens"), .interrupted("Hit the output limit")),
        ]
    }
}
#endif
