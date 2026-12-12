import XCTest
@testable import MiniRegnskapCore

/// K3: foreign currency. The chain follows the directive's verified
/// fixtures: 100 EUR at 11.00 = NOK 1,100; partial payment of 60 EUR
/// at 11.50; period-end revaluation of the remaining 40 EUR at 11.80;
/// settlement at the revalued amount with no second loss. Since
/// Round 5 (R5-05C) BOTH realized payment differences and revaluation
/// differences post to the approved 8160/8060 mapping; the journal
/// source (.purchasePayment vs .fxRevaluation) distinguishes them.
/// Total FX loss over the chain is 30 + 32 = 62 kr. Synthetic only.
final class FXRevaluationTests: XCTestCase {

    private func foreignPurchase(state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        return try PurchaseEngine.post(draft, in: &state)
    }

    private func payPartial60(state: inout LedgerState, purchaseID: UUID) throws {
        _ = try PurchaseEngine.recordPayment(purchaseID: purchaseID, on: "2026-11-10", amountOre: 66_000,
            account: "1920", foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
    }

    func testK3PartialPaymentBooksFXLossAndKeepsRemainingCarrying() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)
        // Carrying value of the settled 60 EUR is 660 kr; 690 kr left
        // the bank, so the 30 kr difference is an FX loss and the
        // original invoice VAT is untouched (there is none here, and
        // the purchase posting is unchanged).
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "2400", amountOre: 66_000),
            Posting(account: "8160", amountOre: 3_000),
            Posting(account: "1920", amountOre: -69_000)])
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 4_000)
        XCTAssertEqual(FXRevaluationEngine.carryingAmountOre(purchaseID: purchase.id, state: state), 44_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 44_000)
    }

    func testK3RevaluationThenSettlementRecognizesLossOnce() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)

        // Period-end: remaining 40 EUR at 11.80 = 472 kr; loss 32 kr.
        let revaluation = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(revaluation.foreignRemainingMinor, 4_000)
        XCTAssertEqual(revaluation.previousCarryingOre, 44_000)
        XCTAssertEqual(revaluation.newCarryingOre, 47_200)
        XCTAssertEqual(revaluation.differenceOre, 3_200)
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "8160", amountOre: 3_200),
            Posting(account: "2400", amountOre: -3_200)])
        XCTAssertEqual(FXRevaluationEngine.carryingAmountOre(purchaseID: purchase.id, state: state), 47_200)
        // Round 5 (R5-05B): ONE authoritative supplier balance —
        // PurchaseEngine.outstanding is the carrying amount, including
        // revaluations effective on or before the query date. (In
        // Round 4 this returned 44 000 here and −32 after settlement,
        // while the FX engine said 472 and 0.)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 47_200)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state, through: "2026-12-30"), 44_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state, through: "2026-12-31"), 47_200)

        // Settlement at the revalued amount: no second loss.
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-15", amountOre: 47_200,
            account: "1920", foreign: ForeignPaymentDetails(paidForeignMinor: 4_000, actualDebitOre: 47_200, bankFeeOre: 0),
            in: &state)
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "2400", amountOre: 47_200),
            Posting(account: "1920", amountOre: -47_200)])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 0)
        XCTAssertEqual(FXRevaluationEngine.carryingAmountOre(purchaseID: purchase.id, state: state), 0)
        // Total FX loss for the whole invoice: 30 kr at payment plus
        // 32 kr at revaluation = 62 kr, recognized exactly once, on the
        // approved 8160 account, and entirely in 2026 (the payment and
        // the valuation are both 2026 events — nothing leaks into the
        // 2027 result). Round 6 (F-07, a Round 5 test defect Work
        // flagged): bookedBalanceOre is a year-scoped saldobalanse
        // figure for result accounts, so the 2027 query must return
        // the 2027 year-to-date amount — zero, because the January
        // settlement booked no difference — NOT the 2026 expense
        // carried forward. The Round 5 assertion of 6 200 at
        // 2027-01-15 was the wrong expectation; production logic was
        // and is correct.
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "8160", date: "2026-12-31", state: state), 6_200)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "8160", date: "2027-01-15", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "8160", date: "2027-12-31", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "8170", date: "2026-12-31", state: state), 0)
        try LedgerEngine.validate(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)))
    }

    func testK3RevaluationIsIdempotentPerDateAndRejectsZeroDifference() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)
        _ = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        let journalCount = state.journal.count
        // Same purchase, same reporting date: rejected, nothing posted.
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 119_000, rateSource: "Synthetic closing rate", state: &state))
        // A later date at the unchanged rate gives no difference.
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2027-01-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state))
        XCTAssertEqual(state.journal.count, journalCount)
        XCTAssertEqual(state.fxRevaluations.count, 1)
    }

    func testK3RevaluationGainUses8060() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        // Closing rate falls to 10.50: liability shrinks by 50 kr.
        let revaluation = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 105_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(revaluation.differenceOre, -5_000)
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "2400", amountOre: 5_000),
            Posting(account: "8060", amountOre: -5_000)])
        XCTAssertEqual(FXRevaluationEngine.carryingAmountOre(purchaseID: purchase.id, state: state), 105_000)
    }

    func testK3SettlementAfterRevaluationAtDifferentRateBooksOnlyTheExtraDifference() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)
        _ = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        // Paid at 12.00 instead of the revalued 11.80: only the extra
        // 8 kr difference is recognized at settlement.
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-15", amountOre: 47_200,
            account: "1920", foreign: ForeignPaymentDetails(paidForeignMinor: 4_000, actualDebitOre: 48_000, bankFeeOre: 0),
            in: &state)
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "2400", amountOre: 47_200),
            Posting(account: "8160", amountOre: 800),
            Posting(account: "1920", amountOre: -48_000)])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
    }

    func testK3RevaluationRejectsInvalidInputs() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 0, rateSource: "Synthetic closing rate", state: &state))
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "  ", state: &state))
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-11-01",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state))
        XCTAssertTrue(state.fxRevaluations.isEmpty)
    }

    func testR5BackdatedRevaluationBeforeLaterPaymentIsRejected() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)
        let journalCount = state.journal.count
        // Work's Round 4 probe: valuation date 5 November, but the
        // 10 November payment already exists. The correct as-of basis
        // would be the full 100 EUR — the engine must not silently
        // revalue only the post-payment 40 EUR at the earlier date.
        // Round 5 fails closed with a chronology error instead.
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-11-05",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state))
        XCTAssertEqual(state.journal.count, journalCount)
        XCTAssertTrue(state.fxRevaluations.isEmpty)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 44_000)
        // A valuation on the payment's own date is chronological: the
        // as-of basis includes that day's payment (40 EUR remain).
        let sameDay = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-11-10",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(sameDay.foreignRemainingMinor, 4_000)
        XCTAssertEqual(sameDay.differenceOre, 3_200)
    }

    func testR5PaymentBackdatedBeforeRevaluationIsRejected() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)
        _ = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        // A settlement inserted before the booked revaluation would
        // invalidate the revaluation's basis: rejected, state unchanged.
        let journalCount = state.journal.count
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-12-15",
            amountOre: 10_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 1_000, actualDebitOre: 11_800, bankFeeOre: 0),
            in: &state))
        XCTAssertEqual(state.journal.count, journalCount)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 47_200)
    }

    func testK3OverpaymentBeyondCarryingIsRejected() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        try payPartial60(state: &state, purchaseID: purchase.id)
        // 40.01 EUR remains; paying 40.01 EUR worth of carrying (440.11
        // kr) exceeds the 440 kr carrying amount and is rejected.
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-20",
            amountOre: 44_011, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 4_001, actualDebitOre: 44_011, bankFeeOre: 0),
            in: &state))
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 4_000)
    }
}

