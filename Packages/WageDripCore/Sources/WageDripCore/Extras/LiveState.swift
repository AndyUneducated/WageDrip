import Foundation

/// What the Live Activity shows. The amount is pre-formatted because the Live Activity cannot
/// compute anything itself between updates.
///
/// Only today's amount, on every surface (Lock Screen, Dynamic Island, watch Smart Stack,
/// CarPlay), whatever periods the app itself shows: a glance should answer "what have I made today".
public struct LiveState: Codable, Hashable, Sendable {
    /// Today's amount, formatted in the display currency.
    public var todayText: String
    /// When these amounts were computed.
    public var asOf: Date
    /// End of work, only while working fixed hours.
    public var countdownEnd: Date?
    /// The day is settled: work has ended and the amounts will not change again today.
    public var isFinal: Bool

    public init(at date: Date, settings: Settings, engine: EarningsEngine, converter: DisplayConverter) {
        let snapshot = engine.snapshot(at: date)
        todayText = MoneyFormatter.string(converter.display(snapshot.today),
                                          currency: settings.displayCurrency, fractionDigits: 2)
        asOf = date
        let fixedHours = !(settings.flexEnabled && settings.payMode != .hourly)
        countdownEnd = snapshot.status == .working && fixedHours ? snapshot.workEnd : nil
        isFinal = snapshot.status == .afterWork
    }

    public static func staleDate(asOf: Date, threshold: TimeInterval) -> Date {
        asOf.addingTimeInterval(threshold)
    }
}

extension EarningsEngine {
    /// The next moment pay starts accruing, strictly after `date`, looking up to two weeks ahead.
    public func nextWorkStart(after date: Date, calendar: Calendar) -> Date? {
        var day = DayKey(date, calendar: calendar)
        for _ in 0..<15 {
            if isPaidDay(day),
               let start = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                                              hour: settings.workStart.hour, minute: settings.workStart.minute)),
               start > date {
                return start
            }
            day = day.adding(days: 1, calendar: calendar)
        }
        return nil
    }
}
