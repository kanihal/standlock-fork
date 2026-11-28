import Foundation
import Testing
@testable import StandLockCore

@Suite("Schedule File Reader")
struct ScheduleFileReaderTests {
    @Test func readsFilesAndRejectsOversizedInput() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let schedules = SettingsExportTests.fullSchedules()
        var data = try ScheduleExport(schedules: schedules).encoded()
        data.append(Data(repeating: 0x20, count: 1_048_576 - data.count))
        try data.write(to: file)
        #expect(try ScheduleFileReader.read(from: file).schedules == schedules)
        let link = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: link) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(try ScheduleFileReader.read(from: link).schedules == schedules)
        data.append(0x20)
        try data.write(to: file)
        #expect(throws: ScheduleImportError.unreadable) { try ScheduleFileReader.read(from: file) }
        #expect(throws: ScheduleImportError.unreadable) { try ScheduleFileReader.read(from: link) }
    }
}
