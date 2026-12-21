import Foundation

/// What every program Ditto starts for a reading (`codex`, `agy`, `security`, `hdiutil`…) needs so that it can neither
/// hang Ditto nor take it down.
enum ChildProcess {
    /// A pipe for a program's input. Writing to one whose program has already exited raises SIGPIPE, which would end
    /// Ditto on the spot; on this one the write fails instead (use `write(contentsOf:)`).
    static func inputPipe() -> Pipe {
        let pipe = Pipe()
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        return pipe
    }

    /// Asks `process` to stop, and kills it 2 seconds later if it hasn't.
    static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    /// Stops `process` once `timeout` has passed, unless the returned item is cancelled first.
    static func stop(_ process: Process, after timeout: TimeInterval) -> DispatchWorkItem {
        let deadline = DispatchWorkItem { stop(process) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        return deadline
    }

    /// Runs a tool to its end, its output dropped; true when it succeeded. (Waiting for one that could not be started
    /// raises an exception.)
    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