/// Round 6 remediation tests (Work Round 5 findings F-08, F-09).
/// Fixtures mirror Work's independent probes. All synthetic.
final class FXRound6Tests: XCTestCase {

    private func foreignPurchase(state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/11111111-1111-1111-1111-111111111111.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        return try PurchaseEngine.post(draft, in: &state)
    }

    // MARK: F-09 — carrying allocation is derived, never trusted

    /// Work's exact exploit: 100 EUR × 11.00 = 1,100 kr carrying, a
    /// payment reporting the full 100 EUR settled and 1,100 kr bank
    /// debit, but a caller-supplied carrying allocation of only
    /// 100 kr. Round 5 booked D2400 100 / D8160 1,000 / C1920 1,100
    /// and persisted it. Round 6 rejects before mutation.
    func testR6FullForeignSettlementWithWrongCarryingShareIsRejected() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 10_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 10_000, actualDebitOre: 110_000, bankFeeOre: 0),
            in: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.purchasePayments.count, 0)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 10_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 110_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "8160", date: "2026-12-31", state: state), 0)
        // The unchanged state commits and reloads; a retry with the
        // derived share (the full carrying amount) then succeeds and
        // settles BOTH dimensions to zero with no FX difference at the
        // unchanged rate.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("R6F09-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let bilag = dir.appendingPathComponent("Bilag", isDirectory: true)
        try FileManager.default.createDirectory(at: bilag, withIntermediateDirectories: true)
        try Data("%PDF-1.4\nSynthetic\n%%EOF".utf8).write(to: bilag.appendingPathComponent("11111111-1111-1111-1111-111111111111.pdf"))
        _ = try repo.commit(state)
        var reloaded = try repo.load()
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 110_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 10_000, actualDebitOre: 110_000, bankFeeOre: 0),
            in: &reloaded)
        XCTAssertEqual(reloaded.journal.last?.postings, [
            Posting(account: "2400", amountOre: 110_000),
            Posting(account: "1920", amountOre: -110_000)])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: reloaded), 0)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: reloaded), 0)
    }

    /// The converse direction: full NOK carrying offered while the
    /// foreign principal is only partly settled is equally
    /// inconsistent and rejected. And a partial payment must carry
    /// exactly its proportional share (44,000 øre for 40 of 100 EUR
    /// at the original carrying), not an invented figure.
    func testR6PartialShareMustEqualDerivedShare() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        // Full carrying for a partial foreign amount: rejected.
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 110_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 4_000, actualDebitOre: 110_000, bankFeeOre: 0),
            in: &state))
        // One øre off the derived share: rejected.
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 44_001, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 4_000, actualDebitOre: 44_011, bankFeeOre: 0),
            in: &state))
        // The derived share with a genuine rate difference: accepted;
        // only the real difference (11 øre) reaches 8160.
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 44_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 4_000, actualDebitOre: 44_011, bankFeeOre: 0),
            in: &state)
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "2400", amountOre: 44_000),
            Posting(account: "8160", amountOre: 11),
            Posting(account: "1920", amountOre: -44_011)])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 66_000)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 6_000)
    }

    /// Rounding policy: proportional shares round half-up, and the
    /// final settlement absorbs the residual so the cumulative shares
    /// equal the original carrying amount to the øre. Carrying
    /// 100,001 øre over 3 minor units: shares 33,334 + 33,334 +
    /// 33,333 (residual) = 100,001.
    func testR6DerivedShareRoundingResidualLandsOnFinalSettlement() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 3; line.grossOre = 100_001
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 3,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 333_336_667)
        // The line-level conversion must reproduce the gross exactly.
        let purchase = try PurchaseEngine.post(draft, in: &state)
        XCTAssertEqual(purchase.totalOre, 100_001)
        for (paid, share) in [(Int64(1), Int64(33_334)), (1, 33_334), (1, 33_333)] {
            _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
                amountOre: share, account: "1920",
                foreign: ForeignPaymentDetails(paidForeignMinor: paid, actualDebitOre: share, bankFeeOre: 0),
                in: &state)
        }
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2400", date: "2026-12-31", state: state), 0)
    }

    // MARK: F-08 — payment reversal must not invalidate a revaluation

    /// Work's exact fixture: pay 60 EUR on 10 Nov, revalue the
    /// remaining 40 EUR at 11.80 on 31 Dec (32 kr loss), then try to
    /// reverse the payment. Round 5 accepted and persisted the
    /// inconsistent state. Round 6 rejects the reversal; balances,
    /// the valuation basis and the persisted state are unchanged.
    func testR6PaymentReversalAfterRevaluationIsRejected() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 66_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
        let revaluation = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(revaluation.differenceOre, 3_200)
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try PurchaseEngine.reversePayment(paymentID: payment.id,
            reason: "Synthetic correction", in: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.purchasePaymentReversals.count, 0)
        XCTAssertEqual(state.fxRevaluations.first?.foreignRemainingMinor, 4_000)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 4_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 47_200)
        try LedgerEngine.validate(state)
        // Persisted state still validates and reloads identically.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("R6F08-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let bilag = dir.appendingPathComponent("Bilag", isDirectory: true)
        try FileManager.default.createDirectory(at: bilag, withIntermediateDirectories: true)
        try Data("%PDF-1.4\nSynthetic\n%%EOF".utf8).write(to: bilag.appendingPathComponent("11111111-1111-1111-1111-111111111111.pdf"))
        _ = try repo.commit(state)
        let reloaded = try repo.load()
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: reloaded), 47_200)
        XCTAssertEqual(reloaded.fxRevaluations.first?.foreignRemainingMinor, 4_000)
    }

    /// Cross-module supplier lifecycle (directive §6): purchase →
    /// partial settlement → revaluation → reversal attempt (rejected,
    /// F-08) → final settlement at the revalued carrying → reporting
    /// balances → persistence/reload, with the accounting invariants
    /// checked at the end: GL 2400 reconciles to zero, foreign and
    /// NOK both closed, total FX loss recognized exactly once.
    func testR6SupplierFXLifecycleEndToEnd() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 66_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
        _ = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertThrowsError(try PurchaseEngine.reversePayment(paymentID: payment.id,
            reason: "Synthetic correction", in: &state))
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-15",
            amountOre: 47_200, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 4_000, actualDebitOre: 47_200, bankFeeOre: 0),
            in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2400", date: "2027-01-15", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "8160", date: "2026-12-31", state: state), 6_200)
        for entry in state.journal {
            XCTAssertEqual(entry.postings.map(\.amountOre).reduce(0, +), 0, "every journal must balance")
        }
        try LedgerEngine.validate(state)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("R6FXLife-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let bilag = dir.appendingPathComponent("Bilag", isDirectory: true)
        try FileManager.default.createDirectory(at: bilag, withIntermediateDirectories: true)
        try Data("%PDF-1.4\nSynthetic\n%%EOF".utf8).write(to: bilag.appendingPathComponent("11111111-1111-1111-1111-111111111111.pdf"))
        _ = try repo.commit(state)
        let reloaded = try repo.load()
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: reloaded), 0)
        XCTAssertEqual(reloaded.journal.count, state.journal.count)
    }

    /// Without a dependent revaluation, payment reversal keeps
    /// working exactly as before (balances restored, history kept).
    func testR6PaymentReversalWithoutRevaluationStillWorks() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 66_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
        _ = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Synthetic correction", in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 110_000)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 10_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2400", date: "2026-12-31", state: state), -110_000)
        try LedgerEngine.validate(state)
    }
}

