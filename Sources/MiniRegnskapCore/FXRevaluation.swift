import Foundation

// MARK: - K3: Foreign-currency period-end revaluation
//
// Open foreign-currency purchases already carry the four rate concepts
// the model requires, in separate places, and this engine does not
// merge them:
// - Initial recognition: PurchaseRecord.foreignDetails stores the
//   foreign amount, the conversion date/source and the rate used on
//   the invoice date; the NOK purchase and its VAT are locked at
//   posting and are never touched here (Bokføringsloven § 8,
//   Bokføringsforskriften § 4-2).
// - Settlement: PurchaseEngine.recordPayment compares the NOK carrying
//   amount settled with the amount actually debited, per payment.
// - Period-end revaluation (this file): a monetary liability still open
//   at the reporting date is restated at the closing rate. Only the
//   difference is posted; the original invoice VAT never changes.
// - The VAT-specific rate for imported goods (customs declaration) and
//   for reverse-charge services follows the MVA rules and is NOT
//   handled here; MVA V2 is another owner's module and is not modified.
//
// FX difference accounts (K3.7 verification, 2026-10-28): account 8160
// "Valutatap (disagio)" already exists in the Core chart and is used
// for revaluation losses. Account 8060 "Valutagevinst (agio)" existed
// only in the reference library; it was added to the Core chart as an
// income account mirroring 8160 after checking Models.swift (absent),
// ReportingEngine (accounts are reported from the chart; no per-code
// table), SAFTExporter (emits chart accounts generically; no per-code
// mapping table) and historical data (no journal can reference an
// account that was not in the chart, so adding it cannot rewrite
// history). Round 4 kept the older purchase-payment flow on 8170/8070
// under a formal challenge; the Round 5 directive resolved the
// challenge — the approved mapping is 8160/8060 for ALL newly generated
// FX differences, realized (journal source .purchasePayment) and
// unrealized (source .fxRevaluation) alike. Historical entries keep
// their original 8170/8070 postings.

/// One period-end revaluation of one open foreign-currency purchase.
public struct FXRevaluation: Codable, Equatable, Identifiable {
    public let id: UUID
    public let purchaseID: UUID
    public let date: String
    public let currencyCode: String
    public let foreignRemainingMinor: Int64
    public let closingRateTenThousandths: Int64
    public let rateSource: String
    public let previousCarryingOre: Int64
    public let newCarryingOre: Int64
    /// newCarrying - previousCarrying. Positive: the NOK liability grew
    /// (FX loss). Negative: it shrank (FX gain).
    public let differenceOre: Int64
    public let journalID: UUID
    /// Round 8B (D8B-6): provenance version of the rate-source
    /// requirement. The engine stamps 2 on every record it creates:
    /// from v2 on, a non-blank, meaningful `rateSource` is part of
    /// the record's integrity and is revalidated with the rate, the
    /// remainder and the carrying amounts at validate/commit/load.
    /// Records written before v2 decode with nil and are LEGACY:
    /// they are never bricked for a blank source they could not have
    /// known about, no source is invented for them, and they are
    /// surfaced for manual review instead
    /// (FXRevaluationEngine.recordsNeedingSourceReview). Any other
    /// version value is unknown and fails closed. Optional so legacy
    /// records decode unchanged.
    public let rateSourceVersion: Int?
    public init(id: UUID = UUID(), purchaseID: UUID, date: String, currencyCode: String,
                foreignRemainingMinor: Int64, closingRateTenThousandths: Int64, rateSource: String,
                previousCarryingOre: Int64, newCarryingOre: Int64, differenceOre: Int64, journalID: UUID,
                rateSourceVersion: Int? = nil) {
        self.id = id; self.purchaseID = purchaseID; self.date = date; self.currencyCode = currencyCode
        self.foreignRemainingMinor = foreignRemainingMinor
        self.closingRateTenThousandths = closingRateTenThousandths; self.rateSource = rateSource
        self.previousCarryingOre = previousCarryingOre; self.newCarryingOre = newCarryingOre
        self.differenceOre = differenceOre; self.journalID = journalID
        self.rateSourceVersion = rateSourceVersion
    }
}

