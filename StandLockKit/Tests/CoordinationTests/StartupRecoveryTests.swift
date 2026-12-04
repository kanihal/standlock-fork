import Foundation
import Testing
@testable import Coordination
import Scheduling
import StandLockCore

@Suite("Restart recovery")
@MainActor
struct StartupRecoveryTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)
    private let rule = RepetitionRule(shortBreakCount: 2, shortBreakDuration: 300, longBreakDuration: 900)
    private func date(_ seconds: Double) -> Date { origin.addingTimeInterval(seconds) }
    private func observation(_ id: String, boot: Double, elapsed: Double) -> BootObservation {
        BootObservation(boot: SystemBoot(id: id, startedAt: date(boot)), continuousTime: elapsed)
    }
    /// Saved at 10_000 in boot "old".
    private func checkpoint(_ enforcement: EnforcementState = EnforcementState()) -> CoordinatorCheckpoint {
        CoordinatorCheckpoint(enforcement: enforcement, statistics: BreakStatistics(),
            savedAt: date(10_000), observation: observation("old", boot: 0, elapsed: 10_000))
    }
    /// The app launches in boot "new" at `now`, a minute after the Mac started.
    private func assess(_ checkpoint: CoordinatorCheckpoint, now: Double, boot: String = "new") -> StartupRecoveryAssessment {
        StartupRecoveryAssessment.assess(checkpoint: checkpoint,
            current: observation(boot, boot: now - 60, elapsed: 60), now: date(now))
    }
    private func onScreen(_ schedule: Schedule, duration: TimeInterval = 900, left: TimeInterval,
                          postponed: Bool = false) -> EnforcementState {
        let event = BreakEvent(scheduledAt: Date(), duration: duration, level: .gentle, scheduleId: schedule.id)
        return EnforcementState(repetitionIndices: [schedule.id: 2], postponedScheduleID: postponed ? schedule.id : nil,
            recovery: BreakRecoveryState(breaks: [schedule.id: InterruptedBreak(event: event,
                remainingDuration: left, isPostponed: postponed)], ownerScheduleID: schedule.id))
    }
    private func restart(_ schedules: [Schedule], _ state: EnforcementState, away: TimeInterval,
                         time: ManualCoordinatorClock = ManualCoordinatorClock()) -> (BreakCoordinator, MockLocker) {
        let locker = MockLocker()
        let coordinator = BreakCoordinator(scheduler: ScheduleEvaluator(), detector: MockDetector(), locker: locker, clock: time.clock)
        coordinator.start(with: schedules, preferences: AppPreferences(), restoring: state, startupRecovery: .restarted(away))
        return (coordinator, locker)
    }

    // MARK: Time away

    @Test func breakOnScreenCountsTheWholeGapAndWorkAllowsOneHeartbeat() {
        let schedule = makeSchedule()
        #expect(assess(checkpoint(onScreen(schedule, left: 600)), now: 11_000) == .restarted(1000))
        #expect(assess(checkpoint(onScreen(schedule, left: 600, postponed: true)), now: 11_000) == .restarted(700))
        #expect(assess(checkpoint(), now: 11_000) == .restarted(700))
        #expect(assess(checkpoint(), now: 10_200) == .preserveProgress)
    }

    @Test func sameBootIsACrashOrQuitNotTimeAway() {
        #expect(assess(checkpoint(), now: 30_000, boot: "old") == .preserveProgress)
    }

    @Test(arguments: [SystemTerminationReason.shutdown, .restart, .logout, .ordinaryQuit, .systemQuitAll, .relaunch])
    func onlyLeavingTheMacCountsAfterAnExitRecord(reason: SystemTerminationReason) {
        var saved = checkpoint()
        saved.exit = SystemExitRecord(reason: reason, requestedAt: date(10_000), boot: SystemBoot(id: "old", startedAt: date(0)))
        let leftMac = [.shutdown, .restart, .logout].contains(reason)
        #expect(assess(saved, now: 11_000) == (leftMac ? .restarted(700) : .preserveProgress))
        saved.observation = nil
        #expect(assess(saved, now: 11_000) == (leftMac ? .restarted(700) : .preserveProgress))
    }

    @Test func implausibleClockOrMissingBootPreservesProgress() {
        var saved = checkpoint()
        saved.savedAt = date(10_990)
        #expect(assess(saved, now: 11_000) == .preserveProgress)
        saved = checkpoint()
        saved.observation = nil
        #expect(assess(saved, now: 11_000) == .preserveProgress)
        #expect(StartupRecoveryAssessment.assess(checkpoint: checkpoint(), current: nil, now: date(11_000)) == .preserveProgress)
    }

    // MARK: Breaks owed at the save

    /// Power held down during a long break: the time away must finish it, not show it again.
    @Test func poweredOffLongBreakIsNotShownAgain() {
        let schedule = makeSchedule(breakInterval: 3300, repetitionRule: rule)
        let saved = checkpoint(onScreen(schedule, left: 840))
        let assessment = assess(saved, now: 11_000)
        #expect(assessment == .restarted(1000))
        let (restored, locker) = restart([schedule], saved.enforcement, away: 1000)
        #expect(!locker.isShowing)
        #expect(restored.captureEnforcementState().repetitionIndices[schedule.id] == 0)
        #expect(restored.currentStatistics.breaksCompleted == 1)
        restored.stop()
    }

    /// Ten minutes of a long break on screen and six minutes off: the break's time has passed,
    /// so it counts as the long break and the cycle restarts.
    @Test func longBreakFinishedByTimeAwayRestartsTheCycle() {
        let schedule = makeSchedule(breakInterval: 3300, repetitionRule: rule)
        let (coordinator, locker) = restart([schedule], onScreen(schedule, left: 300), away: 360)
        #expect(!locker.isShowing)
        #expect(coordinator.captureEnforcementState().repetitionIndices[schedule.id] == 0)
        #expect(coordinator.currentStatistics.breaksCompleted == 1)
        coordinator.stop()
    }

    @Test(arguments: [200.0, 300.0])
    func postponedBreakIsDoneOnlyOnceTimeAwayCoversIt(away: TimeInterval) {
        let schedule = makeSchedule(breakInterval: 1800, breakDuration: 300)
        let (coordinator, _) = restart([schedule], onScreen(schedule, duration: 300, left: 300, postponed: true), away: away)
        #expect(coordinator.captureEnforcementState().postponedScheduleID == (away < 300 ? schedule.id : nil))
        #expect(coordinator.currentStatistics.breaksCompleted == (away < 300 ? 0 : 1))
        coordinator.stop()
    }

    // MARK: Nothing owed at the save

    @Test(arguments: [240.0, 360.0])
    func upcomingCountdownRestartsOnceTimeAwayCoversTheBreak(away: TimeInterval) {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 1800, breakDuration: 300)
        let state = EnforcementState(dailyBreakCounts: [schedule.id: 1],
            recovery: BreakRecoveryState(remainingWork: [schedule.id: 600], ownerScheduleID: schedule.id))
        let (coordinator, _) = restart([schedule], state, away: away, time: time)
        let next = coordinator.captureEnforcementState().pendingBreakDates[schedule.id]
        #expect(next == time.clock.now().addingTimeInterval(away < 300 ? 600 : 1800))
        #expect(coordinator.currentStatistics.breaksCompleted == 0)
        coordinator.stop()
    }

    @Test(arguments: [600.0, 7200.0])
    func longBreakNextIsReplacedOnlyByALongEnoughAbsence(away: TimeInterval) async {
        let time = ManualCoordinatorClock()
        let schedule = makeSchedule(breakInterval: 100, intervalCycle: [.init(duration: 100), .init(duration: 200)],
                                    repetitionRule: rule)
        let state = EnforcementState(dailyBreakCounts: [schedule.id: 4], cycleIndices: [schedule.id: 1],
            repetitionIndices: [schedule.id: 2], consecutiveDismissalCounts: [schedule.id: 2],
            recovery: BreakRecoveryState(remainingWork: [schedule.id: 30], ownerScheduleID: schedule.id))
        let locker = MockLocker()
        let coordinator = BreakCoordinator(scheduler: ScheduleEvaluator(), detector: MockDetector(), locker: locker, clock: time.clock)
        coordinator.start(with: [schedule], preferences: AppPreferences(), restoring: state, startupRecovery: .restarted(away))
        // A rest as long as the long break restarts the cycle and the countdown, but is not
        // counted as a break: the next work block is the one after the interrupted one.
        let rested = away >= 900
        let snapshot = coordinator.captureEnforcementState()
        #expect(snapshot.repetitionIndices[schedule.id] == (rested ? 0 : 2))
        #expect(snapshot.dailyBreakCounts[schedule.id] == 4)
        #expect(snapshot.consecutiveDismissalCounts[schedule.id] == (rested ? nil : 2))
        #expect(snapshot.pendingBreakDates[schedule.id] == time.clock.now().addingTimeInterval(rested ? 200 : 30))
        #expect(coordinator.currentStatistics.breaksCompleted == 0)
        time.advance(rested ? 200 : 30)
        #expect(await waitUntil { locker.isShowing })
        #expect(locker.lastDuration == (rested ? 300 : 900))
        coordinator.stop()
    }
}
