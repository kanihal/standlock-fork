import Foundation
import os

/// Locks the session at once, as Control-Command-Q does. macOS has no public call for this, so
/// it uses the login framework's `SACLockScreenImmediate`, and does nothing if that is missing.
public enum ScreenLocker {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "StandLock", category: "ScreenLock")

    public static func lockNow() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(handle, "SACLockScreenImmediate") else {
            logger.error("Screen lock is unavailable on this version of macOS")
            return
        }
        _ = unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)()
    }
}
