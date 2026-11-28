import Foundation

/// Merges a validated schedule file by identity without removing unrelated schedules.
public struct ScheduleImport: Equatable, Sendable {
    public let schedules: [Schedule]
    public let addedSchedules: [String]
    public let changedSchedules: [String]

    public var isEmpty: Bool { addedSchedules.isEmpty && changedSchedules.isEmpty }

    public init(current: [Schedule], imported: [Schedule]) throws {
        guard Set(imported.map(\.id)).count == imported.count else { throw ScheduleMutationFailure.duplicateID }
        let currentByID = Dictionary(current.map { ($0.id, $0) }) { first, _ in first }
        let importedByID = Dictionary(uniqueKeysWithValues: imported.map { ($0.id, $0) })
        let additions = imported.filter { currentByID[$0.id] == nil }
        schedules = current.map { importedByID[$0.id] ?? $0 } + additions
        addedSchedules = additions.map(\.name)
        changedSchedules = imported.filter { schedule in
            currentByID[schedule.id].map { $0 != schedule } ?? false
        }.map(\.name)
    }
}