/// Round 7 preservation tests (R7 directive §5 / Work Round 6 K3
/// matrix): FX noncash stays fail-closed until an approved
/// foreign-principal model exists, and a tampered stored revaluation
/// basis is caught by validation. All synthetic.
final class FXRound7Tests: XCTestCase {

    private func foreignPurchase(state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/11111111-1111-1111-1111-111111111111.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        return try PurchaseEngine.post(draft, in: &state)
    }

    /// Work's Round 6 K3 probe: an owner-paid noncash settlement
    /// against a foreign-currency purchase is rejected before
    /// mutation (NonCashSettlement.swift requires
    /// `foreignDetails == nil`). The foreign principal and the NOK
    /// carrying amount both stay exactly as booked.
    func testR7ForeignNonCashSettlementIsRejected() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: UUID(), kind: .ownerPaid,
            purchaseID: purchase.id, date: "2026-11-10", amountOre: 20_000, reason: "Synthetic",
            attachmentPaths: ["Bilag/11111111-1111-1111-1111-111111111111.pdf"],
            ownerName: "Synthetic owner", state: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(FXRevaluationEngine.foreignRemainingMinor(purchaseID: purchase.id, state: state), 10_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 110_000)
        try LedgerEngine.validate(state)
    }

    /// Stored-basis corruption: the revaluation record's stored
    /// foreign remainder is rewritten in the persisted JSON (4,000 →
    /// 9,999 minor). Validation replays the basis from the payment
    /// timeline (Round 6, F-08 defence in depth) and rejects the
    /// state, so the corruption can neither validate nor commit.
    func testR7TamperedRevaluationBasisFailsValidation() throws {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 66_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
        _ = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        try LedgerEngine.validate(state)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var revaluations = json["fxRevaluations"] as! [[String: Any]]
        XCTAssertEqual(revaluations.count, 1)
        revaluations[0]["foreignRemainingMinor"] = 9_999
        json["fxRevaluations"] = revaluations
        let tampered = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertThrowsError(try LedgerEngine.validate(tampered))
        XCTAssertThrowsError(try FXRevaluationEngine.validate(tampered))
    }
}

