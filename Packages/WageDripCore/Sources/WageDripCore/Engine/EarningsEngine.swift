import Foundation

public enum WorkStatus: Sendable, Equatable {
    case beforeWork, working, afterWork, flexEvening, restDay
}

/// Earnings at one instant. All amounts are gross, in the pay currency.
public struct EarningsSnapshot: Equatable, Sendable {
    public var today: Decimal
    public var month: Decimal
    public var year: Decimal
    /// What the whole day pays.
    public var dayTotal: Decimal
    public var status: WorkStatus
    /// Nil on rest days.
    public var workStart: Date?
    public var workEnd: Date?

    public func amount(for period: Period) -> Decimal {
        switch period {
        case .today: today
        case .month: month
        case .year: year
        }
    }
}

/// Turns settings and a workday calendar into earned amounts.
///
/// Monthly pay is spread over that month's actual workdays, so the month's running total lands
/// exactly on the monthly pay. Within a day, pay accrues along a piecewise-linear curve.
public struct EarningsEngine: Sendable {
    public let settings: Settings
    private let workdays: WorkdayCalendar
    private let calendar: Calendar

    private static let secondsPerDay = 86400

    public init(settings: Settings, workdays: WorkdayCalendar, calendar: Calendar) {
        self.settings = settings
        self.workdays = workdays
        self.calendar = calendar
    }

    /// Unused in hourly mode, where it is 0.
    public var monthlyGross: Decimal {
        settings.payMode == .hourly ? 0 : (payPerPeriod / Decimal(periodsPerMonthDivisor)).settled
    }

    /// Pay is kept as "amount per period" and divided only once, at the end of each calculation:
    /// annual pay over 12 months, monthly pay over 1.
    private var payPerPeriod: Decimal {
        switch settings.payMode {
        case .annual:
            settings.annualBase
                + (settings.bonusEnabled ? settings.annualBonus : 0)
                + (settings.stockEnabled ? settings.annualStock : 0)
        case .monthly: settings.monthlyPay
        case .hourly: settings.hourlyPay
        }
    }

    private var periodsPerMonthDivisor: Int { settings.payMode == .annual ? 12 : 1 }

    private var startSeconds: Int { settings.workStart.secondsFromMidnight }
    private var endSeconds: Int { settings.workEnd.secondsFromMidnight }
    private var shiftSeconds: Int { max(endSeconds - startSeconds, 0) }
    private var usesFlex: Bool { settings.flexEnabled && settings.payMode != .hourly }

    /// A workday on or after the start date.
    public func isPaidDay(_ day: DayKey) -> Bool {
        if let start = settings.startDate, day < start { return false }
        return workdays.isWorkday(day)
    }

    public func dayWage(on day: DayKey) -> Decimal {
        guard isPaidDay(day) else { return 0 }
        return wage(paidDays: 1, inMonthOf: day)
    }

    /// Pay for `paidDays` paid days (whole days plus any part of today) in the month of `day`.
    /// Everything is multiplied first and divided once, so a full month comes out to exactly the
    /// monthly pay even when it does not divide by the number of workdays.
    private func wage(paidDays: Decimal, inMonthOf day: DayKey) -> Decimal {
        guard paidDays > 0 else { return 0 }
        if settings.payMode == .hourly {
            return (payPerPeriod * Decimal(shiftSeconds) * paidDays / 3600).settled
        }
        let total = workdays.workdays(inMonthOf: day).count
        guard total > 0 else { return 0 }
        return (payPerPeriod * paidDays / Decimal(periodsPerMonthDivisor * total)).settled
    }

    private func paidDayCount(inMonthOf day: DayKey, before limit: DayKey? = nil) -> Int {
        workdays.days(inMonthOf: day).filter { d in
            if let limit, !(d < limit) { return false }
            return isPaidDay(d)
        }.count
    }

    /// The year so far, also with a single division. Adding up month totals would not do: annual
    /// pay that does not divide by 12 makes each month a non-terminating decimal, and twelve of
    /// them add up a hair short of the annual pay.
    private func yearWage(through day: DayKey, todayShare: Decimal) -> Decimal {
        let current = Decimal(paidDayCount(inMonthOf: day, before: day)) + todayShare
        let earlierMonths = (1..<max(day.month, 1)).map { DayKey(year: day.year, month: $0, day: 1) }

        if settings.payMode == .hourly {
            let days = earlierMonths.reduce(current) { $0 + Decimal(paidDayCount(inMonthOf: $1)) }
            return (payPerPeriod * Decimal(shiftSeconds) * days / 3600).settled
        }

        // Finished months contribute paid/total of a month each; keep their sum as an exact
        // fraction num/den. Workday counts are at most 23, so this stays small.
        var num = 0, den = 1
        for first in earlierMonths {
            let total = workdays.workdays(inMonthOf: first).count
            guard total > 0 else { continue }
            num = num * total + paidDayCount(inMonthOf: first) * den
            den *= total
            let g = Self.gcd(num, den)
            num /= g
            den /= g
        }
        let total = workdays.workdays(inMonthOf: day).count
        guard total > 0 else {
            return (payPerPeriod * Decimal(num) / Decimal(periodsPerMonthDivisor * den)).settled
        }
        // pay × (num/den + current/total) / divisor
        return (payPerPeriod * (Decimal(num * total) + current * Decimal(den))
                / Decimal(periodsPerMonthDivisor * den * total)).settled
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var (a, b) = (abs(a), abs(b))
        while b != 0 { (a, b) = (b, a % b) }
        return max(a, 1)
    }

