import AppKit
import Foundation
import Observation

@MainActor @Observable
final class PomodoroStore {
    static let shared = PomodoroStore()

    private enum Keys {
        static let preset = "clawdio.pomodoro.preset"
        static let customFocus = "clawdio.pomodoro.customFocusMinutes"
        static let customBreak = "clawdio.pomodoro.customBreakMinutes"
        static let totalRounds = "clawdio.pomodoro.totalRounds"
        static let autoStartNext = "clawdio.pomodoro.autoStartNext"
        static let soundEnabled = "clawdio.pomodoro.soundEnabled"
        static let todayDate = "clawdio.pomodoro.todayDate"
        static let todayRounds = "clawdio.pomodoro.todayCompletedRounds"
        static let todaySeconds = "clawdio.pomodoro.todayFocusedSeconds"
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX") // a stored key: never in the Mac's own calendar or digits
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private(set) var preset: PomodoroPreset
    private(set) var customFocusMinutes: Int
    private(set) var customBreakMinutes: Int
    private(set) var totalRounds: Int
    private(set) var autoStartNext: Bool
    private(set) var soundEnabled: Bool

    private(set) var todayCompletedRounds: Int = 0
    private(set) var todayFocusedSeconds: Int = 0
    @ObservationIgnored private var todayKey: String = ""

    private(set) var phase: PomodoroPhase = .idle
    private(set) var isPaused = false
    private(set) var currentRound = 1
    private(set) var completedRounds = 0
    /// Rounds passed over with Skip: behind you, but not done.
    private(set) var skippedRounds: Set<Int> = []
    /// Focus time finished in this session, whatever each round's length was.
    @ObservationIgnored private var sessionFocusedSeconds = 0
    private(set) var phaseDuration: TimeInterval = 50 * 60
    private(set) var phaseEndsAt: Date?
    private(set) var pausedRemaining: TimeInterval = 0
    private(set) var now: Date = .now

    @ObservationIgnored var announce: ((_ line: String, _ detail: String) -> Void)?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let persist: Bool

