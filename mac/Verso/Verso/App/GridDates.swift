import Foundation

/// The days of photos as Photos says them under a title: "Nov 15, 2026", or "Nov 15 - 19, 2026" for several. A photo's
/// date is its own clock's, kept as UTC (ImmichDate), so it is written in UTC.
enum GridDates {
    private static let utc = TimeZone(identifier: "UTC")!

    static func range(from first: Date, to last: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        guard first < last, !calendar.isDate(first, inSameDayAs: last) else {
            return first.formatted(Date.FormatStyle(timeZone: utc).month(.abbreviated).day().year())
        }
        return (first..<last).formatted(Date.IntervalFormatStyle(timeZone: utc).month(.abbreviated).day().year())
    }
}
