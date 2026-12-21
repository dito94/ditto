#if DEBUG
import Foundation

/// `Clawdio --pomodoro-selftest`: tests presets, clamping, formatting, pause/resume, phase transitions,
/// round completions, daily stats, and stop/preset-switch behavior on an isolated store.
@MainActor
enum PomodoroSelftest {
    static func run() -> (lines: [String], passed: Bool) {
        var lines: [String] = []
        var passed = true

        func check(_ name: String, _ ok: Bool, _ got: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(got.isEmpty ? "" : ": \(got)")")
            if !ok { passed = false }
        }

        // 1. Formatting
        check("format 25:00", PomodoroFormat.clock(25 * 60) == "25:00", PomodoroFormat.clock(25 * 60))
        check("format 24:51", PomodoroFormat.clock(24 * 60 + 50.2) == "24:51", PomodoroFormat.clock(24 * 60 + 50.2))
        check("format 00:01", PomodoroFormat.clock(0.4) == "00:01", PomodoroFormat.clock(0.4))
        check("format 00:00", PomodoroFormat.clock(0) == "00:00", PomodoroFormat.clock(0))
        check("summary 1h 40m", PomodoroFormat.focusedSummary(100 * 60) == "1h 40m", PomodoroFormat.focusedSummary(100 * 60))

        // 2. Presets & Clamping
        let store = PomodoroStore(persist: false)
        check("default preset 50/10", store.preset == .deep50 && store.focusMinutes == 50 && store.breakMinutes == 10)
        store.updateCustom(focusMinutes: 999, breakMinutes: 0, totalRounds: 99)
        check("clamping upper/lower", store.customFocusMinutes == 180 && store.customBreakMinutes == 1 && store.totalRounds == 8,
              "\(store.customFocusMinutes)/\(store.customBreakMinutes) x\(store.totalRounds)")
        store.updateCustom(focusMinutes: 0, breakMinutes: 120, totalRounds: 0)
        check("clamping lower/upper", store.customFocusMinutes == 1 && store.customBreakMinutes == 60 && store.totalRounds == 1,
              "\(store.customFocusMinutes)/\(store.customBreakMinutes) x\(store.totalRounds)")

        // 3. Start, tick, pause/resume
        let t0 = Date(timeIntervalSince1970: 1_796_640_000) // deterministic reference timestamp
        store.selectPreset(.standard25, at: t0) // starts immediately when idle
        store.setTotalRounds(4)
        check("started 25/5", store.phase == .focus && store.isRunning && store.currentRound == 1 && store.remainingSeconds(at: t0) == 25 * 60)

        let t1 = t0.addingTimeInterval(9) // 9 seconds elapsed -> 24:51 left
        store.tick(at: t1)
        check("tick 24:51", PomodoroFormat.clock(store.remainingSeconds(at: t1)) == "24:51")

        store.togglePause(at: t1)
        check("paused freezes remaining", store.isPaused && !store.isRunning && store.remainingSeconds(at: t1.addingTimeInterval(600)) == 25 * 60 - 9)

        let t2 = t1.addingTimeInterval(120)
        store.togglePause(at: t2)
        check("resume shifts endsAt", !store.isPaused && store.isRunning && store.phaseEndsAt == t2.addingTimeInterval(25 * 60 - 9))

        // 4. Focus -> Break transition (autoStartNext = true)
        var announced: [(String, String)] = []
        store.announce = { line, detail in announced.append((line, detail)) }
        let focusEnd = t2.addingTimeInterval(25 * 60 - 9)
        store.tick(at: focusEnd)
        check("focus complete -> break", store.phase == .breakTime && store.isRunning && store.completedRounds == 1 && store.todayCompletedRounds == 1 && store.todayFocusedSeconds == 25 * 60)
        check("focus announce fired", announced.last?.0.contains("5 min break") == true, announced.last?.0 ?? "none")

        // 5. Break -> Focus transition (autoStartNext = false)
        store.setAutoStartNext(false)
        let breakEnd = focusEnd.addingTimeInterval(5 * 60)
        store.tick(at: breakEnd)
        check("break complete -> paused focus when autoStartNext=false", store.phase == .focus && store.isPaused && store.currentRound == 2 && store.remainingSeconds(at: breakEnd) == 25 * 60)
        check("break announce fired", announced.last?.0.contains("Round 2 of 4") == true, announced.last?.0 ?? "none")

        // 6. Mid-session preset switch preserves round and updates duration
        store.selectPreset(.deep50, at: breakEnd)
        check("preset switch while paused", store.preset == .deep50 && store.currentRound == 2 && store.completedRounds == 1 && store.remainingSeconds(at: breakEnd) == 50 * 60)

        // 7. Complete remaining rounds through round 4 -> returns to idle & preserves today stats
        store.setAutoStartNext(true)
        store.togglePause(at: breakEnd) // resume round 2 (50m)
        var cursor = breakEnd.addingTimeInterval(50 * 60)
        store.tick(at: cursor) // end round 2 -> break 2
        cursor = cursor.addingTimeInterval(10 * 60)
        store.tick(at: cursor) // end break 2 -> focus 3
        cursor = cursor.addingTimeInterval(50 * 60)
        store.tick(at: cursor) // end round 3 -> break 3
        cursor = cursor.addingTimeInterval(10 * 60)
        store.tick(at: cursor) // end break 3 -> focus 4
        check("at round 4", store.phase == .focus && store.currentRound == 4 && store.completedRounds == 3)
        cursor = cursor.addingTimeInterval(50 * 60)
        store.tick(at: cursor) // end round 4 -> idle
        check("final round -> idle", store.phase == .idle && !store.isActive && store.completedRounds == 0 && store.currentRound == 1)
        check("today stats preserved", store.todayCompletedRounds == 4 && store.todayFocusedSeconds == (25 + 3 * 50) * 60,
              "rounds=\(store.todayCompletedRounds) secs=\(store.todayFocusedSeconds)")
        check("session complete announce", announced.last?.0 == "All 4 rounds done!", announced.last?.0 ?? "none")

        // 8. Stop preserves daily stats
        store.start(at: cursor)
        store.stop()
        check("stop preserves stats", !store.isActive && store.todayCompletedRounds == 4 && store.todayFocusedSeconds == (25 + 3 * 50) * 60)

        // 9. A skipped round: the last one still ends the session, with what was really done.
        let skipping = PomodoroStore(persist: false)
        var said: [(String, String)] = []
        skipping.announce = { line, detail in said.append((line, detail)) }
        skipping.updateCustom(focusMinutes: 30, breakMinutes: 5, totalRounds: 3)
        skipping.start(at: t0)
        skipping.skipPhase(at: t0) // round 1 skipped -> break
        check("skipped focus -> break, not counted", skipping.phase == .breakTime && skipping.completedRounds == 0 && skipping.currentRound == 1)
        check("skipped round marked, break on the next one", skipping.mark(ofRound: 1) == .skipped && skipping.mark(ofRound: 2) == .active
              && skipping.mark(ofRound: 3) == .upcoming)
        cursor = t0.addingTimeInterval(5 * 60)
        skipping.tick(at: cursor) // -> round 2
        cursor = cursor.addingTimeInterval(30 * 60)
        skipping.tick(at: cursor) // round 2 done -> break
        check("marks after a skip and a round", skipping.mark(ofRound: 1) == .skipped && skipping.mark(ofRound: 2) == .done && skipping.mark(ofRound: 3) == .active)
        cursor = cursor.addingTimeInterval(5 * 60)
        skipping.tick(at: cursor) // -> round 3
        check("last round says Done", skipping.nextTransitionLabel(at: cursor).hasPrefix("Done at"), skipping.nextTransitionLabel(at: cursor))
        cursor = cursor.addingTimeInterval(30 * 60)
        skipping.tick(at: cursor)
        check("last round ends the session after a skip", skipping.phase == .idle)
        check("summary counts the rounds done", said.last?.0 == "Session done — 2 of 3 rounds", said.last?.0 ?? "none")
        check("summary counts the time focused", said.last?.1.contains("1h focused") == true, said.last?.1 ?? "none")

        // 10. Fewer rounds chosen during a break: the round just done was the last, it isn't run again.
        skipping.start(at: t0)
        cursor = t0.addingTimeInterval(30 * 60)
        skipping.tick(at: cursor) // round 1 done -> break
        skipping.setTotalRounds(1)
        check("break after the last round says Done", skipping.nextTransitionLabel(at: cursor).hasPrefix("Done at"))
        cursor = cursor.addingTimeInterval(5 * 60)
        skipping.tick(at: cursor)
        check("rounds lowered in a break: session over", skipping.phase == .idle, "\(skipping.phase)")

        // 11. Preset switched between rounds: the session's total adds up each round's own length.
        skipping.updateCustom(focusMinutes: 30, breakMinutes: 5, totalRounds: 2)
        skipping.start(at: t0)
        cursor = t0.addingTimeInterval(30 * 60)
        skipping.tick(at: cursor) // 30 min done -> break
        skipping.selectPreset(.standard25, at: cursor)
        cursor = cursor.addingTimeInterval(5 * 60)
        skipping.tick(at: cursor) // -> round 2 (25 min)
        cursor = cursor.addingTimeInterval(25 * 60)
        skipping.tick(at: cursor)
        check("total over two presets", said.last?.0 == "All 2 rounds done!" && said.last?.1.contains("55m focused") == true, said.last?.1 ?? "none")

        return (lines, passed)
    }
}
#endif