/// Round 8A (R7-08): the persisted NOK invariants of a revaluation
/// record are recomputed at validation — previous carrying replayed
/// from the purchase timeline, new carrying from the stored foreign
/// remainder × the stored closing rate. Work's three tampered
/// candidates below all validated, committed and reloaded in
/// Round 7; each must now fail validation (and therefore commit,
/// which validates first). The untampered chain and a two-step
/// revaluation chain must keep validating exactly.
final class FXRound8Tests: XCTestCase {

    private func foreignPurchase(state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        return try PurchaseEngine.post(draft, in: &state)
    }

    /// Work's base chain: 100 EUR at 11.00; pay 60 EUR (carrying
    /// 66 000 øre, actual debit 69 000 øre, no fee); revalue the
    /// remaining 40 EUR on 2026-12-31 at 11.80 → previous 44 000,
    /// new 47 200, difference +3 200.
    private func baseChain() throws -> LedgerState {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10",
            amountOre: 66_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
        let revaluation = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(revaluation.previousCarryingOre, 44_000)
        XCTAssertEqual(revaluation.newCarryingOre, 47_200)
        XCTAssertEqual(revaluation.differenceOre, 3_200)
        try LedgerEngine.validate(state)
        return state
    }

    private func tampered(_ state: LedgerState, mutate: (inout [String: Any]) -> Void) throws -> LedgerState {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var revaluations = json["fxRevaluations"] as! [[String: Any]]
        XCTAssertEqual(revaluations.count, 1)
        mutate(&revaluations[0])
        json["fxRevaluations"] = revaluations
        return try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Work variant (a): the stored closing rate is raised to 12.00
    /// while the stored new carrying keeps the 11.80 value.
    func testR8TamperedClosingRateFailsValidation() throws {
        let state = try baseChain()
        let forged = try tampered(state) { $0["closingRateTenThousandths"] = 120_000 }
        XCTAssertThrowsError(try FXRevaluationEngine.validate(forged))
        XCTAssertThrowsError(try LedgerEngine.validate(forged))
    }

    /// Work variant (b): previous and new carrying are both shifted
    /// by +1 000 øre, so the stored difference still matches.
    func testR8ShiftedCarryingPairFailsValidation() throws {
        let state = try baseChain()
        let forged = try tampered(state) {
            $0["previousCarryingOre"] = 45_000
            $0["newCarryingOre"] = 48_200
        }
        XCTAssertThrowsError(try FXRevaluationEngine.validate(forged))
        XCTAssertThrowsError(try LedgerEngine.validate(forged))
    }

    /// Work variant (c): the difference is rewritten to 1 000 øre
    /// and the journal is rebalanced to match it — internally
    /// consistent, economically wrong (the rate implies 47 200).
    func testR8RebalancedDifferenceFailsValidation() throws {
        let state = try baseChain()
        var forged = try tampered(state) {
            $0["newCarryingOre"] = 45_000
            $0["differenceOre"] = 1_000
        }
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(forged)) as! [String: Any]
        var journals = json["journal"] as! [[String: Any]]
        let index = try XCTUnwrap(journals.firstIndex { ($0["source"] as? String) == "fxRevaluation" })
        journals[index]["postings"] = [
            ["account": "8160", "amountOre": 1_000],
            ["account": "2400", "amountOre": -1_000]]
        json["journal"] = journals
        forged = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertThrowsError(try FXRevaluationEngine.validate(forged))
        XCTAssertThrowsError(try LedgerEngine.validate(forged))
    }

