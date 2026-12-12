import XCTest
@testable import MiniRegnskapCore

final class NonCashSettlementTests: XCTestCase {
    private func fixture(form: BusinessForm = .enk) throws -> (LedgerState, PurchaseRecord, SalesDocument) {
        var state = try preparedLedger()
        state.company.businessForm = form
        state.customers[0].organizationNumber = "123456785"
        let draft = try draftInvoice(state: &state, price: 100_000, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &state)
        var line = PurchaseLine(); line.description = "Test purchase"; line.expenseAccount = "6700"; line.grossOre = 161_679
        var p = PurchaseDraft(); p.supplierName = "Test partner"; p.supplierOrganizationNumber = "123456785"; p.invoiceNumber = "P-1"; p.invoiceDate = "2026-09-01"; p.dueDate = "2026-10-01"; p.lines = [line]; p.attachmentPaths = ["Bilag/original.pdf"]
        let purchase = try PurchaseEngine.post(p, in: &state)
        return (state, purchase, invoice)
    }
    func testPartialOffsetAndReversalAffectBothOpenItemsWithoutBank() throws {
        var (state, purchase, invoice) = try fixture()
        let id = UUID()
        let item = try NonCashSettlementEngine.create(id: id, kind: .offset, purchaseID: purchase.id, invoiceID: invoice.id,
            date: "2026-10-15", amountOre: 50_000, reason: "Skriftlig avtale", attachmentPaths: ["Bilag/avtale.pdf"], offsetAgreementConfirmed: true, state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 111_679)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 50_000)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "2400", amountOre: 50_000), Posting(account: "1500", amountOre: -50_000)])
        XCTAssertFalse(state.journal.last!.postings.contains { $0.account == "1920" })
        let before = state
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: id, kind: .offset, purchaseID: purchase.id, invoiceID: invoice.id, date: "2026-10-15", amountOre: 50_000, reason: "Duplicate", attachmentPaths: ["Bilag/a.pdf"], offsetAgreementConfirmed: true, state: &state))
        XCTAssertEqual(state, before)
        _ = try NonCashSettlementEngine.reverse(id: item.id, date: "2026-10-16", reason: "Feil", state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 161_679)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 100_000)
        try LedgerEngine.validate(state)
        XCTAssertEqual(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)), state)
    }
    func testOwnerPaidENKAndASUseDifferentNonBankAccounts() throws {
        for (form, code) in [(BusinessForm.enk,"2055"), (.asCompany,"2915")] {
            var (state, purchase, _) = try fixture(form: form)
            let item = try NonCashSettlementEngine.create(id: UUID(), kind: .ownerPaid, purchaseID: purchase.id,
                date: "2026-10-15", amountOre: 161_679, reason: "Betalt privat", attachmentPaths: ["Bilag/eier.pdf"], ownerName: "Test owner", ownerRepaymentShortTerm: true, state: &state)
            XCTAssertEqual(item.counterAccount, code)
            XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
            XCTAssertEqual(state.journal.last?.postings.last, Posting(account: code, amountOre: -161_679))
            XCTAssertTrue(state.journal.last!.vat.isEmpty)
            try LedgerEngine.validate(state)
        }
    }
    func testOffsetRequiresSamePartyAndDocumentedConsent() throws {
        var (state, purchase, invoice) = try fixture()
        let before = state
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: UUID(), kind: .offset, purchaseID: purchase.id, invoiceID: invoice.id,
            date: "2026-10-15", amountOre: 20_000, reason: "Test", attachmentPaths: ["Bilag/test.pdf"], state: &state))
        XCTAssertEqual(state, before)
        state.accounts.removeAll { $0.code == "2055" }
        let invalid = state
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: UUID(), kind: .ownerPaid, purchaseID: purchase.id,
            date: "2026-10-15", amountOre: 20_000, reason: "Test", attachmentPaths: ["Bilag/test.pdf"], state: &state))
        XCTAssertEqual(state, invalid)
    }
    func testIdempotencyKeyAndBackdatedOverAllocationAreRejectedAtomically() throws {
        var (state, purchase, _) = try fixture()
        let key = UUID()
        _ = try NonCashSettlementEngine.create(id: UUID(), idempotencyKey: key, kind: .ownerPaid,
            purchaseID: purchase.id, date: "2026-10-15", amountOre: 100_000, reason: "Privat utlegg",
            attachmentPaths: ["Bilag/eier.pdf"], ownerName: "Test owner", ownerRepaymentShortTerm: true, state: &state)
        let afterFirst = state
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: UUID(), idempotencyKey: key, kind: .ownerPaid,
            purchaseID: purchase.id, date: "2026-10-16", amountOre: 10_000, reason: "Duplikat",
            attachmentPaths: ["Bilag/eier.pdf"], ownerName: "Test owner", ownerRepaymentShortTerm: true, state: &state))
        XCTAssertEqual(state, afterFirst)
        _ = try NonCashSettlementEngine.reverse(id: state.nonCashSettlements[0].id, date: "2026-10-20", reason: "Feil", state: &state)
        let afterReversal = state
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: UUID(), kind: .ownerPaid,
            purchaseID: purchase.id, date: "2026-10-16", amountOre: 100_000, reason: "Tilbakedatert",
            attachmentPaths: ["Bilag/eier.pdf"], ownerName: "Test owner", ownerRepaymentShortTerm: true, state: &state))
        XCTAssertEqual(state, afterReversal)
    }
    func testASOwnerRequiresIdentityAndShortTermDebtAndAddsMissingAccount() throws {
        var (state, purchase, _) = try fixture(form: .asCompany)
        state.accounts.removeAll { $0.code == "2915" }
        let before = state
        XCTAssertThrowsError(try NonCashSettlementEngine.create(id: UUID(), kind: .ownerPaid,
            purchaseID: purchase.id, date: "2026-10-15", amountOre: 50_000, reason: "Utlegg",
            attachmentPaths: ["Bilag/eier.pdf"], ownerName: "Test owner", state: &state))
        XCTAssertEqual(state, before)
        _ = try NonCashSettlementEngine.create(id: UUID(), kind: .ownerPaid,
            purchaseID: purchase.id, date: "2026-10-15", amountOre: 50_000, reason: "Utlegg",
            attachmentPaths: ["Bilag/eier.pdf"], ownerName: "Test owner", ownerRepaymentShortTerm: true, state: &state)
        XCTAssertEqual(state.accounts.filter { $0.code == "2915" }.count, 1)
        XCTAssertEqual(state.journal.last?.postings.last, Posting(account: "2915", amountOre: -50_000))
        XCTAssertFalse(state.journal.last!.postings.contains { $0.account == "1920" })
        try LedgerEngine.validate(state)
    }
    func testPartialCreditAndOffsetDoNotDuplicateVAT() throws {
        var state = try preparedLedger(vat: true)
        state.customers[0].organizationNumber = "123456785"
        let draft = try draftInvoice(state: &state, quantity: 2, price: 100_000, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        var line = PurchaseLine(); line.description = "Purchase"; line.expenseAccount = "6700"; line.grossOre = 100_000
        var purchaseDraft = PurchaseDraft(); purchaseDraft.supplierName = "Test partner"; purchaseDraft.supplierOrganizationNumber = "123456785"
        purchaseDraft.invoiceNumber = "P-2"; purchaseDraft.invoiceDate = "2027-01-15"; purchaseDraft.dueDate = "2027-02-01"
        purchaseDraft.lines = [line]; purchaseDraft.attachmentPaths = ["Bilag/original.pdf"]
        let purchase = try PurchaseEngine.post(purchaseDraft, in: &state)
        let credit = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1],
            on: "2027-01-20", reason: "Partial return", state: &state)
        XCTAssertEqual(credit.originalInvoiceID, invoice.id)
        XCTAssertEqual(credit.vatTotalOre, 25_000)
        let vatBefore = state.journal.flatMap(\.vat)
        _ = try NonCashSettlementEngine.create(id: UUID(), kind: .offset, purchaseID: purchase.id, invoiceID: invoice.id,
            date: "2027-01-21", amountOre: 50_000, reason: "Documented offset", attachmentPaths: ["Bilag/agreement.pdf"],
            offsetAgreementConfirmed: true, state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 75_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 50_000)
        XCTAssertEqual(state.journal.flatMap(\.vat), vatBefore)
        XCTAssertTrue(state.journal.last!.vat.isEmpty)
        try LedgerEngine.validate(state)
    }
}
