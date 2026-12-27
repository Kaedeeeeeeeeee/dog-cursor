import CoreGraphics
import Foundation

public enum Safety {
    public static let trial: TimeInterval = 15
    public static let silenceLimit: TimeInterval = 0.36
    public static let rescueHold: TimeInterval = 0.4
    public static let pulse: UInt8 = 0x51
    public static let ready: UInt8 = 0x52

    /// Continuous time includes system sleep. Wall-clock corrections cannot extend a trial.
    public static var now: TimeInterval {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) * 1e-9
    }

    public static func consoleReady() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey as String] as? Bool == true,
              session[kCGSessionLoginDoneKey as String] as? Bool == true,
              session["CGSSessionScreenIsLocked"] as? Bool != true
        else { return false }
        let id = CGMainDisplayID()
        return id != kCGNullDirectDisplay && CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0
    }

    // No keyboard events, hot-key registration, event tap, or keyboard permission.
    public static var rescuePressed: Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.contains([.maskControl, .maskAlternate, .maskCommand])
    }
}

public struct RescueChord {
    private var since: TimeInterval?
    public init() {}

    public mutating func pressed(_ pressed: Bool, at now: TimeInterval) -> Bool {
        guard pressed else {
            since = nil
            return false
        }
        if since == nil { since = now }
        return now - (since ?? now) >= Safety.rescueHold
    }
}

public enum GuardExit: Int32 {
    case released = 0, invalidParent, expired, interrupted, noHeartbeat, emergency
    case unsupported, occupied, failed, unbalanced, unstable
}

/// The guardian must see new main-loop pulses. Drain queued bytes only after
/// checking elapsed time, so an old backlog cannot revive a timed-out lease.
public struct Watchdog {
    private let deadline: TimeInterval?
    private var lastPulse: TimeInterval
    private var rescue = RescueChord()
    public private(set) var armed = false

    public init(start: TimeInterval, deadline: TimeInterval?) {
        self.deadline = deadline
        lastPulse = start
    }

    public mutating func check(at now: TimeInterval, pulse: Bool, chord: Bool) -> GuardExit? {
        if let deadline, now >= deadline { return .expired }
        if now < lastPulse || now - lastPulse >= Safety.silenceLimit { return .noHeartbeat }
        if rescue.pressed(chord, at: now) { return .emergency }
        if pulse {
            lastPulse = now
            armed = true
        }
        return nil
    }
}

public protocol CursorConnection: AnyObject {
    func allowBackground(_ enabled: Bool) -> Bool
    func visible() -> Bool
    func hide() -> Bool
    func show() -> Bool
}

/// At most one successful, unmatched hide. Never issue a speculative show or
/// take ownership of a pointer that was already hidden by another application.
public final class CursorLease {
    private let connection: any CursorConnection
    private var enabled = false
    public private(set) var ownsHide = false
    private var recentRepairs: [TimeInterval] = []

    public init(_ connection: any CursorConnection) { self.connection = connection }

    public func acquire() -> GuardExit? {
        guard !ownsHide, !enabled else { return .failed }
        guard connection.visible() else { return .occupied }
        guard connection.allowBackground(true) else { return .unsupported }
        enabled = true
        return take()
    }

    private func take() -> GuardExit? {
        guard !ownsHide, connection.visible() else { return .occupied }
        guard connection.hide() else { return .failed }
        ownsHide = true
        return nil
    }

    private func giveBack() -> Bool {
        if ownsHide {
            guard connection.show() else { return false }
            ownsHide = false
        }
        return true
    }

    /// Some focus changes bring the system arrow back. Always return the
    /// previous count first. A persistent conflict gives the OS priority.
    public func verify(at now: TimeInterval) -> GuardExit? {
        guard ownsHide else { return .failed }
        guard connection.visible() else { return nil }
        recentRepairs.removeAll { now - $0 > 1 }
        guard recentRepairs.count < 2 else { return .unstable }
        recentRepairs.append(now)
        guard giveBack() else { return .unbalanced }
        return take()
    }

    @discardableResult public func release() -> Bool {
        guard giveBack() else { return false }
        if enabled {
            guard connection.allowBackground(false) else { return false }
            enabled = false
        }
        return true
    }
}