    /// Novel positive chain: a second revaluation after a partial
    /// settlement at the revalued carrying amount replays exactly,
    /// survives reload, and tampering with the FIRST record of the
    /// chain is still caught.
    func testR8SecondRevaluationChainReplays() throws {
        var state = try baseChain()
        let purchase = try XCTUnwrap(state.purchases.first)
        // Settle 20 of the remaining 40 EUR at the revalued carrying
        // amount (23 600 øre), so no new FX difference arises.
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-15",
            amountOre: 23_600, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 2_000, actualDebitOre: 23_600, bankFeeOre: 0),
            in: &state)
        let second = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2027-06-30",
            closingRateTenThousandths: 125_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(second.foreignRemainingMinor, 2_000)
        XCTAssertEqual(second.previousCarryingOre, 23_600)
        XCTAssertEqual(second.newCarryingOre, 25_000)
        XCTAssertEqual(second.differenceOre, 1_400)
        try LedgerEngine.validate(state)
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        try LedgerEngine.validate(reloaded)

        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var revaluations = json["fxRevaluations"] as! [[String: Any]]
        XCTAssertEqual(revaluations.count, 2)
        revaluations[0]["differenceOre"] = 3_201
        json["fxRevaluations"] = revaluations
        let forged = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertThrowsError(try LedgerEngine.validate(forged))
    }
}