/// Round 9 (P1-FX1): a recorded manual review of a legacy
/// (pre-v2) revaluation record whose rate source was never
/// documented. The review is its own append-only record: it
/// SUPPLEMENTS the legacy record with the evidence the reviewer
/// actually consulted, and never edits the record itself — the
/// record's stored fields are immutable (P1-FX2), so provenance
/// is completed by reference, not by rewriting history and
/// pretending the source was there all along. Recording a review
/// is what unblocks new dependent activity for the purchase
/// (see FXRevaluationEngine.recordsBlockingNewActivity).
public struct FXSourceReview: Codable, Equatable, Identifiable {
    public let id: UUID
    public let revaluationID: UUID
    public let reviewedOn: String
    public let reviewer: String
    public let supplementalSource: String
    public init(id: UUID = UUID(), revaluationID: UUID, reviewedOn: String, reviewer: String, supplementalSource: String) {
        self.id = id; self.revaluationID = revaluationID; self.reviewedOn = reviewedOn
        self.reviewer = reviewer; self.supplementalSource = supplementalSource
    }
}

public enum FXRevaluationEngine {
    public static let lossAccount = "8160"
    public static let gainAccount = "8060"
    public static let payableAccount = "2400"

    /// Foreign-currency amount still unpaid on one purchase.
    public static func foreignRemainingMinor(purchaseID: UUID, state: LedgerState) -> Int64 {
        guard let purchase = state.purchases.first(where: { $0.id == purchaseID }),
              let foreign = purchase.foreignDetails,
              !PurchaseEngine.isReversed(purchase, in: state) else { return 0 }
        let paid = Money.safeSum(state.purchasePayments.filter {
            $0.purchaseID == purchaseID && !PurchaseEngine.isReversed($0, in: state)
        }.compactMap { $0.foreignDetails?.paidForeignMinor })
        return foreign.originalAmountMinor - paid
    }

    /// Current NOK carrying amount of the open liability. Since
    /// Round 5 (R5-05B) PurchaseEngine.outstanding IS the authoritative
    /// carrying amount — it includes booked revaluation differences —
    /// so this is a delegation, not a second calculation. (In Round 4
    /// the two calculations diverged by exactly the revaluation
    /// difference on settled invoices.) Settlement must use this amount
    /// so a revaluation is never recognized twice (K3.6).
    public static func carryingAmountOre(purchaseID: UUID, state: LedgerState) -> Int64 {
        PurchaseEngine.outstanding(purchaseID: purchaseID, in: state)
    }

    /// Books a period-end revaluation of the still-open foreign amount
    /// at the closing rate. Idempotent by (purchase, date): a repeated
    /// call for the same reporting date is rejected instead of posting
    /// a second difference.
    @discardableResult
    public static func revalue(purchaseID: UUID, on date: String,
        closingRateTenThousandths: Int64, rateSource: String,
        state: inout LedgerState) throws -> FXRevaluation {
        guard let purchase = state.purchases.first(where: { $0.id == purchaseID }),
              let foreign = purchase.foreignDetails,
              !PurchaseEngine.isReversed(purchase, in: state) else {
            throw LedgerError("Velg et åpent kjøp i utenlandsk valuta.")
        }
        guard DateOnly.isValid(date), date >= purchase.invoiceDate else {
            throw LedgerError("Revalueringsdatoen må være gyldig og ikke før fakturadatoen.")
        }
        guard closingRateTenThousandths > 0 else {
            throw LedgerError("Sluttkursen må være større enn null og dokumentert.")
        }
        guard !rateSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Oppgi dokumentert kilde for sluttkursen.")
        }
        let remaining = foreignRemainingMinor(purchaseID: purchaseID, state: state)
        guard remaining > 0 else {
            throw LedgerError("Kjøpet er allerede fullt oppgjort i utenlandsk valuta.")
        }
        // Round 9 (P1-FX1): provenance gate for dependent activity.
        // Work's Round 8B probe loaded a legacy blank-source
        // revaluation and then booked a NEW revaluation on the same
        // purchase, letting the unverified rate basis propagate
        // into new accounting. A purchase with a legacy record
        // still awaiting source review therefore refuses new
        // revaluations until the review is recorded as its own
        // append-only event (recordSourceReview). The legacy record
        // itself is never edited and never blocks loading. Round 9
        // deliberately left PAYMENTS ungated; Work's Round 9 audit
        // reversed that (directive §1 decision 4 / §6): a payment's
        // realised FX difference is computed against the revalued
        // carrying, so payments are gated too — see the gate in
        // PurchaseEngine.recordPayment and the commit-boundary rule
        // in LocalRepository.validateFXTransition.
        guard recordsBlockingNewActivity(state).allSatisfy({ $0.purchaseID != purchaseID }) else {
            throw LedgerError("Kjøpet har en tidligere valutarevaluering uten dokumentert kurskilde. Registrer kildekontrollen for den før nye valutarevalueringer bokføres på kjøpet.")
        }
        guard !state.fxRevaluations.contains(where: { $0.purchaseID == purchaseID && $0.date == date }) else {
            throw LedgerError("Kjøpet er allerede revaluert per \(date). En ny revaluering krever en ny balansedato.")
        }
        // Round 5 (R5-05A): chronology. The remaining amount and the
        // carrying amount below are as-of figures and must be computed
        // only from events effective on or before the valuation date.
        // Work's probe valued 5 November AFTER a 10 November payment
        // existed and the engine silently revalued only the post-payment
        // remainder at the earlier date. A backdated valuation inserted
        // before later settlements/revaluations is therefore rejected
        // (fail closed): the engine does not replay later events.
        let laterPayment = state.purchasePayments.contains {
            $0.purchaseID == purchaseID && !PurchaseEngine.isReversed($0, in: state) && $0.date > date
        }
        let laterRevaluation = state.fxRevaluations.contains { $0.purchaseID == purchaseID && $0.date > date }
        guard !laterPayment, !laterRevaluation else {
            throw LedgerError("Revalueringsdatoen ligger før en allerede bokført betaling eller revaluering. Tilbakedatert revaluering støttes ikke; velg en balansedato etter siste bevegelse.")
        }
        try VATEngine.requireOpen(date: date, state: state)

