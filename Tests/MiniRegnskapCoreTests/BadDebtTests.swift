import XCTest
@testable import MiniRegnskapCore

/// K2: bad debt / inkasso. The three assessments (accounting,
/// income-tax, VAT) are independent: an accounting write-off never
/// implies VAT correction, and VAT eligibility follows FMVA § 4-7-1
/// (alternative grounds, not cumulative) plus the 2026 related-party
/// 24-month limit in MVAL § 4-7 / FMVA § 4-7-2, with the transition
/// rule for VAT periods in 2025 or earlier. All fixtures synthetic.
/// Round 9 Architecture (§9.8): canonical encoding for the
/// state-unchanged assertions in this file. Work's Round 9
/// full-suite run failed twelve byte-equality assertions across
/// the bad-debt test files although the compared states were equal
/// in content and byte COUNT — the default JSONEncoder emits
/// dictionary keys in a non-deterministic order, so raw bytes of
/// two encodes of the same state can differ. The assertions' MEANING
/// (the state did not change) is unchanged; only the comparison is
/// canonicalised with sorted keys, exactly as Work's canonical
/// follow-up run proved (BadDebtRound9Tests 8/8). The production
/// serializer is NOT changed. Original assertions: see the pre-round
/// backup; the only change is `JSONEncoder().encode(` →
/// `canonicalEncode(` in the state-unchanged before/after
/// comparisons (round-trip encodes, whose key order is irrelevant,
/// are untouched).
func canonicalEncode<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(value)
}

final class BadDebtTests: XCTestCase {

