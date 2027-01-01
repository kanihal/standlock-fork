import Foundation
import Testing
@testable import Coordination
import Scheduling
import StandLockCore

/// A bedtime: 22:45-04:00, 15 minutes of work, then a five-hour break. Its hours hold only that
/// one break, so it belongs to the clock and time away must not push it back.
@Suite("Breaks tied to the clock")
@MainActor
struct ClockBreakTests {
    private let time = ManualCoordinatorClock()
    private let locker = MockLocker()
    private let schedule: Schedule = {
        var schedule = makeSchedule(breakInterval: 900, breakDuration: 18000)
        schedule.windows = [TimeWindow(startHour: 22, startMinute: 45, endHour: 4, endMinute: 0)]
        return schedule
    }()

    /// The manual clock opens on a Monday at 10:00; an hour past 24 is the next day.
    private func date(_ hour: Int, _ minute: Int) -> Date {
        let midnight = Calendar.current.startOfDay(for: Self.monday)
        return midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }
    private static let monday = ManualCoordinatorClock().clock.now()
    private func go(to hour: Int, _ minute: Int) {
        time.advance(date(hour, minute).timeIntervalSince(time.clock.now()))
    }
    private func make() -> BreakCoordinator {
        BreakCoordinator(scheduler: ScheduleEvaluator(), detector: MockDetector(), locker: locker, clock: time.clock)
    }
    private func start(restoring state: EnforcementState = EnforcementState(), away: TimeInterval? = nil) -> BreakCoordinator {
        let coordinator = make()
        coordinator.start(with: [schedule], preferences: AppPreferences(), restoring: state,
                          startupRecovery: away.map { .restarted($0) } ?? .preserveProgress)
        return coordinator
    }
    private func saved(_ coordinator: BreakCoordinator) throws -> EnforcementState {
        try JSONDecoder().decode(EnforcementState.self, from: JSONEncoder().encode(coordinator.captureEnforcementState()))
    }
    private func slot(_ coordinator: BreakCoordinator) -> Date? {
        coordinator.captureEnforcementState().pendingBreakDates[schedule.id]
    }

    /// Shut down at 22:53 with the countdown running, started again at 23:02.
    @Test func restartAfterTheBreakWasDueBlocksAMinuteLaterAndEndsOnTime() async throws {
        go(to: 22, 45)
        let first = start()
        go(to: 22, 53)
        let state = try saved(first)
        first.stop()

        go(to: 23, 2)
        let restarted = start(restoring: state, away: 240)
        defer { restarted.stop() }
        #expect(slot(restarted) == date(23, 3))
        go(to: 23, 3)
        #expect(await waitUntil { locker.isShowing })
        #expect(locker.lastDuration == date(28, 0).timeIntervalSince(date(23, 3)))
        go(to: 28, 0)
        #expect(await waitUntil { restarted.currentStatistics.breaksCompleted == 1 })
        #expect(!locker.isShowing)
        #expect(slot(restarted) == date(47, 0))
    }

    /// Hours away cover the break's length, but not the hours it is for.
    @Test(arguments: [(23, 2), (26, 0)])
    func startingLateAfterALongAbsenceStillBlocks(hour: Int, minute: Int) async throws {
        go(to: 16, 0)
        let first = start()
        let state = try saved(first)
        first.stop()

        go(to: hour, minute)
        let restarted = start(restoring: state, away: date(hour, minute).timeIntervalSince(date(16, 0)))
        defer { restarted.stop() }
        #expect(slot(restarted) == date(hour, minute + 1))
        go(to: hour, minute + 1)
        #expect(await waitUntil { locker.isShowing })
        #expect(locker.lastDuration == date(28, 0).timeIntervalSince(date(hour, minute + 1)))
    }

    @Test(arguments: [600.0, 30])
    func startingBeforeTheBreakIsDueKeepsItsTime(early: TimeInterval) {
        go(to: 23, 0)
        time.advance(-early)
        let coordinator = start()
        defer { coordinator.stop() }
        #expect(slot(coordinator) == date(23, 0))
    }

    /// Less than the warning minute is left, so there is nothing worth blocking.
    @Test func startingAsTheHoursEndWaitsForTheNextEvening() {
        go(to: 27, 59)
        let coordinator = start()
        defer { coordinator.stop() }
        #expect(slot(coordinator) == date(47, 0))
    }