        let previous = carryingAmountOre(purchaseID: purchaseID, state: state)
        let newCarrying = try Money.convertForeignMinorToNOKOre(remaining, rateTenThousandths: closingRateTenThousandths)
        let difference = newCarrying - previous
        guard difference != 0 else {
            throw LedgerError("Sluttkursen gir ingen verdiforskjell å bokføre.")
        }
        let postings = difference > 0
            ? [Posting(account: lossAccount, amountOre: difference), Posting(account: payableAccount, amountOre: -difference)]
            : [Posting(account: payableAccount, amountOre: -difference), Posting(account: gainAccount, amountOre: difference)]
        guard try Money.sum(postings.map(\.amountOre)) == 0 else {
            throw LedgerError("Revalueringen er ikke i balanse.")
        }

        var candidate = state
        let revaluation = FXRevaluation(purchaseID: purchaseID, date: date, currencyCode: foreign.currencyCode,
            foreignRemainingMinor: remaining, closingRateTenThousandths: closingRateTenThousandths,
            rateSource: rateSource, previousCarryingOre: previous, newCarryingOre: newCarrying,
            differenceOre: difference, journalID: UUID(), rateSourceVersion: 2)
        let entry = JournalEntry(id: revaluation.journalID, number: candidate.nextVoucherNumber, date: date,
            memo: "Valutarevaluering · \(purchase.supplierName) · \(foreign.currencyCode)",
            reference: purchase.invoiceNumber,
            postings: postings, source: .fxRevaluation, sourceID: revaluation.id)
        candidate.fxRevaluations.append(revaluation)
        candidate.journal.append(entry)
        candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return revaluation
    }

    // MARK: Validation

    /// Round 8B (D8B-6): legacy (pre-v2) revaluation records whose
    /// stored rate source is blank. They stay valid — history is not
    /// bricked and no source is invented — but they are listed here
    /// so the app/owner can route them to explicit manual review
    /// (MANUAL_REVIEW compatibility path). New engine records are
    /// v2 and can never appear here: a blank source on a v2 record
    /// is an integrity failure rejected in validate().
    public static func recordsNeedingSourceReview(_ state: LedgerState) -> [FXRevaluation] {
        state.fxRevaluations.filter {
            $0.rateSourceVersion == nil
                && $0.rateSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Round 9 (P1-FX1): the subset of recordsNeedingSourceReview
    /// not yet covered by a recorded source review. These block
    /// NEW revaluations on the same purchase (see the gate in
    /// revalue) until recordSourceReview is recorded for them.
    public static func recordsBlockingNewActivity(_ state: LedgerState) -> [FXRevaluation] {
        let reviewed = Set(state.fxSourceReviews.map(\.revaluationID))
        return recordsNeedingSourceReview(state).filter { !reviewed.contains($0.id) }
    }

    /// Round 9 (P1-FX1): records the manual source review of one
    /// legacy revaluation record as an append-only FXSourceReview.
    /// Only a record that actually needs review can be reviewed;
    /// the legacy record is never modified. Reviewer, review date
    /// and the supplemental source actually consulted are all
    /// required — an empty review would be the same self-declared
    /// provenance this round removes elsewhere.
    @discardableResult
    public static func recordSourceReview(revaluationID: UUID, reviewer: String,
        supplementalSource: String, on reviewedOn: String = DateOnly.today,
        state: inout LedgerState) throws -> FXSourceReview {
        guard recordsNeedingSourceReview(state).contains(where: { $0.id == revaluationID }) else {
            throw LedgerError("Velg en valutarevaluering som mangler dokumentert kurskilde å kildekontrollere.")
        }
        guard DateOnly.isValid(reviewedOn),
              !reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !supplementalSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Kildekontrollen krever kontrollør, gyldig dato og den tilleggskilden som faktisk ble kontrollert.")
        }
        guard !state.fxSourceReviews.contains(where: { $0.revaluationID == revaluationID }) else {
            throw LedgerError("Valutarevalueringen er allerede kildekontrollert.")
        }
        let review = FXSourceReview(revaluationID: revaluationID, reviewedOn: reviewedOn,
                                    reviewer: reviewer, supplementalSource: supplementalSource)
        var candidate = state
        candidate.fxSourceReviews.append(review)
        try LedgerEngine.validate(candidate)
        state = candidate
        return review
    }

    public static func validate(_ state: LedgerState) throws {
        guard Set(state.fxRevaluations.map(\.id)).count == state.fxRevaluations.count,
              Set(state.fxRevaluations.map { "\($0.purchaseID)|\($0.date)" }).count == state.fxRevaluations.count else {
            throw LedgerError("Dupliserte valutarevalueringer.")
        }
        // Round 9 (P1-FX1): source reviews are decision records
        // too — unique, one per revaluation, bound to an existing
        // record, with a real reviewer, a valid date and a
        // non-blank supplemental source. Enforced here so commit
        // and load apply the same rule as the recording API.
        guard Set(state.fxSourceReviews.map(\.id)).count == state.fxSourceReviews.count,
              Set(state.fxSourceReviews.map(\.revaluationID)).count == state.fxSourceReviews.count else {
            throw LedgerError("Dupliserte kildekontroller for valutakurser.")
        }
        for review in state.fxSourceReviews {
            guard state.fxRevaluations.contains(where: { $0.id == review.revaluationID }),
                  DateOnly.isValid(review.reviewedOn),
                  !review.reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !review.supplementalSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LedgerError("En kildekontroll for valutakurs er inkonsistent.")
            }
        }
        for revaluation in state.fxRevaluations {
            // Round 8B (D8B-6): rate-source provenance. A v2 record
            // must carry a non-blank documented source — Work's
            // Round 8A probe persisted `rateSource = "  "` through
            // LedgerEngine.validate because only the booking path
            // checked the field. An unknown provenance version fails
            // closed. Legacy (nil-version) records are exempt here
            // and surface via recordsNeedingSourceReview instead;
            // presence/format is checked, never the market truth of
            // the rate itself.
            if let provenance = revaluation.rateSourceVersion {
                guard provenance == 2,
                      !revaluation.rateSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw LedgerError("En valutarevaluering mangler dokumentert kilde for sluttkursen.")
                }
            }
            guard let purchase = state.purchases.first(where: { $0.id == revaluation.purchaseID }),
                  purchase.foreignDetails?.currencyCode == revaluation.currencyCode,
                  revaluation.differenceOre == revaluation.newCarryingOre - revaluation.previousCarryingOre,
                  revaluation.closingRateTenThousandths > 0,
                  let entry = state.journal.first(where: { $0.id == revaluation.journalID }),
                  entry.source == .fxRevaluation, entry.sourceID == revaluation.id,
                  entry.date == revaluation.date else {
                throw LedgerError("En valutarevaluering er inkonsistent.")
            }
            let expected = revaluation.differenceOre > 0
                ? [Posting(account: lossAccount, amountOre: revaluation.differenceOre), Posting(account: payableAccount, amountOre: -revaluation.differenceOre)]
                : [Posting(account: payableAccount, amountOre: -revaluation.differenceOre), Posting(account: gainAccount, amountOre: revaluation.differenceOre)]
            guard entry.postings == expected else {
                throw LedgerError("En valutarevaluering samsvarer ikke med bilaget.")
            }
            // Round 6 (R6-03/F-08): the recorded valuation basis must
            // still replay from the payment timeline. Payments are
            // counted when effective before the valuation in
            // date/voucher order — the same order the engine used when
            // booking it (backdated payments and valuations are
            // rejected at booking time, so this order is stable). If a
            // payment the valuation depended on has been reversed or
            // removed, the recorded remainder no longer matches and
            // the state is rejected instead of persisting silently.
            // (PurchaseEngine.reversePayment also blocks the reversal
            // itself; this is the commit-time defence in depth.)
            if let foreign = purchase.foreignDetails {
                let basisPaid = Money.safeSum(state.purchasePayments.filter { payment in
                    guard payment.purchaseID == purchase.id,
                          !PurchaseEngine.isReversed(payment, in: state),
                          payment.foreignDetails != nil else { return false }
                    if payment.date != revaluation.date { return payment.date < revaluation.date }
                    guard let paymentEntry = state.journal.first(where: { $0.id == payment.journalID }) else { return false }
                    return paymentEntry.number < entry.number
                }.compactMap { $0.foreignDetails?.paidForeignMinor })
                guard foreign.originalAmountMinor - basisPaid == revaluation.foreignRemainingMinor else {
                    throw LedgerError("En valutarevaluering bygger på et betalingsgrunnlag som ikke lenger stemmer.")
                }
            }
            // Round 8A (R7-08): the NOK side of the record must also
            // replay. Round 7 verified the foreign principal and the
            // internal difference identity, but never recomputed the
            // carrying amounts: Work's probes persisted (1) a closing
            // rate of 12.00 with the 11.80 carrying amount kept, (2) a
            // previous/new pair shifted by the same 1 000 øre so the
            // difference still matched, and (3) a smaller difference
            // with the journal rebalanced to match — all validated,
            // committed and reloaded. The previous carrying is now
            // replayed from the purchase's own timeline in the same
            // date/voucher order the booking used (the booking
            // rejected later events, so this order is stable):
            // purchase total, minus payments, non-cash settlements
            // and open-item allocations effective before this
            // revaluation, plus the differences of earlier
            // revaluations of the same purchase. The new carrying is
            // recomputed from the stored foreign remainder and the
            // stored closing rate with the engine's own conversion
            // (half-up, rates ×10 000). All three stored amounts must
            // agree with the replay exactly; a malformed persisted or
            // imported record is rejected at validate/commit/load
            // instead of silently restating the liability. Historical
            // journals are never rewritten — rejection is the remedy,
            // and a genuine correction stays a separate, documented
            // reversal.
            func effectiveBefore(_ date: String, _ journalID: UUID) -> Bool {
                if date != revaluation.date { return date < revaluation.date }
                guard let other = state.journal.first(where: { $0.id == journalID }) else { return false }
                return other.number < entry.number
            }
            let paidBefore = Money.safeSum(state.purchasePayments.filter { payment in
                payment.purchaseID == purchase.id && !PurchaseEngine.isReversed(payment, in: state)
                    && effectiveBefore(payment.date, payment.journalID)
            }.map(\.amountOre))
            let settledBefore = Money.safeSum(state.nonCashSettlements.filter { settlement in
                settlement.purchaseID == purchase.id
                    && !NonCashSettlementEngine.isReversed(settlement, in: state, through: revaluation.date)
                    && effectiveBefore(settlement.date, settlement.journalID)
            }.map(\.amountOre))
            let unlinkedBefore = Set(state.openItemAllocationUnlinks.filter {
                $0.effectiveDate <= revaluation.date
            }.map(\.allocationID))
            let allocatedBefore = Money.safeSum(state.openItemAllocations.filter { allocation in
                guard allocation.openItemKind == .purchase, allocation.openItemID == purchase.id,
                      !unlinkedBefore.contains(allocation.id),
                      effectiveBefore(allocation.effectiveDate, allocation.source.journalID),
                      let sourceEntry = state.journal.first(where: { $0.id == allocation.source.journalID }),
                      sourceEntry.postings.indices.contains(allocation.source.postingIndex) else { return false }
                let posting = sourceEntry.postings[allocation.source.postingIndex]
                return posting.account == payableAccount && posting.amountOre > 0
            }.map(\.amountOre))
            let earlierDifferences = Money.safeSum(state.fxRevaluations.filter {
                $0.purchaseID == purchase.id && $0.id != revaluation.id && $0.date < revaluation.date
            }.map(\.differenceOre))
            let expectedPrevious = (try? Money.sum([purchase.totalOre, earlierDifferences,
                -paidBefore, -settledBefore, -allocatedBefore])) ?? Int64.min
            let expectedNew = try Money.convertForeignMinorToNOKOre(
                revaluation.foreignRemainingMinor, rateTenThousandths: revaluation.closingRateTenThousandths)
            guard expectedPrevious != Int64.min,
                  revaluation.previousCarryingOre == expectedPrevious,
                  revaluation.newCarryingOre == expectedNew,
                  revaluation.differenceOre == expectedNew - expectedPrevious else {
                throw LedgerError("En valutarevaluering samsvarer ikke med gjenberegnet balanseført verdi (kurs, tidligere eller ny balanse).")
            }
        }
    }
}
