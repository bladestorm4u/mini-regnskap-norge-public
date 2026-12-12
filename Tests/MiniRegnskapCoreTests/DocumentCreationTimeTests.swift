import XCTest
@testable import MiniRegnskapCore

final class DocumentCreationTimeTests: XCTestCase {
    func testSalesCreationTimeSurvivesEditIssueAndReload() throws {
        var state = try preparedLedger(vat: true)
        let original = try draftInvoice(state: &state, code: .output25)
        var saved = try XCTUnwrap(state.drafts.first { $0.id == original.id })
        let created = try XCTUnwrap(saved.createdAt)
        saved.note = "Endret"
        saved.createdAt = "2099-01-01T00:00:00Z"
        try LedgerEngine.saveDraft(saved, state: &state)
        XCTAssertEqual(state.drafts.first?.createdAt, created)
        let document = try LedgerEngine.issueInvoice(draftID: saved.id, on: "2027-01-15", state: &state)
        XCTAssertEqual(document.createdAt, created)
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.documents.first?.createdAt, created)
        XCTAssertEqual(restored.journal, state.journal)
    }

    func testLegacyDraftDoesNotGainInventedCreationTime() throws {
        var state = try preparedLedger(vat: true)
        let original = try draftInvoice(state: &state, code: .output25)
        var legacy = try XCTUnwrap(state.drafts.first { $0.id == original.id })
        legacy.createdAt = nil
        state.drafts = [legacy]
        try LedgerEngine.saveDraft(legacy, state: &state)
        XCTAssertNil(state.drafts.first?.createdAt)
        let document = try LedgerEngine.issueInvoice(draftID: legacy.id, on: "2027-01-15", state: &state)
        XCTAssertNil(document.createdAt)
    }

    func testPurchaseCreationTimeSurvivesEditPostAndReload() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Test"; line.expenseAccount = "4000"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceNumber = "TEST-17"
        draft.invoiceDate = "2026-01-02"; draft.dueDate = "2026-01-16"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/test.pdf"]
        try PurchaseEngine.saveDraft(draft, in: &state)
        let created = try XCTUnwrap(state.purchaseDrafts.first?.createdAt)
        draft.createdAt = "2099-01-01T00:00:00Z"
        try PurchaseEngine.saveDraft(draft, in: &state)
        XCTAssertEqual(state.purchaseDrafts.first?.createdAt, created)
        let purchase = try PurchaseEngine.post(draft, in: &state)
        XCTAssertEqual(purchase.createdAt, created)
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.purchases.first?.createdAt, created)
        XCTAssertEqual(restored.journal, state.journal)
    }
}
