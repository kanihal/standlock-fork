import Foundation

public enum ScheduleFileReader {
    /// Reads at most one byte beyond the 1 MiB budget, even if the file grows or
    /// the URL has cached an earlier file size.
    public static func read(from url: URL) throws -> ScheduleExport {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 1_048_577) ?? Data()
        guard data.count <= 1_048_576 else { throw ScheduleImportError.unreadable }
        return try ScheduleExport.decode(data)
    }
}
