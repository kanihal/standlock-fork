import Foundation

/// Shared runtime safety checks for schedules in settings and schedule-only files.
enum ScheduleValidation {
    static func areRunnable(_ schedules: [Schedule]) -> Bool {
        guard Set(schedules.map(\.id)).count == schedules.count else { return false }
        return schedules.allSatisfy { schedule in
            let intervals = [schedule.breakInterval]
                + (schedule.intervalCycle ?? []).map(\.duration)
            let breaks = [schedule.breakDuration]
                + [schedule.repetitionRule?.shortBreakDuration, schedule.repetitionRule?.longBreakDuration].compactMap { $0 }
            return schedule.consecutiveSkipLimit.map { (0...20).contains($0) } != false
                && intervals.allSatisfy { $0.isFinite && $0 > 0 && $0 <= 366 * 86_400 }
                && breaks.allSatisfy { $0.isFinite && $0 > 0 && $0 <= BreakSafety.maximumBreakDuration }
                && (0...100_000).contains(schedule.repetitionRule?.shortBreakCount ?? 0)
                && schedule.windows.allSatisfy { window in
                    (0...23).contains(window.startHour) && (0...23).contains(window.endHour)
                        && (0...59).contains(window.startMinute) && (0...59).contains(window.endMinute)
                }
        }
    }
}