    /// What the month pays in total, after trimming days before the start date.
    public func monthEntitlement(year: Int, month: Int) -> Decimal {
        let first = DayKey(year: year, month: month, day: 1)
        return wage(paidDays: Decimal(paidDayCount(inMonthOf: first)), inMonthOf: first)
    }

    /// Share of the day's pay earned by `date`, 0...1. Uses wall-clock time so that days with a
    /// daylight-saving shift still reach exactly 1 at the end of work.
    public func dayFraction(at date: Date) -> Decimal {
        let day = DayKey(date, calendar: calendar)
        guard isPaidDay(day) else { return 0 }
        return fraction(atSeconds: wallSeconds(of: date))
    }

    private func wallSeconds(of date: Date) -> Decimal {
        let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let whole = (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
        // Millisecond resolution is plenty and keeps the arithmetic exact.
        let millis = (c.nanosecond ?? 0) / 1_000_000
        return Decimal(whole) + Decimal(millis) / 1000
    }

    private func fraction(atSeconds seconds: Decimal) -> Decimal {
        let start = Decimal(startSeconds), end = Decimal(endSeconds)
        guard shiftSeconds > 0 else { return seconds >= end ? 1 : 0 }
        let workShare = min(max((seconds - start) / (end - start), 0), 1)
        guard usesFlex else { return workShare }
        let weight = settings.flexWorkWeight
        if seconds < end { return weight * workShare }
        let evening = Decimal(Self.secondsPerDay) - end
        let eveningShare = evening > 0 ? min((seconds - end) / evening, 1) : 1
        return weight + (1 - weight) * eveningShare
    }

    /// Inverse of the day curve: the earliest wall-clock second at which `fraction` of the day's
    /// pay is earned. Nil if that fraction is never reached on the curve.
    public func secondsFromMidnight(forFraction fraction: Decimal) -> Decimal? {
        guard fraction >= 0, fraction <= 1, shiftSeconds > 0 else { return nil }
        let start = Decimal(startSeconds), end = Decimal(endSeconds)
        guard usesFlex else { return start + fraction * (end - start) }
        let weight = settings.flexWorkWeight
        if fraction <= weight, weight > 0 {
            return start + fraction / weight * (end - start)
        }
        guard weight < 1 else { return nil }
        return end + (fraction - weight) / (1 - weight) * (Decimal(Self.secondsPerDay) - end)
    }

    /// How fast pay is accruing right now, per second. Zero outside paid hours.
    public func perSecondRate(at date: Date) -> Decimal {
        let day = DayKey(date, calendar: calendar)
        let wage = dayWage(on: day)
        guard wage > 0, shiftSeconds > 0 else { return 0 }
        let seconds = wallSeconds(of: date)
        let start = Decimal(startSeconds), end = Decimal(endSeconds)
        if seconds < start { return 0 }
        if seconds < end {
            return wage * (usesFlex ? settings.flexWorkWeight : 1) / (end - start)
        }
        guard usesFlex else { return 0 }
        let evening = Decimal(Self.secondsPerDay) - end
        return evening > 0 ? wage * (1 - settings.flexWorkWeight) / evening : 0
    }

    public func snapshot(at date: Date) -> EarningsSnapshot {
        let day = DayKey(date, calendar: calendar)
        let paid = isPaidDay(day)
        let dayTotal = dayWage(on: day)
        let fraction = dayFraction(at: date)
        let today = paid ? wage(paidDays: fraction, inMonthOf: day) : 0
        // One division for the whole month so far, rather than finished days plus today added
        // together, which would fall a hair short of the monthly pay on the last workday.
        let month = wage(paidDays: Decimal(paidDayCount(inMonthOf: day, before: day)) + (paid ? fraction : 0),
                         inMonthOf: day)
        let year = yearWage(through: day, todayShare: paid ? fraction : 0)
        return EarningsSnapshot(
            today: today, month: month, year: year, dayTotal: dayTotal,
            status: status(paid: paid, seconds: wallSeconds(of: date)),
            workStart: paid ? wallClock(day, settings.workStart) : nil,
            workEnd: paid ? wallClock(day, settings.workEnd) : nil
        )
    }

    private func status(paid: Bool, seconds: Decimal) -> WorkStatus {
        guard paid else { return .restDay }
        if seconds < Decimal(startSeconds) { return .beforeWork }
        if seconds < Decimal(endSeconds) { return .working }
        return usesFlex ? .flexEvening : .afterWork
    }

    private func wallClock(_ day: DayKey, _ time: TimeOfDay) -> Date? {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                           hour: time.hour, minute: time.minute))
    }
}