    private func issued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .none) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: code)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
    }

    private func accountingEligible() -> AccountingLossAssessment {
        BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: "2027-08-01")
    }

    private func writeOffEntry(_ state: LedgerState, _ badCase: BadDebtCase) throws -> JournalEntry {
        try XCTUnwrap(state.journal.first { $0.id == badCase.writeOffJournalID })
    }

    /// Round 9 Architecture (§4) fixture rule: a VAT correction can
    /// only book against a recorded, verified security position —
    /// including a documented position of zero — so fixtures record
    /// the position explicitly, exactly as the product flow must.
    /// (Before this round the first booking established the position
    /// from the assessment itself; Work's Round 9 audit removed that
    /// path, and the fixtures that relied on it record the fact
    /// instead. Assertions are unchanged.)
    private func recordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64,
                                on: String = "2027-01-20") throws {
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
    }

    // MARK: - Required ledger examples

    func testK2CaseANoVATBadDebtPostsExpenseAgainstReceivable() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        let entry = try writeOffEntry(state, badCase)
        XCTAssertEqual(entry.postings, [Posting(account: "7830", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)])
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-08-01", state: state), 0)
        XCTAssertEqual(badCase.writtenOffOre, 100_000)
        XCTAssertEqual(badCase.status, .writtenOff)
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    func testK2CaseBExistingAllowanceIsUsedBeforeExpense() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        // Previously recognized allowance of 400 kr on 1580.
        _ = try LedgerEngine.postFreeEntry(date: "2027-01-20", memo: "Synthetic provision",
            postings: [Posting(account: "7830", amountOre: 40_000), Posting(account: "1580", amountOre: -40_000)], state: &state)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        let entry = try writeOffEntry(state, badCase)
        // 1580 supplies 400 kr; only the remaining 600 kr hits 7830 again.
        XCTAssertEqual(entry.postings, [
            Posting(account: "1580", amountOre: 40_000),
            Posting(account: "7830", amountOre: 60_000),
            Posting(account: "1500", amountOre: -100_000)])
        XCTAssertEqual(badCase.allowanceUsedOre, 40_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "7830", date: "2027-08-01", state: state), 100_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1580", date: "2027-08-01", state: state), 0)
    }

    func testK2CaseCVATCorrectionUsesVerified2700Contract() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        XCTAssertEqual(invoice.totalOre, 125_000)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning med utilstrekkelig dekning dokumentert"], asOf: "2027-08-01")
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertEqual(vat.eligibleAmountOre, 125_000)
        try recordSecurity(state: &state, invoice: invoice, amount: 0)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        let entry = try writeOffEntry(state, badCase)
        XCTAssertEqual(entry.postings, [
            Posting(account: "7830", amountOre: 100_000),
            Posting(account: "2700", amountOre: 25_000),
            Posting(account: "1500", amountOre: -125_000)])
        // Round 5 (R5-02): the breakdown is classified as INPUT VAT of
        // the same rate (code 1), not as negative output VAT — the loss
        // period must not report a negative sales base.
        let breakdown = try XCTUnwrap(entry.vat.first)
        XCTAssertEqual(breakdown.code, .input25)
        XCTAssertEqual(breakdown.taxOre, -25_000)
        XCTAssertEqual(breakdown.baseOre, -100_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2700", date: "2027-08-01", state: state), 0)
    }

    func testR5VATReportClassifiesBadDebtCorrectionAsInputAdjustment() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning med utilstrekkelig dekning dokumentert"], asOf: "2027-08-01")
        try recordSecurity(state: &state, invoice: invoice, amount: 0)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        // Original period (Jan–Feb 2027) is unchanged: sales base and
        // output VAT exactly as invoiced.
        let january = try VATEngine.report(period: VATPeriod(year: 2027, term: 1), state: state)
        let januaryOutput = try XCTUnwrap(january.rows.first { $0.code == .output25 })
        XCTAssertEqual(januaryOutput.baseOre, 100_000)
        XCTAssertEqual(januaryOutput.taxOre, 25_000)
        XCTAssertEqual(january.payableOre, 25_000)
        // Loss period (Jul–Aug 2027): an input-VAT adjustment of
        // +25 000 øre deductible effect (signed −25 000 in the report's
        // convention), no output row, no negative sales base.
        let august = try VATEngine.report(period: VATPeriod(year: 2027, term: 4), state: state)
        XCTAssertNil(august.rows.first { $0.code == .output25 })
        let augustInput = try XCTUnwrap(august.rows.first { $0.code == .input25 })
        XCTAssertNil(augustInput.baseOre)
        XCTAssertEqual(augustInput.taxOre, -25_000)
        XCTAssertEqual(august.payableOre, -25_000)
        XCTAssertTrue(august.issues.isEmpty)
    }

    func testK2VATBlockedDoesNotBlockAccountingWriteOff() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        // Only two reminders: ground B fails, no other ground documented.
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: ["2027-02-15", "2027-03-15"],
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Purringer og inkassologg"], asOf: "2027-08-01")
        XCTAssertEqual(vat.decision, .notEligible)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        let entry = try writeOffEntry(state, badCase)
        // The full gross amount hits the expense account; VAT is untouched.
        XCTAssertEqual(entry.postings, [Posting(account: "7830", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)])
        XCTAssertTrue(entry.vat.isEmpty)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2700", date: "2027-08-01", state: state), -25_000)
    }

    // MARK: - Eligibility rules

    func testK2SixMonthsThreeRemindersAlternative() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let reminders = ["2027-02-15", "2027-03-15", "2027-04-15"]
        // Six months after the 2027-01-29 due date have not passed yet.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: reminders, collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Purringer og inkassologg"], asOf: "2027-07-28").decision, .notEligible)
        // Six months passed, three reminders after due date, documented
        // collection activity: eligible under FMVA § 4-7-1 (1) b.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: reminders, collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Purringer og inkassologg"], asOf: "2027-07-29").decision, .eligible)
        // Without documented collection activity the ground fails.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: reminders, collectionActivityDocumented: false,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Purringer og inkassologg"], asOf: "2027-07-29").decision, .notEligible)
    }

    func testR5ReminderEvidenceChronologyIsEnforced() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        // Work's Round 4 probe: all three reminders dated the year AFTER
        // the assessment — later events cannot justify an earlier
        // decision, so the reminder ground fails.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: ["2028-01-10", "2028-02-10", "2028-03-10"],
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Purringer"], asOf: "2027-08-01").decision, .notEligible)
        // The same notice date three times is ONE reminder, not three.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: ["2027-02-15", "2027-02-15", "2027-02-15"],
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Purringer"], asOf: "2027-08-01").decision, .notEligible)
        // Reminders on or before the due date (2027-01-29) do not count.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: ["2027-01-20", "2027-02-15", "2027-03-15"],
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Purringer"], asOf: "2027-08-01").decision, .notEligible)
        // A documented flag without recorded evidence is not proof.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders, reminderDates: ["2027-02-15", "2027-03-15", "2027-04-15"],
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: [], asOf: "2027-08-01").decision, .notEligible)
        // Another ground is unaffected by reminder defects: insolvency
        // qualifies independently with its own documentation.
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Konkursåpning"], asOf: "2027-08-01").decision, .eligible)
    }

    func testK2SecuredPortionIsNotLost() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .unsuccessfulEnforcement, enforcementDocumented: true, securedAmountOre: 125_000,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Resultatløs utleggsforretning"], asOf: "2027-08-01")
        XCTAssertEqual(vat.decision, .notEligible)
        XCTAssertEqual(vat.eligibleAmountOre, 0)
    }

    func testK2RelatedPartyMatrix() throws {
        XCTAssertFalse(BadDebtEngine.isRelatedParty(directBasisPoints: 8_999))
        XCTAssertTrue(BadDebtEngine.isRelatedParty(directBasisPoints: 9_000))
        // Indirect ownership counts only when every link meets 90%.
        XCTAssertFalse(BadDebtEngine.isRelatedParty(indirectChainBasisPoints: [9_000, 8_500]))
        XCTAssertTrue(BadDebtEngine.isRelatedParty(indirectChainBasisPoints: [9_000, 9_000]))
        XCTAssertTrue(BadDebtEngine.isRelatedParty(jointOwnershipMeetsThreshold: true))
        XCTAssertTrue(BadDebtEngine.isRelatedParty(commonOwnership: true))
        XCTAssertFalse(BadDebtEngine.isRelatedParty())
    }

    func testK2RelatedPartyDeadlineAndTransitionRule() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        // The 24 months run from the VAT invoice date, never the due date.
        XCTAssertEqual(BadDebtEngine.relatedPartyDeadline(vatInvoicedDate: "2026-03-01", vatPeriodYear: 2026, extensionDays: 0), "2028-03-01")
        XCTAssertEqual(BadDebtEngine.relatedPartyDeadline(vatInvoicedDate: "2026-03-01", vatPeriodYear: 2026, extensionDays: 30), "2028-03-31")
        let before = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2026-03-01", vatPeriodYear: 2026, evidence: ["Konkursåpning"], asOf: "2028-02-28")
        XCTAssertEqual(before.decision, .eligible)
        XCTAssertEqual(before.deadlineDate, "2028-03-01")
        XCTAssertEqual(BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2026-03-01", vatPeriodYear: 2026, evidence: ["Konkursåpning"], asOf: "2028-03-02").decision, .notEligible)
        // Bankruptcy administration extends the period day for day.
        // Round 9 Architecture (§4.2) fixture update: the extension
        // is no longer a bare day count — it is computed from a
        // documented proceeding period (1–31 March 2026 = 30 days,
        // bobehandling, evidence, named reviewer). A bare
        // extensionDays claim without periods is denied instead;
        // that denial is asserted in the Round 9 Architecture tests.
        let extended = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2026-03-01", vatPeriodYear: 2026,
            extensionPeriods: [VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2026-03-01",
                endOn: "2026-03-31", evidence: ["Konkursåpning og bobehandling dokumentert"],
                reviewer: "TestBed regnskapsfører")],
            evidence: ["Konkursåpning"], asOf: "2028-03-15")
        XCTAssertEqual(extended.decision, .eligible)
        XCTAssertEqual(extended.extensionDays, 30)
        XCTAssertEqual(extended.deadlineDate, "2028-03-31")
        // Transition rule: VAT from a 2025 period follows the pre-2026
        // law; no 24-month deadline is imposed retroactively.
        XCTAssertNil(BadDebtEngine.relatedPartyDeadline(vatInvoicedDate: "2025-03-01", vatPeriodYear: 2025, extensionDays: 0))
        let oldLaw = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2025-03-01", vatPeriodYear: 2025, evidence: ["Konkursåpning"], asOf: "2028-06-01")
        XCTAssertEqual(oldLaw.decision, .eligible)
        XCTAssertNil(oldLaw.deadlineDate)
    }

    func testK2WriteOffAboveVATEligibleAmountIsRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        // Half the receivable is secured: only 62 500 øre can carry VAT.
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: 62_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Konkursåpning"], asOf: "2027-08-01")
        XCTAssertEqual(vat.eligibleAmountOre, 62_500)
        try recordSecurity(state: &state, invoice: invoice, amount: 62_500)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state))
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 62_500, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        let entry = try writeOffEntry(state, badCase)
        XCTAssertEqual(entry.postings, [
            Posting(account: "7830", amountOre: 50_000),
            Posting(account: "2700", amountOre: 12_500),
            Posting(account: "1500", amountOre: -62_500)])
    }

    // MARK: - Inkasso and disputes

    func testK2InkassovarselRequirements() throws {
        XCTAssertNoThrow(try BadDebtEngine.validateInkassovarsel(written: true,
            claimDueOn: "2027-01-29", issuedOn: "2027-02-15", paymentDeadline: "2027-03-01"))
        // 13 days to pay is not enough.
        XCTAssertThrowsError(try BadDebtEngine.validateInkassovarsel(written: true,
            claimDueOn: "2027-01-29", issuedOn: "2027-02-15", paymentDeadline: "2027-02-28"))
        // The claim must already be due.
        XCTAssertThrowsError(try BadDebtEngine.validateInkassovarsel(written: true,
            claimDueOn: "2027-01-29", issuedOn: "2027-01-20", paymentDeadline: "2027-03-01"))
        // The notice must be written.
        XCTAssertThrowsError(try BadDebtEngine.validateInkassovarsel(written: false,
            claimDueOn: "2027-01-29", issuedOn: "2027-02-15", paymentDeadline: "2027-03-01"))
    }

    func testK2DisputedClaimBlocksOrdinaryCollection() throws {
        XCTAssertThrowsError(try BadDebtEngine.assertCollectionAllowed(.disputed))
        XCTAssertNoThrow(try BadDebtEngine.assertCollectionAllowed(.overdue))
        XCTAssertFalse(BadDebtEngine.canTransition(from: .disputed, to: .collectionInProgress))
        XCTAssertFalse(BadDebtEngine.canTransition(from: .disputed, to: .inkassovarselIssued))
        XCTAssertTrue(BadDebtEngine.canTransition(from: .disputed, to: .badDebtAssessment))
        XCTAssertTrue(BadDebtEngine.canTransition(from: .inkassovarselIssued, to: .collectionInProgress))
        XCTAssertTrue(BadDebtEngine.canTransition(from: .badDebtAssessment, to: .writtenOff))
    }

    // MARK: - Independence, partials, recovery

    func testK2AssessmentsAreIndependentAndTaxStaysUndecidedForRelatedParties() throws {
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: false,
            evidence: ["Konkursbo-oppgjør"], asOf: "2027-08-01")
        XCTAssertEqual(tax.decision, .eligible)
        let relatedTax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: true,
            evidence: ["Konkursbo-oppgjør"], asOf: "2027-08-01")
        // FSFIN § 6-2-1 related-party conditions are flagged for a
        // documented manual decision, never auto-approved.
        XCTAssertEqual(relatedTax.decision, .undecided)
        XCTAssertEqual(BadDebtEngine.evaluateAccountingLoss(evidence: ["Styrets vurdering"], asOf: "2027-08-01").decision, .eligible)
        XCTAssertEqual(BadDebtEngine.evaluateAccountingLoss(evidence: [], asOf: "2027-08-01").decision, .notEligible)
    }

    func testK2WriteOffRequiresEligibleAccountingAssessmentAndRespectsOutstanding() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        // No eligible accounting assessment: no write-off.
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 10_000, on: "2027-08-01",
            accounting: AccountingLossAssessment(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state))
        // More than outstanding: rejected.
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_001, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state))
        // Partial write-offs accumulate; a further attempt then fails.
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 40_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 60_000, on: "2027-08-02",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        XCTAssertEqual(BadDebtEngine.effectiveOutstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(state.badDebtCases.count, 2)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 1, on: "2027-08-03",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state))
    }

    func testK2CaseDRecoveryAfterWriteOffMirrorsOriginalTreatment() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: ["Konkursåpning"], asOf: "2027-08-01")
        // The loss was finally established and tax-deducted, so a later
        // recovery is taxable income (7821) under R5-04. Round 7
        // (NEW-03): the actual claimed treatment is recorded
        // explicitly — eligibility alone no longer classifies.
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: false,
            actuallyClaimed: true, claimedTaxYear: 2027,
            evidence: ["Konkursbo-oppgjør"], asOf: "2027-08-01")
        try recordSecurity(state: &state, invoice: invoice, amount: 0)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: tax, vat: vat, state: &state)
        // Half of the written-off amount is recovered from the estate.
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-201", amountOre: 62_500,
            on: "2027-11-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
        let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        // Round 5 (R5-04): recovery is income of the recovery period —
        // net part to 7821, VAT part restores 2700. The write-off's
        // expense (7830) and allowance (1580) are NOT reversed.
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 62_500),
            Posting(account: "7821", amountOre: -50_000),
            Posting(account: "2700", amountOre: -12_500)])
        // The VAT breakdown mirrors the correction: input code of the
        // same rate, opposite (positive) sign.
        let breakdown = try XCTUnwrap(entry.vat.first)
        XCTAssertEqual(breakdown.code, .input25)
        XCTAssertEqual(breakdown.taxOre, 12_500)
        XCTAssertEqual(breakdown.baseOre, 50_000)
        // No revenue is re-recognized and no receivable is reinstated.
        // (The fixture's InvoiceLine revenue account defaults to 3200 —
        // Round 5 C1: the Round 4 test asserted 3000 and failed on its
        // own fixture, not on production code.)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-11-01", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "3200", date: "2027-11-01", state: state), -100_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "3000", date: "2027-11-01", state: state), 0)
        XCTAssertEqual(recovered.status, .recoveredAfterWriteOff)
        // Recovering more than remains written off is rejected.
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-202", amountOre: 62_501,
            on: "2027-11-02", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))
    }

    // MARK: - Round 5: R5-03 receivable contract, R5-04 recovery

    func testR5WriteOffClosesReceivableForOrdinaryPayments() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        // Work's fixture: after a full write-off the authoritative
        // outstanding is 0 — and a historical query dated before the
        // write-off still shows the amount then outstanding.
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2027-07-31"), 125_000)
        XCTAssertEqual(BadDebtEngine.effectiveOutstanding(invoiceID: invoice.id, state: state, through: "2027-07-31"), 125_000)
        // An ordinary payment after the write-off is rejected, so GL
        // 1500 can never be driven to −1 250 by a duplicate settlement.
        XCTAssertThrowsError(try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-08-02",
            amountOre: 125_000, account: "1920", state: &state))
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-08-02", state: state), 0)
        // Partial write-off leaves exactly the remainder settleable.
        var state2 = try preparedLedger(vat: true)
        let invoice2 = try issued(state: &state2, code: .output25)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice2.id, amountOre: 25_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state2)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice2.id, state: state2), 100_000)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice2.id, on: "2027-08-05",
            amountOre: 100_000, account: "1920", state: &state2)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice2.id, state: state2), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-08-05", state: state2), 0)
        // Persistence: the balances survive a JSON round trip unchanged.
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state2))
        try LedgerEngine.validate(reloaded)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice2.id, state: reloaded), 0)
    }

    func testR5RecoveryDoesNotRecreateConsumedAllowance() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        // Prior allowance: D7830 400 / C1580 400.
        _ = try LedgerEngine.postFreeEntry(date: "2027-01-20", memo: "Synthetic provision",
            postings: [Posting(account: "7830", amountOre: 40_000), Posting(account: "1580", amountOre: -40_000)], state: &state)
        // The loss was tax-deducted (eligible tax assessment).
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: false,
            actuallyClaimed: true, claimedTaxYear: 2027,
            evidence: ["Endelig tap konstatert"], asOf: "2027-08-01")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: tax, vat: VATAdjustmentAssessment(), state: &state)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1580", date: "2027-08-01", state: state), 0)
        // Full recovery in the NEXT financial year (Work's fixture):
        // D1920 / C7821 — 1580 stays 0 and the prior-year P&L is intact.
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-203", amountOre: 100_000,
            on: "2028-02-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
        let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 100_000),
            Posting(account: "7821", amountOre: -100_000)])
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1580", date: "2028-02-01", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2028-02-01", state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "7830", date: "2027-12-31", state: state), 100_000)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "7821", date: "2028-02-01", state: state), -100_000)
    }

    func testR5HistoricalLedgerWithoutK2K3KeysDecodes() throws {
        // Historical compatibility (Part D3): a ledger.json written
        // before K2/K3 has no badDebtCases / fxRevaluations keys. The
        // additive Codable migration must decode it with empty
        // collections and validate unchanged.
        var state = try preparedLedger()
        _ = try issued(state: &state)
        let data = try JSONEncoder().encode(state)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "badDebtCases")
        object.removeValue(forKey: "fxRevaluations")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(LedgerState.self, from: legacyData)
        XCTAssertTrue(decoded.badDebtCases.isEmpty)
        XCTAssertTrue(decoded.fxRevaluations.isEmpty)
        try LedgerEngine.validate(decoded)
    }

    func testR5RecoveryClassificationFollowsIndependentTaxAssessment() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        // Loss NOT tax-deducted: recovery is not taxable income (7825).
        let noDeduction = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: false, relatedParty: false,
            actuallyClaimed: false,
            evidence: ["Tap ikke endelig konstatert"], asOf: "2027-08-01")
        XCTAssertEqual(noDeduction.decision, .notEligible)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: noDeduction, vat: VATAdjustmentAssessment(), state: &state)
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-204", amountOre: 40_000,
            on: "2027-09-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
        let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 40_000),
            Posting(account: "7825", amountOre: -40_000)])
        // Undecided tax assessment (e.g. related party): classification
        // is blocked until the independent assessment is made.
        var state2 = try preparedLedger()
        let invoice2 = try issued(state: &state2)
        let badCase2 = try BadDebtEngine.writeOff(invoiceID: invoice2.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state2)
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(caseID: badCase2.id, idempotencyKey: "idem-bd-301", amountOre: 10_000,
            on: "2027-09-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state2))
    }
}

