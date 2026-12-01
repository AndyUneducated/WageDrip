import Foundation

extension Decimal {
    /// Decimal keeps 38 significant digits, so a division that never terminates (20000 / 19)
    /// is cut short, a hair below the true value. Adding several such parts can land just under a
    /// round total, and the truncating formatter then shows it one cent short (19,999.99 instead
    /// of 20,000.00). Rounding to 20 decimal places removes that noise. It is far below anything
    /// shown (at most 8 decimal places), so it never changes a displayed digit.
    var settled: Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, 20, .plain)
        return result
    }

    /// Tolerance for comparing amounts that each went through `settled`.
    static let settleSlack = Decimal(sign: .plus, exponent: -15, significand: 1)
}
