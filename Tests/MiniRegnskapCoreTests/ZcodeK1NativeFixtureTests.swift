import XCTest
import Foundation
@testable import MiniRegnskapCore

// Test-only fixtures for native GUI runs; never part of the application source.
// Writes synthetic TestBed AS ledgers into isolated directories that the GUI app
// opens via MINIREGNSKAP_DATA_DIR. Data is synthetic; no real company is touched.
final class ZcodeK1NativeFixtureTests: XCTestCase {

    // Set MINIREGNSKAP_KEEP_GUI_FIXTURES=1 to keep the generated directory for a GUI run.
    private func fixtureDirectory(_ scenario: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mini-gui-\(scenario)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        if ProcessInfo.processInfo.environment["MINIREGNSKAP_KEEP_GUI_FIXTURES"] == "1" {
            print("Retained \(scenario) fixture for MINIREGNSKAP_DATA_DIR: \(directory.path)")
        } else {
            addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        }
        return directory
    }

    private func testbedCompany() throws -> (URL, LocalRepository) {
        let directory = try fixtureDirectory("z1-date")
        let repo = try LocalRepository(directory: directory)
        _ = try repo.load()
        return (directory, repo)
    }

    private func proofPNG(in directory: URL, repo: LocalRepository) throws -> String {
        // 1x1 transparent PNG, synthetic placeholder evidence.
        let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!
        let url = directory.appendingPathComponent("zcode-proof.png")
        try bytes.write(to: url)
        return try repo.importAttachment(from: url)
    }

    private func baseCompany(state: inout LedgerState) throws -> Customer {
        var company = Company(); company.name = "TestBed AS"; company.businessForm = .asCompany
        company.organizationNumber = "123456785"; company.address = "Testveien 1"
        company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        var customer = Customer(); customer.name = "Synthetic Customer A"; customer.organizationNumber = "987654325"
        customer.address = "Kundegata 10"; customer.postalCode = "0160"; customer.city = "Oslo"
        try LedgerEngine.saveCustomer(customer, state: &state)
        return customer
    }