    @Test(arguments: [(22, 55, 23, 0), (23, 5, 23, 6)])
    func lockingTheScreenDoesNotMoveTheBreak(hour: Int, minute: Int, dueHour: Int, dueMinute: Int) {
        go(to: 22, 45)
        let coordinator = start()
        defer { coordinator.stop() }
        go(to: 22, 50)
        coordinator.handleScreenLock()
        go(to: hour, minute)
        coordinator.handleScreenUnlock()
        #expect(slot(coordinator) == date(dueHour, dueMinute))
    }

    @Test func cancelledTerminationPromptDoesNotMoveTheBreak() {
        go(to: 22, 45)
        let coordinator = start()
        defer { coordinator.stop() }
        go(to: 22, 50)
        coordinator.suspendForTerminationPrompt()
        go(to: 22, 55)
        coordinator.resumeAfterTerminationPrompt()
        #expect(slot(coordinator) == date(23, 0))
    }

    /// Skipping is still allowed outside Strict, and buys an interval as it does elsewhere.
    @Test func skippingBuysAnIntervalThatALockDoesNotUndo() async {
        go(to: 22, 45)
        let coordinator = start()
        defer { coordinator.stop() }
        go(to: 22, 50)
        coordinator.skipNextBreak()
        #expect(slot(coordinator) == date(23, 5))
        coordinator.handleScreenLock()
        go(to: 22, 52)
        coordinator.handleScreenUnlock()
        #expect(slot(coordinator) == date(23, 5))

        go(to: 23, 5)
        #expect(await waitUntil { locker.isShowing })
        go(to: 23, 10)
        coordinator.skipActiveBreak()
        #expect(slot(coordinator) == date(23, 25))
    }

    /// The menu names the schedule being counted down to, not the first one in the list.
    @Test func nextScheduleIsTheOneWhoseBreakIsDue() async {
        var day = makeSchedule(breakInterval: 3300, breakDuration: 300)
        day.windows = [TimeWindow(startHour: 4, startMinute: 0, endHour: 22, endMinute: 45)]
        go(to: 21, 0)
        let coordinator = make()
        defer { coordinator.stop() }
        coordinator.start(with: [day, schedule], preferences: AppPreferences())
        #expect(coordinator.nextScheduleID == day.id)
        go(to: 21, 55)
        #expect(await waitUntil { locker.isShowing })
        #expect(coordinator.nextScheduleID == day.id)
        go(to: 22, 0)
        #expect(await waitUntil { !locker.isShowing })
        #expect(coordinator.nextScheduleID == schedule.id)
    }

    /// With no room left for another interval, the exit ends the break for the night.
    @Test func emergencyExitNearTheEndIsNotUndoneByALock() async {
        go(to: 22, 45)
        let coordinator = start()
        defer { coordinator.stop() }
        go(to: 23, 0)
        #expect(await waitUntil { locker.isShowing })
        go(to: 27, 50)
        coordinator.escapeActiveBreak()
        #expect(slot(coordinator) == date(47, 0))
        coordinator.handleScreenLock()
        go(to: 27, 52)
        coordinator.handleScreenUnlock()
        #expect(slot(coordinator) == date(47, 0))
    }

    /// An emergency exit leaves its full interval whatever happens in between, then the break
    /// returns for what is left of the hours.
    @Test func emergencyExitKeepsItsIntervalAcrossALockARestartAndMidnight() async throws {
        go(to: 22, 45)
        let first = start()
        go(to: 23, 0)
        #expect(await waitUntil { locker.isShowing })
        go(to: 23, 50)
        first.escapeActiveBreak()
        #expect(slot(first) == date(24, 5))

        first.handleScreenLock()
        go(to: 23, 52)
        first.handleScreenUnlock()
        #expect(slot(first) == date(24, 5))

        let state = try saved(first)
        first.stop()
        go(to: 23, 55)
        let restarted = start(restoring: state, away: 180)
        defer { restarted.stop() }
        #expect(slot(restarted) == date(24, 5))

        go(to: 24, 0)
        restarted.refreshDailyRollover()
        #expect(slot(restarted) == date(24, 5))

        go(to: 24, 5)
        #expect(await waitUntil { locker.isShowing })
        #expect(locker.lastDuration == date(28, 0).timeIntervalSince(date(24, 5)))
    }
}
