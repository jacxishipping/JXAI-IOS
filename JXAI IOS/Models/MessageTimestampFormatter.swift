import Foundation

enum MessageTimestampFormatter {
    static func string(
        for date: Date,
        relativeTo now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let dateStyle: Date.FormatStyle.DateStyle = calendar.isDate(date, inSameDayAs: now)
            ? .omitted
            : .abbreviated
        let style = Date.FormatStyle(
            date: dateStyle,
            time: .shortened,
            locale: locale,
            calendar: calendar,
            timeZone: calendar.timeZone
        )
        return date.formatted(style)
    }
}
