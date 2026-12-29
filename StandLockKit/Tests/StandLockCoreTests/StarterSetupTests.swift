import Foundation
import Testing
@testable import StandLockCore

@Suite("StarterSetup Tests")
struct StarterSetupTests {

    @Test func schedulesAreOffAndRunnable() {
        #expect(StarterSetup.schedules.count == 2)
        #expect(StarterSetup.schedules.allSatisfy { !$0.isEnabled && $0.days == .everyDay && $0.disciplineLevel == .strict })
        #expect(ScheduleValidation.areRunnable(StarterSetup.schedules))
    }

    @Test func pomodoroIsFiftyFiveFiveWithASevenMinuteLongBreak() {
        let pomodoro = StarterSetup.schedules[0]
        #expect(pomodoro.breakInterval == TimeInterval(55 * 60))
        #expect(pomodoro.repetitionRule == RepetitionRule(shortBreakCount: 2, shortBreakDuration: 300, longBreakDuration: 420))
    }

    @Test func sleepBreakRunsFromElevenToFour() {
        let sleep = StarterSetup.schedules[1]
        let window = sleep.windows[0]
        let breakStart = window.startHour * 60 + window.startMinute + Int(sleep.breakInterval / 60)
        #expect(breakStart == 23 * 60)
        #expect((breakStart + Int(sleep.breakDuration / 60)) % (24 * 60) == window.endHour * 60 + window.endMinute)
    }

    @Test func exactlyOneScheduleCoversEachMinuteOfTheDay() {
        for minute in 0..<(24 * 60) {
            let covering = StarterSetup.schedules.filter { schedule in
                schedule.windows.contains { $0.contains(hour: minute / 60, minute: minute % 60) }
            }
            #expect(covering.count == 1, "minute \(minute)")
        }
    }

    /// The form must open them without reporting an edit the user did not make.
    @Test func schedulesSurviveTheEditForm() {
        for schedule in StarterSetup.schedules {
            #expect(ScheduleDraft(schedule: schedule).build(existing: schedule) == schedule)
        }
    }

    @Test func preferencesChangeOnlyMicrophoneAndScene() {
        var stock = AppPreferences()
        stock.microphoneDetection = .ignore
        stock.menuScene = .hammock
        #expect(StarterSetup.preferences == stock)
    }
}
