import XCTest
@testable import MiniRegnskapCore

final class OpenItemAllocationFoundationTests: XCTestCase {
    func testLegacyStateWithoutAllocationFieldsKeepsBalancesAndJournal() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, date: "2026-06-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-06-16", amountOre: 1_000, account: "1920", state: &state)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        object.removeValue(forKey: "openItemAllocations")
        object.removeValue(forKey: "openItemAllocationUnlinks")
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(restored.openItemAllocations.isEmpty)
        XCTAssertTrue(restored.openItemAllocationUnlinks.isEmpty)
        XCTAssertEqual(restored.journal, state.journal)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: restored), 9_000)
        try LedgerEngine.validate(restored)
        XCTAssertEqual(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(restored)), restored)
    }

    func testUnfinishedAllocationFailsValidationAndDoesNotChangeExistingJournal() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, date: "2026-06-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)
        let originalJournal = state.journal
        let entry = try XCTUnwrap(state.journal.first)
        state.openItemAllocations.append(OpenItemAllocation(idempotencyKey: UUID(), companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice, openItemID: invoice.id, source: PostingReference(journalID: entry.id, postingIndex: 0),
            amountOre: 1, effectiveDate: "2026-06-15", counterpartyID: state.customers[0].id, evidencePaths: ["Bilag/test.pdf"]))
        XCTAssertThrowsError(try LedgerEngine.validate(state))
        XCTAssertEqual(state.journal, originalJournal)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre)
    }
    func testRejectedAllocationCommitDoesNotModifyRepositoryBytes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("K1-TestBed-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repository = try LocalRepository(directory: dir)
        var state = try repository.load()
        let ledger = dir.appendingPathComponent("ledger.json")
        let before = try Data(contentsOf: ledger)
        state.openItemAllocations.append(OpenItemAllocation(idempotencyKey: UUID(), companyOrganizationNumber: "123456785",
            openItemKind: .invoice, openItemID: UUID(), source: PostingReference(journalID: UUID(), postingIndex: 0),
            amountOre: 1, effectiveDate: "2026-06-15", counterpartyID: UUID(), evidencePaths: ["Bilag/test.pdf"]))
        XCTAssertThrowsError(try repository.commit(state))
        XCTAssertEqual(try Data(contentsOf: ledger), before)
        XCTAssertTrue(try repository.load().openItemAllocations.isEmpty)
    }

    func testLegacyRepositoryBackupAndRestoreRetainsBalancesWithoutAllocations() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("K1-Legacy-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("source")
        var repository: LocalRepository? = try LocalRepository(directory: dir)
        var state = try repository!.load()
        var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
        state.company = company
        state = try repository!.commit(state)
        let ledger = dir.appendingPathComponent("ledger.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: ledger)) as? [String: Any])
        json.removeValue(forKey: "openItemAllocations"); json.removeValue(forKey: "openItemAllocationUnlinks")
        try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: ledger)
        repository = nil
        let reopened = try LocalRepository(directory: dir)
        let legacy = try reopened.load()
        XCTAssertTrue(legacy.openItemAllocations.isEmpty)
        let backup = root.appendingPathComponent("backup")
        try reopened.backup(to: backup)
        try LocalRepository.verifyBackup(at: backup)
        let destination = root.appendingPathComponent("restored")
        try LocalRepository.restoreBackup(at: backup, to: destination)
        let restored = try LocalRepository(directory: destination).load()
        XCTAssertEqual(restored, legacy)
    }

}