/// Round 6 remediation tests (Work Round 5 findings F-01, F-02, F-03,
/// F-04, F-05, F-10). Fixtures mirror Work's independent probes so the
/// retest can compare like for like. All synthetic.
final class BadDebtRound6Tests: XCTestCase {

    private func issued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .none) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: code)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
    }

    private func accountingEligible(asOf: String = "2027-08-01",
                                      factsEstablishedOn: String? = nil) -> AccountingLossAssessment {
        BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf,
            factsEstablishedOn: factsEstablishedOn)
    }

    private func vatEligible(invoice: SalesDocument, asOf: String = "2027-08-01",
                             factsEstablishedOn: String? = nil) -> VATAdjustmentAssessment {
        BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            factsEstablishedOn: factsEstablishedOn,
            evidence: ["Konkursåpning med utilstrekkelig dekning dokumentert"], asOf: asOf)
    }

    /// Round 9 Architecture (§4) fixture rule — see the note on
    /// recordSecurity in BadDebtTests: eligible bookings record the
    /// verified security position (here: a documented zero) first.
    private func recordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64 = 0,
                                on: String = "2027-01-20") throws {
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
    }

    // MARK: F-01 — backdated write-off must not over-close

    /// Work's exact fixture: invoice 1,000 kr on 15 Jan 2027, ordinary
    /// payment of the full amount on 1 Sep 2027, then a write-off of
    /// 1,000 kr attempted backdated to 1 Aug 2027. Round 5 accepted it
    /// (GL 1500 → −1,000 kr, persisted). Round 6 rejects it before
    /// mutation, and the unchanged state commits and reloads cleanly.
    func testR6BackdatedWriteOffAfterLaterPaymentIsRejected() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-09-01",
            amountOre: 100_000, account: "1920", state: &state)
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: VATAdjustmentAssessment(), state: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.badDebtCases.count, 0)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-09-01", state: state), 0)
        // The valid state still commits and reloads identically.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("R6F01-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        _ = try repo.commit(state)
        let reloaded = try repo.load()
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: reloaded), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-09-01", state: reloaded), 0)
        // Retry after the rejection behaves identically (no residue).
        var copy = reloaded
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: VATAdjustmentAssessment(), state: &copy))
    }

    /// A partial backdated write-off that genuinely fits the timeline
    /// is still allowed: 400 kr written off on 1 Aug, 600 kr paid on
    /// 1 Sep — total settlements equal the invoice exactly.
    func testR6PartialBackdatedWriteOffThatFitsTimelineIsAllowed() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-09-01",
            amountOre: 60_000, account: "1920", state: &state)
        // 401 kr would over-close (400 fits exactly, 401 does not).
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 40_100,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: VATAdjustmentAssessment(), state: &state))
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 40_000,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: VATAdjustmentAssessment(), state: &state)
        XCTAssertEqual(badCase.writtenOffOre, 40_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-09-01", state: state), 0)
        try LedgerEngine.validate(state)
    }

    // MARK: F-03 — cumulative recovery VAT restoration

    /// Work's exact fixture: 5.00 kr gross claim, 1.00 kr corrected
    /// VAT, recoveries of 1.67 + 1.67 + 1.66 kr. Round 5 restored
    /// 0.33 + 0.33 + 0.33 = 0.99 kr. Cumulative allocation restores
    /// exactly 1.00 kr, with the final recovery taking the residual.
    func testR6RecoveryVATRestorationIsCumulativeAndExact() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, price: 400, code: .output25)
        XCTAssertEqual(invoice.totalOre, 500)
        let vat = vatEligible(invoice: invoice)
        XCTAssertEqual(vat.decision, .eligible)
        // Round 7 (NEW-03): the actual claimed treatment is recorded
        // explicitly; eligibility alone no longer classifies recovery.
        let tax = IncomeTaxDeductionAssessment(decision: .eligible, deductionActuallyClaimed: true, deductionTaxYear: 2027, evidence: ["Synthetic"], assessedOn: "2027-08-01")
        try recordSecurity(state: &state, invoice: invoice)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 500, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: tax, vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 100)
        var steps: [Int64] = []
        for (i, amount) in [Int64(167), 167, 166].enumerated() {
            let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-x401-\(i)", amountOre: amount,
                on: "2028-02-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
            let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
            steps.append(entry.vat.map(\.taxOre).reduce(0, +))
        }
        XCTAssertEqual(steps, [33, 33, 34])
        XCTAssertEqual(steps.reduce(0, +), badCase.vatCorrectionOre)
        // Every recovery breakdown carries the tapPåKrav specification.
        let recoveryEntries = state.journal.filter { $0.source == .badDebtRecovery }
        XCTAssertEqual(recoveryEntries.count, 3)
        XCTAssertTrue(recoveryEntries.allSatisfy { $0.vat.allSatisfy { $0.specification == VATSpecification.tapPaKrav } })
        try LedgerEngine.validate(state)
    }

    // MARK: F-04 — blank evidence never qualifies

    func testR6BlankEvidenceNeverQualifies() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        for blank in [[""], ["   "], ["", "  "]] {
            let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
                ground: .insolvencyProceedings, insolvencyDocumented: true,
                vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, evidence: blank, asOf: "2027-08-01")
            XCTAssertNotEqual(vat.decision, .eligible, "blank evidence \(blank) must not qualify")
            let accounting = BadDebtEngine.evaluateAccountingLoss(evidence: blank, asOf: "2027-08-01")
            XCTAssertNotEqual(accounting.decision, .eligible)
            let tax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: false,
                evidence: blank, asOf: "2027-08-01")
            XCTAssertNotEqual(tax.decision, .eligible)
        }
        // One genuine entry among blanks does qualify (content rules).
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["", "Konkursåpning dokumentert"], asOf: "2027-08-01")
        XCTAssertEqual(vat.decision, .eligible)
    }

    // MARK: F-10 — factual chronology of the VAT grounds

    /// Work's exact fixture: insolvency assessment dated 1 Sep 2027
    /// used for a write-off dated 1 Aug 2027. The write-off must throw
    /// and leave the ledger unchanged. But a later assessment that
    /// DOCUMENTS an earlier fact date is accepted (directive nuance):
    /// with factsEstablishedOn in July, the August write-off proceeds.
    func testR6WriteOffCannotUseFutureVATGrounds() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let futureVat = vatEligible(invoice: invoice, asOf: "2027-09-01")
        XCTAssertEqual(futureVat.decision, .eligible)
        let journalBefore = state.journal.count
        // Round 9 fixture note (red test 1 of the Round 8B audit):
        // this test FAILED in Work's Round 8B run — not because the
        // VAT future-grounds rule was wrong, but because the
        // accounting leg was also dated 2027-09-01 with no
        // documented facts, so the Round 8B (D8B-4) accounting
        // chronology guard — "det regnskapsmessige grunnlaget
        // forelå først 2027-09-01" (swift-full.log line 153) —
        // fired FIRST here, masking the VAT guard this test
        // isolates, and wrongly rejected the lawful second part.
        // Only the fixture preconditions are corrected:
        //  • Part 1: the accounting leg is dated the write-off date
        //    (2027-08-01) — the same isolation pattern the Round 8B
        //    six-months fixture uses — so the VAT future-grounds
        //    guard is the rejecting element.
        //  • Part 2: the documented historical facts (2027-07-15)
        //    are recorded on the accounting leg as well as the VAT
        //    leg — the scenario this test's own name describes.
        // Every assertion is unchanged: part 1 still throws with no
        // journal and no case; part 2 still books a 25 000 øre
        // correction with factsEstablishedOn "2027-07-15". The
        // before/after diff is recorded in the Round 9 remediation
        // report; the original Round 8B failure log is preserved in
        // the audit package.
        try recordSecurity(state: &state, invoice: invoice)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(asOf: "2027-08-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: futureVat, state: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.badDebtCases.count, 0)
        // Same late assessment, but the underlying insolvency is
        // documented as having occurred on 15 July — before the
        // write-off. Now the correction is properly grounded.
        let documentedVat = vatEligible(invoice: invoice, asOf: "2027-09-01", factsEstablishedOn: "2027-07-15")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(asOf: "2027-09-01",
                                                             factsEstablishedOn: "2027-07-15"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: documentedVat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
        XCTAssertEqual(badCase.vat.factsEstablishedOn, "2027-07-15")
    }

    // MARK: F-02 — tapPåKrav is a separate reporting line

    /// The directive's mandatory fixture: ordinary purchase input VAT
    /// of 100 kr and a bad-debt correction of 250 kr in the same
    /// period produce TWO code-1 rows — an ordinary row (−100 kr) and
    /// a tapPåKrav row (−250 kr) — that reconcile in total (−350 kr)
    /// without merging. The original sales period is unchanged.
    func testR6TapPaKravIsASeparateReportLine() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let vat = vatEligible(invoice: invoice)
        try recordSecurity(state: &state, invoice: invoice)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        _ = try LedgerEngine.postFreeEntry(date: "2027-08-02", memo: "Synthetic ordinary VAT purchase",
            postings: [Posting(account: "6550", amountOre: 40_000), Posting(account: "2710", amountOre: 10_000),
                       Posting(account: "1920", amountOre: -50_000)],
            vat: [VATBreakdown(code: .input25, baseOre: 40_000, taxOre: -10_000)], state: &state)
        let report = try VATEngine.report(period: VATPeriod(year: 2027, term: 4), state: state)
        let inputRows = report.rows.filter { $0.code == .input25 }
        XCTAssertEqual(inputRows.count, 2)
        let ordinary = try XCTUnwrap(inputRows.first { $0.specification == nil })
        XCTAssertEqual(ordinary.taxOre, -10_000)
        let tap = try XCTUnwrap(inputRows.first { $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(tap.taxOre, -25_000)
        XCTAssertNil(tap.remark)
        XCTAssertEqual(report.payableOre, -35_000)
        let january = try VATEngine.report(period: VATPeriod(year: 2027, term: 1), state: state)
        XCTAssertEqual(january.rows.first { $0.code == .output25 }?.taxOre, 25_000)
        XCTAssertEqual(january.payableOre, 25_000)
    }

    /// A recovery restores VAT on the tapPåKrav line with the
    /// opposite (positive) sign, and a positive tapPåKrav amount
    /// carries the explanatory remark DFØ requires.
    func testR6RecoveryProducesPositiveTapPaKravLineWithRemark() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let vat = vatEligible(invoice: invoice)
        // Round 7 (NEW-03): the actual claimed treatment is recorded
        // explicitly; eligibility alone no longer classifies recovery.
        let tax = IncomeTaxDeductionAssessment(decision: .eligible, deductionActuallyClaimed: true, deductionTaxYear: 2027, evidence: ["Synthetic"], assessedOn: "2027-08-01")
        try recordSecurity(state: &state, invoice: invoice)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(), incomeTax: tax, vat: vat, state: &state)
        _ = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-303", amountOre: invoice.totalOre,
            on: "2028-02-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        let report = try VATEngine.report(period: VATPeriod(year: 2028, term: 1), state: state)
        let inputRows = report.rows.filter { $0.code == .input25 }
        XCTAssertEqual(inputRows.count, 1)
        let tap = try XCTUnwrap(inputRows.first)
        XCTAssertEqual(tap.specification, VATSpecification.tapPaKrav)
        XCTAssertEqual(tap.taxOre, 25_000)
        XCTAssertNotNil(tap.remark)
        XCTAssertEqual(report.payableOre, 25_000)
    }

    /// Legacy compatibility: a journal written before breakdowns
    /// carried the specification still separates in the report,
    /// because the specification is derived from the journal source.
    /// Simulated by stripping the specification keys from the encoded
    /// ledger and decoding it back.
    func testR6LegacyBreakdownWithoutSpecificationStillSeparates() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state, code: .output25)
        let vat = vatEligible(invoice: invoice)
        try recordSecurity(state: &state, invoice: invoice)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var journal = json["journal"] as! [[String: Any]]
        for index in journal.indices {
            guard var breakdowns = journal[index]["vat"] as? [[String: Any]] else { continue }
            for part in breakdowns.indices { breakdowns[part].removeValue(forKey: "specification") }
            journal[index]["vat"] = breakdowns
        }
        json["journal"] = journal
        let legacy = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
        let report = try VATEngine.report(period: VATPeriod(year: 2027, term: 4), state: legacy)
        let inputRows = report.rows.filter { $0.code == .input25 }
        XCTAssertEqual(inputRows.count, 1)
        XCTAssertEqual(inputRows.first?.specification, VATSpecification.tapPaKrav)
        XCTAssertEqual(inputRows.first?.taxOre, -25_000)
    }

    /// Frozen reports written before the specification field existed
    /// still decode, with a nil specification on their rows.
    func testR6LegacyFrozenReportDecodesWithoutSpecification() throws {
        let legacyJSON = #"{"period":{"year":2027,"term":4},"rows":[{"code":"1","taxOre":-25000}],"payableOre":-25000,"issues":[],"sourceJournalIDs":[]}"#
        let report = try JSONDecoder().decode(VATReport.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(report.rows.count, 1)
        XCTAssertNil(report.rows[0].specification)
        XCTAssertEqual(report.rows[0].taxOre, -25_000)
    }

    // MARK: F-05 — actual tax treatment governs recovery classification

    /// An ELIGIBLE loss that was never actually deducted: the
    /// recovery is not taxable income (7825). Round 5 mapped
    /// eligibility alone to 7821 — the conflation Work flagged.
    func testR6EligibleButNeverDeductedRecoveryIsNotTaxable() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: false,
            actuallyClaimed: false, evidence: ["Endelig tap dokumentert; fradrag aldri krevd"], asOf: "2027-08-01")
        XCTAssertEqual(tax.decision, .eligible)
        XCTAssertEqual(tax.deductionActuallyClaimed, false)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: tax, vat: VATAdjustmentAssessment(), state: &state)
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-205", amountOre: 100_000,
            on: "2028-03-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
        let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 100_000),
            Posting(account: "7825", amountOre: -100_000)])
    }

    /// A loss that WAS actually deducted (recorded with its tax
    /// year): the recovery is taxable income (7821), and the recorded
    /// treatment survives a JSON round-trip.
    func testR6ActuallyDeductedRecoveryIsTaxable() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state)
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(finallyLostDocumented: true, relatedParty: false,
            actuallyClaimed: true, claimedTaxYear: 2027,
            evidence: ["Fradrag krevd i skattemeldingen 2027"], asOf: "2027-08-01")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: tax, vat: VATAdjustmentAssessment(), state: &state)
        let decoded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.badDebtCases.first?.incomeTax.deductionActuallyClaimed, true)
        XCTAssertEqual(decoded.badDebtCases.first?.incomeTax.deductionTaxYear, 2027)
        var mutable = decoded
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-x402", amountOre: 50_000,
            on: "2028-03-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &mutable).updatedCase
        let entry = try XCTUnwrap(mutable.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 50_000),
            Posting(account: "7821", amountOre: -50_000)])
    }
}