    init(defaults: UserDefaults = .standard, persist: Bool = true) {
        self.defaults = defaults
        self.persist = persist

        if persist {
            let rawPreset = defaults.string(forKey: Keys.preset) ?? PomodoroPreset.deep50.rawValue
            self.preset = PomodoroPreset(rawValue: rawPreset) ?? .deep50
            let savedFocus = defaults.object(forKey: Keys.customFocus) as? Int ?? 45
            let savedBreak = defaults.object(forKey: Keys.customBreak) as? Int ?? 10
            let savedRounds = defaults.object(forKey: Keys.totalRounds) as? Int ?? 4
            self.customFocusMinutes = Self.clamp(savedFocus, min: 1, max: 180)
            self.customBreakMinutes = Self.clamp(savedBreak, min: 1, max: 60)
            self.totalRounds = Self.clamp(savedRounds, min: 1, max: 8)
            self.autoStartNext = defaults.object(forKey: Keys.autoStartNext) as? Bool ?? true
            self.soundEnabled = defaults.object(forKey: Keys.soundEnabled) as? Bool ?? true

            let today = Self.dayFormatter.string(from: .now)
            let savedDay = defaults.string(forKey: Keys.todayDate)
            self.todayKey = today
            if savedDay == today {
                self.todayCompletedRounds = defaults.integer(forKey: Keys.todayRounds)
                self.todayFocusedSeconds = defaults.integer(forKey: Keys.todaySeconds)
            } else {
                defaults.set(today, forKey: Keys.todayDate)
                defaults.set(0, forKey: Keys.todayRounds)
                defaults.set(0, forKey: Keys.todaySeconds)
            }
        } else {
            self.preset = .deep50
            self.customFocusMinutes = 45
            self.customBreakMinutes = 10
            self.totalRounds = 4
            self.autoStartNext = true
            self.soundEnabled = true
            self.todayKey = Self.dayFormatter.string(from: .now)
        }

        self.phaseDuration = TimeInterval(focusMinutes * 60)

        if persist {
            // Nothing ticks while the timer is idle: without this, yesterday's rounds stay up as "Today".
            NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rollDayIfNeeded(at: .now) }
            }
        }
    }

    // MARK: Computed

    var isActive: Bool { phase != .idle }
    var isRunning: Bool { phase != .idle && !isPaused }

    var focusMinutes: Int {
        preset.focusMinutes ?? customFocusMinutes
    }

    var breakMinutes: Int {
        preset.breakMinutes ?? customBreakMinutes
    }

    func remainingSeconds(at date: Date? = nil) -> TimeInterval {
        let reference = date ?? now
        switch phase {
        case .idle:
            return TimeInterval(focusMinutes * 60)
        case .focus, .breakTime:
            if isPaused {
                return max(0, pausedRemaining)
            }
            guard let endsAt = phaseEndsAt else { return 0 }
            return max(0, endsAt.timeIntervalSince(reference))
        }
    }

    func phaseProgress(at date: Date? = nil) -> Double {
        guard phase != .idle else { return 0 }
        let total = max(phaseDuration, 1)
        let rem = remainingSeconds(at: date)
        return min(max(1 - rem / total, 0), 1)
    }

    var headerLabel: String {
        switch phase {
        case .idle:
            "Pomodoro · \(focusMinutes)/\(breakMinutes)"
        case .focus:
            "Focus · Round \(currentRound) of \(totalRounds)"
        case .breakTime:
            "Break · Round \(currentRound) of \(totalRounds)"
        }
    }

    var progressCaption: String {
        "\(completedRounds) of \(totalRounds) done"
    }

    enum RoundMark { case done, skipped, active, upcoming }

    /// Where `round` (from 1) stands, for the segments and the notch's dots. A break shows on the round it leads to.
    func mark(ofRound round: Int) -> RoundMark {
        let active: Int
        switch phase {
        case .idle: return .upcoming
        case .focus: active = currentRound
        case .breakTime: active = currentRound + 1
        }
        if round == active { return .active }
        if round > active { return .upcoming }
        return skippedRounds.contains(round) ? .skipped : .done
    }

    /// No round follows this one (also when the number of rounds was lowered during a break).
    private var isLastRound: Bool { currentRound >= totalRounds }

    func nextTransitionLabel(at date: Date? = nil) -> String {
        let reference = date ?? now
        switch phase {
        case .idle:
            return "\(totalRounds) rounds · \(focusMinutes)/\(breakMinutes)"
        case .focus:
            if isPaused { return "Paused" }
            let end = phaseEndsAt ?? reference.addingTimeInterval(remainingSeconds(at: reference))
            let time = PomodoroFormat.timeOfDay(end)
            return isLastRound ? "Done at \(time)" : "Break at \(time)"
        case .breakTime:
            if isPaused { return "Paused" }
            let end = phaseEndsAt ?? reference.addingTimeInterval(remainingSeconds(at: reference))
            return "\(isLastRound ? "Done" : "Focus") at \(PomodoroFormat.timeOfDay(end))"
        }
    }

    // MARK: Actions

    func start(at date: Date = .now) {
        rollDayIfNeeded(at: date)
        now = date
        phase = .focus
        isPaused = false
        resetRounds()
        phaseDuration = TimeInterval(focusMinutes * 60)
        phaseEndsAt = date.addingTimeInterval(phaseDuration)
        pausedRemaining = 0
        startTicker()
    }

    func togglePause(at date: Date = .now) {
        rollDayIfNeeded(at: date)
        now = date
        if phase == .idle {
            start(at: date)
            return
        }
        if isPaused {
            isPaused = false
            phaseEndsAt = date.addingTimeInterval(max(0, pausedRemaining))
            pausedRemaining = 0
            startTicker()
        } else {
            pausedRemaining = remainingSeconds(at: date)
            phaseEndsAt = nil
            isPaused = true
            stopTicker()
        }
    }

    func stop() {
        stopTicker()
        phase = .idle
        isPaused = false
        resetRounds()
        phaseEndsAt = nil
        pausedRemaining = 0
        phaseDuration = TimeInterval(focusMinutes * 60)
    }

    private func resetRounds() {
        currentRound = 1
        completedRounds = 0
        skippedRounds = []
        sessionFocusedSeconds = 0
    }

    /// Moves to `next`: under way at once, or waiting for Start when "auto-start next" is off.
    private func begin(_ next: PomodoroPhase, at date: Date) {
        phase = next
        phaseDuration = TimeInterval((next == .breakTime ? breakMinutes : focusMinutes) * 60)
        isPaused = !autoStartNext
        if autoStartNext {
            phaseEndsAt = date.addingTimeInterval(phaseDuration)
            pausedRemaining = 0
            startTicker()
        } else {
            phaseEndsAt = nil
            pausedRemaining = phaseDuration
            stopTicker()
        }
    }

    func selectPreset(_ newPreset: PomodoroPreset, at date: Date = .now) {
        rollDayIfNeeded(at: date)
        now = date
        preset = newPreset
        saveSettings()

        if phase == .idle {
            start(at: date)
            return
        }

        let newDuration = TimeInterval((phase == .breakTime ? breakMinutes : focusMinutes) * 60)
        phaseDuration = newDuration
        if isPaused {
            pausedRemaining = newDuration
            phaseEndsAt = nil
        } else {
            phaseEndsAt = date.addingTimeInterval(newDuration)
            startTicker()
        }
    }

    func updateCustom(focusMinutes: Int, breakMinutes: Int, totalRounds: Int) {
        customFocusMinutes = Self.clamp(focusMinutes, min: 1, max: 180)
        customBreakMinutes = Self.clamp(breakMinutes, min: 1, max: 60)
        self.totalRounds = Self.clamp(totalRounds, min: 1, max: 8)
        preset = .custom
        saveSettings()

        if currentRound > self.totalRounds {
            currentRound = self.totalRounds
        }
        if phase == .idle {
            phaseDuration = TimeInterval(self.focusMinutes * 60)
        }
    }

    func setTotalRounds(_ rounds: Int) {
        totalRounds = Self.clamp(rounds, min: 1, max: 8)
        saveSettings()
        if currentRound > totalRounds {
            currentRound = totalRounds
        }
    }

    func setAutoStartNext(_ enabled: Bool) {
        autoStartNext = enabled
        saveSettings()
    }

    func setSoundEnabled(_ enabled: Bool) {
        soundEnabled = enabled
        saveSettings()
    }

    func skipPhase(at date: Date = .now) {
        rollDayIfNeeded(at: date)
        now = date
        switch phase {
        case .idle:
            return
        case .focus:
            if isLastRound {
                stop()
            } else {
                skippedRounds.insert(currentRound)
                begin(.breakTime, at: date)
            }
        case .breakTime:
            if isLastRound {
                stop()
            } else {
                currentRound += 1
                begin(.focus, at: date)
            }
        }
    }

    func tick(at date: Date = .now) {
        rollDayIfNeeded(at: date)
        now = date
        guard isRunning, let endsAt = phaseEndsAt, date >= endsAt else { return }
        completeCurrentPhase(at: date)
    }

    private func completeCurrentPhase(at date: Date) {
        switch phase {
        case .idle:
            stopTicker()
        case .focus:
            completedRounds += 1
            todayCompletedRounds += 1
            todayFocusedSeconds += Int(phaseDuration)
            sessionFocusedSeconds += Int(phaseDuration)
            saveDailyStats()
            playChime(name: "Glass")

            if isLastRound {
                finishSession()
            } else {
                announce?(
                    "Focus done — \(breakMinutes) min break",
                    "Round \(currentRound) of \(totalRounds) · Step away, no phone"
                )
                begin(.breakTime, at: date)
            }

        case .breakTime:
            playChime(name: "Purr", fallback: "Ping")
            if isLastRound {
                finishSession()
                return
            }
            currentRound += 1
            announce?(
                "Break's over — Round \(currentRound) of \(totalRounds)",
                "\(focusMinutes) min focus"
            )
            begin(.focus, at: date)
        }
    }

    private func finishSession() {
        announce?(
            completedRounds >= totalRounds
                ? "All \(completedRounds) rounds done!"
                : "Session done — \(completedRounds) of \(totalRounds) rounds",
            "Session complete · \(PomodoroFormat.focusedSummary(sessionFocusedSeconds)) focused"
        )
        stop()
    }

    // MARK: Persistence & Timer

    private func startTicker() {
        guard persist, ticker == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(at: .now) }
        }
        timer.tolerance = 0.15
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func playChime(name: String, fallback: String = "Ping") {
        guard persist, soundEnabled else { return }
        (NSSound(named: NSSound.Name(name)) ?? NSSound(named: NSSound.Name(fallback)))?.play()
    }

    private func rollDayIfNeeded(at date: Date) {
        let key = Self.dayFormatter.string(from: date)
        guard key != todayKey else { return }
        todayKey = key
        todayCompletedRounds = 0
        todayFocusedSeconds = 0
        saveDailyStats()
    }

    private func saveSettings() {
        guard persist else { return }
        defaults.set(preset.rawValue, forKey: Keys.preset)
        defaults.set(customFocusMinutes, forKey: Keys.customFocus)
        defaults.set(customBreakMinutes, forKey: Keys.customBreak)
        defaults.set(totalRounds, forKey: Keys.totalRounds)
        defaults.set(autoStartNext, forKey: Keys.autoStartNext)
        defaults.set(soundEnabled, forKey: Keys.soundEnabled)
    }

    private func saveDailyStats() {
        guard persist else { return }
        defaults.set(todayKey, forKey: Keys.todayDate)
        defaults.set(todayCompletedRounds, forKey: Keys.todayRounds)
        defaults.set(todayFocusedSeconds, forKey: Keys.todaySeconds)
    }

    private static func clamp(_ value: Int, min lower: Int, max upper: Int) -> Int {
        Swift.max(lower, Swift.min(upper, value))
    }

    #if DEBUG
    func configureDemo(
        preset: PomodoroPreset,
        phase: PomodoroPhase,
        isPaused: Bool = false,
        currentRound: Int = 1,
        completedRounds: Int = 0,
        totalRounds: Int = 4,
        remaining: TimeInterval,
        phaseDuration: TimeInterval,
        now: Date = .now,
        todayCompletedRounds: Int = 2,
        todayFocusedSeconds: Int = 50 * 60
    ) {
        stopTicker()
        self.preset = preset
        self.totalRounds = totalRounds
        self.phase = phase
        self.isPaused = isPaused
        self.currentRound = currentRound
        self.completedRounds = completedRounds
        self.skippedRounds = []
        self.phaseDuration = phaseDuration
        self.now = now
        if phase == .idle {
            self.phaseEndsAt = nil
            self.pausedRemaining = 0
        } else if isPaused {
            self.phaseEndsAt = nil
            self.pausedRemaining = remaining
        } else {
            self.phaseEndsAt = now.addingTimeInterval(remaining)
            self.pausedRemaining = 0
        }
        self.todayCompletedRounds = todayCompletedRounds
        self.todayFocusedSeconds = todayFocusedSeconds
    }
    #endif
}
