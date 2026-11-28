import Foundation
import Testing
@testable import StandLockCore

@Suite("Schedule Import")
struct ScheduleImportTests {
    @Test func mergesByIDWhilePreservingUnrelatedSchedulesAndOrder() throws {
        let current = SettingsExportTests.fullSchedules()
        var updated = current[0]
        updated.name = "Updated work"
        updated.isEnabled = false
        let added = Schedule(name: "New", days: .weekends, windows: [], breakInterval: 1800, breakDuration: 300)
        let result = try ScheduleImport(current: current, imported: [added, updated])
        #expect(result.schedules == [updated] + Array(current.dropFirst()) + [added])
        #expect(result.addedSchedules == ["New"])
        #expect(result.changedSchedules == ["Updated work"])
        #expect(!result.isEmpty)
    }

    @Test func reimportDoesNotDuplicateSchedules() throws {
        let schedules = SettingsExportTests.fullSchedules()
        let result = try ScheduleImport(current: schedules, imported: schedules.reversed())
        #expect(result.schedules == schedules)
        #expect(result.isEmpty)
    }

    @Test func emptyFileLeavesSchedulesUnchanged() throws {
        let schedules = SettingsExportTests.fullSchedules()
        let result = try ScheduleImport(current: schedules, imported: [])
        #expect(result.schedules == schedules)
        #expect(result.isEmpty)
    }

    @Test func sameNameWithDifferentIDsAddsBoth() throws {
        let first = Schedule(name: "Work", days: .weekdays, windows: [], breakInterval: 1800, breakDuration: 300)
        let second = Schedule(name: "Work", days: .weekdays, windows: [], breakInterval: 3600, breakDuration: 600)
        let result = try ScheduleImport(current: [first], imported: [second])
        #expect(result.schedules == [first, second])
        #expect(result.addedSchedules == ["Work"])
        #expect(result.changedSchedules.isEmpty)
    }

    @Test func duplicateIncomingIDsAreRejected() {
        let schedule = SettingsExportTests.fullSchedules()[0]
        #expect(throws: ScheduleMutationFailure.duplicateID) {
            try ScheduleImport(current: [], imported: [schedule, schedule])
        }
    }

    @Test func mergedSchedulesPreserveEditingLocks() throws {
        let current = SettingsExportTests.fullSchedules()
        let locks = [current[0].id: ScheduleEditLockRecord()]
        let now = Date()
        let addition = Schedule(name: "New", days: .everyDay, windows: [], breakInterval: 1800, breakDuration: 300)
        let allowed = try ScheduleImport(current: current, imported: [addition])
        #expect(ScheduleEditPolicy.blockedIDs(current: current, incoming: allowed.schedules, locks: locks, at: now).isEmpty)
        var changed = current[0]
        changed.breakDuration = 60
        let blocked = try ScheduleImport(current: current, imported: [changed, addition])
        #expect(ScheduleEditPolicy.blockedIDs(current: current, incoming: blocked.schedules, locks: locks, at: now) == [current[0].id])
    }
}
