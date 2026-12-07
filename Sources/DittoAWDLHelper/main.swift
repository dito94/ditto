import Darwin
import Dispatch
import Foundation

/// Ditto's ping-guard helper: keeps `awdl0` (the AirDrop / AirPlay / Continuity radio, whose channel hopping lag-spikes
/// cloud gaming) down while Ditto asks for it. Installed once as a root LaunchDaemon by Ditto (AWDLGuard.swift); Ditto
/// says "block" by keeping a control file (line 1: its PID, line 2: its executable path). Same technique as
/// oliverames/ping-warden and james-howard/AWDLControl (MIT): a routing-socket monitor + SIOCSIFFLAGS; code our own.
///
///   DittoAWDLHelper --version                        the helper's version (Ditto reinstalls when it changes)
///   DittoAWDLHelper --status                         whether awdl0 exists and is up
///   DittoAWDLHelper --control <path> [--dry-run]     daemon (root; --dry-run: as any user, nothing is changed)

let helperVersion = 1
let interfaceName = "awdl0"
/// Exists while awdl0 is down because of this helper: only then is it brought back up.
let markerPath = "/var/run/dev.clawdio.notch.awdl-lowered"
// <sys/sockio.h> macros, not imported into Swift: _IOWR('i', 17, struct ifreq), _IOW('i', 16, struct ifreq).
let SIOCGIFFLAGS: UInt = 0xc0206911
let SIOCSIFFLAGS: UInt = 0x80206910
let RTM_IFINFO_TYPE: UInt8 = 14
let maxControlSize = 2048

func log(_ message: String) {
    let stamp = ISO8601DateFormatter().string(from: Date())
    FileHandle.standardError.write(Data("\(stamp) \(message)\n".utf8))
}

/// Error lines at most once a minute per kind (macOS can fight for hours).
var lastErrorLog: [String: Date] = [:]
func logError(_ kind: String, _ code: Int32) {
    if let last = lastErrorLog[kind], Date().timeIntervalSince(last) < 60 { return }
    lastErrorLog[kind] = Date()
    log("error: \(kind): \(String(cString: strerror(code))) (\(code))")
}

// MARK: Interface flags

func interfaceRequest() -> ifreq {
    var request = ifreq()
    withUnsafeMutableBytes(of: &request.ifr_name) { name in
        for (i, byte) in interfaceName.utf8.enumerated() where i < name.count - 1 { name[i] = byte }
    }
    return request
}

/// awdl0's flags, or nil and the errno (ENXIO: there is no awdl0).
func readFlags(_ sock: Int32) -> (flags: Int16?, error: Int32) {
    var request = interfaceRequest()
    let result = withUnsafeMutablePointer(to: &request) { ioctl(sock, SIOCGIFFLAGS, $0) }
    return result == 0 ? (request.ifr_ifru.ifru_flags, 0) : (nil, errno)
}

/// 0, or the errno.
func writeFlags(_ sock: Int32, _ flags: Int16) -> Int32 {
    var request = interfaceRequest()
    request.ifr_ifru.ifru_flags = flags
    let result = withUnsafeMutablePointer(to: &request) { ioctl(sock, SIOCSIFFLAGS, $0) }
    return result == 0 ? 0 : errno
}

let upFlag = Int16(IFF_UP)

// MARK: Control file

