import Foundation

public enum SystemTerminationReason: String, Codable, Sendable {
    case ordinaryQuit, shutdown, restart, logout, systemQuitAll, relaunch

    public func allowsTermination(hasUnfinishedBreak: Bool) -> Bool {
        self != .ordinaryQuit || !hasUnfinishedBreak
    }
}
