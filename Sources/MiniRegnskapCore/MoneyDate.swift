import Foundation

public enum DateOnly {
    private static func formatter() -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: "Europe/Oslo")
        f.dateFormat = "yyyy-MM-dd"; f.isLenient = false; return f
    }
    public static var today: String { formatter().string(from: Date()) }
    public static func string(from date: Date) -> String { formatter().string(from: date) }
    public static func days(from start: String, to end: String) -> Int? {
        let f = formatter()
        guard let first = f.date(from: start), let last = f.date(from: end) else { return nil }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return cal.dateComponents([.day], from: first, to: last).day
    }
    public static func isValid(_ value: String) -> Bool {
        guard value.count == 10, let date = formatter().date(from: value) else { return false }
        return formatter().string(from: date) == value
    }
    public static func addDays(_ days: Int, to value: String) -> String {
        let f = formatter()
        guard let date = f.date(from: value) else { return value }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Oslo")!
        guard let result = cal.date(byAdding: .day, value: days, to: date) else { return value }
        return f.string(from: result)
    }
}

public enum Money {
    private static let exchangeRateScale: Int64 = 10_000

    public static func format(_ ore: Int64) -> String {
        let magnitude = ore.magnitude
        let digits = String(magnitude / 100)
        let groups = stride(from: digits.count, to: 0, by: -3).map { end -> String in
            let start = max(0, end - 3)
            let lower = digits.index(digits.startIndex, offsetBy: start)
            let upper = digits.index(digits.startIndex, offsetBy: end)
            return String(digits[lower..<upper])
        }.reversed().joined(separator: " ")
        return "\(ore < 0 ? "−" : "")\(groups),\(String(format: "%02llu", magnitude % 100)) kr"
    }
    public static func parse(_ text: String) throws -> Int64 {
        let compact = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "−", with: "-")
        guard compact.range(of: #"^[+-]?[0-9]+([,.][0-9]{1,2})?$"#, options: .regularExpression) != nil else {
            throw LedgerError("Skriv et beløp med høyst to desimaler, for eksempel 1250,50.")
        }
        let negative = compact.hasPrefix("-")
        let unsigned = compact.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
        let parts = unsigned.split(whereSeparator: { $0 == "," || $0 == "." })
        let fraction = parts.count == 2 ? String(parts[1]).padding(toLength: 2, withPad: "0", startingAt: 0) : "00"
        guard let magnitude = UInt64(String(parts[0]) + fraction) else { throw LedgerError("Beløpet er for stort.") }
        if negative {
            guard magnitude <= UInt64(Int64.max) + 1 else { throw LedgerError("Beløpet er for stort.") }
            return magnitude == UInt64(Int64.max) + 1 ? Int64.min : -Int64(magnitude)
        }
        guard magnitude <= UInt64(Int64.max) else { throw LedgerError("Beløpet er for stort.") }
        return Int64(magnitude)
    }
    /// Parses NOK per one unit of foreign currency with up to four decimals.
    public static func parseExchangeRate(_ text: String) throws -> Int64 {
        let compact = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard compact.range(of: #"^[0-9]+(\.[0-9]{1,4})?$"#, options: .regularExpression) != nil else {
            throw LedgerError("Skriv NOK-kurs med inntil fire desimaler, for eksempel 10,1234.")
        }
        let parts = compact.split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count == 2 ? String(parts[1]).padding(toLength: 4, withPad: "0", startingAt: 0) : "0000"
        guard let value = Int64(String(parts[0]) + fraction), value > 0 else {
            throw LedgerError("NOK-kursen må være større enn null.")
        }
        return value
    }
    public static func formatExchangeRate(_ rateTenThousandths: Int64) -> String {
        "\(rateTenThousandths / exchangeRateScale),\(String(format: "%04lld", rateTenThousandths % exchangeRateScale))"
    }
    /// Converts minor units of a foreign currency to NOK øre, rounded to the nearest øre.
    public static func convertForeignMinorToNOKOre(_ amountMinor: Int64, rateTenThousandths: Int64) throws -> Int64 {
        guard amountMinor >= 0, rateTenThousandths > 0 else { throw LedgerError("Valutabeløp eller kurs er ugyldig.") }
        let (product, overflow) = amountMinor.multipliedReportingOverflow(by: rateTenThousandths)
        guard !overflow else { throw LedgerError("Valutaomregningen er for stor.") }
        let whole = product / exchangeRateScale
        let remainder = product % exchangeRateScale
        let (rounded, roundingOverflow) = whole.addingReportingOverflow(remainder >= exchangeRateScale / 2 ? 1 : 0)
        guard !roundingOverflow else { throw LedgerError("Valutaomregningen er for stor.") }
        return rounded
    }
    /// Returns NOK per foreign unit from an actual bank debit (both inputs in minor units).
    public static func exchangeRateTenThousandths(nokOre: Int64, foreignMinor: Int64) throws -> Int64 {
        guard nokOre > 0, foreignMinor > 0 else { throw LedgerError("Betalt beløp må være større enn null.") }
        let (scaledAmount, overflow) = nokOre.multipliedReportingOverflow(by: exchangeRateScale)
        guard !overflow else { throw LedgerError("Valutakursen er for stor.") }
        let quotient = scaledAmount / foreignMinor
        let remainder = scaledAmount % foreignMinor
        let roundedUp = remainder >= foreignMinor / 2 + foreignMinor % 2
        let (result, roundingOverflow) = quotient.addingReportingOverflow(roundedUp ? 1 : 0)
        guard !roundingOverflow, result > 0 else { throw LedgerError("Betalt beløp gir en ugyldig valutakurs.") }
        return result
    }
    public static func lineTotal(quantity: Decimal, unitPriceOre: Int64, discountBasisPoints: Int = 0) throws -> Int64 {
        guard !quantity.isNaN else { throw LedgerError("Antallet er ugyldig.") }
        guard (0...10000).contains(discountBasisPoints) else { throw LedgerError("Rabatten må være mellom 0 og 100 prosent.") }
        var q = quantity; var price = Decimal(unitPriceOre); var product = Decimal()
        guard NSDecimalMultiply(&product, &q, &price, .plain) == .noError else { throw LedgerError("Linjebeløpet er for stort eller har for mange desimaler.") }
        if discountBasisPoints != 0 {
            var factor = Decimal(10000 - discountBasisPoints) / 10000
            var discounted = Decimal()
            guard NSDecimalMultiply(&discounted, &product, &factor, .plain) == .noError else { throw LedgerError("Linjebeløpet er for stort eller har for mange desimaler.") }
            product = discounted
        }
        var rounded = Decimal(); NSDecimalRound(&rounded, &product, 0, .plain)
        guard rounded >= Decimal(Int64.min), rounded <= Decimal(Int64.max) else { throw LedgerError("Linjebeløpet er for stort.") }
        return NSDecimalNumber(decimal: rounded).int64Value
    }
    public static func tax(onNet net: Int64, percent: Int) throws -> Int64 {
        try lineTotal(quantity: Decimal(percent) / 100, unitPriceOre: net)
    }
    public static func net(fromGross gross: Int64, percent: Int) throws -> Int64 {
        guard gross >= 0, percent >= 0 else { throw LedgerError("Ugyldig MVA-beløp.") }
        return try lineTotal(quantity: Decimal(100) / Decimal(100 + percent), unitPriceOre: gross)
    }
    public static func sum(_ values: [Int64]) throws -> Int64 {
        var result: Int64 = 0
        for value in values {
            let (next, overflow) = result.addingReportingOverflow(value)
            guard !overflow else { throw LedgerError("Summen er for stor.") }; result = next
        }
        return result
    }
    internal static func safeSum(_ values: [Int64]) -> Int64 { (try? sum(values)) ?? 0 }
    internal static func negate(_ value: Int64) throws -> Int64 {
        guard value != Int64.min else { throw LedgerError("Beløpet er for stort.") }; return -value
    }
    internal static func csv(_ value: Int64) -> String {
        let m = value.magnitude
        return "\(value < 0 ? "-" : "")\(m / 100),\(String(format: "%02llu", m % 100))"
    }
}
