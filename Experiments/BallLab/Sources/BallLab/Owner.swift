import AppKit
import BallSafety
import Darwin

/// LaunchServices normally reopens our status item. A per-user advisory lock
/// also covers open -n, duplicate downloads, and direct launches of the binary.
final class InstanceLock {
    private let descriptor: Int32
    init?(directory: URL = FileManager.default.temporaryDirectory) {
        let path = directory
            .appendingPathComponent("com.kaede.doudou.ball-lab.lock").path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return nil }
        descriptor = fd
    }
    deinit { close(descriptor) }
}

/// One child, two private pipes. Closing the writer releases the cursor even
/// when the parent is killed and cannot run applicationWillTerminate.
@MainActor final class GuardOwner {
    private let process = Process()
    private let pulses = Pipe()
    private let receipt = Pipe()
    private(set) var acknowledged = false
    private(set) var started: TimeInterval = 0
    private(set) var closed = false
    var pid: pid_t { process.processIdentifier }
    var alive: Bool { process.isRunning }

    init(deadline: TimeInterval?) throws {
        signal(SIGPIPE, SIG_IGN)
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/PointerGuard")
        process.arguments = [String(getpid()), String(deadline ?? 0)]
        process.standardInput = pulses
        process.standardOutput = receipt
        try process.run()
        started = Safety.now
        for fd in [pulses.fileHandleForWriting.fileDescriptor, receipt.fileHandleForReading.fileDescriptor] {
            let flags = fcntl(fd, F_GETFL)
            guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
                closeLease()
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    /// Called exclusively from the main loop, after actual panel checks.
    func sendPulse() -> GuardExit? {
        guard !closed, process.isRunning else { return reason ?? .interrupted }
        var byte = Safety.pulse
        guard write(pulses.fileHandleForWriting.fileDescriptor, &byte, 1) == 1 else { return .interrupted }
        if !acknowledged {
            var ack: UInt8 = 0
            let n = read(receipt.fileHandleForReading.fileDescriptor, &ack, 1)
            if n == 1 && ack == Safety.ready {
                acknowledged = true
            } else if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) || Safety.now - started > 1 {
                return .failed
            }
        }
        return nil
    }

    var reason: GuardExit? {
        guard !process.isRunning else { return nil }
        guard process.terminationReason == .exit else { return .interrupted }
        return GuardExit(rawValue: process.terminationStatus) ?? .failed
    }

    func closeLease() {
        guard !closed else { return }
        closed = true
        try? pulses.fileHandleForWriting.close()
    }

    func stopIfStuck() {
        guard closed, process.isRunning else { return }
        // Only our own, still-live direct child. A stopped child cannot
        // process pipe EOF. Its WindowServer connection is process-scoped.
        if process.processIdentifier > 1 { kill(process.processIdentifier, SIGKILL) }
    }
}
