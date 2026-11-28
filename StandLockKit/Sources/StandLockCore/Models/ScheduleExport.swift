import Foundation

/// A portable schedule-only file, without preferences, history or editing-lock records.
public struct ScheduleExport: Codable, Sendable, Equatable {
    public static let formatIdentifier = "com.yagizdokumaci.standlock.schedules"
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var schedules: [Schedule]

    public init(schedules: [Schedule]) {
        format = Self.formatIdentifier
        version = Self.currentVersion
        self.schedules = schedules
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Validates the whole file before a caller can apply any schedule.
    public static func decode(_ data: Data) throws -> ScheduleExport {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else {
            throw data.range(of: Data("\"\(formatIdentifier)\"".utf8)) == nil
                ? ScheduleImportError.notScheduleFile : ScheduleImportError.unreadable
        }
        guard header.format == formatIdentifier, let version = header.version, version >= 1
        else { throw ScheduleImportError.notScheduleFile }
        guard version <= currentVersion else { throw ScheduleImportError.newerVersion }
        guard let export = try? decoder.decode(Self.self, from: data),
              ScheduleValidation.areRunnable(export.schedules)
        else { throw ScheduleImportError.unreadable }
        return export
    }

    private struct Header: Decodable {
        var format: String?
        var version: Int?
    }
}

public enum ScheduleImportError: Error, Equatable, Sendable {
    case notScheduleFile
    case newerVersion
    case unreadable
}
