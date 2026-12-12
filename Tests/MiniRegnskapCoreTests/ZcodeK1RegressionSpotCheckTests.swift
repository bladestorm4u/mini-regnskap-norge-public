import XCTest
@testable import MiniRegnskapCore

/// Z-6 regression spot-checks on the final Z-code state: SAF-T export over a
/// forgiveness + reversal ledger, and a backup/restore roundtrip over a ledger
/// containing forgiveness plus allocation/unlink history.
final class ZcodeK1RegressionSpotCheckTests: XCTestCase {

    private func stateWithForgivenessAndAllocation() throws -> (LedgerState, URL, LocalRepository, SalesDocument) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ZcodeK1Roundtrip-\(UUID())", isDirectory: true)
        let repo = try LocalRepository(directory: directory)
        var state = try repo.load()

        /// Commit the current stage and continue on the freshly loaded bytes, so
        /// forgiveness and its reversal each land in their own transaction (the
        /// engine requires exactly one new journal in a forgiveness commit).
        func save() throws { state = try repo.commit(state); state = try repo.load() }

        // Real attachment file inside the data folder (commit validates paths).
        let proofSource = directory.appendingPathComponent("roundtrip-proof.pdf")
        try Data("%PDF-1.4\nSynthetic roundtrip evidence".utf8).write(to: proofSource)
        let proof = try repo.importAttachment(from: proofSource)

        var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
        company.address = "Testveien 1"; company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        var customer = Customer(); customer.name = "Synthetic Customer A"; customer.organizationNumber = "987654325"
        customer.address = "Kundegata 10"; customer.postalCode = "0160"; customer.city = "Oslo"
        try LedgerEngine.saveCustomer(customer, state: &state)
        try save()

        var line = InvoiceLine(); line.description = "Konsulentbistand"; line.quantity = 1
        line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = "2026-10-15"
        draft.deliveryDate = "2026-10-15"; draft.dueDate = "2026-10-29"; draft.lines = [line]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-10-15", state: &state)
        try save()

        let journal = try LedgerEngine.postFreeEntry(
            date: "2026-10-15", memo: "Synthetic receipt", reference: "RT-1",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [proof], state: &state)
        _ = try LedgerEngine.attributePosting(
            source: PostingReference(journalID: journal.id, postingIndex: 1),
            counterpartyID: customer.id, sourceReference: "RT-1", eventType: "receipt",
            provenance: "userVerified", evidencePaths: [proof], verified: true, state: &state)
        try save()

        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: journal.id, postingIndex: 1),
            amountOre: 25_000, effectiveDate: "2026-10-15", evidencePaths: [proof], state: &state)
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: allocation.id, effectiveDate: "2026-10-31",
            reason: "Feil faktura", evidencePaths: [], state: &state)
        try save()

        let assessment = ForgivenessAssessment(
            invoiceID: invoice.id, companyOrganizationNumber: company.organizationNumber,
            assessedOn: "2026-10-31", basis: .commercial, relationship: .unrelated,
            declarant: "Zcode", reviewer: "Synthetic Reviewer", reason: "Kommersiell ettergivelse",
            evidencePaths: [proof])
        let forgiveness = try ForgivenessEngine.create(
            id: UUID(), idempotencyKey: UUID(), assessment: assessment,
            date: "2026-10-31", amountOre: 10_000, state: &state)
        try save()

        _ = try ForgivenessEngine.reverse(
            id: forgiveness.id, date: "2026-10-31", reason: "Test reversal", state: &state)
        try save()

        try LedgerEngine.validate(state)
        return (state, directory, repo, invoice)
    }

    func testSAFTSpotCheckForgivenessAndReversalExportsCleanly() throws {
        let (state, directory, _, invoice) = try stateWithForgivenessAndAllocation()
        defer { try? FileManager.default.removeItem(at: directory) }
        let xml = SAFTExporter.export(state: state, year: 2026)
        XCTAssertTrue(xml.contains("<AuditFile"))
        XCTAssertTrue(xml.contains("7835"), "Forgiveness account 7835 must appear in the export")
        XCTAssertTrue(xml.contains("1500"), "Accounts receivable 1500 must appear in the export")
        XCTAssertFalse(xml.contains("tapPåKrav"), "No K2 write-off happened in this fixture")
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 100_000, "Reversal restores the debt")
    }

    func testBackupRestoreRoundtripKeepsForgivenessAndAllocationHistory() throws {
        let (state, directory, repo, invoice) = try stateWithForgivenessAndAllocation()
        defer { try? FileManager.default.removeItem(at: directory) }

        let backup = FileManager.default.temporaryDirectory.appendingPathComponent("ZcodeK1Backup-\(UUID())", isDirectory: true)
        try repo.backup(to: backup)
        try LocalRepository.verifyBackup(at: backup)

        let restoredDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ZcodeK1Restored-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: restoredDirectory) }
        try LocalRepository.restoreBackup(at: backup, to: restoredDirectory)
        let restoredRepo = try LocalRepository(directory: restoredDirectory)
        let restored = try restoredRepo.load()
        try LedgerEngine.validate(restored)

        XCTAssertEqual(restored.journal.count, state.journal.count)
        XCTAssertEqual(restored.openItemAllocations.count, 1)
        XCTAssertEqual(restored.openItemAllocationUnlinks.count, 1)
        XCTAssertEqual(restored.debtForgiveness.count, 1)
        XCTAssertEqual(restored.postingAttributions.count, 1)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: restored), 100_000)
    }
}
