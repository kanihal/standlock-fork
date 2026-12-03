import Foundation
import Testing
@testable import StandLockCore

@Suite("Adaptive settings")
struct AdaptiveSettingsTests {
    /// Time away is measured against each break's own length, so the old threshold is dropped.
    @Test func legacyIdleAndTimeAwaySettingsAreIgnored() throws {
        let preferences = try JSONDecoder().decode(AppPreferences.self,
            from: Data("{\"idleDetectionEnabled\":true,\"naturalBreakThresholdMinutes\":7}".utf8))
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences)) as? [String: Any])
        #expect(encoded["idleDetectionEnabled"] == nil)
        #expect(encoded["naturalBreakThresholdMinutes"] == nil)
    }

    @Test func capAndDetectionSettingRoundTripAndAppearInImportSummary() throws {
        var draft = ScheduleDraft(schedule: nil)
        draft.name = "Work"
        draft.progressiveEnforcement = true
        draft.consecutiveSkipLimit = 2
        let schedule = draft.build(existing: nil)
        #expect(ScheduleDraft(schedule: schedule).consecutiveSkipLimit == 2)
        let original = SettingsExport(preferences: AppPreferences(), schedules: [schedule], theme: nil, language: nil, showHelp: true)
        var changed = original
        changed.preferences.calendarLookAheadMinutes = 10
        let decoded = try SettingsExport.decode(changed.encoded())
        #expect(decoded == changed)
        #expect(SettingsImportSummary(current: original, imported: decoded).changedPages == [.detection])
    }

    @Test(arguments: [-1, 21]) func invalidCapCannotBeImported(_ cap: Int) throws {
        var draft = ScheduleDraft(schedule: nil)
        draft.name = "Work"
        var schedule = draft.build(existing: nil)
        schedule.consecutiveSkipLimit = cap
        let export = SettingsExport(preferences: AppPreferences(), schedules: [schedule], theme: nil, language: nil, showHelp: true)
        let data = try export.encoded()
        #expect(throws: SettingsImportError.unreadable) { try SettingsExport.decode(data) }
    }

    @Test func zeroCapSurvivesDraftAndSettingsRoundTrip() throws {
        var draft = ScheduleDraft(schedule: nil)
        draft.name = "No skips"
        draft.consecutiveSkipLimit = 0
        let schedule = draft.build(existing: nil)
        #expect(schedule.consecutiveSkipLimit == 0)
        #expect(ScheduleDraft(schedule: schedule).consecutiveSkipLimit == 0)
        let export = SettingsExport(preferences: AppPreferences(), schedules: [schedule], theme: nil, language: nil, showHelp: true)
        let restored = try SettingsExport.decode(export.encoded())
        #expect(restored.schedules.first?.consecutiveSkipLimit == 0)
    }
}