/// Block iff the control file exists, is valid, and the app that wrote it is still running. Root reads a path the user
/// controls: no links followed, a small regular file only, bounded read, never written or deleted.
func readIntent(_ path: String) -> (block: Bool, reason: String) {
    let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    if fd < 0 {
        let code = errno
        return (false, code == ENOENT ? "no control file" : "control file unreadable (\(String(cString: strerror(code))))")
    }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= maxControlSize else {
        return (false, "control file is not a small regular file")
    }
    var bytes = [UInt8](repeating: 0, count: maxControlSize)
    var total = 0
    while total < maxControlSize {
        let count = bytes.withUnsafeMutableBytes { read(fd, $0.baseAddress! + total, maxControlSize - total) }
        if count < 0, errno == EINTR { continue }
        if count <= 0 { break }
        total += count
    }
    let lines = String(decoding: bytes[0..<total], as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
    guard lines.count >= 2, let pid = pid_t(lines[0].trimmingCharacters(in: .whitespaces)), pid > 1 else {
        return (false, "control file invalid")
    }
    let expected = String(lines[1])
    guard expected.hasPrefix("/") else { return (false, "control file invalid") }
    // EPERM: alive but someone else's (a dry run as a user); the path check below still decides.
    guard kill(pid, 0) == 0 || errno == EPERM else { return (false, "app \(pid) gone") }
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return (false, "app \(pid) gone") }
    let actual = String(cString: buffer)
    var resolved = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard actual == expected || (realpath(expected, &resolved) != nil && String(cString: resolved) == actual) else {
        return (false, "pid \(pid) is not the app any more")
    }
    return (true, "app \(pid) running")
}

// MARK: Daemon

final class Guard {
    let controlPath: String
    let directoryPath: String
    let dryRun: Bool
    let sock: Int32
    /// nil until the first look.
    var blocking: Bool?
    var interventions = 0
    /// Dry run: what the marker file would say.
    var dryRunLowered = false

    var timer: DispatchSourceTimer?
    var directorySource: DispatchSourceFileSystemObject?
    var directoryIdentity: (dev: dev_t, ino: ino_t)?
    var routeSource: DispatchSourceRead?
    var routeBuffer = [UInt8](repeating: 0, count: 4096)
    var signalSources: [DispatchSourceSignal] = []

    init(controlPath: String, dryRun: Bool) {
        self.controlPath = controlPath
        directoryPath = (controlPath as NSString).deletingLastPathComponent
        self.dryRun = dryRun
        sock = socket(AF_INET, SOCK_DGRAM, 0)
        if sock < 0 { logError("socket", errno) }
    }

