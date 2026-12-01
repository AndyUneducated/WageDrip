import Foundation
import Testing
@testable import WageDripCore

/// Pay that does not divide evenly (by the month's workdays, by 12 months, by 3600 seconds) must
/// still add up to exact totals. Summing separately divided parts used to land a hair below the
/// true total, which the truncating formatter then showed one cent short.
@Suite struct ExactTotalsTests {
    /// February 2027 in China has 15 workdays, and 20000 / 15 does not terminate.
    let engine = makeEngine(cnSettings { $0.monthlyPay = 20000 })

    private func workdays(_ e: EarningsEngine, year: Int, month: Int) -> [DayKey] {
        var result: [DayKey] = []
        var d = day(year, month, 1)
        while d.month == month {
            if e.isPaidDay(d) { result.append(d) }
            d = d.adding(days: 1, calendar: shanghai)
        }
        return result
    }

    private func lastWorkday(_ e: EarningsEngine, year: Int, month: Int) -> DayKey {
        workdays(e, year: year, month: month).last!
    }

    @Test func monthEndsExactlyAfterLastWorkday() {
        let last = lastWorkday(engine, year: 2027, month: 2)
        let s = engine.snapshot(at: at(last.year, last.month, last.day, 18, 0))
        #expect(s.month == 20000)
        #expect(MoneyFormatter.string(s.month, currency: "CNY", fractionDigits: 2).hasSuffix("20,000.00"))
        #expect(engine.snapshot(at: at(2027, 2, 28, 23, 59)).month == 20000)
    }

    @Test func yearEndsExactly() {
        #expect(engine.snapshot(at: at(2027, 12, 31, 23, 59)).year == 240000)
        #expect(engine.snapshot(at: at(2027, 3, 1, 0, 0)).year == 40000)
    }

    @Test func annualPayNotDivisibleByTwelve() {
        let e = makeEngine(cnSettings {
            $0.payMode = .annual
            $0.annualBase = 250000
            $0.bonusEnabled = false
            $0.stockEnabled = false
        })
        #expect(e.snapshot(at: at(2027, 12, 31, 23, 59)).year == 250000)
        #expect(e.snapshot(at: at(2027, 7, 1, 0, 0)).year == 125000)
    }

    @Test func hourlyPayWithUnevenShift() {
        // 35.5 an hour over 8h20m is 295.8333... a day; six days are exactly 1775.
        let e = makeEngine(cnSettings {
            $0.payMode = .hourly
            $0.hourlyPay = dec("35.5")
            $0.workEnd = TimeOfDay(hour: 17, minute: 20)
        })
        let sixth = workdays(e, year: 2027, month: 3)[5]
        #expect(e.snapshot(at: at(sixth.year, sixth.month, sixth.day, 17, 20)).month == 1775)
    }

    @Test func afterTaxMonthEndsExactly() {
        let settings = cnSettings {
            $0.monthlyPay = 20000
            $0.showAfterTax = true
            $0.deductionRate = dec("0.22")
        }
        let converter = DisplayConverter(settings: settings, rate: 1)
        #expect(converter.display(makeEngine(settings).snapshot(at: at(2027, 2, 28, 23, 59)).month) == 15600)
    }

    @Test func milestoneAtExactMonthTotal() {
        let settings = cnSettings { $0.monthlyPay = 20000 }
        let milestone = Milestone(amount: 20000, currency: "CNY", period: .month)
        let evaluator = MilestoneEvaluator(engine: engine, converter: DisplayConverter(settings: settings, rate: 1),
                                           calendar: shanghai)
        let last = lastWorkday(engine, year: 2027, month: 2)
        let end = at(last.year, last.month, last.day, 18, 0)
        #expect(evaluator.reached([milestone], at: end, thresholds: [milestone.id: 20000]).count == 1)
        #expect(evaluator.crossingDate(threshold: 20000, period: .month, after: at(2027, 2, 1, 0, 0)) == end)
    }

    @Test(arguments: [
        (PayMode.annual, "250000"), (.annual, "333333.33"), (.annual, "100000.01"),
        (.monthly, "12345.67"), (.monthly, "20000"),
    ], [HolidayCalendarKind.cn, .us])
    func everyMonthAndYearEndExactly(pay: (PayMode, String), holidays: HolidayCalendarKind) {
        let e = makeEngine(cnSettings {
            $0.payMode = pay.0
            $0.annualBase = dec(pay.1)
            $0.monthlyPay = dec(pay.1)
            $0.bonusEnabled = false
            $0.stockEnabled = false
            $0.holidayCalendar = holidays
        })
        let annual = pay.0 == .annual ? dec(pay.1) : dec(pay.1) * 12
        for year in [2026, 2027] {
            for month in 1...12 {
                let last = lastWorkday(e, year: year, month: month)
                let end = e.snapshot(at: at(last.year, last.month, last.day, 23, 59))
                #expect(end.month == e.monthEntitlement(year: year, month: month), "\(year)-\(month)")
                // Twelve monthly figures cannot all be exact when pay does not divide by 12, but
                // they must never fall below the displayed cent.
                #expect(MoneyFormatter.string(end.month, currency: "CNY", fractionDigits: 2)
                        == MoneyFormatter.string(e.monthlyGross, currency: "CNY", fractionDigits: 2))
            }
            #expect(e.snapshot(at: at(year, 12, 31, 23, 59)).year == annual, "\(year)")
        }
    }
}