    private func invoice(state: inout LedgerState, customer: Customer, price: Int64, date: String) throws -> SalesDocument {
        var line = InvoiceLine(); line.description = "Konsulentbistand Z1"; line.quantity = 1
        line.unitPriceOre = price; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = date
        draft.deliveryDate = date; draft.dueDate = DateOnly.addDays(14, to: date); draft.lines = [line]
        try LedgerEngine.saveDraft(draft, state: &state)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: date, state: &state)
    }

    /// Z-1 GUI: TestBed AS with an open 1.000 kr invoice (issued 2026-10-15), a
    /// 1.000 kr receipt source journaled 2026-10-15, a 250 kr allocation made on
    /// 2026-10-15 and then unlinked on 2026-10-31 — the exact Work repro case.
    func testCreateZ1DateSuggestionFixture() throws {
        let (directory, repo) = try testbedCompany()
        var state = try repo.load()
        let customer = try baseCompany(state: &state)
        let invoice = try invoice(state: &state, customer: customer, price: 100_000, date: "2026-10-15")
        let proof = try proofPNG(in: directory, repo: repo)
        let journal = try LedgerEngine.postFreeEntry(
            date: "2026-10-15", memo: "Synthetic bank receipt", reference: "Z1-SRC-1",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [proof], state: &state)
        _ = try LedgerEngine.attributePosting(
            source: PostingReference(journalID: journal.id, postingIndex: 1),
            counterpartyID: customer.id, sourceReference: "Z1-SRC-1", eventType: "receipt",
            provenance: "userVerified", evidencePaths: [proof], verified: true, state: &state)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: journal.id, postingIndex: 1),
            amountOre: 25_000, effectiveDate: "2026-10-15", evidencePaths: [proof], state: &state)
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: allocation.id, effectiveDate: "2026-10-31",
            reason: "Kunden betalte en annen faktura", evidencePaths: [], state: &state)
        try repo.commit(state)
        let loaded = try repo.load()
        XCTAssertEqual(loaded.company.name, "TestBed AS")
        XCTAssertEqual(loaded.openItemAllocations.count, 1)
        XCTAssertEqual(loaded.openItemAllocationUnlinks.count, 1)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: loaded), 100_000)
        XCTAssertEqual(loaded.journal.count, 2, "Invoice + receipt source, no allocation journals")
    }

    /// Z-2 GUI: Kjøp-side LINK_EXISTING evidence set. Four purchases with
    /// pre-attributed disbursement sources covering: full link, source > debt
    /// (partial), source < debt (partial), two sources for one purchase, and a
    /// bank-matched source (statement line already matched to the journal).
    func testCreateZ2KjopFixture() throws {
        let directory = try fixtureDirectory("z2-kjop")
        let repo = try LocalRepository(directory: directory)
        var state = try repo.load()
        var company = Company(); company.name = "TestBed AS"; company.businessForm = .asCompany
        company.organizationNumber = "123456785"; company.address = "Testveien 1"
        company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        var supplier = Supplier(); supplier.name = "Synthetic Supplier S"; supplier.organizationNumber = "876543214"
        supplier.address = "Leverandørveien 5"; supplier.postalCode = "5000"; supplier.city = "Bergen"
        try LedgerEngine.saveSupplier(supplier, state: &state)
        let savedSupplier = state.suppliers[0]
        let proof = try proofPNG(in: directory, repo: repo)

        func purchase(price: Int64, date: String, number: String) throws -> PurchaseRecord {
            var line = PurchaseLine(); line.description = "Varekjøp \(number)"
            line.expenseAccount = "4000"; line.grossOre = price; line.taxCode = .none
            var draft = PurchaseDraft(); draft.supplierName = supplier.name
            draft.supplierOrganizationNumber = supplier.organizationNumber
            draft.invoiceNumber = number; draft.invoiceDate = date
            draft.dueDate = DateOnly.addDays(14, to: date); draft.lines = [line]
            draft.attachmentPaths = [proof]
            try PurchaseEngine.saveDraft(draft, in: &state)
            return try PurchaseEngine.post(draft, in: &state)
        }
        func source(amount: Int64, date: String) throws -> JournalEntry {
            let journal = try LedgerEngine.postFreeEntry(
                date: date, memo: "Synthetic disbursement", reference: "Z2-SRC-\(date)",
                postings: [Posting(account: "2400", amountOre: amount), Posting(account: "1920", amountOre: -amount)],
                attachmentPaths: [proof], state: &state)
            _ = try LedgerEngine.attributePosting(
                source: PostingReference(journalID: journal.id, postingIndex: 0),
                counterpartyID: savedSupplier.id, sourceReference: "Z2-SRC-\(date)", eventType: "disbursement",
                provenance: "userVerified", evidencePaths: [proof], verified: true, state: &state)
            return journal
        }

        _ = try purchase(price: 100_000, date: "2026-10-10", number: "K-1001")
        _ = try purchase(price: 80_000, date: "2026-10-11", number: "K-1002")
        _ = try purchase(price: 60_000, date: "2026-10-12", number: "K-1003")
        _ = try purchase(price: 90_000, date: "2026-10-13", number: "K-1004")

        _ = try source(amount: 150_000, date: "2026-10-15") // S1 source > debt (P1 1.000)
        _ = try source(amount: 50_000, date: "2026-10-16")  // S2 source < debt (P2 800)
        _ = try source(amount: 40_000, date: "2026-10-17")  // S3 multiple (P3)
        _ = try source(amount: 20_000, date: "2026-10-18")  // S4 multiple (P3)
        let bankSource = try source(amount: 90_000, date: "2026-10-19") // S5 bank-matched (P4)

        let bank = try XCTUnwrap(state.company.effectiveBankAccounts.first)
        let line = BankStatementLine(date: "2026-10-19", description: "Betaling K-1004", amountOre: -90_000, reference: "K-1004")
        let statement = BankStatement(account: "1920", bankAccountID: bank.id, fileName: "synthetic-kjop.csv",
                                      lines: [line], periodStart: "2026-10-01", periodEnd: "2026-10-31",
                                      openingBalanceOre: 0, closingBalanceOre: -90_000)
        try state.addBankStatement(statement)
        try state.matchBankLine(statementID: statement.id, lineID: line.id, journalID: bankSource.id)

        try repo.commit(state)
        let loaded = try repo.load()
        XCTAssertEqual(loaded.purchases.count, 4)
        XCTAssertEqual(loaded.openItemAllocations.count, 0)
        XCTAssertEqual(loaded.bankStatements.first?.activeMatches.count, 1)
        XCTAssertEqual(loaded.journal.count, 9, "4 purchases + 5 sources")
    }

    /// Z-3 GUI: one source split across two invoices; unlink one leg later.
    func testCreateZ3SplitFixture() throws {
        let directory = try fixtureDirectory("z3-split")
        let repo = try LocalRepository(directory: directory)
        var state = try repo.load()
        let customer = try baseCompany(state: &state)
        _ = try invoice(state: &state, customer: customer, price: 50_000, date: "2026-10-15")
        _ = try invoice(state: &state, customer: customer, price: 50_000, date: "2026-10-18")
        let proof = try proofPNG(in: directory, repo: repo)
        let journal = try LedgerEngine.postFreeEntry(
            date: "2026-10-20", memo: "Synthetic bank receipt", reference: "Z3-SRC-1",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [proof], state: &state)
        _ = try LedgerEngine.attributePosting(
            source: PostingReference(journalID: journal.id, postingIndex: 1),
            counterpartyID: customer.id, sourceReference: "Z3-SRC-1", eventType: "receipt",
            provenance: "userVerified", evidencePaths: [proof], verified: true, state: &state)
        try repo.commit(state)
        let loaded = try repo.load()
        XCTAssertEqual(loaded.documents.filter { $0.kind == .invoice }.count, 2)
        XCTAssertEqual(loaded.journal.count, 3)
    }

    /// Z-4 GUI: forgiveness matrix (commercial basis) + over-waiver attack.
    func testCreateZ4ForgivenessFixture() throws {
        let directory = try fixtureDirectory("z4-forgiveness")
        let repo = try LocalRepository(directory: directory)
        var state = try repo.load()
        let customer = try baseCompany(state: &state)
        _ = try invoice(state: &state, customer: customer, price: 100_000, date: "2026-10-15")
        _ = try invoice(state: &state, customer: customer, price: 100_000, date: "2026-10-16")
        _ = try invoice(state: &state, customer: customer, price: 100_000, date: "2026-10-17")
        _ = try invoice(state: &state, customer: customer, price: 100_000, date: "2026-10-18")
        try repo.commit(state)
        let loaded = try repo.load()
        XCTAssertEqual(loaded.documents.filter { $0.kind == .invoice }.count, 4)
        XCTAssertEqual(loaded.journal.count, 4)
    }
}
