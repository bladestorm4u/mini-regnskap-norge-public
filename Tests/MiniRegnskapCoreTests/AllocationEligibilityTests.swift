import XCTest
@testable import MiniRegnskapCore

final class AllocationEligibilityTests: XCTestCase {
    func testLegacyPaymentIsFullyConsumedAndWrongCompanyOrDirectionRejected() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, date: "2026-06-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-06-16", amountOre: 1_000, account: "1920", state: &state)
        let entry = try XCTUnwrap(state.journal.first { $0.id == payment.journalID })
        let index = try XCTUnwrap(entry.postings.firstIndex { $0.account == "1500" })
        let ref = PostingReference(journalID: entry.id, postingIndex: index)
        let result = try AllocationEligibilityValidator.assess(source: ref, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(result.status, .legacyConsumed)
        XCTAssertEqual(result.legacyConsumedOre, 1_000)
        XCTAssertEqual(result.availableOre, 0)
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(source: ref, companyOrganizationNumber: "wrong", targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state))
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(source: PostingReference(journalID: entry.id, postingIndex: 0), companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state))
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 9_000)
    }
    func testUnverifiedManualPostingRequiresManualReviewAndInvalidIndexRejected() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, date: "2026-06-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)
        let entry = try LedgerEngine.postFreeEntry(date: "2026-06-16", memo: "Test", reference: "TEST-01",
            postings: [Posting(account: "1920", amountOre: 1_000), Posting(account: "1500", amountOre: -1_000)], state: &state)
        let result = try AllocationEligibilityValidator.assess(source: PostingReference(journalID: entry.id, postingIndex: 1), companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(result.status, .manualReview)
        XCTAssertNil(result.availableOre)
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(source: PostingReference(journalID: entry.id, postingIndex: 2), companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state))
    }
    func testPurchaseLegacyPaymentIsConsumedAndReversedSourceRejected() throws {
        var state = try preparedLedger()
        var line = PurchaseLine(); line.description = "Test"; line.expenseAccount = "4000"; line.grossOre = 10_000
        var draft = PurchaseDraft(); draft.supplierName = "Test supplier"; draft.supplierOrganizationNumber = "123456785"
        draft.invoiceNumber = "TEST-10"; draft.invoiceDate = "2026-06-15"; draft.dueDate = "2026-06-29"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/test.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-06-16", amountOre: 1_000, account: "1920", in: &state)
        let entry = try XCTUnwrap(state.journal.first { $0.id == payment.journalID })
        let index = try XCTUnwrap(entry.postings.firstIndex { $0.account == "2400" })
        let ref = PostingReference(journalID: entry.id, postingIndex: index)
        let result = try AllocationEligibilityValidator.assess(source: ref, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(result.status, .legacyConsumed); XCTAssertEqual(result.availableOre, 0)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 9_000)
        _ = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Test", in: &state)
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(source: ref, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", state: state))
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 10_000)
    }

    func testCreditNotePostingIsNotAvailableForASecondAllocation() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, date: "2026-06-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)
        let credit = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2026-06-16", reason: "Test", state: &state)
        let entry = try XCTUnwrap(state.journal.first { $0.id == credit.journalID })
        let index = try XCTUnwrap(entry.postings.firstIndex { $0.account == "1500" })
        let result = try AllocationEligibilityValidator.assess(source: PostingReference(journalID: entry.id, postingIndex: index),
            companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id,
            effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(result.status, .legacyConsumed); XCTAssertEqual(result.availableOre, 0)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
    }

}
