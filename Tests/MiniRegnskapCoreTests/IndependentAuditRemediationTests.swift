import XCTest
@testable import MiniRegnskapCore

final class IndependentAuditRemediationTests: XCTestCase {
    func makeScenario(_ repo: LocalRepository, evidence: String) throws -> (LedgerState, SalesDocument, PostingReference) {
        var state = try repo.load()
        let fixture = try preparedLedger(vat: true)
        state.company = fixture.company
        state.customers = fixture.customers
        state.vatSettings = fixture.vatSettings
        state.vatSettings.registrationDate = "2026-01-01"
        var line = InvoiceLine()
        line.description = "Independent synthetic"
        line.revenueAccount = "3000"
        line.unitPriceOre = 100_000
        line.taxCode = .output25
        var draft = InvoiceDraft()
        draft.customerID = state.customers[0].id
        draft.invoiceDate = "2026-06-01"
        draft.deliveryDate = draft.invoiceDate
        draft.dueDate = "2026-06-15"
        draft.lines = [line]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-01", state: &state)
        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-02",
            memo: "Synthetic receipt",
            reference: "TEST-RECEIPT",
            postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
            state: &state
        )
        let ref = PostingReference(journalID: entry.id, postingIndex: 1)
        _ = try LedgerEngine.attributePosting(source: ref, counterpartyID: invoice.buyer.id, evidencePaths: [evidence], state: &state)
        return (state, invoice, ref)
    }

    // F-03 Remediation: Nonexistent evidence must block persistence and leave disk bytes unchanged
    func testIndependentMissingEvidenceMustNotCommit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AuditMissing-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        let missing = "Bilag/\(UUID().uuidString).pdf"
        var (state, invoice, ref) = try makeScenario(repo, evidence: missing)
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: ref,
            amountOre: 125_000,
            effectiveDate: "2026-06-02",
            state: &state
        )
        let before = try Data(contentsOf: dir.appendingPathComponent("ledger.json"))
        XCTAssertThrowsError(try repo.commit(state), "Nonexistent evidence must block persistence")
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("ledger.json")), before, "Rejected operation must leave bytes unchanged")
    }

    // Sales link, GL neutrality, and persistence
    func testIndependentSalesJournalAndLinkUnlink() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AuditSales-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir); _ = try repo.load()
        let source = dir.appendingPathComponent("synthetic-evidence.pdf")
        try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: source)
        let evidence = try repo.importAttachment(from: source)
        var (state, invoice, ref) = try makeScenario(repo, evidence: evidence)
        func balance(_ code: String) -> Int64 {
            state.journal.flatMap(\.postings).filter { $0.account == code }.reduce(0) { $0 + $1.amountOre }
        }
        XCTAssertEqual(invoice.totalOre, 125_000)
        XCTAssertEqual(balance("1500"), 0)
        XCTAssertEqual(balance("3000"), -100_000)
        XCTAssertEqual(balance("2700"), -25_000)
        let journals = state.journal
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let item = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: ref,
            amountOre: 125_000,
            effectiveDate: "2026-06-02",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(state.journal, journals)
        XCTAssertEqual(balance("1500"), 0)
        state = try repo.commit(state)
        XCTAssertEqual(try repo.load(), state)
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: item.id,
            effectiveDate: "2026-06-03",
            reason: "Independent audit",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)
        XCTAssertEqual(state.journal, journals)
        XCTAssertEqual(balance("1500"), 0)
        state = try repo.commit(state)
        XCTAssertEqual(try repo.load(), state)
    }

    // F-02 Remediation: Unlink effective tomorrow must not rewrite yesterday's historical balance
    func testIndependentUnlinkDoesNotChangeEarlierBalance() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AuditTimeline-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir); _ = try repo.load()
        let file = dir.appendingPathComponent("synthetic.pdf")
        try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: file)
        let evidence = try repo.importAttachment(from: file)
        var (state, invoice, ref) = try makeScenario(repo, evidence: evidence)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: ref,
            amountOre: 125_000,
            effectiveDate: "2026-06-02",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-06-02"), 0)
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: alloc.id,
            effectiveDate: "2026-06-03",
            reason: "Test",
            state: &state
        )
        XCTAssertEqual(
            LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-06-02"),
            0,
            "Unlink effective tomorrow must not rewrite yesterday"
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-06-03"), 125_000)
        state = try repo.commit(state)
        XCTAssertEqual(try repo.load(), state)
    }

    // Purchase link, GL neutrality, and persistence
    func testIndependentPurchaseJournalLinkAndUnlink() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AuditPurchase-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir); var state = try repo.load()
        let fixture = try preparedLedger(vat: true)
        state.company = fixture.company
        state.vatSettings = fixture.vatSettings
        state.vatSettings.registrationDate = "2026-01-01"
        var supplier = Supplier()
        supplier.name = "Synthetic Supplier"
        supplier.organizationNumber = "123456785"
        state.suppliers = [supplier]
        let file = dir.appendingPathComponent("synthetic.pdf")
        try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: file)
        let evidence = try repo.importAttachment(from: file)
        var line = PurchaseLine()
        line.description = "Synthetic"
        line.expenseAccount = "4000"
        line.grossOre = 125_000
        line.taxCode = .input25
        var draft = PurchaseDraft()
        draft.supplierName = supplier.name
        draft.supplierOrganizationNumber = supplier.organizationNumber
        draft.invoiceNumber = "TEST-P-1"
        draft.invoiceDate = "2026-06-01"
        draft.dueDate = "2026-06-15"
        draft.lines = [line]
        draft.attachmentPaths = [evidence]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let payment = try LedgerEngine.postFreeEntry(
            date: "2026-06-02",
            memo: "Synthetic supplier disbursement",
            reference: "TEST-BANK",
            postings: [Posting(account: "2400", amountOre: 125_000), Posting(account: "1920", amountOre: -125_000)],
            state: &state
        )
        let ref = PostingReference(journalID: payment.id, postingIndex: 0)
        _ = try LedgerEngine.attributePosting(source: ref, counterpartyID: supplier.id, evidencePaths: [evidence], state: &state)
        func gl(_ account: String) -> Int64 {
            state.journal.flatMap(\.postings).filter { $0.account == account }.reduce(0) { $0 + $1.amountOre }
        }
        XCTAssertEqual(gl("2400"), 0)
        XCTAssertEqual(gl("4000"), 100_000)
        XCTAssertEqual(gl("2710"), 25_000)
        let before = state.journal
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .purchase,
            targetID: purchase.id,
            source: ref,
            amountOre: 125_000,
            effectiveDate: "2026-06-02",
            state: &state
        )
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertEqual(state.journal, before)
        XCTAssertEqual(gl("2400"), 0)
        state = try repo.commit(state)
        XCTAssertEqual(try repo.load(), state)
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: allocation.id,
            effectiveDate: "2026-06-03",
            reason: "Audit",
            state: &state
        )
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 125_000)
        XCTAssertEqual(state.journal, before)
        state = try repo.commit(state)
        XCTAssertEqual(try repo.load(), state)
    }

    // F-04 Remediation: Reversal of source entry after unlink must pass validation and persistence
    func testIndependentSourceReversalAfterUnlinkRemainsPersistable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AuditReverse-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir); _ = try repo.load()
        let file = dir.appendingPathComponent("synthetic.pdf")
        try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: file)
        let evidence = try repo.importAttachment(from: file)
        var (state, invoice, ref) = try makeScenario(repo, evidence: evidence)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let item = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: ref,
            amountOre: 125_000,
            effectiveDate: "2026-06-02",
            state: &state
        )
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: item.id,
            effectiveDate: "2026-06-03",
            reason: "Audit",
            state: &state
        )
        _ = try LedgerEngine.reverseEntry(
            id: ref.journalID,
            on: "2026-06-03",
            reason: "Audit correction",
            state: &state
        )
        XCTAssertNoThrow(try LedgerEngine.validate(state), "Reversal after unlink must still pass persistence validation")
        state = try repo.commit(state)
        XCTAssertEqual(try repo.load(), state)
    }
}
