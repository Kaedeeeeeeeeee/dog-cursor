import AppKit
import BallSafety
import Darwin

enum StopReason: Equatable {
    case user, ended, emergency, interrupted, remote, noLocalInput, otherEdition, surface, unsupported, guardian
    var message: String {
        switch self {
        case .user: return "已暂停"
        case .ended: return "试用已结束"
        case .emergency: return "已紧急暂停"
        case .interrupted: return "屏幕或会话已变更，请手动重新开启"
        case .remote: return "可能正在远程操作，请回到本机后重试"
        case .noLocalInput: return "未检测到本机鼠标移动，请重试"
        case .otherEdition: return "请先退出 Doudou Cursor"
        case .surface: return "无法确认网球可见，已暂停"
        case .unsupported: return "此系统暂时无法隐藏指针"
        case .guardian: return "指针保护已中止本次试用"
        }
    }

    init(_ result: GuardExit) {
        switch result {
        case .emergency: self = .emergency
        case .expired: self = .ended
        case .unsupported, .failed, .unstable, .occupied: self = .unsupported
        case .interrupted: self = .interrupted
        default: self = .guardian
        }
    }
}

enum InputOrigin {
    case local, remote, unknown
}

/// Only the sender of pointer events is considered. No keystrokes, window
/// titles, screen images or event contents are retained or written to disk.
struct SourceCheck {
    private var cachedPID: pid_t = -1
    private var cachedName = ""
    private static let remoteNames = [
        "uuremote", "sunlogin", "rustdesk", "todesk", "teamviewer", "anydesk", "screensharing",
        "ardagent", "remoting_host", "remoting_desktop", "parsecd", "splashtop", "srserver",
        "jumpdesktop", "tailremote", "vncserver", "synergy", "nomachine", "nxnode", "awesun",
    ]

    static func remote(_ process: String) -> Bool {
        let name = process.lowercased()
        return remoteNames.contains { name.hasPrefix($0) }
    }

    static func classify(pid: pid_t, name: String, recentHardware: Bool) -> InputOrigin {
        if remote(name) { return .remote }
        if pid == 0 || name == "WindowServer" || name == "Window Server" {
            return recentHardware ? .local : .unknown
        }
        // Positive non-WindowServer senders include accessibility tools and
        // unrecognized remote controllers. Never hide on their behalf.
        return .unknown
    }

    mutating func origin(of event: NSEvent) -> InputOrigin {
        guard let cg = event.cgEvent else { return .unknown }
        let pid = pid_t(truncatingIfNeeded: cg.getIntegerValueField(.eventSourceUnixProcessID))
        if pid != cachedPID {
            cachedPID = pid
            var name = [CChar](repeating: 0, count: 512)
            cachedName = pid > 0 && proc_name(pid, &name, UInt32(name.count)) > 0
                ? String(cString: name) : ""
        }
        let hardware = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: cg.type)
        return Self.classify(pid: pid, name: cachedName, recentHardware: hardware >= 0 && hardware < 0.2)
    }
}

@MainActor enum EnvironmentCheck {
    static let editions = ["com.kaede.doudoucursor", "local.dogcursor.DoudouCursor"]

    static var conflict: Bool {
        editions.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }

    static var unsafeForeground: StopReason? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return .interrupted }
        if let name = app.executableURL?.lastPathComponent, SourceCheck.remote(name) { return .remote }
        if ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.SecurityAgent",
            "com.apple.ScreenSharing", "com.apple.RemoteDesktop", "com.apple.screensharing.agent",
            "com.netease.uuremote", "com.reddawn.tailremote"].contains(app.bundleIdentifier ?? "") {
            return .interrupted
        }
        return nil
    }

    /// Window metadata only. A daemon installed but not currently controlling
    /// the console must not disable the feature. A live remote overlay must.
    static func check(ball: FloatingSurface? = nil) -> StopReason? {
        guard Safety.consoleReady(), !NSScreen.screens.isEmpty else { return .interrupted }
        if conflict { return .otherEdition }
        if let unsafeForeground { return unsafeForeground }
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                   kCGNullWindowID) as? [[String: Any]]
        else { return .surface }
        var found = false
        let ownID = ball?.windowNumber
        for row in rows {
            let layer = row[kCGWindowLayer as String] as? Int ?? 0
            if let ownID, row[kCGWindowNumber as String] as? Int == ownID {
                found = true
                continue
            }
            guard layer >= NSWindow.Level.popUpMenu.rawValue else { continue }
            let owner = row[kCGWindowOwnerName as String] as? String ?? ""
            if SourceCheck.remote(owner) { return .remote }
            // The actual pointer is necessarily above the ball until handoff.
            // MonitorControl's full-display brightness filter composites all
            // apps underneath it. Neither is an opaque application window.
            if owner == "Window Server" && layer == Int(CGWindowLevelForKey(.cursorWindow)) { continue }
            if owner == "MonitorControl", layer == Int(CGShieldingWindowLevel()),
               let pid = row[kCGWindowOwnerPID as String] as? pid_t,
               NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "app.monitorcontrol.MonitorControl" {
                continue
            }
            if let ball, !found, layer >= ball.level.rawValue,
               let dict = row[kCGWindowBounds as String] as? [String: Any],
               let bounds = CGRect(dictionaryRepresentation: dict as CFDictionary),
               let top = NSScreen.screens.first?.frame.maxY {
                let p = NSEvent.mouseLocation
                if bounds.contains(CGPoint(x: p.x, y: top - p.y)) { return .surface }
            }
        }
        return ball != nil && !found ? .surface : nil
    }
}

struct ScreenGeometry: Equatable {
    let frame: CGRect
    let work: CGRect
    let scale: CGFloat

    func contains(_ p: CGPoint) -> Bool {
        p.x >= frame.minX && p.x < frame.maxX && p.y > frame.minY && p.y <= frame.maxY
    }

    @MainActor static func current(at point: CGPoint) -> Self? {
        for screen in NSScreen.screens {
            let value = Self(frame: screen.frame, work: screen.visibleFrame, scale: screen.backingScaleFactor)
            if value.contains(point) { return value }
        }
        return nil
    }
}
