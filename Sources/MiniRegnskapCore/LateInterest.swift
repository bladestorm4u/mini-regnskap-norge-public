import Foundation

/// A dated statutory rate. A missing future period is an error, never an assumed extension.
public struct LateInterestRate: Equatable {
    public let effectiveFrom: String
    public let effectiveThrough: String
    public let basisPoints: Int
    public let sourceURL: String
}

public enum InterestMethod: String, Codable { case automatic, manual, agreed }
public enum InterestDebtorType: String, Codable { case business, consumer }
public struct InterestTerms: Codable, Equatable {
    public let method: InterestMethod
    public let calculatedThrough: String
    public let debtorType: InterestDebtorType?
    public let agreedBasisPoints: Int?
    public let agreedEffectiveFrom: String?
    public let businessConfirmed: Bool?
    public init(method: InterestMethod, calculatedThrough: String, debtorType: InterestDebtorType? = nil,
                agreedBasisPoints: Int? = nil, agreedEffectiveFrom: String? = nil, businessConfirmed: Bool? = nil) {
        self.method = method; self.calculatedThrough = calculatedThrough; self.debtorType = debtorType
        self.agreedBasisPoints = agreedBasisPoints; self.agreedEffectiveFrom = agreedEffectiveFrom
        self.businessConfirmed = businessConfirmed
    }
}

public struct LateInterestPreview: Equatable {
    public let amountOre: Int64
    public let firstInterestDay: String
    public let lastInterestDay: String
    public let appliedRates: [LateInterestRate]
}

public enum LateInterestCalculator {
    // Finanstilsynet publishes rates for each half-year. The calculator uses
    // actual calendar days and 365/366 as described by its official calculator.
    // https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/
    public static let verifiedRates: [LateInterestRate] = [
        .init(effectiveFrom: "2023-01-01", effectiveThrough: "2023-06-30", basisPoints: 1075, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2023-07-01", effectiveThrough: "2023-12-31", basisPoints: 1175, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2024-01-01", effectiveThrough: "2024-06-30", basisPoints: 1250, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2024-07-01", effectiveThrough: "2024-12-31", basisPoints: 1250, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2025-01-01", effectiveThrough: "2025-06-30", basisPoints: 1250, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2025-07-01", effectiveThrough: "2025-12-31", basisPoints: 1225, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2026-01-01", effectiveThrough: "2026-06-30", basisPoints: 1200, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/"),
        .init(effectiveFrom: "2026-07-01", effectiveThrough: "2026-12-31", basisPoints: 1225, sourceURL: "https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/")
    ]

    /// The due date earns no interest. `through` is included in the calculation.
    /// This is only a preview; it does not create a claim or a journal entry.
    public static func preview(principalOre: Int64, dueOn: String, through: String,
                               rates: [LateInterestRate] = verifiedRates) throws -> LateInterestPreview {
        guard principalOre > 0 else {
            throw LedgerError("Kontroller hovedstol og datoer før renteberegning.")
        }
        return try preview(dueOn: dueOn, through: through, rates: rates) { _ in principalOre }
    }

    /// The callback returns the unpaid principal for the start of each day.
    /// Interest is never calculated on previous interest or collection fees.
    public static func preview(dueOn: String, through: String,
                               rates: [LateInterestRate] = verifiedRates,
                               principalOn: (String) throws -> Int64) throws -> LateInterestPreview {
        guard DateOnly.isValid(dueOn), DateOnly.isValid(through),
              let days = DateOnly.days(from: dueOn, to: through), days >= 0, days <= 3650 else {
            throw LedgerError("Kontroller hovedstol og datoer før renteberegning.")
        }
        let first = DateOnly.addDays(1, to: dueOn)
        guard days > 0 else {
            return LateInterestPreview(amountOre: 0, firstInterestDay: first,
                                       lastInterestDay: through, appliedRates: [])
        }
        var date = first
        var sum = Decimal(0)
        var applied: [LateInterestRate] = []
        for _ in 0..<days {
            guard let rate = rates.first(where: { $0.effectiveFrom <= date && date <= $0.effectiveThrough }) else {
                throw LedgerError("Forsinkelsesrenten for \(date) er ikke kontrollert mot Finanstilsynet.")
            }
            if applied.last != rate { applied.append(rate) }
            let year = Int(date.prefix(4)) ?? 0
            let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            let principalOre = try principalOn(date)
            guard principalOre >= 0 else { throw LedgerError("Hovedstolen kan ikke være negativ i renteberegningen.") }
            sum += Decimal(principalOre) * Decimal(rate.basisPoints) / Decimal(10_000 * (leap ? 366 : 365))
            date = DateOnly.addDays(1, to: date)
        }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &sum, 0, .plain)
        guard rounded <= Decimal(Int64.max) else { throw LedgerError("Rentebeløpet er for stort.") }
        return LateInterestPreview(amountOre: NSDecimalNumber(decimal: rounded).int64Value,
                                   firstInterestDay: first, lastInterestDay: through, appliedRates: applied)
    }
}
