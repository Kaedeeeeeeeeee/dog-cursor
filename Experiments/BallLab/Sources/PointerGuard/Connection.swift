import BallSafety
import CoreGraphics
import Darwin
import Foundation

/// Private WindowServer SPI is isolated in this one experimental executable.
/// Its connection, property and counter die with it. Never replace cursor
/// resources, change settings, manipulate devices, or post an input event.
final class BackgroundConnection: CursorConnection {
    private typealias CurrentID = @convention(c) () -> Int32
    private typealias SetValue = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private typealias Visibility = @convention(c) () -> UInt32

    private let identifier: Int32
    private let set: SetValue
    private let visibility: Visibility

    init?() {
        _ = CGMainDisplayID()
        guard let symbols = dlopen(nil, RTLD_NOW),
              let getID = dlsym(symbols, "CGSMainConnectionID") ?? dlsym(symbols, "_CGSDefaultConnection"),
              let setProperty = dlsym(symbols, "CGSSetConnectionProperty"),
              let isVisible = dlsym(symbols, "CGCursorIsVisible")
        else { return nil }

        let connection = unsafeBitCast(getID, to: CurrentID.self)()
        guard connection > 0 else { return nil }
        identifier = connection
        set = unsafeBitCast(setProperty, to: SetValue.self)
        visibility = unsafeBitCast(isVisible, to: Visibility.self)
    }

    func visible() -> Bool { visibility() != 0 }

    func allowBackground(_ enabled: Bool) -> Bool {
        set(identifier, identifier, "SetsCursorInBackground" as CFString,
            enabled ? kCFBooleanTrue : kCFBooleanFalse) == 0
    }

    func hide() -> Bool { CGDisplayHideCursor(CGMainDisplayID()) == .success }
    func show() -> Bool { CGDisplayShowCursor(CGMainDisplayID()) == .success }
}
