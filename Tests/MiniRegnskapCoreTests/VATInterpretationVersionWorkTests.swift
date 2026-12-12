import XCTest
@testable import MiniRegnskapCore

final class VATInterpretationVersionWorkTests: XCTestCase {
    private func reviewed() throws -> (LedgerState, VATSettlement) {
        var state = try preparedLedger(vat: true)
        var input = ManualInput(); input.kind = .income; input.account = "3200"
        input.date = "2027-01-15"; input.memo = "Synthetic sale"; input.amountOre = 12_500; input.taxCode = .output25
        _ = try LedgerEngine.postManual(input, state: &state)
        let settlement = try VATEngine.review(period: VATPeriod(year: 2027, term: 1), today: "2027-03-01", state: &state)
        return (state, settlement)
    }
    private func withVersion(_ report: VATReport, _ version: Int?) -> VATReport {
        VATReport(period: report.period, rows: report.rows, payableOre: report.payableOre, issues: report.issues,
                  sourceJournalIDs: report.sourceJournalIDs, interpretationVersion: version)
    }

    func testReviewStampsVersionAndRoundTrips() throws {
        let (state, settlement) = try reviewed()
        let frozen = try XCTUnwrap(settlement.frozenReport)
        XCTAssertEqual(frozen.interpretationVersion, 1)
        XCTAssertEqual(settlement.history.last?.report?.interpretationVersion, 1)
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.vatSettlements.first?.frozenReport, frozen)
        XCTAssertFalse(VATEngine.interpretationRequiresReview(frozen: frozen))
        XCTAssertTrue(VATEngine.interpretationRequiresReview(frozen: frozen, activeVersion: 2))
        XCTAssertEqual(restored.vatSettlements.first?.frozenReport, frozen)
    }

    func testUnstampedLegacyReviewStillApprovesWithoutRetroactiveStamp() throws {
        var (state, settlement) = try reviewed()
        let i = try XCTUnwrap(state.vatSettlements.firstIndex(where: { $0.id == settlement.id }))
        let legacy = withVersion(try XCTUnwrap(settlement.frozenReport), nil)
        state.vatSettlements[i].frozenReport = legacy
        XCTAssertFalse(VATEngine.interpretationRequiresReview(frozen: legacy))
        XCTAssertTrue(VATEngine.interpretationRequiresReview(frozen: legacy, activeVersion: 2))
        settlement = try VATEngine.approve(period: settlement.period, today: "2027-03-02", state: &state)
        XCTAssertNil(settlement.frozenReport?.interpretationVersion)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertNil(restored.vatSettlements.first?.frozenReport?.interpretationVersion)
        XCTAssertNoThrow(try LedgerEngine.validate(restored))
    }

    func testReopenRetainsPriorFrozenHistoryAndReapprovalStampsVersion() throws {
        var (state, settlement) = try reviewed()
        settlement = try VATEngine.approve(period: settlement.period, today: "2027-03-02", state: &state)
        let prior = try XCTUnwrap(settlement.frozenReport)
        try VATEngine.reopenApproved(period: settlement.period, reason: "Synthetic correction", on: "2027-03-03", state: &state)
        XCTAssertTrue(state.vatSettlements[0].history.contains { $0.action == "approved" && $0.report == prior })
        let rechecked = try VATEngine.review(period: settlement.period, today: "2027-03-04", state: &state)
        XCTAssertEqual(rechecked.frozenReport?.interpretationVersion, 1)
        _ = try VATEngine.approve(period: settlement.period, today: "2027-03-05", state: &state)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
        XCTAssertTrue(state.vatSettlements[0].history.contains { $0.action == "approved" && $0.report == prior })
    }

    func testUnknownVersionFailsClosedWithoutMutatingFrozen() throws {
        var (state, settlement) = try reviewed()
        let i = try XCTUnwrap(state.vatSettlements.firstIndex(where: { $0.id == settlement.id }))
        let future = withVersion(try XCTUnwrap(settlement.frozenReport), 2)
        state.vatSettlements[i].frozenReport = future
        let before = state
        XCTAssertTrue(VATEngine.interpretationRequiresReview(frozen: future))
        XCTAssertThrowsError(try VATEngine.approve(period: settlement.period, today: "2027-03-02", state: &state))
        XCTAssertEqual(state, before)
    }
    func testSettlementComponentsRejectUnknownAccountOverflowAndUnbalancedBasis() throws {
        let id = UUID()
        let unknown = SettlementApprovalRecord(contractVersion: 2, journalID: nil, approvedOn: "2027-03-01", payableOre: 0,
            components: [SettlementComponent(journalID: id, account: "2720", amountOre: 1, code: .input25)])
        XCTAssertThrowsError(try unknown.expectedPostings())
        let overflow = SettlementApprovalRecord(contractVersion: 2, journalID: nil, approvedOn: "2027-03-01", payableOre: 0,
            components: [SettlementComponent(journalID: id, account: "2700", amountOre: Int64.max, code: .output25),
                         SettlementComponent(journalID: id, account: "2700", amountOre: 1, code: .output25)])
        XCTAssertThrowsError(try overflow.expectedPostings())
        let unbalanced = SettlementApprovalRecord(contractVersion: 2, journalID: nil, approvedOn: "2027-03-01", payableOre: 100,
            components: [SettlementComponent(journalID: id, account: "2700", amountOre: -99, code: .output25)])
        XCTAssertThrowsError(try unbalanced.expectedPostings())
    }

    func testRecoveredBadDebtSettlesActualOutputControlAccount() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let first = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: first, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: first, today: "2027-03-01", state: &state)
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: 0, effectiveOn: "2027-01-20", recordedOn: "2027-01-20",
            evidence: ["Synthetic verification"], reviewer: "Test reviewer", reviewerRole: "Accountant",
            attestationStatement: "Verified", state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, vatInvoicedDate: "2027-01-15",
            vatPeriodYear: 2027, evidence: ["Synthetic bankruptcy"], asOf: "2027-08-01")
        let accounting = BadDebtEngine.evaluateAccountingLoss(evidence: ["Synthetic final loss"], asOf: "2027-08-01")
        let tax = IncomeTaxDeductionAssessment(decision: .eligible, deductionActuallyClaimed: true,
            deductionTaxYear: 2027, evidence: ["Synthetic tax return"], assessedOn: "2027-08-01")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2027-08-01",
            accounting: accounting, incomeTax: tax, vat: vat, state: &state)
        let fourth = VATPeriod(year: 2027, term: 4)
        _ = try VATEngine.review(period: fourth, today: "2027-09-10", state: &state)
        _ = try VATEngine.approve(period: fourth, today: "2027-09-10", state: &state)
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-v2-recovery-1",
            amountOre: 62_500, on: "2027-11-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
        let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertTrue(entry.postings.contains(Posting(account: "2700", amountOre: -12_500)))
        let sixth = VATPeriod(year: 2027, term: 6)
        _ = try VATEngine.review(period: sixth, today: "2028-01-15", state: &state)
        let approved = try VATEngine.approve(period: sixth, today: "2028-01-15", state: &state)
        let settlement = try XCTUnwrap(state.journal.first { $0.id == approved.journalID })
        XCTAssertEqual(settlement.postings, [Posting(account: "2700", amountOre: 12_500),
                                             Posting(account: "2740", amountOre: -12_500)])
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2700", date: "2028-12-31", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2710", date: "2028-12-31", state: state), 0)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertNoThrow(try LedgerEngine.validate(restored))
    }

}
