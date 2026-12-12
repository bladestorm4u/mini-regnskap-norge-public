import XCTest
@testable import MiniRegnskapCore

final class WorkK1SupplierIdentityTests: XCTestCase {
    func testSameNameDifferentOrgCannotAuthorizeAllocation() throws {
        var state = try preparedLedger()
        let wrong = Supplier(name: "Same synthetic name", organizationNumber: "111111111")
        state.suppliers = [wrong]
        var line = PurchaseLine(); line.description = "Synthetic"; line.expenseAccount = "4000"; line.grossOre = 10_000
        var draft = PurchaseDraft(); draft.supplierName = wrong.name; draft.supplierOrganizationNumber = "123456785"
        draft.invoiceNumber = "SYNTH-1"; draft.invoiceDate = "2026-06-15"; draft.dueDate = "2026-06-29"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/test.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let entry = try LedgerEngine.postFreeEntry(date: "2026-06-16", memo: "Synthetic", reference: "SYNTH-2",
            postings: [Posting(account: "2400", amountOre: 1_000), Posting(account: "1920", amountOre: -1_000)], state: &state)
        let ref = PostingReference(journalID: entry.id, postingIndex: 0)
        let attr = PostingAttribution(companyOrganizationNumber: state.company.organizationNumber, source: ref,
            counterpartyID: wrong.id, evidencePaths: ["Bilag/synthetic.pdf"])
        let assessment = try AllocationEligibilityValidator.assess(source: ref, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", attribution: attr, state: state)
        XCTAssertEqual(assessment.status, .manualReview)
        XCTAssertNil(assessment.availableOre)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 10_000)
    }
    func testAmbiguousOrganizationNumberCannotAuthorizeAllocation() throws {
        var state = try preparedLedger()
        let a = Supplier(name: "A", organizationNumber: "123456785")
        let b = Supplier(name: "B", organizationNumber: "123456785")
        state.suppliers = [a,b]
        var line = PurchaseLine(); line.description = "Synthetic"; line.expenseAccount = "4000"; line.grossOre = 10_000
        var draft = PurchaseDraft(); draft.supplierName = "A"; draft.supplierOrganizationNumber = "123456785"
        draft.invoiceNumber = "SYNTH-3"; draft.invoiceDate = "2026-06-15"; draft.dueDate = "2026-06-29"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/test.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let entry = try LedgerEngine.postFreeEntry(date: "2026-06-16", memo: "Synthetic", reference: "SYNTH-4",
            postings: [Posting(account: "2400", amountOre: 1_000), Posting(account: "1920", amountOre: -1_000)], state: &state)
        let ref = PostingReference(journalID: entry.id, postingIndex: 0)
        let attr = PostingAttribution(companyOrganizationNumber: state.company.organizationNumber, source: ref,
            counterpartyID: a.id, evidencePaths: ["Bilag/synthetic.pdf"])
        let result = try AllocationEligibilityValidator.assess(source: ref, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", attribution: attr, state: state)
        XCTAssertEqual(result.status, .manualReview)
        XCTAssertNil(result.availableOre)
    }
}
