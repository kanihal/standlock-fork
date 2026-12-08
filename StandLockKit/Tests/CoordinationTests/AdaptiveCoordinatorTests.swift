import Foundation
import Testing
@testable import Coordination
import StandLockCore
import Scheduling

@Suite("Adaptive coordinator")
@MainActor
struct AdaptiveCoordinatorTests {
    private func make(_ time: ManualCoordinatorClock, _ locker: MockLocker, schedules: [Schedule],
                      state: EnforcementState = EnforcementState()) -> BreakCoordinator {
        let result = BreakCoordinator(scheduler: ScheduleEvaluator(), detector: MockDetector(),
                                      locker: locker, clock: time.clock)
        result.start(with: schedules, preferences: AppPreferences(), restoring: state)
        return result
    }

    @Test func absenceShorterThanTheBreakPreservesEveryRemainingDeadline() {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let a = makeSchedule(breakInterval: 2700, breakDuration: 300)
        let b = makeSchedule(breakInterval: 3600, breakDuration: 300)
        let coordinator = make(time, locker, schedules: [a, b])
        time.advance(1200)
        coordinator.handleScreenLock()
        time.advance(30)
        coordinator.handleScreenUnlock()
        let slots = coordinator.captureEnforcementState().pendingBreakDates
        #expect(slots[a.id] == time.clock.now().addingTimeInterval(1500))
        #expect(slots[b.id] == time.clock.now().addingTimeInterval(2400))
        coordinator.stop()
    }

