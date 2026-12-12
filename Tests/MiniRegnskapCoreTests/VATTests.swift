import XCTest
@testable import MiniRegnskapCore

final class VATTests: XCTestCase {
    private func manual(_ state: inout LedgerState, income: Bool, code: VATCode, amount: Int64, date: String = "2027-01-15") throws {
        var input = ManualInput(); input.kind = income ? .income : .expense; input.account = income ? "3200" : "4000"
        input.date = date; input.memo = "MVA-test"; input.amountOre = amount; input.taxCode = code
        _ = try LedgerEngine.postManual(input, state: &state)
    }
    func testDefaultDisabledAndAllSixPeriodBoundaries() throws {
        let disabled = LedgerState(); XCTAssertFalse(disabled.vatSettings.enabled)
        XCTAssertThrowsError(try VATEngine.report(period: VATPeriod(year: 2027, term: 1), state: disabled))
        let state = try preparedLedger(vat: true)
        for term in 1...6 {
            let period = VATPeriod(year: 2027, term: term)
            XCTAssertTrue(DateOnly.isValid(period.startDate)); XCTAssertTrue(DateOnly.isValid(period.endDate))
            XCTAssertEqual(period.startDate, String(format: "2027-%02d-01", term * 2 - 1))
            XCTAssertTrue(period.contains(period.startDate)); XCTAssertTrue(period.contains(period.endDate))
            XCTAssertFalse(period.contains(DateOnly.addDays(1, to: period.endDate)))
            XCTAssertTrue(try VATEngine.report(period: period, state: state).rows.isEmpty)
        }
        XCTAssertEqual(VATPeriod(year: 2028, term: 1).endDate, "2028-02-29")
        XCTAssertThrowsError(try VATEngine.report(period: VATPeriod(year: 2027, term: 7), state: state))
    }
    func testDomesticCodesGroupOutputBasesAndInputDeductions() throws {
        var state = try preparedLedger(vat: true)
        for (output, input, gross) in [(VATCode.output25, VATCode.input25, Int64(12500)), (.output15, .input15, 11500), (.output12, .input12, 11200)] {
            try manual(&state, income: true, code: output, amount: gross)
            try manual(&state, income: false, code: input, amount: gross / 2)
        }
        let report = try VATEngine.report(period: VATPeriod(year: 2027, term: 1), state: state)
        XCTAssertEqual(report.rows.count, 6); XCTAssertTrue(report.issues.isEmpty)
        XCTAssertEqual(report.rows.first { $0.code == .output25 }?.baseOre, 10000)
        XCTAssertEqual(report.rows.first { $0.code == .input25 }?.taxOre, -1250)
        XCTAssertNil(report.rows.first { $0.code == .input25 }?.baseOre)
        XCTAssertEqual(report.payableOre, 2600)
        try LedgerEngine.validate(state)
    }
    func testApproveBooksSettlementLocksAndReopenPreservesHistory() throws {
        var state = try preparedLedger(vat: true)
        try manual(&state, income: true, code: .output25, amount: 12500)
        try manual(&state, income: false, code: .input25, amount: 2500)
        let period = VATPeriod(year: 2027, term: 1)
        XCTAssertThrowsError(try VATEngine.review(period: period, today: "2027-02-28", state: &state))
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        let approved = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        XCTAssertEqual(approved.status, .approved); XCTAssertEqual(approved.frozenReport?.payableOre, 2000)
        let entry = try XCTUnwrap(state.journal.first { $0.id == approved.journalID })
        XCTAssertEqual(entry.postings, [Posting(account: "2700", amountOre: 2500), Posting(account: "2710", amountOre: -500), Posting(account: "2740", amountOre: -2000)])
        XCTAssertEqual(try VATEngine.report(period: period, state: state), approved.frozenReport)
        XCTAssertThrowsError(try manual(&state, income: false, code: .input25, amount: 125))
        XCTAssertThrowsError(try VATEngine.approve(period: period, today: "2027-03-02", state: &state))
        try LedgerEngine.validate(state)
        try VATEngine.reopenApproved(period: period, reason: "Ekstra bilag", on: "2027-03-02", state: &state)
        XCTAssertEqual(state.vatSettlements[0].status, .draft)
        XCTAssertEqual(state.journal.last?.reversesID, entry.id)
        XCTAssertEqual(state.journal.filter { $0.source == .vatSettlement }.flatMap(\.postings).reduce(0) { $0 + $1.amountOre }, 0)
        try manual(&state, income: false, code: .input25, amount: 1250)
        _ = try VATEngine.review(period: period, today: "2027-03-02", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-02", state: &state)
        XCTAssertEqual(state.vatSettlements[0].frozenReport?.payableOre, 1750)
        XCTAssertEqual(state.vatSettlements[0].history.filter { $0.action == "approved" }.compactMap(\.report).map(\.payableOre), [2000, 1750])
        try LedgerEngine.validate(state)
    }
    func testReviewedNumbersRequireFreshReviewAfterChanges() throws {
        var state = try preparedLedger(vat: true); let period = VATPeriod(year: 2027, term: 1)
        try manual(&state, income: true, code: .output25, amount: 12500)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        try manual(&state, income: false, code: .input25, amount: 1250)
        XCTAssertThrowsError(try VATEngine.approve(period: period, today: "2027-03-01", state: &state))
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        try LedgerEngine.validate(state)
    }
    func testAnnualPermissionAndFrequencyOverlap() throws {
        var state = try preparedLedger(vat: true); let annual = VATPeriod(year: 2027, term: 0)
        XCTAssertThrowsError(try VATEngine.report(period: annual, state: state))
        state.vatSettings.annualReportingAllowed = true
        XCTAssertEqual(annual.startDate, "2027-01-01"); XCTAssertEqual(annual.endDate, "2027-12-31")
        _ = try VATEngine.review(period: annual, today: "2028-01-01", state: &state)
        XCTAssertThrowsError(try VATEngine.review(period: VATPeriod(year: 2027, term: 1), today: "2028-01-01", state: &state))
        _ = try VATEngine.approve(period: annual, today: "2028-01-01", state: &state)
        XCTAssertNil(state.vatSettlements[0].journalID)
        try LedgerEngine.validate(state)
    }
    func testSubmittedRequiresReceiptAndNeverMeansOnlyApproved() throws {
        var state = try preparedLedger(vat: true); let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        XCTAssertNil(state.vatSettlements[0].submittedOn)
        XCTAssertThrowsError(try VATEngine.markSubmitted(period: period, on: "2027-03-01", externalReference: "REF", receiptPath: "", state: &state))
        try VATEngine.markSubmitted(period: period, on: "2027-03-01", externalReference: "REF", receiptPath: "Bilag/\(UUID().uuidString).pdf", state: &state)
        XCTAssertEqual(state.vatSettlements[0].status, .submittedExternal)
        XCTAssertThrowsError(try VATEngine.reopenApproved(period: period, reason: "Feil", on: "2027-03-02", state: &state))
        try LedgerEngine.validate(state)
    }
    func testUnclassifiedSaleBlocksAndCrossPeriodReversalDoesNotHideIt() throws {
        var state = try preparedLedger(vat: true)
        try manual(&state, income: true, code: .none, amount: 10000)
        let id = state.journal[0].id
        _ = try LedgerEngine.reverseEntry(id: id, on: "2027-03-02", reason: "Feil kode", state: &state)
        let period = VATPeriod(year: 2027, term: 1)
        XCTAssertFalse(try VATEngine.report(period: period, state: state).issues.isEmpty)
        XCTAssertThrowsError(try VATEngine.review(period: period, today: "2027-03-02", state: &state))
    }
    func testSamePeriodReversalAndPreRegistrationCreditCanBeReviewed() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2027-02-01"
        let draft = try draftInvoice(state: &state, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        _ = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2027-02-10", reason: "Retur før registrering", state: &state)
        try manual(&state, income: true, code: .none, amount: 10000, date: "2027-02-15")
        _ = try LedgerEngine.reverseEntry(id: state.journal.last!.id, on: "2027-02-16", reason: "Feil", state: &state)
        let report = try VATEngine.report(period: VATPeriod(year: 2027, term: 1), state: state)
        XCTAssertTrue(report.issues.isEmpty)
        _ = try VATEngine.review(period: report.period, today: "2027-03-01", state: &state)
    }
    func testCorruptedSettlementJournalIsRejected() throws {
        var state = try preparedLedger(vat: true)
        try manual(&state, income: true, code: .output25, amount: 12500)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        state.vatSettlements[0].journalID = nil
        XCTAssertThrowsError(try LedgerEngine.validate(state))
    }
    func testSubmittedVATBooksPartialPaymentInterestAndCompletionSeparately() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let period = VATPeriod(year: 2026, term: 4)
        try manual(&state, income: true, code: .output25, amount: 12500, date: "2026-07-15")
        _ = try VATEngine.review(period: period, today: "2026-09-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2026-09-01", state: &state)
        XCTAssertThrowsError(try VATEngine.registerMovement(period: period, kind: .payment, on: "2026-09-03", amountOre: 2500,
                                                             paymentAccount: "1920", reference: "KID", state: &state))
        try VATEngine.markSubmitted(period: period, on: "2026-09-02", externalReference: "SKATT-1",
                                    receiptPath: "Bilag/\(UUID().uuidString).pdf", state: &state)
        let first = try VATEngine.registerMovement(period: period, kind: .payment, on: "2026-09-03", amountOre: 1000,
                                                   paymentAccount: "1920", reference: "KID", state: &state)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "2740", amountOre: 1000), Posting(account: "1920", amountOre: -1000)])
        XCTAssertEqual(first.journalID, state.journal.last?.id)
        XCTAssertEqual(try VATEngine.remainingOre(for: state.vatSettlements[0]), 1500)
        XCTAssertThrowsError(try VATEngine.markComplete(period: period, on: "2026-09-03", state: &state))
        _ = try VATEngine.registerMovement(period: period, kind: .interest, on: "2026-09-04", amountOre: 50,
                                           paymentAccount: "1920", reference: "RENTE", state: &state)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "8150", amountOre: 50), Posting(account: "1920", amountOre: -50)])
        XCTAssertEqual(try VATEngine.remainingOre(for: state.vatSettlements[0]), 1500)
        XCTAssertThrowsError(try VATEngine.registerMovement(period: period, kind: .payment, on: "2026-09-04", amountOre: 1501,
                                                             paymentAccount: "1920", reference: "KID", state: &state))
        _ = try VATEngine.registerMovement(period: period, kind: .payment, on: "2026-09-04", amountOre: 1500,
                                           paymentAccount: "1920", reference: "KID", state: &state)
        try VATEngine.markComplete(period: period, on: "2026-09-04", state: &state)
        XCTAssertEqual(try VATEngine.remainingOre(for: state.vatSettlements[0]), 0)
        XCTAssertNotNil(state.vatSettlements[0].completedOn)
        XCTAssertThrowsError(try VATEngine.registerMovement(period: period, kind: .fee, on: "2026-09-05", amountOre: 10,
                                                             paymentAccount: "1920", reference: "GEBYR", state: &state))
        try VATEngine.reopenFollowUp(period: period, on: "2026-09-05", reason: "Nytt gebyr", state: &state)
        _ = try VATEngine.registerMovement(period: period, kind: .fee, on: "2026-09-05", amountOre: 10,
                                           paymentAccount: "1920", costAccount: "7790", reference: "GEBYR", state: &state)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "7790", amountOre: 10), Posting(account: "1920", amountOre: -10)])
        try VATEngine.markComplete(period: period, on: "2026-09-05", state: &state)
        try LedgerEngine.validate(state)
    }
    func testVATRefundAndOldSettlementDecode() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let period = VATPeriod(year: 2026, term: 4)
        try manual(&state, income: false, code: .input25, amount: 12500, date: "2026-07-15")
        _ = try VATEngine.review(period: period, today: "2026-09-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2026-09-01", state: &state)
        try VATEngine.markSubmitted(period: period, on: "2026-09-02", externalReference: "SKATT-2",
                                    receiptPath: "Bilag/\(UUID().uuidString).pdf", state: &state)
        _ = try VATEngine.registerMovement(period: period, kind: .refund, on: "2026-09-20", amountOre: 2500,
                                           paymentAccount: "1920", reference: "SKATT-2", state: &state)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "1920", amountOre: 2500), Posting(account: "2740", amountOre: -2500)])
        try VATEngine.markComplete(period: period, on: "2026-09-20", state: &state)
        try LedgerEngine.validate(state)
        let encoded = try JSONEncoder().encode(state.vatSettlements[0])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "movements"); object.removeValue(forKey: "completedOn")
        let old = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(VATSettlement.self, from: old)
        XCTAssertTrue(decoded.movements.isEmpty); XCTAssertNil(decoded.completedOn)
    }
}

