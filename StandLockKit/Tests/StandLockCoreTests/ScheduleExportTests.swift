import Foundation
import Testing
@testable import StandLockCore

@Suite("Schedule Export")
struct ScheduleExportTests {
    @Test func allScheduleValuesRoundTripWithoutPreferences() throws {
        var schedules = SettingsExportTests.fullSchedules()
        schedules[0].consecutiveSkipLimit = 0
        schedules[1].consecutiveSkipLimit = 20
        let data = try ScheduleExport(schedules: schedules).encoded()
        #expect(try ScheduleExport.decode(data).schedules == schedules)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["format", "version", "schedules"])
    }

    @Test func singleAndEmptyScheduleFilesRoundTrip() throws {
        for schedules in [[], Array(SettingsExportTests.fullSchedules().prefix(1))] {
            #expect(try ScheduleExport.decode(ScheduleExport(schedules: schedules).encoded()).schedules == schedules)
        }
    }

    private func edited(_ change: (inout [String: Any]) -> Void) throws -> Data {
        let data = try ScheduleExport(schedules: SettingsExportTests.fullSchedules()).encoded()
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        change(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test func rejectsOtherFiles() throws {
        for data in [Data("{}".utf8), Data([0xFF]), try SettingsExportTests.full().encoded()] {
            #expect(throws: ScheduleImportError.notScheduleFile) { try ScheduleExport.decode(data) }
        }
    }

    @Test func rejectsNewerVersions() throws {
        let data = try edited { $0["version"] = 2 }
        #expect(throws: ScheduleImportError.newerVersion) { try ScheduleExport.decode(data) }
    }

    @Test func rejectsTruncatedFiles() throws {
        let data = try ScheduleExport(schedules: SettingsExportTests.fullSchedules()).encoded()
        #expect(throws: ScheduleImportError.unreadable) { try ScheduleExport.decode(data.prefix(data.count / 2)) }
    }

    @Test func rejectsDuplicateIDs() throws {
        let data = try edited { object in
            var schedules = object["schedules"] as! [[String: Any]]
            schedules[1]["id"] = schedules[0]["id"]
            object["schedules"] = schedules
        }
        #expect(throws: ScheduleImportError.unreadable) { try ScheduleExport.decode(data) }
    }

    @Test(arguments: [0.0, -1.0, 1e30])
    func rejectsUnsafeIntervals(value: Double) throws {
        var schedules = SettingsExportTests.fullSchedules()
        schedules[0].breakInterval = value
        let data = try ScheduleExport(schedules: schedules).encoded()
        #expect(throws: ScheduleImportError.unreadable) { try ScheduleExport.decode(data) }
    }

    @Test(arguments: ["breakDuration", "intervalCycle", "repetitionRule", "windows", "consecutiveSkipLimit", "disciplineLevel"])
    func rejectsUnsafeScheduleFields(field: String) throws {
        let data = try edited { object in
            var schedules = object["schedules"] as! [[String: Any]]
            switch field {
            case "breakDuration": schedules[0][field] = 86_401
            case "intervalCycle": schedules[0][field] = [["duration": 0]]
            case "repetitionRule": schedules[0][field] = ["shortBreakCount": -1, "shortBreakDuration": 30, "longBreakDuration": 300]
            case "windows": schedules[0][field] = [["startHour": 24, "startMinute": 0, "endHour": 17, "endMinute": 0]]
            case "consecutiveSkipLimit": schedules[0][field] = 21
            default: schedules[0][field] = "unknown"
            }
            object["schedules"] = schedules
        }
        #expect(throws: ScheduleImportError.unreadable) { try ScheduleExport.decode(data) }
    }

    @Test func ignoresUnknownFields() throws {
        let data = try edited { $0["futureField"] = true }
        #expect(try ScheduleExport.decode(data).schedules == SettingsExportTests.fullSchedules())
    }
}
