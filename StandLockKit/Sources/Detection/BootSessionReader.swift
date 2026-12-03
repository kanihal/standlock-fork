import Foundation
import Darwin
import StandLockCore

/// Read-only Darwin APIs identifying the current boot, so a restart can be told from a relaunch.
public struct BootSessionReader: Sendable {
    public init() {}

    public func currentObservation() -> BootObservation? {
        currentBoot().map { BootObservation(boot: $0,
            continuousTime: Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000) }
    }

    public func currentBoot() -> SystemBoot? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return nil }
        let id = String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        var time = timeval()
        size = MemoryLayout<timeval>.size
        guard !id.isEmpty, sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return nil }
        return SystemBoot(id: id, startedAt: Date(timeIntervalSince1970:
            Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000))
    }
}