    /// When a break's own timer runs out the app locks the Mac, and the next work interval
    /// starts only once you unlock, however long you were away.
    @Test(arguments: [120.0, 600.0])
    func breakEndLocksTheScreenAndTheNextIntervalStartsAtUnlock(away: TimeInterval) async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let schedule = makeSchedule(breakInterval: 3300, breakDuration: 300)
        let coordinator = make(time, locker, schedules: [schedule])
        var lockRequests = 0
        coordinator.onBreakTimeUp = { lockRequests += 1 }
        time.advance(3300)
        #expect(await waitUntil { locker.isShowing })
        time.advance(300)
        #expect(await waitUntil { lockRequests == 1 })
        #expect(!locker.isShowing)
        coordinator.handleScreenLock()
        time.advance(away)
        coordinator.handleScreenUnlock()
        #expect(coordinator.captureEnforcementState().pendingBreakDates[schedule.id]
            == time.clock.now().addingTimeInterval(3300))
        #expect(lockRequests == 1)
        coordinator.stop()
    }

    /// A break whose time passed while you were already away ends when you unlock; locking
    /// again then would shut you out right after logging in.
    @Test func breakFinishedWhileAwayDoesNotLockAgain() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let schedule = makeSchedule(breakInterval: 100, breakDuration: 300)
        let coordinator = make(time, locker, schedules: [schedule])
        var lockRequests = 0
        coordinator.onBreakTimeUp = { lockRequests += 1 }
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        coordinator.handleScreenLock()
        time.advance(400)
        coordinator.handleScreenUnlock()
        #expect(coordinator.currentStatistics.breaksCompleted == 1)
        for _ in 0..<20 { await Task.yield() }
        #expect(lockRequests == 0)
        coordinator.stop()
    }

    /// The screen locked five idle minutes after a long break and stayed locked for 6 min 48 s.
    /// That rest restarts the countdown but is not one of the two short breaks before a long one.
    @Test func lockAfterALongBreakDoesNotUseUpAShortBreak() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let schedule = makeSchedule(breakInterval: 3300, repetitionRule:
            RepetitionRule(shortBreakCount: 2, shortBreakDuration: 300, longBreakDuration: 900))
        let coordinator = make(time, locker, schedules: [schedule],
                               state: EnforcementState(repetitionIndices: [schedule.id: 2]))
        time.advance(3300)
        #expect(await waitUntil { locker.isShowing })
        #expect(locker.lastDuration == 900)
        time.advance(900)
        #expect(await waitUntil { coordinator.currentStatistics.breaksCompleted == 1 })
        time.advance(300)
        coordinator.handleScreenLock()
        time.advance(408)
        coordinator.handleScreenUnlock()
        let state = coordinator.captureEnforcementState()
        #expect(state.repetitionIndices[schedule.id] == 0)
        #expect(state.pendingBreakDates[schedule.id] == time.clock.now().addingTimeInterval(3300))
        #expect(coordinator.currentStatistics.breaksCompleted == 1)
        coordinator.stop()
    }

    @Test(arguments: [299.0, 300.0, 600.0])
    func theBreaksOwnLengthDeterminesReset(duration: TimeInterval) {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 2700, breakDuration: 300, progressiveEnforcement: true)
        var disabled = makeSchedule(breakDuration: 300)
        disabled.isEnabled = false
        let disabledID = disabled.id
        let initial = EnforcementState(escalationTiers: [schedule.id: 2, disabledID: 2],
            consecutiveDismissalCounts: [schedule.id: 2, disabledID: 2])
        let coordinator = make(time, MockLocker(), schedules: [schedule, disabled], state: initial)
        time.advance(1200)
        coordinator.handleScreenLock()
        time.advance(duration)
        coordinator.handleScreenUnlock()
        let state = coordinator.captureEnforcementState()
        #expect(state.pendingBreakDates[schedule.id] == time.clock.now().addingTimeInterval(duration >= 300 ? 2700 : 1500))
        #expect(state.consecutiveDismissalCounts[disabledID] == (duration >= 300 ? nil : 2))
        #expect(state.dailyBreakCounts[schedule.id, default: 0] == 0)
        coordinator.stop()
    }

    /// Six minutes locked during a fifteen-minute break leaves nine to go; the break is done
    /// only once its own time has passed.
    @Test(arguments: [360.0, 900.0])
    func lockDuringABreakIsMeasuredAgainstItsTimeLeft(away: TimeInterval) async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let schedule = makeSchedule(breakInterval: 100, breakDuration: 900)
        let coordinator = make(time, locker, schedules: [schedule])
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        coordinator.handleScreenLock()
        time.advance(away)
        coordinator.handleScreenUnlock()
        #expect(locker.isShowing == (away < 900))
        if away < 900 { #expect(locker.lastDuration == 540) }
        #expect(coordinator.currentStatistics.breaksCompleted == (away < 900 ? 0 : 1))
        coordinator.stop()
    }

    @Test func wakeDoesNotResumeBeforeUnlock() {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 2700)
        let coordinator = make(time, MockLocker(), schedules: [schedule])
        coordinator.handleScreenLock()
        coordinator.handleSystemSleep()
        time.advance(600)
        coordinator.handleSystemWake()
        #expect(!coordinator.canSkipNextBreak)
        coordinator.handleScreenUnlock()
        #expect(coordinator.canSkipNextBreak)
        let slots = coordinator.captureEnforcementState().pendingBreakDates
        coordinator.handleScreenUnlock()
        #expect(coordinator.captureEnforcementState().pendingBreakDates == slots)
        coordinator.stop()
    }

    @Test func activeBreakResumesSameIdentityAndCompletesWhileLocked() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let schedule = makeSchedule(breakInterval: 100, breakDuration: 60)
        let coordinator = make(time, locker, schedules: [schedule])
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        let id = locker.lastBreakID
        coordinator.handleScreenLock()
        time.advance(30)
        coordinator.handleScreenUnlock()
        #expect(locker.lastBreakID == id)
        #expect(locker.lastDuration == 30)
        #expect(coordinator.captureEnforcementState().cycleIndices[schedule.id] == 1)
        coordinator.handleScreenLock()
        time.advance(30)
        coordinator.handleScreenUnlock()
        #expect(!locker.isShowing)
        #expect(coordinator.captureEnforcementState().pendingBreakDates[schedule.id] == time.clock.now().addingTimeInterval(100))
        coordinator.stop()
    }

    @Test func postponedBreakIsSatisfiedOnceByNaturalRest() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let schedule = makeSchedule(breakInterval: 100)
        let coordinator = make(time, locker, schedules: [schedule])
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        coordinator.postponeActiveBreak()
        coordinator.handleScreenLock()
        time.advance(300)
        coordinator.handleScreenUnlock()
        let state = coordinator.captureEnforcementState()
        #expect(state.postponedScheduleID == nil)
        #expect(state.dailyBreakCounts[schedule.id] == 1)
        #expect(state.cycleIndices[schedule.id] == 1)
        #expect(!locker.isShowing)
        coordinator.stop()
    }

    @Test func manualPauseSurvivesAnAbsence() async {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 100)
        let coordinator = make(time, MockLocker(), schedules: [schedule])
        coordinator.pause(for: 600)
        coordinator.handleScreenLock()
        time.advance(300)
        coordinator.handleScreenUnlock()
        #expect(!coordinator.canSkipNextBreak)
        time.advance(300)
        #expect(await waitUntil { coordinator.canSkipNextBreak })
        coordinator.stop()
    }

    @Test func suspendedRuntimeSurvivesCoordinatorRebuild() {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 2700, breakDuration: 300)
        let first = make(time, MockLocker(), schedules: [schedule])
        time.advance(1200)
        first.handleScreenLock()
        let state = first.captureEnforcementState()
        first.stop()
        let rebuilt = make(time, MockLocker(), schedules: [schedule], state: state)
        time.advance(30)
        rebuilt.handleScreenUnlock()
        #expect(rebuilt.captureEnforcementState().pendingBreakDates[schedule.id] == time.clock.now().addingTimeInterval(1500))
        rebuilt.stop()
    }

    @Test(arguments: DisciplineLevel.allCases)
    func mixedDismissalsHitCapAndCompletionRestoresIt(level: DisciplineLevel) async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(level: level, breakInterval: 100, breakDuration: 600, progressiveEnforcement: true)
        schedule.consecutiveSkipLimit = 2
        let coordinator = make(time, locker, schedules: [schedule])
        if level == .strict {
            time.advance(100)
            #expect(await waitUntil { locker.isShowing })
            coordinator.escapeActiveBreak(expectedBreakID: locker.lastBreakID)
        } else {
            coordinator.skipNextBreak(expectedSlotID: coordinator.pendingSlotID)
        }
        let next = coordinator.captureEnforcementState().pendingBreakDates[schedule.id]!
        time.advance(next.timeIntervalSince(time.clock.now()))
        #expect(await waitUntil { locker.isShowing })
        let oldID = locker.lastBreakID
        coordinator.escapeActiveBreak(expectedBreakID: oldID)
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        let state = coordinator.captureEnforcementState()
        #expect(!locker.lastAvailability.emergencyEscapeAllowed)
        coordinator.skipActiveBreak(expectedBreakID: locker.lastBreakID)
        coordinator.escapeActiveBreak(expectedBreakID: locker.lastBreakID)
        #expect(locker.isShowing)
        #expect(coordinator.captureEnforcementState().consecutiveDismissalCounts == state.consecutiveDismissalCounts)
        coordinator.completeActiveBreak(expectedBreakID: oldID)
        #expect(locker.isShowing)
        coordinator.completeActiveBreak(expectedBreakID: locker.lastBreakID)
        #expect(coordinator.captureEnforcementState().consecutiveDismissalCounts[schedule.id] == 0)
        #expect(coordinator.canSkipNextBreak == (level != .strict))
        coordinator.stop()
    }

    @Test func staleMenuSlotCannotSpendAllowance() {
        let time = ManualCoordinatorClock()
        var schedule = makeSchedule(breakInterval: 100, progressiveEnforcement: true)
        schedule.consecutiveSkipLimit = 2
        let coordinator = make(time, MockLocker(), schedules: [schedule])
        let old = coordinator.pendingSlotID
        coordinator.skipNextBreak(expectedSlotID: old)
        coordinator.skipNextBreak(expectedSlotID: old)
        #expect(coordinator.captureEnforcementState().consecutiveDismissalCounts[schedule.id] == 1)
        coordinator.stop()
    }

    @Test func lifetimeCountSurvivesMidnightAndJSON() throws {
        let id = UUID()
        var state = EnforcementState(dailyBreakCounts: [id: 3], escalationTiers: [id: 2],
                                     consecutiveDismissalCounts: [id: 2])
        state.resetDailyCounters()
        let decoded = try JSONDecoder().decode(EnforcementState.self, from: JSONEncoder().encode(state))
        #expect(decoded.consecutiveDismissalCounts[id] == 2)
        #expect(decoded.dailyBreakCounts.isEmpty)
        #expect(try JSONDecoder().decode(EnforcementState.self, from: Data("{}".utf8)).consecutiveDismissalCounts.isEmpty)
    }

    @Test func deletingAnActiveScheduleDoesNotStrandOtherSchedules() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let a = makeSchedule(breakInterval: 100, breakDuration: 600)
        let b = makeSchedule(breakInterval: 200)
        let first = make(time, locker, schedules: [a, b])
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        let state = first.captureEnforcementState()
        first.stop()
        let next = make(time, locker, schedules: [b], state: state)
        #expect(next.captureEnforcementState().pendingBreakDates[b.id] != nil)
        #expect(next.canSkipNextBreak)
        next.stop()
    }

    @Test func liveCapChangesDoNotRecreateTheOverlay() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(breakInterval: 100, breakDuration: 600, progressiveEnforcement: true)
        let state = EnforcementState(consecutiveDismissalCounts: [schedule.id: 2])
        let coordinator = make(time, locker, schedules: [schedule], state: state)
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        let id = locker.lastBreakID
        locker.showOverlayCalled = false
        schedule.consecutiveSkipLimit = 2
        coordinator.updateEnforcementSettings(for: schedule)
        #expect(!locker.lastAvailability.emergencyEscapeAllowed)
        #expect(!locker.showOverlayCalled)
        #expect(locker.lastBreakID == id)
        schedule.consecutiveSkipLimit = 3
        coordinator.updateEnforcementSettings(for: schedule)
        #expect(locker.lastAvailability.emergencyEscapeAllowed)
        coordinator.stop()
    }

    @Test func capChangedWhileWorkIsPendingAppliesToTheNextBreak() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(breakInterval: 100, breakDuration: 600, progressiveEnforcement: true)
        let coordinator = make(time, locker, schedules: [schedule],
            state: EnforcementState(consecutiveDismissalCounts: [schedule.id: 2]))
        schedule.consecutiveSkipLimit = 2
        coordinator.updateEnforcementSettings(for: schedule)
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        #expect(!locker.lastAvailability.emergencyEscapeAllowed)
        coordinator.escapeActiveBreak(expectedBreakID: locker.lastBreakID)
        #expect(locker.isShowing)
        coordinator.stop()
    }

    @Test func capChangedDuringPostponeAppliesOnReturn() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(breakInterval: 100, breakDuration: 600, progressiveEnforcement: true)
        let coordinator = make(time, locker, schedules: [schedule],
            state: EnforcementState(consecutiveDismissalCounts: [schedule.id: 2]))
        time.advance(100)
        #expect(await waitUntil { locker.isShowing })
        var returnArmed = false
        let listener = Task {
            for await event in coordinator.events {
                if case .nextBreakScheduled(let date) = event, date > time.clock.now() { returnArmed = true }
            }
        }
        coordinator.postponeActiveBreak()
        schedule.consecutiveSkipLimit = 2
        coordinator.updateEnforcementSettings(for: schedule)
        for _ in 0..<20 { await Task.yield() }
        time.advance(10)
        #expect(await waitUntil { returnArmed })
        time.advance(120)
        #expect(await waitUntil { locker.isShowing })
        #expect(!locker.lastAvailability.emergencyEscapeAllowed)
        coordinator.stop()
        listener.cancel()
    }

    @Test func disabledPostponedBreakCannotBecomeAnotherSchedulesBreak() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let a = makeSchedule(breakInterval: 30, breakDuration: 60)
        let b = makeSchedule(breakInterval: 200, breakDuration: 120)
        let first = make(time, locker, schedules: [a, b])
        time.advance(30)
        #expect(await waitUntil { locker.isShowing })
        let id = locker.lastBreakID
        first.postponeActiveBreak()
        let state = first.captureEnforcementState()
        first.stop()
        let next = make(time, locker, schedules: [b], state: state)
        time.advance(200)
        #expect(await waitUntil { locker.isShowing })
        #expect(locker.lastBreakID != id)
        #expect(locker.lastDuration == 120)
        next.stop()
    }

    @Test func completedBreakIsCreditedAfterItsWindowEnds() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(breakInterval: 30, breakDuration: 60, progressiveEnforcement: true)
        schedule.windows = [TimeWindow(startHour: 10, startMinute: 0, endHour: 10, endMinute: 2)]
        let coordinator = make(time, locker, schedules: [schedule],
            state: EnforcementState(consecutiveDismissalCounts: [schedule.id: 2]))
        time.advance(30)
        #expect(await waitUntil { locker.isShowing })
        coordinator.handleScreenLock()
        time.advance(90)
        coordinator.handleScreenUnlock()
        #expect(coordinator.captureEnforcementState().consecutiveDismissalCounts[schedule.id] == 0)
        #expect(!locker.isShowing)
        coordinator.stop()
    }

    @Test func postponedBreakDoesNotAppearOutsideItsWindow() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(breakInterval: 30, breakDuration: 120)
        schedule.windows = [TimeWindow(startHour: 10, startMinute: 0, endHour: 10, endMinute: 2)]
        let coordinator = make(time, locker, schedules: [schedule])
        time.advance(30)
        #expect(await waitUntil { locker.isShowing })
        coordinator.postponeActiveBreak()
        coordinator.handleScreenLock()
        time.advance(90)
        coordinator.handleScreenUnlock()
        for _ in 0..<20 { await Task.yield() }
        time.advance(10)
        for _ in 0..<20 { await Task.yield() }
        time.advance(120)
        for _ in 0..<20 { await Task.yield() }
        #expect(!locker.isShowing)
        #expect(coordinator.captureEnforcementState().postponedScheduleID == schedule.id)
        coordinator.stop()
    }

    @Test func overnightRestClearsDisabledStreaksWithoutInventingACompletion() async {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 2700, dailyBreakCap: 1)
        var disabled = makeSchedule()
        disabled.isEnabled = false
        let state = EnforcementState(dailyBreakCounts: [schedule.id: 1],
            consecutiveDismissalCounts: [schedule.id: 2, disabled.id: 2])
        let coordinator = make(time, MockLocker(), schedules: [schedule, disabled], state: state)
        var completed = false
        let listener = Task {
            for await event in coordinator.events {
                if case .breakCompleted = event { completed = true }
            }
        }
        coordinator.handleScreenLock()
        time.advance(86_400)
        coordinator.handleScreenUnlock()
        for _ in 0..<20 { await Task.yield() }
        #expect(!completed)
        #expect(coordinator.captureEnforcementState().consecutiveDismissalCounts.isEmpty)
        #expect(coordinator.captureEnforcementState().dailyBreakCounts.isEmpty)
        #expect(coordinator.canSkipNextBreak)
        coordinator.stop()
        listener.cancel()
    }

    @Test func naturalRestCannotCreditADormantEventToAnotherOwner() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        let a = makeSchedule(breakInterval: 30, breakDuration: 60)
        let b = makeSchedule(breakInterval: 200, breakDuration: 120)
        let first = make(time, locker, schedules: [a, b])
        time.advance(30)
        #expect(await waitUntil { locker.isShowing })
        first.postponeActiveBreak()
        let state = first.captureEnforcementState()
        first.stop()
        let next = make(time, locker, schedules: [b], state: state)
        var completions: [BreakEvent] = []
        let listener = Task {
            for await event in next.events {
                if case .breakCompleted(let completed) = event { completions.append(completed) }
            }
        }
        next.handleScreenLock()
        time.advance(300)
        next.handleScreenUnlock()
        for _ in 0..<20 { await Task.yield() }
        #expect(completions.isEmpty)
        next.stop()
        listener.cancel()
    }

    @Test func permissionDowngradeAppliesToARestoredActiveBreak() async {
        let time = ManualCoordinatorClock()
        let locker = MockLocker()
        var schedule = makeSchedule(level: .strict, breakInterval: 30, breakDuration: 600)
        let first = make(time, locker, schedules: [schedule])
        time.advance(30)
        #expect(await waitUntil { locker.isShowing })
        let id = locker.lastBreakID
        let state = first.captureEnforcementState()
        first.stop()
        schedule.disciplineLevel = .firm
        let rebuilt = make(time, locker, schedules: [schedule], state: state)
        #expect(locker.lastBreakID == id)
        #expect(locker.lastLevel == .firm)
        rebuilt.stop()
    }
}