/// Round 8B (D8B-5): settlement contract v2. The clearing follows
/// the GL account each component actually posted to — the R7-07
/// defect (bad-debt correction reported as input but posted to
/// 2700, leaving a dormant D2700/K2710 pair under v1) cannot occur;
/// unattributed control-account postings stop the approval; legacy
/// v1 approvals keep validating under the explicit v1 rule; and the
/// direct progression methods re-verify the approval basis.
final class VATRound8BTests: XCTestCase {
    private func manual(_ state: inout LedgerState, income: Bool, code: VATCode, amount: Int64, date: String = "2027-01-15") throws {
        var input = ManualInput(); input.kind = income ? .income : .expense; input.account = income ? "3200" : "4000"
        input.date = date; input.memo = "MVA-test"; input.amountOre = amount; input.taxCode = code
        _ = try LedgerEngine.postManual(input, state: &state)
    }

    private func issuedInvoice(state: inout LedgerState) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
    }

    private func writeOffFull(state: inout LedgerState, invoice: SalesDocument, on: String, asOf: String) throws {
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: asOf)
        let accounting = BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
        // Round 9 Architecture (§4) fixture addition: the verified
        // security position (a documented zero) is recorded before
        // the booking — first-booking establishment was removed by
        // Work's Round 9 audit.
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: 0, effectiveOn: "2027-01-20", recordedOn: "2027-01-20",
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre, on: on,
            accounting: accounting, incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
    }

    /// Work's R7-07 probe under v2: sale in term 1, bad-debt
    /// correction in term 4. Term 4's settlement journal must clear
    /// 2700 — where the correction actually posted — and must NOT
    /// fabricate a 2710 line. After both settlements the attributed
    /// control accounts net to zero; no dormant pair remains.
    func testR8BSettlementV2CrossPeriodBadDebtClears2700() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issuedInvoice(state: &state)
        let term1 = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: term1, today: "2027-03-01", state: &state)
        let approved1 = try VATEngine.approve(period: term1, today: "2027-03-01", state: &state)
        XCTAssertEqual(approved1.settlementContractVersion, 2)
        XCTAssertEqual(approved1.approvalRecords.count, 1)
        let journal1 = try XCTUnwrap(state.journal.first { $0.id == approved1.journalID })
        XCTAssertEqual(journal1.postings, [Posting(account: "2700", amountOre: 25_000),
                                           Posting(account: "2740", amountOre: -25_000)])

        try writeOffFull(state: &state, invoice: invoice, on: "2027-08-01", asOf: "2027-08-01")
        let writeOffEntry = try XCTUnwrap(state.journal.first { $0.source == .badDebtWriteOff })
        let term4 = VATPeriod(year: 2027, term: 4)
        let report4 = try VATEngine.report(period: term4, state: state)
        XCTAssertEqual(report4.payableOre, -25_000)
        _ = try VATEngine.review(period: term4, today: "2027-09-10", state: &state)
        let approved4 = try VATEngine.approve(period: term4, today: "2027-09-10", state: &state)
        XCTAssertEqual(approved4.settlementContractVersion, 2)
        let journal4 = try XCTUnwrap(state.journal.first { $0.id == approved4.journalID })
        XCTAssertEqual(journal4.postings, [Posting(account: "2700", amountOre: -25_000),
                                           Posting(account: "2740", amountOre: 25_000)])
        let record = try XCTUnwrap(approved4.approvalRecords.first)
        XCTAssertEqual(record.contractVersion, 2)
        XCTAssertEqual(record.components, [SettlementComponent(journalID: writeOffEntry.id, account: "2700",
                                                               amountOre: 25_000, code: .input25,
                                                               specification: VATSpecification.tapPaKrav)])
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2700", date: "2027-12-31", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2710", date: "2027-12-31", state: state), 0)
        try LedgerEngine.validate(state)
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        try LedgerEngine.validate(reloaded)
    }

    /// Sale and its write-off in the SAME period: output +25 000 and
    /// the tapPåKrav correction −25 000 both live on 2700 and cancel.
    /// Contract v1 would have booked a non-empty clearing journal
    /// (2700 +25 000 / 2710 −25 000) inventing a 2710 movement that
    /// never happened; v2 correctly books NO settlement journal.
    func testR8BSettlementV2SamePeriodWriteOffNetsToNoJournal() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issuedInvoice(state: &state)
        try writeOffFull(state: &state, invoice: invoice, on: "2027-02-15", asOf: "2027-02-15")
        let term1 = VATPeriod(year: 2027, term: 1)
        let report = try VATEngine.report(period: term1, state: state)
        XCTAssertEqual(report.payableOre, 0)
        XCTAssertTrue(report.issues.isEmpty)
        _ = try VATEngine.review(period: term1, today: "2027-03-01", state: &state)
        let approved = try VATEngine.approve(period: term1, today: "2027-03-01", state: &state)
        XCTAssertNil(approved.journalID)
        XCTAssertEqual(approved.settlementContractVersion, 2)
        XCTAssertEqual(approved.approvalRecords.count, 1)
        XCTAssertNil(approved.approvalRecords.first?.journalID)
        XCTAssertTrue(state.journal.filter { $0.source == .vatSettlement }.isEmpty)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2700", date: "2027-12-31", state: state), 0)
        try LedgerEngine.validate(state)
    }

    /// A manual posting on 2700 with no VAT breakdown is legitimate
    /// bookkeeping the report cannot attribute. The review passes
    /// (the report is unaffected), but the APPROVAL must stop with
    /// manual clarification instead of sweeping the unattributed
    /// 1 000 øre into the settlement.
    func testR8BUnattributedControlPostingBlocksApproval() throws {
        var state = try preparedLedger(vat: true)
        try manual(&state, income: true, code: .output25, amount: 12500)
        state.journal.append(JournalEntry(number: state.nextVoucherNumber, date: "2027-01-20",
            memo: "Manuell korreksjon uten MVA-grunnlag",
            postings: [Posting(account: "2700", amountOre: 1000), Posting(account: "1920", amountOre: -1000)],
            source: .manual))
        state.nextVoucherNumber += 1
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        XCTAssertThrowsError(try VATEngine.approve(period: period, today: "2027-03-01", state: &state))
        XCTAssertEqual(state.vatSettlements[0].status, .reviewed)
        XCTAssertNil(state.vatSettlements[0].settlementContractVersion)
        XCTAssertTrue(state.journal.filter { $0.source == .vatSettlement }.isEmpty)
    }

    /// Legacy compatibility, explicit rule: an approval with NO
    /// contract version validates under v1 semantics (its journal
    /// matches the v1 derivation of its frozen report — identical
    /// here because the period has no bad-debt component). An
    /// UNKNOWN version fails closed.
    func testR8BLegacyV1ApprovalStillValidatesAndUnknownVersionFails() throws {
        var state = try preparedLedger(vat: true)
        try manual(&state, income: true, code: .output25, amount: 12500)
        try manual(&state, income: false, code: .input25, amount: 2500)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        var legacy = state
        legacy.vatSettlements[0].settlementContractVersion = nil
        legacy.vatSettlements[0].approvalRecords = []
        try LedgerEngine.validate(legacy)
        var unknown = state
        unknown.vatSettlements[0].settlementContractVersion = 3
        XCTAssertThrowsError(try LedgerEngine.validate(unknown))
    }

    /// Reopen keeps the first approval's record; re-approval appends
    /// its own. Afterwards the direct progression boundary verifies
    /// the basis: with the settlement journal tampered, markSubmitted
    /// throws in the engine itself (Work's Round 8A frozen-path probe
    /// previously progressed in memory and was stopped only by the
    /// repository), and full validation rejects the state too.
    func testR8BReopenReapproveAppendsRecordAndProgressionVerifiesBasis() throws {
        var state = try preparedLedger(vat: true)
        try manual(&state, income: true, code: .output25, amount: 12500)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        try VATEngine.reopenApproved(period: period, reason: "Ekstra kontroll", on: "2027-03-02", state: &state)
        XCTAssertNil(state.vatSettlements[0].settlementContractVersion)
        XCTAssertEqual(state.vatSettlements[0].approvalRecords.count, 1)
        _ = try VATEngine.review(period: period, today: "2027-03-02", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-02", state: &state)
        XCTAssertEqual(state.vatSettlements[0].settlementContractVersion, 2)
        XCTAssertEqual(state.vatSettlements[0].approvalRecords.count, 2)
        try LedgerEngine.validate(state)

        var tampered = state
        let journalID = try XCTUnwrap(tampered.vatSettlements[0].journalID)
        let index = try XCTUnwrap(tampered.journal.firstIndex { $0.id == journalID })
        let original = tampered.journal[index]
        tampered.journal[index] = JournalEntry(id: original.id, number: original.number, date: original.date,
            memo: original.memo, reference: original.reference,
            postings: [Posting(account: "2700", amountOre: 1), Posting(account: "2740", amountOre: -1)],
            source: .vatSettlement, sourceID: original.sourceID, vat: original.vat)
        XCTAssertThrowsError(try VATEngine.markSubmitted(period: period, on: "2027-03-05",
            externalReference: "REF", receiptPath: "Bilag/kvittering.pdf", state: &tampered))
        XCTAssertEqual(tampered.vatSettlements[0].status, .approved)
        XCTAssertThrowsError(try LedgerEngine.validate(tampered))
    }
}
