import Foundation
import CoreGraphics
import os

/// Locks the session at once, as Control-Command-Q does. macOS has no public call for this, so
/// it uses the login framework's `SACLockScreenImmediate`, and does nothing if that is missing.
public enum ScreenLocker {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "StandLock", category: "ScreenLock")

    /// Locks once the window server no longer shows a break overlay of this app. A closed window
    /// stays on screen until the main run loop commits the close; locking before that froze the
    /// close, and the overlay then covered its display, blank and unusable, after the unlock.
    /// Does not lock if an overlay is still on screen after `timeout`, as when another break has
    /// already started.
    @MainActor
    public static func lockOnceOverlaysClose(timeout: Duration = .seconds(3)) async {
        guard await overlaysClose(within: timeout) else {
            logger.error("Not locking: a break overlay is still on screen")
            return
        }
        lockNow()
    }

    /// Always lets the run loop turn at least once, so a window closed just now can leave.
    @MainActor
    public static func overlaysClose(within timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        repeat {
            try? await Task.sleep(for: .milliseconds(20))
            if !overlayIsOnScreen() { return true }
        } while ContinuousClock.now < deadline
        return false
    }

    /// Break overlays are this app's only windows at screen-saver level.
    public static func overlayIsOnScreen() -> Bool {
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        let level = Int(CGWindowLevelForKey(.screenSaverWindow))
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            ($0[kCGWindowOwnerPID as String] as? Int) == pid && ($0[kCGWindowLayer as String] as? Int ?? 0) >= level
        }
    }

    public static func lockNow() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(handle, "SACLockScreenImmediate") else {
            logger.error("Screen lock is unavailable on this version of macOS")
            return
        }
        _ = unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)()
    }
}
