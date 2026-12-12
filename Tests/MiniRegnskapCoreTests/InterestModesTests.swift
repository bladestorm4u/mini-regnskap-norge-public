import XCTest
@testable import MiniRegnskapCore

final class InterestModesTests: XCTestCase {
    private func fixture(business: Bool = false) throws -> (LedgerState, SalesDocument) {
        var state = try preparedLedger()
        if business { state.customers[0].organizationNumber = "123456785" }
        let draft = try draftInvoice(state: &state, price: 1_000_000, date: "2026-06-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)
        return (state, invoice)
    }
    func testRateChangeAndPartialPaymentKeepOriginalDueDate() throws {
        var (state, invoice) = try fixture()
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-07-02", amountOre: 500_000, account: "1920", state: &state)
        let p = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-04", state: state)
        XCTAssertEqual(p.firstInterestDay, "2026-06-30")
        XCTAssertEqual(p.appliedRates.map(\.basisPoints), [1200, 1225])
        XCTAssertEqual(p.amountOre, 1336)
    }
    func testSameDayPaymentAfterInterestClaimKeepsInterestAndEarlierPaymentsBlocked() throws {
        var (state, invoice) = try fixture()
        let before = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-02", state: state)
        var (paidFirst, paidFirstInvoice) = try fixture()
        _ = try LedgerEngine.recordPayment(invoiceID: paidFirstInvoice.id, on: "2026-07-02", amountOre: 100_000, account: "1920", state: &paidFirst)
        _ = try LedgerEngine.recordPayment(invoiceID: paidFirstInvoice.id, on: "2026-07-02", amountOre: 200_000, account: "1920", state: &paidFirst)
        XCTAssertEqual(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: paidFirstInvoice.id, through: "2026-07-02", state: paidFirst).amountOre, before.amountOre)
        let claim = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-07-02", dueOn: "2026-07-16", amountOre: before.amountOre,
            reference: "SAME-DAY", basis: "Documented interest", attachmentPaths: ["Bilag/rente.pdf"], state: &state)
        let unchanged = state
        XCTAssertThrowsError(try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-07-01", amountOre: 100_000, account: "1920", state: &state))
        XCTAssertEqual(state, unchanged)
        let first = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-07-02", amountOre: 100_000, account: "1920", state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-07-02", amountOre: 200_000, account: "1920", state: &state)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: claim.id, state: state), before.amountOre)
        let next = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-03", state: state)
        XCTAssertEqual(next.amountOre, 235) // 7,000 NOK × 12.25% / 365, rounded to øre.
        _ = try LedgerEngine.reversePayment(paymentID: first.id, reason: "Test", state: &state)
        try LedgerEngine.validate(state)
    }
    func testIssuedInterestBlocksEarlierPaymentReversalUntilClaimReversed() throws {
        var (state, invoice) = try fixture()
        let full = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-04", state: state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-07-01", amountOre: 400_000, account: "1920", state: &state)
        let calculated = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-04", state: state)
        XCTAssertLessThan(calculated.amountOre, full.amountOre)
        let claim = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-07-04", dueOn: "2026-07-18", amountOre: calculated.amountOre,
            reference: "R10-REVERSAL", basis: "Dokumentert rentekrav", attachmentPaths: ["Bilag/rente.pdf"], state: &state)
        let before = state
        XCTAssertThrowsError(try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil", state: &state))
        XCTAssertEqual(state, before, "A failed backdated reversal must be atomic and leave the issued claim untouched")
        let reversal = try SupplementaryClaimEngine.reverse(claimID: claim.id, on: "2026-07-05", reason: "Feil grunnlag", state: &state)
        XCTAssertEqual(reversal.reversesID, claim.journalID)
        _ = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil betaling", state: &state)
        XCTAssertEqual(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-04", state: state).amountOre, full.amountOre)
        XCTAssertEqual(state.supplementaryClaims.first, claim)
        try LedgerEngine.validate(state)
        XCTAssertEqual(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)), state)
    }

    func testConsumerAgreedRateChecksEveryOfficialPeriodAndBusinessRequiresIdentity() throws {
        let (consumer, invoice) = try fixture()
        let invalid = InterestTerms(method: .agreed, calculatedThrough: "2026-07-02", debtorType: .consumer, agreedBasisPoints: 1225, agreedEffectiveFrom: "2026-06-01")
        XCTAssertThrowsError(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: invalid.calculatedThrough, state: consumer, terms: invalid))
        let valid = InterestTerms(method: .agreed, calculatedThrough: "2026-07-02", debtorType: .consumer, agreedBasisPoints: 1200, agreedEffectiveFrom: "2026-06-01")
        XCTAssertEqual(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: valid.calculatedThrough, state: consumer, terms: valid).appliedRates.map(\.basisPoints), [1200, 1200])
        let unverified = InterestTerms(method: .agreed, calculatedThrough: "2026-07-02", debtorType: .business, agreedBasisPoints: 1500, agreedEffectiveFrom: "2026-06-01", businessConfirmed: true)
        XCTAssertThrowsError(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: unverified.calculatedThrough, state: consumer, terms: unverified))
        let (business, businessInvoice) = try fixture(business: true)
        XCTAssertNoThrow(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: businessInvoice.id, through: unverified.calculatedThrough, state: business, terms: unverified))
        let noConfirmation = InterestTerms(method: .agreed, calculatedThrough: "2026-07-02", debtorType: .business, agreedBasisPoints: 1500, agreedEffectiveFrom: "2026-06-01")
        XCTAssertThrowsError(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: businessInvoice.id, through: noConfirmation.calculatedThrough, state: business, terms: noConfirmation))
    }
    func testManualClaimRequiresEvidenceProtectsConsumerAndPreventsOverlap() throws {
        var (state, invoice) = try fixture()
        let terms = InterestTerms(method: .manual, calculatedThrough: "2026-07-02", debtorType: .consumer)
        let legal = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: terms.calculatedThrough, state: state, terms: terms)
        func attempt(_ amount: Int64, _ attachments: [String], _ date: String = "2026-07-03") throws -> SupplementaryClaim {
            try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest, on: date, dueOn: "2026-07-20", amountOre: amount,
                reference: "MANUAL", basis: "Beregning med dokumentert grunnlag", attachmentPaths: attachments, interestTerms: terms, state: &state)
        }
        XCTAssertThrowsError(try attempt(legal.amountOre + 1, ["Bilag/rente.pdf"]))
        XCTAssertThrowsError(try attempt(legal.amountOre, []))
        XCTAssertThrowsError(try attempt(legal.amountOre, ["Bilag/rente.pdf"], "2026-07-01"))
        let claim = try attempt(legal.amountOre, ["Bilag/rente.pdf"])
        XCTAssertEqual(claim.interestThrough, "2026-07-02")
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "1500", amountOre: legal.amountOre), Posting(account: "8055", amountOre: -legal.amountOre)])
        XCTAssertTrue(state.journal.last!.vat.isEmpty)
        XCTAssertThrowsError(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-02", state: state))
        let next = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-04", state: state)
        XCTAssertEqual(next.firstInterestDay, "2026-07-03")
        _ = try SupplementaryClaimEngine.reverse(claimID: claim.id, on: "2026-07-04", reason: "Feil", state: &state)
        XCTAssertEqual(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-02", state: state).firstInterestDay, "2026-06-30")
        try LedgerEngine.validate(state)
        XCTAssertEqual(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)), state)
    }
    func testAgreedBusinessClaimUsesCalculationDateNotClaimDueDate() throws {
        var (state, invoice) = try fixture(business: true)
        let terms = InterestTerms(method: .agreed, calculatedThrough: "2026-07-02", debtorType: .business, agreedBasisPoints: 1500, agreedEffectiveFrom: "2026-07-01", businessConfirmed: true)
        let p = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: terms.calculatedThrough, state: state, terms: terms)
        XCTAssertEqual(p.appliedRates.map(\.basisPoints), [1200, 1500])
        let claim = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-07-03", dueOn: "2026-07-20", amountOre: p.amountOre, reference: "AGREED",
            basis: "Documented agreement", attachmentPaths: ["Bilag/agreement.pdf"], interestTerms: terms, state: &state)
        XCTAssertEqual(claim.interestThrough, "2026-07-02")
        XCTAssertEqual(claim.interestTerms, terms)
        XCTAssertEqual(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-07-05", state: state).firstInterestDay, "2026-07-03")
        try LedgerEngine.validate(state)
    }
    func testReasonCodeDoesNotBypassReminderTimingOrAllowWrongType() throws {
        var (state, invoice) = try fixture()
        let before = state
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .reminderFee,
            on: "2026-06-30", dueOn: "2026-07-14", amountOre: 3_800, reference: "EARLY",
            basis: "Betalingspåminnelse etter forfall", attachmentPaths: ["Bilag/notice.pdf"], reasonCode: "payment_reminder", state: &state))
        XCTAssertEqual(state,before)
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .reminderFee,
            on: "2026-07-15", dueOn: "2026-07-29", amountOre: 3_800, reference: "WRONG",
            basis: "Faktura ikke betalt innen forfall", attachmentPaths: ["Bilag/notice.pdf"], reasonCode: "unpaid_due", state: &state))
        XCTAssertEqual(state,before)
    }
    func testManualBusinessCanBeDocumentedWhenOfficialRatesAreUnavailable() throws {
        var (state, invoice) = try fixture(business: true)
        let terms = InterestTerms(method: .manual, calculatedThrough: "2027-01-05", debtorType: .business, businessConfirmed: true)
        XCTAssertThrowsError(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: terms.calculatedThrough, state: state, terms: terms))
        let claim = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2027-01-06", dueOn: "2027-01-20", amountOre: 1500, reference: "MISSING-RATE",
            basis: "Dokumentert individuelt beregnet rente", attachmentPaths: ["Bilag/rente.pdf"], interestTerms: terms, reasonCode: "other", state: &state)
        XCTAssertEqual(claim.amountOre,1500)
        XCTAssertTrue(state.journal.last!.vat.isEmpty)
        try LedgerEngine.validate(state)
        var (consumer, consumerInvoice) = try fixture()
        let consumerTerms = InterestTerms(method: .manual, calculatedThrough: "2027-01-05", debtorType: .consumer)
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: consumerInvoice.id, kind: .lateInterest,
            on: "2027-01-06", dueOn: "2027-01-20", amountOre: 1500, reference: "CONSUMER",
            basis: "Dokumentert individuelt beregnet rente", attachmentPaths: ["Bilag/rente.pdf"], interestTerms: consumerTerms, state: &consumer))
    }
}