/// Round 8B (D8B-6): rate-source provenance. Work's Round 8A FX
/// probe showed a revaluation whose stored rate source was blanked
/// to "  " still passed LedgerEngine.validate — only the booking
/// path checked the field. Engine records now carry provenance
/// version 2 and validate re-checks the source with the rest of the
/// record; pre-v2 records stay readable under the explicit legacy
/// path and are listed for manual source review instead of being
/// bricked or silently upgraded.
final class FXRound8BTests: XCTestCase {

    private func foreignPurchase(state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        return try PurchaseEngine.post(draft, in: &state)
    }

    private func revaluedState() throws -> (state: LedgerState, record: FXRevaluation) {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10", amountOre: 66_000,
            account: "1920", foreign: ForeignPaymentDetails(paidForeignMinor: 6_000, actualDebitOre: 69_000, bankFeeOre: 0),
            in: &state)
        let record = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        return (state, record)
    }

    private func rebuilt(_ record: FXRevaluation, rateSource: String, version: Int?) -> FXRevaluation {
        FXRevaluation(id: record.id, purchaseID: record.purchaseID, date: record.date,
            currencyCode: record.currencyCode, foreignRemainingMinor: record.foreignRemainingMinor,
            closingRateTenThousandths: record.closingRateTenThousandths, rateSource: rateSource,
            previousCarryingOre: record.previousCarryingOre, newCarryingOre: record.newCarryingOre,
            differenceOre: record.differenceOre, journalID: record.journalID, rateSourceVersion: version)
    }

    func testR8BVersionedRecordWithBlankSourceFailsValidation() throws {
        let (state, record) = try revaluedState()
        XCTAssertEqual(record.rateSourceVersion, 2)
        XCTAssertTrue(FXRevaluationEngine.recordsNeedingSourceReview(state).isEmpty)
        try LedgerEngine.validate(state)

        var tampered = state
        tampered.fxRevaluations = [rebuilt(record, rateSource: "  ", version: 2)]
        XCTAssertThrowsError(try LedgerEngine.validate(tampered))
        // The same rejection holds after a persistence round trip —
        // the load path runs the same validation.
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(tampered))
        XCTAssertThrowsError(try LedgerEngine.validate(reloaded))

        var unknownVersion = state
        unknownVersion.fxRevaluations = [rebuilt(record, rateSource: "Synthetic closing rate", version: 3)]
        XCTAssertThrowsError(try LedgerEngine.validate(unknownVersion))
    }

    func testR8BLegacyBlankSourceRecordLoadsAndNeedsReview() throws {
        let (state, record) = try revaluedState()
        var legacy = state
        legacy.fxRevaluations = [rebuilt(record, rateSource: "", version: nil)]
        // Legacy records are NOT bricked and no source is invented:
        // the state validates, and the record is surfaced for
        // explicit manual review through the compatibility path.
        try LedgerEngine.validate(legacy)
        XCTAssertEqual(FXRevaluationEngine.recordsNeedingSourceReview(legacy).map(\.id), [record.id])
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(legacy))
        try LedgerEngine.validate(reloaded)
        XCTAssertEqual(FXRevaluationEngine.recordsNeedingSourceReview(reloaded).count, 1)
    }
}
