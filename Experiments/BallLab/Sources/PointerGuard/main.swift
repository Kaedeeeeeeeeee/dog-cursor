import BallSafety
import CoreGraphics
import Darwin
import Foundation

// This is a child of the menu app for one visible overlay only. There is
// no background registration, filesystem IPC, socket, or standalone mode.
private func parentMatches(_ parent: pid_t) -> Bool {
    var path = [CChar](repeating: 0, count: 4096)
    var info = stat()
    guard parent > 1, parent == getppid(),
          fstat(STDIN_FILENO, &info) == 0, (info.st_mode & S_IFMT) == S_IFIFO,
          proc_pidpath(parent, &path, UInt32(path.count)) > 0,
          let executable = Bundle.main.executableURL
    else { return false }
    let expected = executable.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("MacOS/DoudouBallLab").resolvingSymlinksInPath()
    return URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath() == expected
}

private func run() -> GuardExit {
    let args = CommandLine.arguments
    guard args.count == 3, let parent = pid_t(args[1]), parentMatches(parent),
          let end = Double(args[2]), end.isFinite,
          end == 0 || (end > Safety.now && end <= Safety.now + Safety.trial),
          Safety.consoleReady(), !Safety.rescuePressed
    else { return .invalidParent }

    guard let api = BackgroundConnection() else { return .unsupported }
    let lease = CursorLease(api)
    var watch = Watchdog(start: Safety.now, deadline: end == 0 ? nil : end)
    var verified = false
    var nextCheck: TimeInterval = 0
    var nextSessionCheck: TimeInterval = 0
    var bytes = [UInt8](repeating: 0, count: 256)
    var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    func supervise() -> GuardExit {
        while getppid() == parent {
            let count = poll(&input, 1, 20)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { return .interrupted }
            if input.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 { return .released }
            let pulse = input.revents & Int16(POLLIN) != 0
            if pulse {
                let n = read(STDIN_FILENO, &bytes, bytes.count)
                guard n > 0, bytes.prefix(n).allSatisfy({ $0 == Safety.pulse }) else { return .released }
            }
            let now = Safety.now
            if let reason = watch.check(at: now, pulse: pulse, chord: Safety.rescuePressed) { return reason }
            if now >= nextSessionCheck {
                guard autoreleasepool(invoking: Safety.consoleReady) else { return .interrupted }
                nextSessionCheck = now + 0.18
            }
            guard watch.armed else { continue }
            if !lease.ownsHide {
                guard !Safety.rescuePressed else { return .emergency }
                if let reason = lease.acquire() { return reason }
                nextCheck = now + 0.045
            } else if now >= nextCheck {
                if let reason = lease.verify(at: now) { return reason }
                if !verified && !api.visible() {
                    var ready = Safety.ready
                    guard write(STDOUT_FILENO, &ready, 1) == 1 else { return .interrupted }
                    verified = true
                }
                nextCheck = now + 0.06
            }
        }
        return .interrupted
    }
    let result = supervise()
    // A failed show retains ownership. Never show again after success.
    for _ in 0..<3 {
        if lease.release() { return result }
        usleep(8_000)
    }
    return .unbalanced
}

signal(SIGPIPE, SIG_IGN)
exit(run().rawValue)
