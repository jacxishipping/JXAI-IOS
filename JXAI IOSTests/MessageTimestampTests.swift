import Foundation
import Testing
@testable import JXAI_IOS

struct MessageTimestampFormatterTests {
    @Test func showsTimeOnlyForTodayAndDateForOlderMessages() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")

        let now = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 10, minute: 0))
        )
        let earlierToday = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 9, minute: 30))
        )
        let yesterday = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9, minute: 30))
        )

        let todayText = MessageTimestampFormatter.string(
            for: earlierToday,
            relativeTo: now,
            calendar: calendar,
            locale: locale
        )
        let olderText = MessageTimestampFormatter.string(
            for: yesterday,
            relativeTo: now,
            calendar: calendar,
            locale: locale
        )

        #expect(todayText.contains("9:30"))
        #expect(!todayText.contains("2026"))
        #expect(olderText.contains("9:30"))
        #expect(olderText.contains("2026"))
        #expect(todayText != olderText)
    }

    @Test func showMessageTimesDefaultsOffAndPersists() throws {
        let defaults = InferenceSettings()
        #expect(!defaults.showMessageTimes)

        let legacy = try JSONDecoder().decode(InferenceSettings.self, from: Data(#"{"temperature":0.4}"#.utf8))
        #expect(!legacy.showMessageTimes)

        var enabled = InferenceSettings()
        enabled.showMessageTimes = true
        let data = try JSONEncoder().encode(enabled)
        let decoded = try JSONDecoder().decode(InferenceSettings.self, from: data)
        #expect(decoded.showMessageTimes)
        #expect(decoded == enabled)
    }
}
