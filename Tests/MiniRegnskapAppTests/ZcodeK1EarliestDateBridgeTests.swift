import XCTest
import MiniRegnskapCore
@testable import MiniRegnskapApp

/// Z-1 (CLOSURE-03): the bridge payload `earliestAllocatableDate` must reflect
/// the source's history (journal date, prior link/unlink dates) and the open VAT
/// period, so the UI can suggest a valid re-link date without ever moving or
/// weakening a commit-time guard. These tests assert the payload and that Core
/// keeps rejecting invalid dates exactly as before.
@MainActor
final class ZcodeK1EarliestDateBridgeTests: XCTestCase {

    private func fixture() throws -> (URL, AppStore) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZcodeK1Date-\(UUID())", isDirectory: true)
        // Keep the repository scoped so its data-folder lock is released before
        // AppStore opens the same directory (same pattern as ReactBridgeTests).
        do {
            let repository = try LocalRepository(directory: folder)
            var state = try repository.load()
            var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
            company.address = "Testveien 1"; company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
            try LedgerEngine.saveCompany(company, state: &state)
            state.reminderSettings.startOn = "2026-01-01"
            state.vatSettings.enabled = true; state.vatSettings.registered = true; state.vatSettings.registrationDate = "2026-01-01"
            _ = try repository.commit(state)
        }
        return (folder, AppStore(dataDirectoryOverride: folder))
    }

    private func invoice(date: String, dueDate: String, amountKr: Double = 1000, vatRate: Int = 0) -> [String: Any] {
        ["id": UUID().uuidString, "date": date, "dueDate": dueDate, "language": "no",
         "customer": ["name": "Synthetic Customer", "address": "Kundegata 2", "postalCode": "0160", "city": "Oslo"],
         "lines": [["description": "Konsulentbistand", "quantity": 1, "unitPrice": amountKr, "account": "3000", "vatRate": vatRate]]]
    }

    /// Physical evidence attachment so the bridge allocation path keeps its real
    /// staging flow (the same pattern as ReactBridgeTests.testLinkExistingAndUnlinkViaBridge).
    private func postSource(_ store: AppStore, folder: URL, date: String, amountKr: Double) throws -> (UUID, String) {
        let file = folder.appendingPathComponent("source-\(UUID().uuidString.prefix(6)).pdf")
        try Data("%PDF-1.4\nSynthetic allocation evidence".utf8).write(to: file)
        let attachment = try XCTUnwrap(store.importAttachments(from: [file]).first)
        var entryID = UUID()
        let ok = store.perform { state in
            let entry = try LedgerEngine.postFreeEntry(
                date: date, memo: "Synthetic source", reference: "SRC-\(date)",
                postings: [
                    Posting(account: "1920", amountOre: Int64(amountKr * 100)),
                    Posting(account: "1500", amountOre: -Int64(amountKr * 100))
                ],
                attachmentPaths: [attachment], state: &state)
            entryID = entry.id
        }
        XCTAssertTrue(ok)
        return (entryID, attachment)
    }

    /// Z-1 (a)+(e): the exact 15.10 → 31.10 case Work reproduced natively.
    /// The source was fully consumed at 15.10 and unlinked on 31.10; a re-link of
    /// the same amount dated before the unlink must fail closed ("Krever manuell
    /// avklaring"), and the bridge must suggest the unlink date.
    func testZ1RelinkAfterUnlinkSuggestsUnlinkDateAndOldDateStillFailsClosed() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice(date: "2026-10-15", dueDate: "2026-10-29")) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let (sourceID, attachment) = try postSource(store, folder: folder, date: "2026-10-15", amountKr: 1000)

        _ = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": sourceID.uuidString, "postingIndex": 1,
            "amount": "1000.00", "date": "2026-10-15", "operationID": UUID().uuidString,
            "evidencePaths": [attachment], "reference": "SRC-1"
        ]) as? Bool)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: UUID(uuidString: invoiceID)!, state: store.state), 0)

        let allocationID = try XCTUnwrap(store.state.openItemAllocations.first?.id)
        _ = try XCTUnwrap(try bridge.handle("unlinkAllocation", [
            "allocationID": allocationID.uuidString, "reason": "Feil faktura", "date": "2026-10-31"
        ]) as? Bool)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: UUID(uuidString: invoiceID)!, state: store.state), 100_000)

        let candidates = try XCTUnwrap(try bridge.handle("getAllocationCandidates", ["id": invoiceID]) as? [[String: Any]])
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0]["earliestAllocatableDate"] as? String, "2026-10-31")
        XCTAssertEqual(candidates[0]["available"] as? Double, 1000.0)

        // Z-1 (e): the old journal date must keep failing at commit, atomically.
        let journalCountBefore = store.state.journal.count
        let allocationsBefore = store.state.openItemAllocations.count
        XCTAssertThrowsError(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": sourceID.uuidString, "postingIndex": 1,
            "amount": "1000.00", "date": "2026-10-15", "operationID": UUID().uuidString,
            "evidencePaths": [attachment]
        ])) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("Krever manuell avklaring") == true,
                          "Unexpected error: \(error)")
        }
        XCTAssertEqual(store.state.journal.count, journalCountBefore)
        XCTAssertEqual(store.state.openItemAllocations.count, allocationsBefore)

        // Accepting the suggestion succeeds.
        _ = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": sourceID.uuidString, "postingIndex": 1,
            "amount": "1000.00", "date": "2026-10-31", "operationID": UUID().uuidString,
            "evidencePaths": [attachment]
        ]) as? Bool)
        XCTAssertEqual(store.state.openItemAllocations.count, allocationsBefore + 1)
        XCTAssertEqual(store.state.journal.count, journalCountBefore)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: UUID(uuidString: invoiceID)!, state: store.state), 0)
    }

    /// Z-1 (b): after consecutive link/unlink rounds the suggestion always
    /// tracks the most recent unlink date, never an earlier one.
    func testZ1ConsecutiveLinkUnlinkSuggestionTracksLatestUnlink() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice(date: "2026-10-15", dueDate: "2026-10-29")) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let (sourceID, attachment) = try postSource(store, folder: folder, date: "2026-10-15", amountKr: 1000)

        func link(_ date: String, amount: String) throws -> String {
            _ = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
                "id": invoiceID, "journalID": sourceID.uuidString, "postingIndex": 1,
                "amount": amount, "date": date, "operationID": UUID().uuidString,
                "evidencePaths": [attachment]
            ]) as? Bool)
            return try XCTUnwrap(store.state.openItemAllocations.last?.id.uuidString)
        }
        func unlink(_ id: String, _ date: String) throws {
            _ = try XCTUnwrap(try bridge.handle("unlinkAllocation", [
                "allocationID": id, "reason": "Runde", "date": date
            ]) as? Bool)
        }

        try unlink(try link("2026-10-15", amount: "250.00"), "2026-10-20")
        try unlink(try link("2026-10-20", amount: "250.00"), "2026-10-31")

        let candidates = try XCTUnwrap(try bridge.handle("getAllocationCandidates", ["id": invoiceID]) as? [[String: Any]])
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0]["earliestAllocatableDate"] as? String, "2026-10-31")

        // Same-day unlink (date-only boundary): the suggestion is exactly the
        // unlink date — no +1 day shift and no timezone drift.
        _ = try link("2026-10-31", amount: "100.00")
        try unlink(try XCTUnwrap(store.state.openItemAllocations.last?.id.uuidString), "2026-10-31")
        let candidatesAfter = try XCTUnwrap(try bridge.handle("getAllocationCandidates", ["id": invoiceID]) as? [[String: Any]])
        XCTAssertEqual(candidatesAfter.count, 1)
        XCTAssertEqual(candidatesAfter[0]["earliestAllocatableDate"] as? String, "2026-10-31")
    }

    /// Z-1 (c)+(d): a source journaled inside a now-locked VAT period must be
    /// suggested from the first open day after that period — including the exact
    /// period-end boundary (2026-08-31 → 2026-09-01) — and committing inside the
    /// locked period must keep failing closed.
    /// NOTE: this fixture locks the period BEFORE any allocation exists there —
    /// LedgerEngine.validate re-runs requireOpen over every allocation/unlink, so
    /// a period containing allocation events cannot be approved in the first
    /// place (recorded as a finding in the completion report, not changed here).
    func testZ1LockedPeriodMovesSuggestionToFirstOpenDayIncludingBoundary() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice(date: "2026-08-10", dueDate: "2026-08-24", vatRate: 25)) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let (sourceID, attachment) = try postSource(store, folder: folder, date: "2026-08-12", amountKr: 1000)
        // Boundary source journaled on the very last day of the soon-to-be-locked period.
        let (boundarySourceID, boundaryAttachment) = try postSource(store, folder: folder, date: "2026-08-31", amountKr: 1000)

        // Lock term 4 (2026-07-01 … 2026-08-31) through the real review/approve flow.
        let locked = store.perform { state in
            do {
                _ = try VATEngine.review(period: VATPeriod(year: 2026, term: 4), today: "2026-10-31", state: &state)
                _ = try VATEngine.approve(period: VATPeriod(year: 2026, term: 4), today: "2026-10-31", state: &state)
            } catch {
                XCTFail("Locking term 4 failed: \(error)")
            }
        }
        XCTAssertTrue(locked, "Term 4 must be lockable for this fixture; errorMessage=\(String(describing: store.errorMessage))")

        let candidates = try XCTUnwrap(try bridge.handle("getAllocationCandidates", ["id": invoiceID]) as? [[String: Any]])
        XCTAssertEqual(candidates.count, 2)
        let bySource = Dictionary(uniqueKeysWithValues: try candidates.map { c in
            (try XCTUnwrap(c["journalID"] as? String), c)
        })
        XCTAssertEqual(bySource[sourceID.uuidString]?["earliestAllocatableDate"] as? String, "2026-09-01")
        XCTAssertEqual(bySource[boundarySourceID.uuidString]?["earliestAllocatableDate"] as? String, "2026-09-01")

        // Committing inside the locked period still fails closed.
        let journalCountBefore = store.state.journal.count
        XCTAssertThrowsError(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": sourceID.uuidString, "postingIndex": 1,
            "amount": "100.00", "date": "2026-08-12", "operationID": UUID().uuidString,
            "evidencePaths": [attachment]
        ])) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("låst") == true, "Unexpected error: \(error)")
        }
        XCTAssertEqual(store.state.journal.count, journalCountBefore)

        // The suggested date works.
        _ = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": sourceID.uuidString, "postingIndex": 1,
            "amount": "100.00", "date": "2026-09-01", "operationID": UUID().uuidString,
            "evidencePaths": [attachment]
        ]) as? Bool)
        // Invoice total 1.250 kr (incl. 25 % VAT); 100 allocated.
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: UUID(uuidString: invoiceID)!, state: store.state), 115_000)

        // Boundary source accepts its suggested first-open day too.
        _ = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": boundarySourceID.uuidString, "postingIndex": 1,
            "amount": "100.00", "date": "2026-09-01", "operationID": UUID().uuidString,
            "evidencePaths": [boundaryAttachment]
        ]) as? Bool)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: UUID(uuidString: invoiceID)!, state: store.state), 105_000)
    }
}
