import Foundation
import os

/// CPU measuring aid (debug builds; build optimised with `swift build -c release -Xswiftc -DDEBUG` to measure what the
/// release app costs). `CLAWDIO_CPU_OFF=mascot,ambient,poseanim,dots,badge,bars,logscan` switches parts off for an
/// A/B; `CLAWDIO_PROBE=1` prints every 30 s, to stderr, how long the scanners took and how often the views redrew,
/// plus how busy the main thread was. Never prints anything read from a transcript. Release builds: no-ops.
enum Probe {
#if DEBUG
    static let off: Set<String> = Set((ProcessInfo.processInfo.environment["CLAWDIO_CPU_OFF"] ?? "")
        .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
    static let enabled = ProcessInfo.processInfo.environment["CLAWDIO_PROBE"] != nil

    static func isOff(_ part: String) -> Bool { off.contains(part) }

    private struct Tally { var count = 0; var seconds = 0.0 }
    private static let tallies = OSAllocatedUnfairLock(initialState: [String: Tally]())

    /// Times `body` under `key` (wall clock: the scanners don't wait on anything but the disk).
    static func time<T>(_ key: String, _ body: () throws -> T) rethrows -> T {
        guard enabled else { return try body() }
        let start = DispatchTime.now().uptimeNanoseconds
        defer { add(key, seconds: Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9) }
        return try body()
    }

    static func time<T>(_ key: String, _ body: () async throws -> T) async rethrows -> T {
        guard enabled else { return try await body() }
        let start = DispatchTime.now().uptimeNanoseconds
        defer { add(key, seconds: Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9) }
        return try await body()
    }

    /// Counts one more of `key` (a view body evaluated, a frame drawn).
    static func count(_ key: String) {
        guard enabled else { return }
        add(key, seconds: 0)
    }

    private static func add(_ key: String, seconds: Double) {
        tallies.withLock { $0[key, default: Tally()].count += 1; $0[key, default: Tally()].seconds += seconds }
    }

    /// Main-thread busy time: from each wake-up of the main run loop to its next wait.
    nonisolated(unsafe) private static var wokeAt: UInt64 = 0
    nonisolated(unsafe) private static var mainBusy: UInt64 = 0

    @MainActor static func start() {
        guard enabled else { return }
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, activity in
            let now = DispatchTime.now().uptimeNanoseconds
            if activity == .afterWaiting { wokeAt = now } else if wokeAt > 0 { mainBusy += now - wokeAt; wokeAt = 0 }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        let every = 30.0
        Task { @MainActor in
            var last = DispatchTime.now().uptimeNanoseconds
            while true {
                try? await Task.sleep(for: .seconds(every))
                let now = DispatchTime.now().uptimeNanoseconds
                let span = Double(now - last) / 1e9
                last = now
                let busy = Double(mainBusy) / 1e9
                mainBusy = 0
                let snapshot = tallies.withLock { tallies in defer { tallies = [:] }; return tallies }
                var line = String(format: "probe %.0fs main %.1f%%", span, 100 * busy / span)
                for (key, tally) in snapshot.sorted(by: { $0.key < $1.key }) {
                    line += tally.seconds > 0
                        ? String(format: " | %@ %d× %.1fms (%.2f%%)", key, tally.count, 1000 * tally.seconds, 100 * tally.seconds / span)
                        : String(format: " | %@ %.1f/s", key, Double(tally.count) / span)
                }
                FileHandle.standardError.write(Data((line + "\n").utf8))
            }
        }
    }
#else
    @inline(__always) static func isOff(_ part: String) -> Bool { false }
    @inline(__always) static func count(_ key: String) {}
    @inline(__always) static func time<T>(_ key: String, _ body: () throws -> T) rethrows -> T { try body() }
    @inline(__always) static func time<T>(_ key: String, _ body: () async throws -> T) async rethrows -> T { try await body() }
    @MainActor static func start() {}
#endif
}
