import Foundation

public protocol SchedulingEngine: Sendable {
    func nextBreakTime(for schedule: Schedule, after date: Date, cycleIndex: Int) -> Date?
    func breakDuration(for schedule: Schedule, breakIndex: Int) -> TimeInterval
    func isWithinActiveWindow(_ schedule: Schedule, at date: Date) -> Bool
    /// The fixed span of a break whose hours, open at `date`, hold only that one. It belongs to
    /// the clock: time away neither pauses the countdown to it nor moves its end.
    func clockBreak(for schedule: Schedule, at date: Date) -> DateInterval?
}

extension SchedulingEngine {
    public func clockBreak(for schedule: Schedule, at date: Date) -> DateInterval? { nil }
}