/// Round 7 remediation tests (Work Round 6 findings NEW-01, NEW-02,
/// NEW-03, plus preservation extensions from the R7 directive §5).
/// Fixtures mirror Work's independent adversarial probes so the
/// retest compares like for like. All synthetic.
final class BadDebtRound7Tests: XCTestCase {

    private func issued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .output25) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: code)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
    }

    private func accountingEligible(asOf: String = "2027-08-01") -> AccountingLossAssessment {
        BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
    }

    private func vatEligible(invoice: SalesDocument, asOf: String = "2027-08-01",
                             factsEstablishedOn: String? = nil) -> VATAdjustmentAssessment {
        BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            factsEstablishedOn: factsEstablishedOn,
            evidence: ["Konkursåpning med utilstrekkelig dekning dokumentert"], asOf: asOf)
    }

    /// Round 9 Architecture (§4) fixture rule — see the note on
    /// recordSecurity in BadDebtTests.
    private func recordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64 = 0,
                                on: String = "2027-01-20") throws {
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
    }

    // MARK: NEW-02 — assessment identity and booking-boundary revalidation

    /// Work's NEW-02 reproduction 1: an eligible September assessment
    /// whose fact date is mutated to "not-a-date" must not authorize
    /// an August correction. Round 6 skipped the chronology check for
    /// invalid dates; Round 7 fails closed, and the rejected state
    /// commits and reloads unchanged.
    func testR7InvalidFactDateCannotAuthorizeVATCorrection() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        var vat = vatEligible(invoice: invoice, asOf: "2027-09-01")
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertEqual(vat.invoiceID, invoice.id)
        vat.factsEstablishedOn = "not-a-date"
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.badDebtCases.count, 0)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("R7NEW02a-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        _ = try repo.commit(state)
        let reloaded = try repo.load()
        XCTAssertEqual(reloaded.journal.count, journalBefore)
        XCTAssertEqual(reloaded.badDebtCases.count, 0)
    }

    /// An impossible calendar date is not a date: same attack with
    /// "2027-02-30" as the documented fact date.
    func testR7ImpossibleFactDateCannotAuthorizeVATCorrection() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        var vat = vatEligible(invoice: invoice, asOf: "2027-09-01")
        vat.factsEstablishedOn = "2027-02-30"
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)
    }

    /// Work's NEW-02 reproduction 2: two equal-value invoices issued
    /// the same day; the assessment evaluated for the FIRST must not
    /// authorize a correction on the SECOND. Positive control: the
    /// same assessment still works on its own invoice.
    func testR7AssessmentBoundToAnotherInvoiceIsRejected() throws {
        var state = try preparedLedger(vat: true)
        let first = try issued(state: &state)
        let second = try issued(state: &state)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(first.totalOre, second.totalOre)
        let vat = vatEligible(invoice: first)
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: second.id, amountOre: second.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.badDebtCases.count, 0)
        try recordSecurity(state: &state, invoice: first)
        let badCase = try BadDebtEngine.writeOff(invoiceID: first.id, amountOre: first.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
        XCTAssertEqual(badCase.vat.invoiceID, first.id)
    }

    /// Company isolation: an assessment bound to an invoice in one
    /// company's ledger cannot authorize a correction in another
    /// company's ledger — the binding does not resolve there.
    func testR7AssessmentFromAnotherCompanyStateIsRejected() throws {
        var stateA = try preparedLedger(vat: true)
        let invoiceA = try issued(state: &stateA)
        let vatA = vatEligible(invoice: invoiceA)
        var stateB = try preparedLedger(vat: true)
        let invoiceB = try issued(state: &stateB)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoiceB.id, amountOre: invoiceB.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vatA, state: &stateB))
        XCTAssertEqual(stateB.badDebtCases.count, 0)
    }

    /// A hand-assembled ELIGIBLE assessment without the evaluator's
    /// invoice binding is not trusted for a new correction — it is
    /// blocked for manual clarification. The evaluator-issued
    /// assessment WITH the binding recorded books normally.
    func testR7UnboundEligibleAssessmentRequiresManualClarification() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let unbound = VATAdjustmentAssessment(decision: .eligible, ground: .insolvencyProceedings,
            eligibleAmountOre: invoice.totalOre, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], assessedOn: "2027-08-01")
        XCTAssertNil(unbound.invoiceID)
        try recordSecurity(state: &state, invoice: invoice)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: unbound, state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)
        // Round 9 fixture note (P0-C1): the Round 7 version of this
        // test hand-assembled the bound copy — a fresh id and the
        // invoice binding set by hand on the unbound object — and
        // booked it. Round 9 withdraws trust in hand-assembled
        // assessments altogether: only an assessment exactly as the
        // evaluator issued it can be consumed (issuance registry),
        // because a candidate that may declare its own identity can
        // equally declare its own security facts. The bound half is
        // therefore produced by the evaluator, which stamps the
        // same binding. Assertions unchanged: the unbound object is
        // rejected above; the issued, bound assessment books with a
        // 25 000 øre correction.
        let bound = vatEligible(invoice: invoice)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: bound, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
    }

    /// The booking boundary re-derives the claimed legal ground from
    /// the stored documentation fields: stripping the insolvency
    /// flag or the evidence from an evaluated assessment after the
    /// fact invalidates it, even though `decision` still says
    /// eligible.
    func testR7GroundsAndEvidenceAreRevalidatedAtBooking() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        var noEvidence = vatEligible(invoice: invoice)
        noEvidence.evidence = []
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: noEvidence, state: &state))
        var noGround = vatEligible(invoice: invoice)
        noGround.insolvencyDocumented = false
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: noGround, state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre)
    }

    /// Locked reporting periods stay locked for write-offs
    /// (preservation of the pre-existing requireOpen guard, now
    /// exercised on the K2 path).
    func testR7WriteOffInLockedVATPeriodIsRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        var settlement = VATSettlement(period: VATPeriod(year: 2027, term: 4))
        settlement.status = .approved
        state.vatSettlements.append(settlement)
        let vat = vatEligible(invoice: invoice)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 50_000,
            on: "2027-08-15", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)
    }

    // MARK: NEW-03 — recovery classification requires the actual treatment

    /// Work's NEW-03 reproduction: eligible loss, actual treatment
    /// never recorded (nil). Round 6 fell back to eligibility and
    /// booked D1920/K7821; Round 7 fails closed before mutation, the
    /// state reloads unchanged, and documenting the fact afterwards
    /// unblocks the same recovery.
    func testR7UnknownActualTaxTreatmentBlocksRecovery() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state, code: .none)
        let tax = IncomeTaxDeductionAssessment(decision: .eligible, evidence: ["Synthetic eligibility"], assessedOn: "2027-08-01")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: tax, vat: VATAdjustmentAssessment(), state: &state)
        let journalBefore = state.journal.count
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-206", amountOre: 50_000,
            on: "2028-03-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))
        XCTAssertEqual(state.journal.count, journalBefore)
        XCTAssertEqual(state.badDebtCases.first?.recoveredOre, 0)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("R7NEW03-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        _ = try repo.commit(state)
        var reloaded = try repo.load()
        XCTAssertEqual(reloaded.badDebtCases.first?.recoveredOre, 0)
        // Manual clarification: once the actual treatment is
        // documented on the case, classification proceeds from it.
        reloaded.badDebtCases[0].incomeTax.deductionActuallyClaimed = true
        reloaded.badDebtCases[0].incomeTax.deductionTaxYear = 2027
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-x403", amountOre: 50_000,
            on: "2028-03-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &reloaded).updatedCase
        let entry = try XCTUnwrap(reloaded.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 50_000),
            Posting(account: "7821", amountOre: -50_000)])
    }

    /// The recorded fact governs in BOTH directions, even when it
    /// contradicts the eligibility decision: not-eligible but
    /// actually claimed → taxable (7821); eligible but never claimed
    /// → not taxable (7825).
    func testR7RecordedTaxTreatmentGovernsOverEligibilityDecision() throws {
        var state = try preparedLedger()
        let invoice = try issued(state: &state, code: .none)
        let claimedAnyway = IncomeTaxDeductionAssessment(decision: .notEligible,
            deductionActuallyClaimed: true, deductionTaxYear: 2027,
            evidence: ["Fradrag likevel krevd og innrømmet"], assessedOn: "2027-08-01")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: claimedAnyway, vat: VATAdjustmentAssessment(), state: &state)
        let recovered = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-207", amountOre: 40_000,
            on: "2027-11-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state).updatedCase
        let entry = try XCTUnwrap(state.journal.first { $0.id == recovered.recoveryJournalIDs.last })
        XCTAssertEqual(entry.postings, [
            Posting(account: "1920", amountOre: 40_000),
            Posting(account: "7821", amountOre: -40_000)])

        var state2 = try preparedLedger()
        let invoice2 = try issued(state: &state2, code: .none)
        let neverClaimed = IncomeTaxDeductionAssessment(decision: .eligible,
            deductionActuallyClaimed: false,
            evidence: ["Fradrag aldri krevd"], assessedOn: "2027-08-01")
        let badCase2 = try BadDebtEngine.writeOff(invoiceID: invoice2.id, amountOre: 100_000, on: "2027-08-01",
            accounting: accountingEligible(), incomeTax: neverClaimed, vat: VATAdjustmentAssessment(), state: &state2)
        let recovered2 = try BadDebtEngine.recordRecovery(caseID: badCase2.id, idempotencyKey: "idem-bd-302", amountOre: 40_000,
            on: "2027-11-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state2).updatedCase
        let entry2 = try XCTUnwrap(state2.journal.first { $0.id == recovered2.recoveryJournalIDs.last })
        XCTAssertEqual(entry2.postings, [
            Posting(account: "1920", amountOre: 40_000),
            Posting(account: "7825", amountOre: -40_000)])
    }

    // MARK: NEW-01 — versioned historical MVA interpretation

    /// Work's NEW-01 reproduction: a valid R6 write-off whose journal
    /// is rewritten into R4 shape (output code 3, specification
    /// removed). The case still stores the authoritative input-code
    /// breakdown and reconciles to the øre, so the report projects
    /// the correction onto code 1 + tapPåKrav — the forbidden
    /// combination code 3 + tapPåKrav is never emitted.
    func testR7LegacyOutputCodeWriteOffIsProjectedFromCaseBreakdown() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = vatEligible(invoice: invoice)
        try recordSecurity(state: &state, invoice: invoice)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var journal = json["journal"] as! [[String: Any]]
        let index = try XCTUnwrap(journal.firstIndex { ($0["source"] as? String) == "badDebtWriteOff" })
        var parts = journal[index]["vat"] as! [[String: Any]]
        parts[0]["code"] = "3"
        parts[0].removeValue(forKey: "specification")
        journal[index]["vat"] = parts
        json["journal"] = journal
        let legacy = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
        let report = try VATEngine.report(period: VATPeriod(year: 2027, term: 4), state: legacy)
        let row = try XCTUnwrap(report.rows.first { $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(row.code, .input25)
        XCTAssertEqual(row.taxOre, -25_000)
        XCTAssertFalse(report.rows.contains { $0.code == .output25 && $0.specification == VATSpecification.tapPaKrav })
    }

    /// Genuine R4 history: the CASE breakdown is also output-code, so
    /// no provenance reconciles. The entry is reported exactly as
    /// booked (code 3, no specification — history is not rewritten),
    /// the period is flagged for manual clarification, and review of
    /// the period is blocked.
    func testR7UnreconciledLegacyOutputCodeIsFlaggedNotRelabelled() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = vatEligible(invoice: invoice)
        try recordSecurity(state: &state, invoice: invoice)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accountingEligible(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var journal = json["journal"] as! [[String: Any]]
        let index = try XCTUnwrap(journal.firstIndex { ($0["source"] as? String) == "badDebtWriteOff" })
        var parts = journal[index]["vat"] as! [[String: Any]]
        parts[0]["code"] = "3"
        parts[0].removeValue(forKey: "specification")
        journal[index]["vat"] = parts
        json["journal"] = journal
        var cases = json["badDebtCases"] as! [[String: Any]]
        var breakdown = cases[0]["vatCorrectionBreakdown"] as! [[String: Any]]
        breakdown[0]["code"] = "3"
        breakdown[0].removeValue(forKey: "specification")
        cases[0]["vatCorrectionBreakdown"] = breakdown
        json["badDebtCases"] = cases
        let legacy = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
        let report = try VATEngine.report(period: VATPeriod(year: 2027, term: 4), state: legacy)
        XCTAssertFalse(report.rows.contains { $0.specification == VATSpecification.tapPaKrav })
        let original = try XCTUnwrap(report.rows.first { $0.code == .output25 })
        XCTAssertEqual(original.taxOre, -25_000)
        XCTAssertTrue(report.issues.contains { $0.contains("R038") })
        var copy = legacy
        XCTAssertThrowsError(try VATEngine.review(period: VATPeriod(year: 2027, term: 4), today: "2027-09-10", state: &copy))
    }

    /// An EXPLICIT tapPåKrav specification on an output code —
    /// however it got into a journal — fails closed at the reporting
    /// boundary instead of being emitted (R038).
    func testR7ExplicitTapPaKravOnOutputCodeFailsClosed() throws {
        var state = try preparedLedger(vat: true)
        _ = try LedgerEngine.postFreeEntry(date: "2027-08-01", memo: "Synthetic corrupt breakdown",
            postings: [Posting(account: "3000", amountOre: -125_000), Posting(account: "1500", amountOre: 125_000)],
            vat: [VATBreakdown(code: .output25, baseOre: 100_000, taxOre: 25_000, specification: VATSpecification.tapPaKrav)],
            state: &state)
        XCTAssertThrowsError(try VATEngine.report(period: VATPeriod(year: 2027, term: 4), state: state))
    }

    // MARK: Preservation — cross-year partial chain

    /// Directive §5 extension: partial payment, partial write-off,
    /// cross-year recovery and final payment on one invoice. The
    /// receivable closes exactly, the correction lands in the loss
    /// period, the restoration in the recovery period with its
    /// remark, and 1500 returns to zero.
    func testR7CrossYearPartialChainStaysConsistent() throws {
        // Round 8A (R7-09): fixture correction only, per Work's
        // corrected fixture in the Round 7 extended matrices — the
        // draft must carry the 2026-11-15 date it is issued on, and
        // the VAT registration must predate the November 2026 issue
        // (the shared helper defaults registration to 2027-01-01,
        // which made issueInvoice throw before any assertion ran).
        // The shared helper default, the amounts and every assertion
        // below are unchanged.
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-11-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-11-15", state: &state)
        XCTAssertEqual(invoice.totalOre, 125_000)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-12-01",
            amountOre: 25_000, account: "1920", state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: 100_000,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2026-11-15", vatPeriodYear: 2026,
            evidence: ["Konkursåpning dokumentert"], asOf: "2026-12-20")
        XCTAssertEqual(vat.decision, .eligible)
        let tax = IncomeTaxDeductionAssessment(decision: .eligible, deductionActuallyClaimed: true,
            deductionTaxYear: 2026, evidence: ["Fradrag krevd 2026"], assessedOn: "2026-12-20")
        try recordSecurity(state: &state, invoice: invoice, on: "2026-11-20")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 50_000, on: "2026-12-20",
            accounting: accountingEligible(asOf: "2026-12-20"), incomeTax: tax, vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 10_000)
        _ = try BadDebtEngine.recordRecovery(caseID: badCase.id, idempotencyKey: "idem-bd-recovery-208", amountOre: 20_000,
            on: "2027-02-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-03-01",
            amountOre: 50_000, account: "1920", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1500", date: "2027-03-01", state: state), 0)
        let report2026 = try VATEngine.report(period: VATPeriod(year: 2026, term: 6), state: state)
        let correction = try XCTUnwrap(report2026.rows.first { $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(correction.code, .input25)
        XCTAssertEqual(correction.taxOre, -10_000)
        let report2027 = try VATEngine.report(period: VATPeriod(year: 2027, term: 1), state: state)
        let restored = try XCTUnwrap(report2027.rows.first { $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(restored.taxOre, 4_000)
        XCTAssertNotNil(restored.remark)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "7821", date: "2027-12-31", state: state), -16_000)
        try LedgerEngine.validate(state)
    }
}

/// Round 8A: Work's Round 7 findings R7-01…R7-06. Every rejection
/// below is asserted together with an unchanged state (the operation
/// fails before mutation) and, where persistence is the point, a
/// JSON round trip. Fixtures are synthetic, mirroring Work's probe
/// constructions in the Round 7 audit evidence.
final class BadDebtRound8Tests: XCTestCase {

    private func issued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .output25) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: code)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
    }

    private func accounting(asOf: String = "2027-08-01") -> AccountingLossAssessment {
        BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
    }

    private func eligibleVAT(_ invoice: SalesDocument, secured: Int64 = 0, asOf: String = "2027-08-01") -> VATAdjustmentAssessment {
        BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: secured,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: asOf)
    }

    /// Round 9 Architecture (§4) fixture rule — see the note on
    /// recordSecurity in BadDebtTests. Reminder events are the
    /// ledger facts the (1) b ground now books against (§4.2).
    private func recordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64 = 0,
                                on: String = "2027-01-20") throws {
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
    }

    private func recordReminders(state: inout LedgerState, invoice: SalesDocument, dates: [String]) throws {
        for date in dates {
            _ = try BadDebtEngine.recordCollectionReminder(invoiceID: invoice.id, sentOn: date,
                recordedOn: date, evidence: ["Purring sendt (dok. P-\(date))"],
                reviewer: "TestBed regnskapsfører",
                reviewerRole: "Regnskapsfører",
                attestationStatement: "Purring bekreftet sendt",
                state: &state)
        }
    }

    // MARK: R7-02 — company binding

    /// Work's probe: a whole state copied, the company re-labelled
    /// (name + a different valid organization number), the same
    /// invoice UUID kept — the other company's eligible assessment
    /// booked a full write-off. Now the seller snapshot check rejects
    /// before mutation, and the honest state still books.
    func testR8CrossCompanyCopyCannotBookWriteOff() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = eligibleVAT(invoice)
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertEqual(vat.companyOrganizationNumber, "123456785")

        var foreign = state
        foreign.company.name = "Annet AS"
        foreign.company.organizationNumber = "123456793"
        let before = try canonicalEncode(foreign)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &foreign))
        XCTAssertEqual(try canonicalEncode(foreign), before)
        XCTAssertTrue(foreign.badDebtCases.isEmpty)

        // The same assessment in its own company books normally.
        try recordSecurity(state: &state, invoice: invoice)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    /// Novel variation: the state stays in its own company, but the
    /// presented assessments carry a foreign company stamp.
    func testR8ForeignCompanyStampOnAssessmentIsRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        var vat = eligibleVAT(invoice)
        vat.companyOrganizationNumber = "123456793"
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)

        var stampedAccounting = BadDebtEngine.evaluateAccountingLoss(
            evidence: ["Inkassorapport uten dekning"], asOf: "2027-08-01", invoice: invoice)
        stampedAccounting.companyOrganizationNumber = "123456793"
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: stampedAccounting, incomeTax: IncomeTaxDeductionAssessment(),
            vat: eligibleVAT(invoice), state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)
    }

    // MARK: R7-03 — supersession

    /// Work's construction: a newer assessment record (revision 2,
    /// not eligible, fully secured) appended directly as a case; the
    /// eligible revision 1 must no longer book.
    func testR8SupersededAssessmentReplayRejectedViaCase() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let rev1 = eligibleVAT(invoice)
        var rev2 = rev1
        rev2.revision = 2; rev2.decision = .notEligible
        rev2.securedAmountOre = invoice.totalOre; rev2.eligibleAmountOre = 0
        state.badDebtCases.append(BadDebtCase(invoiceID: invoice.id, status: .badDebtAssessment,
            createdOn: "2027-08-15", vat: rev2))
        try recordSecurity(state: &state, invoice: invoice)
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: rev1, state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)
    }

    /// Novel variation: the newer revision is recorded directly in
    /// the append-only history (no case), and a same-revision record
    /// with a different decision conflicts.
    func testR8SupersededAssessmentReplayRejectedViaHistory() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let rev1 = eligibleVAT(invoice)
        state.assessmentHistory.append(AssessmentHistoryEntry(
            recordedOn: "2027-08-15", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .vat, assessmentID: rev1.id!, revision: 2,
            decision: .notEligible, assessedOn: "2027-08-15",
            securedAmountOre: invoice.totalOre, eligibleAmountOre: 0))
        try recordSecurity(state: &state, invoice: invoice)
        try LedgerEngine.validate(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: rev1, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)

        var conflicted = try preparedLedger(vat: true)
        let invoice2 = try issued(state: &conflicted)
        let assessment = eligibleVAT(invoice2)
        try recordSecurity(state: &conflicted, invoice: invoice2)
        conflicted.assessmentHistory.append(AssessmentHistoryEntry(
            recordedOn: "2027-08-15", companyOrganizationNumber: "123456785",
            invoiceID: invoice2.id, kind: .vat, assessmentID: assessment.id!, revision: 1,
            decision: .notEligible, assessedOn: "2027-08-01",
            securedAmountOre: 0, eligibleAmountOre: 0))
        // A recorded entry for the same revision with a different
        // decision conflicts with the presented eligible assessment:
        // the booking fails closed even though the state itself is
        // structurally valid.
        try LedgerEngine.validate(conflicted)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice2.id, amountOre: invoice2.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: assessment, state: &conflicted))
        XCTAssertTrue(conflicted.badDebtCases.isEmpty)
    }

    /// Consumption is recorded atomically with the booking and is
    /// idempotent: a second partial write-off under the same
    /// revision stays possible and does not rewrite the record.
    func testR8ConsumptionRecordedInHistoryAndSurvivesReload() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = eligibleVAT(invoice)
        // Round 9 Architecture fixture notes: (§4) the verified
        // security position is recorded before the first booking —
        // the Round 8A version relied on first-booking
        // establishment, which Work's Round 9 audit removed.
        // (§9.8) This test FAILED in Work's Round 9 full-suite run
        // at the SECOND write-off: Round 9's evaluated-outstanding
        // re-derivation ran again at the second consumption, when
        // the outstanding "as of the assessment date" legitimately
        // included the first consumption made the same day. The
        // production rule now re-derives at FIRST consumption only
        // (see BadDebtEngine.writeOff), so the designed two-partial
        // flow below stands as originally asserted.
        try recordSecurity(state: &state, invoice: invoice)
        let stampedAccounting = BadDebtEngine.evaluateAccountingLoss(
            evidence: ["Inkassorapport uten dekning"], asOf: "2027-08-01", invoice: invoice)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 50_000,
            on: "2027-08-01", accounting: stampedAccounting, incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(state.assessmentHistory.count, 2)
        for entry in state.assessmentHistory {
            XCTAssertEqual(entry.companyOrganizationNumber, "123456785")
            XCTAssertEqual(entry.invoiceID, invoice.id)
            XCTAssertEqual(entry.caseID, badCase.id)
            XCTAssertEqual(entry.revision, 1)
            XCTAssertEqual(entry.decision, .eligible)
        }
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-02", accounting: stampedAccounting, incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(state.assessmentHistory.count, 2)
        XCTAssertEqual(state.badDebtCases.count, 2)
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(reloaded.assessmentHistory, state.assessmentHistory)
        try LedgerEngine.validate(reloaded)
    }

    // MARK: R7-04 — ground chronology at the write-off date

    /// Work's probe, unchanged in construction: reminders on
    /// 2027-02-01, 2027-08-20 and 2027-08-25; assessed 2027-09-01
    /// with facts established 2027-07-15; a write-off dated
    /// 2027-08-01 was authorized by the two future reminders.
    func testR8FutureRemindersCannotAuthorizeEarlierWriteOff() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        XCTAssertEqual(invoice.dueOn, "2027-01-29")
        try recordSecurity(state: &state, invoice: invoice)
        try recordReminders(state: &state, invoice: invoice, dates: ["2027-02-01", "2027-08-20", "2027-08-25"])
        let reminderIDs = state.collectionReminderEvents.map { $0.id }
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders,
            reminderDates: ["2027-02-01", "2027-08-20", "2027-08-25"],
            // Round 8B fixture note (D8B-3): the booking now also
            // requires one document reference per reminder and a
            // recorded normal-interval review. Both are supplied here
            // so chronology remains the ONLY failing element at the
            // early write-off date; no monetary assertion changes.
            // Round 9 fixture note (P0-C3): the review is now the
            // structured record (reviewer, date, rationale), dated
            // after the last reminder it covers.
            reminderDocumentRefs: ["Purring 2027-02-01 (dok. P-1)", "Purring 2027-08-20 (dok. P-2)", "Inkassovarsel 2027-08-25 (dok. P-3)"],
            normalIntervalsReviewed: true,
            intervalReview: ReminderIntervalReview(reviewer: "TestBed regnskapsfører", reviewedOn: "2027-08-28",
                rationale: "Purringsintervallene og inkassovarslet er gjennomgått mot fordringens historikk."),
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            factsEstablishedOn: "2027-07-15",
            collectionReminderEventIDs: reminderIDs,
            evidence: ["Purringer og inkassovarsel dokumentert"], asOf: "2027-09-01")
        XCTAssertEqual(vat.decision, .eligible)
        // Round 9 Architecture (§4.2) fixture addition: the three
        // reminders are recorded as ledger events (recorded on their
        // sending dates) and the security position is recorded, so
        // the early write-off is rejected by the reminder
        // CHRONOLOGY guard this test isolates — not by a missing
        // fact. Assertions unchanged.
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)
        // On the assessment date itself the same facts do authorize.
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    /// Novel variation: all reminders predate the write-off, but the
    /// six-month period has not run by the write-off date.
    func testR8SixMonthsNotReachedAtWriteOffDateRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .sixMonthsThreeReminders,
            reminderDates: ["2027-02-15", "2027-03-15", "2027-04-15"],
            // Round 8B fixture note (D8B-3): document references and
            // the interval review are supplied so the six-month rule
            // remains the rejecting element; no monetary assertion
            // changes.
            // Round 9 fixture note (P0-C3): the review is supplied
            // in its structured form (reviewer, date, rationale).
            reminderDocumentRefs: ["Purring 2027-02-15 (dok. P-1)", "Purring 2027-03-15 (dok. P-2)", "Purring 2027-04-15 (dok. P-3)"],
            normalIntervalsReviewed: true,
            intervalReview: ReminderIntervalReview(reviewer: "TestBed regnskapsfører", reviewedOn: "2027-04-20",
                rationale: "Purringsintervallene er gjennomgått og funnet normale."),
            collectionActivityDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            factsEstablishedOn: "2027-03-01",
            evidence: ["Purringer dokumentert"], asOf: "2027-09-01")
        XCTAssertEqual(vat.decision, .eligible)
        // Round 9 Architecture (§4.2) fixture addition: security
        // position and the three reminder events are recorded, so
        // the six-month guard remains the rejecting element.
        try recordSecurity(state: &state, invoice: invoice)
        try recordReminders(state: &state, invoice: invoice, dates: ["2027-02-15", "2027-03-15", "2027-04-15"])
        // Round 8B fixture note (D8B-4): the accounting assessment is
        // dated 2027-03-01 so the accounting leg's new factual
        // chronology does not fire first; the VAT six-month guard is
        // the rejecting element this test isolates.
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-06-01", accounting: accounting(asOf: "2027-03-01"), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)
    }

    // MARK: R7-05 — secured cap re-derived at booking

    /// Work's probe: the evaluator found 75 000 øre eligible with
    /// 50 000 øre secured; the caller raised the stored eligible
    /// field to the full 125 000 øre and booked the whole invoice.
    func testR8InflatedEligibleAmountCannotBypassSecuredCap() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = eligibleVAT(invoice, secured: 50_000)
        XCTAssertEqual(vat.eligibleAmountOre, 75_000)
        var inflated = vat
        inflated.eligibleAmountOre = invoice.totalOre
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: inflated, state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)
        // The genuinely eligible part still books, with its VAT share.
        try recordSecurity(state: &state, invoice: invoice, amount: 50_000)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 15_000)
    }

    /// Novel variation: security recorded after the assessment
    /// shrinks the cap even though the stored eligible amount was
    /// honestly computed when no security existed.
    /// Round 9 fixture note (P0-C1): the Round 8A version of this
    /// test raised `securedAmountOre` on the evaluated object in
    /// place and booked the edited object. Round 9 withdraws
    /// in-place edits of an issued assessment (issuance registry):
    /// a security position documented after the assessment is
    /// recorded as a security EVENT and the assessment is re-issued
    /// against the recorded position — the flow the booking error
    /// messages have pointed to since Round 8B. The scenario and
    /// every assertion are unchanged: with 100 000 øre secured, a
    /// 125 000 øre write-off is rejected and 25 000 øre books.
    func testR8SecuredIncreaseAfterAssessmentShrinksCap() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = eligibleVAT(invoice)
        XCTAssertEqual(vat.eligibleAmountOre, 125_000)
        // Round 9 Architecture (§4) fixture note: the event now
        // also names its reviewer — a text-only event is history,
        // not a verified fact that can carry the re-issued
        // assessment's booking below.
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: 100_000, effectiveOn: "2027-07-20", recordedOn: "2027-07-20",
            evidence: ["Pant i driftstilbehør registrert (dok. S-9)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Pant bekreftet",
            state: &state)
        let reassessed = eligibleVAT(invoice, secured: 100_000)
        XCTAssertEqual(reassessed.eligibleAmountOre, 25_000)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 125_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: reassessed, state: &state))
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 25_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: reassessed, state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    // MARK: R7-06 — accounting assessment date

    /// Work's probe: an eligible accounting assessment dated
    /// "not-a-date", VAT undecided, booked a full write-off.
    func testR8AccountingAssessmentInvalidDateRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        for badDate in ["not-a-date", ""] {
            let forged = AccountingLossAssessment(decision: .eligible,
                evidence: ["Syntetisk dokumentasjon"], assessedOn: badDate)
            let before = try canonicalEncode(state)
            XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
                on: "2027-08-01", accounting: forged, incomeTax: IncomeTaxDeductionAssessment(),
                vat: VATAdjustmentAssessment(), state: &state))
            XCTAssertEqual(try canonicalEncode(state), before)
        }
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    // MARK: R7-01 — legacy per-component reconciliation

    private func twoRateWriteOff(state: inout LedgerState) throws -> SalesDocument {
        var line1 = InvoiceLine(); line1.description = "Tjeneste 25 %"
        line1.quantity = 1; line1.unitPriceOre = 100_000; line1.taxCode = .output25
        var line2 = InvoiceLine(); line2.description = "Tjeneste 15 %"
        line2.quantity = 1; line2.unitPriceOre = 100_000; line2.taxCode = .output15
        var draft = InvoiceDraft(); draft.customerID = state.customers[0].id
        draft.invoiceDate = "2027-01-15"; draft.deliveryDate = "2027-01-15"
        draft.dueDate = "2027-01-29"; draft.deliveryPlace = "Oslo"; draft.lines = [line1, line2]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-01")
        try recordSecurity(state: &state, invoice: invoice)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        return invoice
    }

    /// Rewrites the write-off journal into the legacy R4 shape
    /// (output codes, no specification), optionally swapping the two
    /// rates' tax components in the journal only — the case's stored
    /// breakdown keeps the correct per-rate amounts.
    private func legacyTamper(_ state: LedgerState, swapTax: Bool) throws -> LedgerState {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        var journals = json["journal"] as! [[String: Any]]
        let index = try XCTUnwrap(journals.firstIndex { ($0["source"] as? String) == "badDebtWriteOff" })
        var parts = journals[index]["vat"] as! [[String: Any]]
        XCTAssertEqual(parts.count, 2)
        for i in parts.indices {
            parts[i]["code"] = (parts[i]["code"] as? String) == "1" ? "3" : "31"
            parts[i].removeValue(forKey: "specification")
        }
        if swapTax {
            let tax = parts[0]["taxOre"]; parts[0]["taxOre"] = parts[1]["taxOre"]; parts[1]["taxOre"] = tax
        }
        journals[index]["vat"] = parts
        json["journal"] = journals
        return try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Work's probe: swapping the 25 %/15 % tax components keeps the
    /// −40 000 øre total, and Round 7's aggregate-only reconciliation
    /// reported it issue-free. Per-component reconciliation must
    /// flag the period and block review, while the state itself
    /// still validates (the defect is a reporting provenance failure,
    /// not a ledger inconsistency).
    func testR8LegacyPerRateSwapBlocksReview() throws {
        var state = try preparedLedger(vat: true)
        _ = try twoRateWriteOff(state: &state)
        let tampered = try legacyTamper(state, swapTax: true)
        try LedgerEngine.validate(tampered)
        let period = VATPeriod(year: 2027, term: 4)
        let report = try VATEngine.report(period: period, state: tampered)
        XCTAssertFalse(report.issues.isEmpty)
        var mutable = tampered
        XCTAssertThrowsError(try VATEngine.review(period: period, today: "2027-09-10", state: &mutable))
    }

    /// The same legacy shape with intact components projects onto
    /// the input codes with tapPåKrav and reviews cleanly.
    func testR8LegacyProjectionValidWhenComponentsReconcile() throws {
        var state = try preparedLedger(vat: true)
        _ = try twoRateWriteOff(state: &state)
        let legacy = try legacyTamper(state, swapTax: false)
        let period = VATPeriod(year: 2027, term: 4)
        let report = try VATEngine.report(period: period, state: legacy)
        XCTAssertTrue(report.issues.isEmpty)
        let row25 = try XCTUnwrap(report.rows.first { $0.code == .input25 && $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(row25.taxOre, -25_000)
        let row15 = try XCTUnwrap(report.rows.first { $0.code == .input15 && $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(row15.taxOre, -15_000)
        var mutable = legacy
        _ = try VATEngine.review(period: period, today: "2027-09-10", state: &mutable)
    }
}

/// Round 8B: Work's Round 8A adversarial probes R8A-A/B/C and the
/// R7-06 accounting-date variant, plus the positive paths the new
/// rules must NOT block (documented security release, documented
/// retrospective fact date, documented interval review). Every
/// rejection is asserted with an unchanged state. Synthetic only.
final class BadDebtRound8BTests: XCTestCase {

    private func issued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .output25) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: code)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
    }

    private func accounting(asOf: String = "2027-08-01") -> AccountingLossAssessment {
        BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
    }

    private func eligibleVAT(_ invoice: SalesDocument, outstanding: Int64? = nil, secured: Int64 = 0,
                             asOf: String = "2027-08-01") -> VATAdjustmentAssessment {
        BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: outstanding ?? invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: secured,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: asOf)
    }

    /// Round 9 Architecture (§4) fixture rule — see the note on
    /// recordSecurity in BadDebtTests. Reminder events are the
    /// ledger facts the (1) b ground now books against (§4.2).
    private func recordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64 = 0,
                                on: String = "2027-01-20") throws {
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
    }

    private func recordReminders(state: inout LedgerState, invoice: SalesDocument, dates: [String]) throws {
        for date in dates {
            _ = try BadDebtEngine.recordCollectionReminder(invoiceID: invoice.id, sentOn: date,
                recordedOn: date, evidence: ["Purring sendt (dok. P-\(date))"],
                reviewer: "TestBed regnskapsfører",
                reviewerRole: "Regnskapsfører",
                attestationStatement: "Purring bekreftet sendt",
                state: &state)
        }
    }

    // MARK: R8A-B / D8B-2 — caller-lowered security is detected

    /// Work's Round 8A probe B, exact amounts: gross 125 000 øre,
    /// 50 000 paid, recoverable security 50 000 → the largest lawful
    /// VAT-eligible write-off is 25 000 øre. Lowering the assessment's
    /// secured field to 0 in memory (which in Round 8A let 75 000
    /// through) now breaks the evaluator's own stamped arithmetic
    /// (eligible was computed as 75 000 outstanding − 50 000 secured)
    /// and is rejected before mutation. The honest 25 000 books
    /// against the recorded security position.
    /// Round 9 Architecture (§4) fixture change: the Round 8B
    /// version asserted the booking itself ESTABLISHED the position
    /// (securityEvents.count == 1 after the booking, none before).
    /// Work's Round 9 audit removed establishment — the position is
    /// now recorded explicitly BEFORE the honest booking, and the
    /// same assertions (one event, kind .established, 50 000 øre,
    /// this company, this invoice) are made against the recorded
    /// event. The tampered attempt still runs first, still leaves
    /// no case and — before the position is recorded — no events.
    func testR8BSecuredLoweredAfterEvaluationIsRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-02-01",
                                           amountOre: 50_000, account: "1920", state: &state)
        let vat = eligibleVAT(invoice, outstanding: 75_000, secured: 50_000)
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertEqual(vat.eligibleAmountOre, 25_000)

        var tampered = vat
        tampered.securedAmountOre = 0
        tampered.eligibleAmountOre = 75_000
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: tampered, state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)
        XCTAssertTrue(state.badDebtCases.isEmpty)
        XCTAssertTrue(state.securityEvents.isEmpty)

        try recordSecurity(state: &state, invoice: invoice, amount: 50_000)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 25_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 5_000)
        XCTAssertEqual(state.securityEvents.count, 1)
        let event = try XCTUnwrap(state.securityEvents.first)
        XCTAssertEqual(event.kind, .established)
        XCTAssertEqual(event.recoverableAmountOre, 50_000)
        XCTAssertEqual(event.companyOrganizationNumber, "123456785")
        XCTAssertEqual(event.invoiceID, invoice.id)
        try LedgerEngine.validate(state)
    }

    /// The trusted position governs later bookings: a fresh
    /// assessment claiming no security is stale against the recorded
    /// event and fails; only a documented release event (dated,
    /// evidenced) changes the position, and then the full remaining
    /// amount books. A release without reviewable evidence is
    /// rejected at the recording boundary itself.
    func testR8BDocumentedReleaseRaisesCapAndUndocumentedReleaseFails() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat1 = eligibleVAT(invoice, secured: 50_000)
        // Round 9 Architecture (§4) fixture change: the position is
        // recorded explicitly before the first booking (the Round 8B
        // version relied on first-booking establishment, removed by
        // Work's Round 9 audit). The count assertions below are
        // unchanged: one event after the first booking, two after
        // the documented release.
        try recordSecurity(state: &state, invoice: invoice, amount: 50_000)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat1, state: &state)
        XCTAssertEqual(state.securityEvents.count, 1)

        // Stale claim: no security any more — but no release exists.
        let stale = eligibleVAT(invoice, outstanding: 50_000, secured: 0, asOf: "2027-08-10")
        XCTAssertEqual(stale.eligibleAmountOre, 50_000)
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 50_000,
            on: "2027-08-10", accounting: accounting(asOf: "2027-08-10"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: stale, state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)
        XCTAssertEqual(state.badDebtCases.count, 1)

        // Undocumented or impossible releases record nothing.
        XCTAssertThrowsError(try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-15", recordedOn: "2027-08-15",
            evidence: ["  "], priorEventID: state.securityEvents.first?.id, state: &state))
        XCTAssertThrowsError(try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-16", recordedOn: "2027-08-15",
            evidence: ["Frigivelseserklæring, dok. S-2"], priorEventID: state.securityEvents.first?.id, state: &state))
        XCTAssertEqual(state.securityEvents.count, 1)

        // Documented release, then the remaining 50 000 books whole.
        // Round 9 Architecture (§4) fixture note: the release now
        // also names its reviewer. Work's Round 9 probe was exactly
        // this release carried by text alone (it persisted and
        // released the full position); a text-only release remains
        // recordable history, but the booking below requires the
        // governing event to be verified — bilag-form evidence or a
        // named reviewer.
        let release = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-15", recordedOn: "2027-08-15",
            evidence: ["Frigivelseserklæring fra panthaver, dok. S-2"],
            reviewer: "TestBed regnskapsfører", reviewerRole: "Regnskapsfører",
            attestationStatement: "Frigivelse bekreftet",
            priorEventID: state.securityEvents.first?.id,
            state: &state)
        XCTAssertEqual(release.kind, .released)
        XCTAssertEqual(state.securityEvents.count, 2)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 50_000,
            on: "2027-08-20", accounting: accounting(asOf: "2027-08-10"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: stale, state: &state)
        XCTAssertEqual(state.badDebtCases.count, 2)
        XCTAssertEqual(state.badDebtCases.map(\.writtenOffOre).reduce(0, +), 125_000)
        try LedgerEngine.validate(state)
    }

    // MARK: R8A-C / D8B-3 — reminder dates alone are not evidence

    /// Work's Round 8A probe C: three reminders on 1, 2 and 3
    /// February with the evidence text "Three reminders". The
    /// evaluator still calls the ground eligible on dates alone
    /// (decision layer unchanged), but the BOOKING now requires one
    /// document reference per reminder and a recorded conclusion
    /// that the intervals were normal. With both recorded, the same
    /// close dates book — the engine imposes no invented number of
    /// days; the interval judgement is the reviewer's documented
    /// conclusion, exactly as D8B-3 specifies.
    func testR8BCloseRemindersWithoutDocumentsRejectedAtBooking() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        func groundB(refs: [String], reviewed: Bool, eventIDs: [UUID]? = nil) -> VATAdjustmentAssessment {
            // Round 9 fixture note (P0-C3): "reviewed" now records
            // the structured interval review (reviewer, date,
            // rationale) the booking requires — the Round 8B Boolean
            // alone no longer books. Assertions unchanged.
            BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
                ground: .sixMonthsThreeReminders,
                reminderDates: ["2027-02-01", "2027-02-02", "2027-02-03"],
                reminderDocumentRefs: refs, normalIntervalsReviewed: reviewed,
                intervalReview: reviewed ? ReminderIntervalReview(reviewer: "TestBed regnskapsfører",
                    reviewedOn: "2027-09-01",
                    rationale: "De tre purringene og inkassovarselet er gjennomgått; intervallene er normale for denne fordringen.") : nil,
                collectionActivityDocumented: true,
                vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
                collectionReminderEventIDs: eventIDs,
                evidence: ["Three reminders"], asOf: "2027-09-01")
        }
        let bare = groundB(refs: [], reviewed: false)
        XCTAssertEqual(bare.decision, .eligible)
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: bare, state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)

        let refsOnly = groundB(refs: ["Purring 1 (dok. P-1)", "Purring 2 (dok. P-2)", "Purring 3 (dok. P-3)"],
                               reviewed: false)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: refsOnly, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)

        // Round 9 Architecture (§4.2) fixture addition: references
        // and the review are no longer enough on their own — the
        // three reminders are recorded as ledger events and the
        // security position is recorded, and only then does the
        // documented ground book. The two rejections above are
        // unchanged (they fail earlier, on the references/review).
        try recordSecurity(state: &state, invoice: invoice)
        try recordReminders(state: &state, invoice: invoice, dates: ["2027-02-01", "2027-02-02", "2027-02-03"])
        let reminderIDs = state.collectionReminderEvents.filter { $0.invoiceID == invoice.id }.map(\.id)
        let documented = groundB(refs: ["Purring 1 (dok. P-1)", "Purring 2 (dok. P-2)", "Purring 3 (dok. P-3)"],
                                 reviewed: true, eventIDs: reminderIDs)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: documented, state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
        try LedgerEngine.validate(state)
    }

    // MARK: R7-06 variant / D8B-4 — accounting fact date

    /// Work's Round 8A accounting probe: an eligible accounting
    /// assessment dated 2027-09-01 authorized a 2027-08-01 write-off.
    /// The accounting leg now applies the same factual chronology as
    /// the VAT leg: without a documented fact date the September
    /// review cannot carry an August booking; with the facts
    /// documented as established 2027-07-15, it can.
    func testR8BFutureAccountingAssessmentRejectedUnlessFactsDocumented() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let futureReview = BadDebtEngine.evaluateAccountingLoss(
            evidence: ["Inkassorapport uten dekning"], asOf: "2027-09-01")
        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: futureReview, incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state))
        XCTAssertEqual(try canonicalEncode(state), before)

        let documentedFacts = BadDebtEngine.evaluateAccountingLoss(
            evidence: ["Inkassorapport uten dekning"], asOf: "2027-09-01",
            factsEstablishedOn: "2027-07-15")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: documentedFacts, incomeTax: IncomeTaxDeductionAssessment(),
            vat: VATAdjustmentAssessment(), state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
        let entry = try XCTUnwrap(state.journal.first { $0.id == badCase.writeOffJournalID })
        XCTAssertEqual(entry.postings, [Posting(account: "7830", amountOre: 125_000),
                                        Posting(account: "1500", amountOre: -125_000)])
        try LedgerEngine.validate(state)
    }
}