    func run() {
        log("start v\(helperVersion)\(dryRun ? " (dry run: nothing is changed)" : ""), control file \(controlPath)")
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [unowned self] in self.stop(sig == SIGTERM ? "SIGTERM" : "SIGINT") }
            source.resume()
            signalSources.append(source)
        }
        watchDirectory()
        evaluate()
        dispatchMain()
    }

    func stop(_ why: String) {
        log("stopping (\(why)), \(interventions) interventions")
        restoreIfLowered(why)
        exit(0)
    }

    /// Recomputes "should I block?" and acts on a change; while blocking, also checks awdl0 is still down.
    func evaluate() {
        let intent = readIntent(controlPath)
        guard intent.block != blocking else {
            if intent.block { reconcile() }
            return
        }
        blocking = intent.block
        if intent.block {
            interventions = 0
            log("intent: block (\(intent.reason))")
            startRouteMonitor()
            reconcile()
        } else {
            log("intent: allow (\(intent.reason)), \(interventions) interventions")
            stopRouteMonitor()
            restoreIfLowered(intent.reason)
        }
        scheduleTimer()
    }

    /// While blocking: awdl0 up → down. The flags are always read again, whatever woke us.
    func reconcile() {
        guard blocking == true else { return }
        let current = readFlags(sock)
        guard let flags = current.flags else {
            if current.error != ENXIO { logError("read awdl0 flags", current.error) }
            return
        }
        guard flags & upFlag != 0 else { return }
        if dryRun {
            if !dryRunLowered { log("dry run: would lower awdl0 (SIOCSIFFLAGS without IFF_UP)") }
            dryRunLowered = true
            return
        }
        // The marker first: a crash right after lowering still gets awdl0 back.
        let marker = open(markerPath, O_WRONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o644)
        if marker >= 0 { close(marker) } else { logError("create marker", errno) }
        let error = writeFlags(sock, flags & ~upFlag)
        if error == 0 {
            interventions += 1
            if interventions == 1 { log("lowered awdl0") }
        } else if error != ENXIO {
            logError("lower awdl0", error)
        }
    }

    /// Brings awdl0 back up, only if this helper took it down.
    func restoreIfLowered(_ why: String) {
        if dryRun {
            if dryRunLowered { log("dry run: would restore awdl0 (\(why))") }
            dryRunLowered = false
            return
        }
        guard access(markerPath, F_OK) == 0 else { return }
        let current = readFlags(sock)
        if let flags = current.flags, flags & upFlag == 0 {
            let error = writeFlags(sock, flags | upFlag)
            guard error == 0 else { return logError("restore awdl0", error) }
            log("restored awdl0 (\(why))")
        } else if current.flags == nil, current.error != ENXIO {
            return logError("read awdl0 flags", current.error)
        }
        unlink(markerPath)
    }

    /// Every 5 s while blocking (also catches the app's death), every 30 s idle (also re-watches the directory).
    func scheduleTimer() {
        let interval: DispatchTimeInterval = blocking == true ? .seconds(5) : .seconds(30)
        if timer == nil {
            let source = DispatchSource.makeTimerSource(queue: .main)
            source.setEventHandler { [unowned self] in
                self.watchDirectory()
                self.evaluate()
            }
            source.resume()
            timer = source
        }
        timer?.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(1))
    }

    /// Watches the control file's directory, so turning the toggle on or off is seen at once. Opened again if it
    /// failed (no directory yet) or the directory was replaced.
    func watchDirectory() {
        var info = stat()
        let exists = stat(directoryPath, &info) == 0
        if let source = directorySource {
            if exists, let id = directoryIdentity, id.dev == info.st_dev, id.ino == info.st_ino { return }
            source.cancel()
            directorySource = nil
        }
        guard exists else { return }
        let fd = open(directoryPath, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return logError("watch \(directoryPath)", errno) }
        var opened = stat()
        fstat(fd, &opened)
        directoryIdentity = (opened.st_dev, opened.st_ino)
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .link, .revoke], queue: .main)
        source.setEventHandler { [unowned self] in
            if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) {
                source.cancel()
                self.directorySource = nil
                self.watchDirectory()
            }
            self.evaluate()
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        directorySource = source
    }

    /// The routing socket, only while blocking: any interface message means "look now".
    func startRouteMonitor() {
        guard routeSource == nil else { return }
        let fd = socket(PF_ROUTE, SOCK_RAW, 0)
        guard fd >= 0 else { return logError("routing socket", errno) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var size: Int32 = 256 * 1024
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [unowned self] in
            var lookNow = false
            for _ in 0..<1024 {
                let count = self.routeBuffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
                if count < 0 {
                    if errno == ENOBUFS { lookNow = true; continue } // overflowed: messages lost
                    break
                }
                if count == 0 { break }
                if count >= 4, self.routeBuffer[3] == RTM_IFINFO_TYPE { lookNow = true }
            }
            if lookNow { self.reconcile() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        routeSource = source
    }

    func stopRouteMonitor() {
        routeSource?.cancel()
        routeSource = nil
    }
}

// MARK: Command line

let arguments = CommandLine.arguments
if arguments.contains("--version") {
    print(helperVersion)
    exit(0)
}
if arguments.contains("--status") {
    let sock = socket(AF_INET, SOCK_DGRAM, 0)
    let current = readFlags(sock)
    close(sock)
    if let flags = current.flags {
        print("\(interfaceName): present, \(flags & upFlag != 0 ? "up" : "down")")
    } else if current.error == ENXIO {
        print("\(interfaceName): absent")
    } else {
        print("\(interfaceName): unreadable (\(String(cString: strerror(current.error))))")
    }
    exit(0)
}
if let index = arguments.firstIndex(of: "--control"), index + 1 < arguments.count, arguments[index + 1].hasPrefix("/") {
    let dryRun = arguments.contains("--dry-run")
    guard dryRun || geteuid() == 0 else {
        FileHandle.standardError.write(Data("DittoAWDLHelper: --control needs root (or --dry-run)\n".utf8))
        exit(1)
    }
    Guard(controlPath: arguments[index + 1], dryRun: dryRun).run()
}
FileHandle.standardError.write(Data("usage: DittoAWDLHelper --version | --status | --control <absolute path> [--dry-run]\n".utf8))
exit(2)
