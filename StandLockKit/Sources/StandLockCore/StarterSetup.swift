import Foundation

/// What a new install starts with. The schedules are off until the user turns them on.
public enum StarterSetup {
    /// The IDs are fixed so that importing a schedule file from another install updates these
    /// instead of adding copies.
    public static let schedules = [
        Schedule(
            id: UUID(uuidString: "1B71135E-D264-41AB-A7E1-1A1125A21C7B")!,
            name: "55/5 pomodoros", isEnabled: false,
            days: .everyDay,
            windows: [TimeWindow(startHour: 4, startMinute: 0, endHour: 22, endMinute: 45)],
            breakInterval: 55 * 60, breakDuration: 5 * 60,
            repetitionRule: RepetitionRule(shortBreakCount: 2, shortBreakDuration: 5 * 60, longBreakDuration: 7 * 60),
            disciplineLevel: .strict, progressiveEnforcement: true, consecutiveSkipLimit: 0
        ),
        // The window opens one interval early: the break itself runs 23:00-04:00.
        Schedule(
            id: UUID(uuidString: "C9961BD1-456C-4D3A-86E3-77181DC9C865")!,
            name: "sleep time", isEnabled: false,
            days: .everyDay,
            windows: [TimeWindow(startHour: 22, startMinute: 45, endHour: 4, endMinute: 0)],
            breakInterval: 15 * 60, breakDuration: 5 * 3600,
            disciplineLevel: .strict, progressiveEnforcement: true, consecutiveSkipLimit: 0
        ),
    ]

    public static let preferences = AppPreferences(microphoneDetection: .ignore, menuScene: .hammock)
}
