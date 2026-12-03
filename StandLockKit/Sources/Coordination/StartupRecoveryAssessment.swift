import Foundation
import StandLockCore

/// Time away across a restart: the clock after the restart minus the last saved checkpoint.
public enum StartupRecoveryAssessment: Equatable, Sendable {
    case preserveProgress
    case restarted(TimeInterval)

    public static func assess(checkpoint: CoordinatorCheckpoint, current: BootObservation?, now: Date) -> Self {
        // The same boot is a crash or quit, not time away; a quit before a restart leaves the
        // time the Mac kept running unknown; a save after this boot means the clock is wrong.
        guard let current, let saved = checkpoint.observation?.boot ?? checkpoint.exit?.boot,
              saved.id != current.boot.id, checkpoint.savedAt < current.boot.startedAt,
              checkpoint.exit.map({ [.shutdown, .restart, .logout].contains($0.reason) }) ?? true
        else { return .preserveProgress }
        // A break on screen is saved every few seconds; otherwise the last save can be one
        // heartbeat old, and that heartbeat may have been work.
        let onBreak = checkpoint.enforcement.recovery?.breaks.values.contains { !$0.isPostponed } == true
        let away = now.timeIntervalSince(checkpoint.savedAt) - (onBreak ? 0 : ActivityCheckpointCadence.interval)
        return away.isFinite && away > 0 ? .restarted(away) : .preserveProgress
    }
}
