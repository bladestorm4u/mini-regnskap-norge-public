import Foundation
import XCTest
@testable import MiniRegnskapCore

final class RepositoryTests: XCTestCase {
    private var temporary: URL!
    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskapRepositoryTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: temporary) }
    private var dataDirectory: URL { temporary.appendingPathComponent("Data") }
    private var samplePDF: Data { Data("%PDF-1.4\n% local test attachment\n%%EOF\n".utf8) }

    func testRoundTripAndRevisionConflict() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        var original = try repository.load()
        XCTAssertEqual(original.revision, 0)
        original.company.name = "Eksempel ENK"
        let saved = try repository.commit(original)
        XCTAssertEqual(saved.revision, 1)
        XCTAssertEqual(try repository.load(), saved)
        XCTAssertThrowsError(try repository.commit(original))
        XCTAssertEqual(try repository.load(), saved)
    }

    /// Round 6 (R4-A.1 staging/recovery POLICY, completing the matrix
    /// Work left BLOCKED): a file staged by an operation that is then
    /// interrupted (crash/kill between staging and commit) becomes an
    /// inert, unreferenced orphan. The repository NEVER deletes it
    /// automatically — neither on commit nor on restart/load — because
    /// its reference status cannot be re-established with certainty
    /// after an interruption, and it may be evidence. Cleanup happens
    /// only through the explicit rollback path
    /// (removeUnreferencedAttachments), which deletes only files the
    /// persisted state provably does not reference, and never a
    /// referenced file.
    func testR6InterruptedStagingLeavesInertOrphanUntilExplicitCleanup() throws {
        let source = temporary.appendingPathComponent("staged.pdf")
        try samplePDF.write(to: source)
        var stagedPath = ""
        do {
            let repository = try LocalRepository(directory: dataDirectory)
            let state = try repository.load()
            stagedPath = try repository.importAttachment(from: source)
            // The operation is interrupted here: no commit ever
            // references the staged file.
            _ = try repository.commit(state)
        }
        // Simulated restart: the ledger loads cleanly, does not
        // reference the file, and the file is still on disk.
        let repository = try LocalRepository(directory: dataDirectory)
        let reloaded = try repository.load()
        XCTAssertFalse(reloaded.journal.flatMap(\.attachmentPaths).contains(stagedPath))
        let stagedURL = dataDirectory.appendingPathComponent(stagedPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedURL.path),
                      "An interrupted staging must leave the file inert, never auto-deleted")
        // A referenced file is untouchable by the cleanup path: build
        // a state that references a second staged file and offer both.
        let referencedPath = try repository.importAttachment(from: source)
        var referencing = reloaded
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-10", memo: "Synthetic referenced",
            postings: [Posting(account: "1920", amountOre: 1_000), Posting(account: "2050", amountOre: -1_000)],
            attachmentPaths: [referencedPath], state: &referencing)
        repository.removeUnreferencedAttachments([stagedPath, referencedPath], referencedIn: referencing)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path),
                       "Explicit cleanup removes the provably unreferenced orphan")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dataDirectory.appendingPathComponent(referencedPath).path),
                      "Explicit cleanup never removes a referenced file")
    }

    func testSecondWriterIsRejectedAndReleasedOnClose() throws {
        var first: LocalRepository? = try LocalRepository(directory: dataDirectory)
        _ = try first!.load()
        XCTAssertThrowsError(try LocalRepository(directory: dataDirectory))
        first = nil
        let next = try LocalRepository(directory: dataDirectory)
        XCTAssertEqual(try next.load().revision, 0)
    }

    func testCorruptLedgerNeverResets() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let corrupt = Data("{broken JSON".utf8)
        let ledger = dataDirectory.appendingPathComponent("ledger.json")
        try corrupt.write(to: ledger)
        XCTAssertThrowsError(try repository.load())
        XCTAssertEqual(try Data(contentsOf: ledger), corrupt)
    }

    func testDeletedLedgerNeverCreatesBlankLedger() throws {
        var repository: LocalRepository? = try LocalRepository(directory: dataDirectory)
        _ = try repository!.load()
        let ledger = dataDirectory.appendingPathComponent("ledger.json")
        try FileManager.default.removeItem(at: ledger)
        repository = nil
        let reopened = try LocalRepository(directory: dataDirectory)
        XCTAssertThrowsError(try reopened.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: ledger.path))
    }

    func testRemovingAllFilesDuringSessionNeverCreatesBlankLedger() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        try FileManager.default.removeItem(at: dataDirectory.appendingPathComponent("ledger.json"))
        try FileManager.default.removeItem(at: dataDirectory.appendingPathComponent("repository.json"))
        XCTAssertThrowsError(try repository.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: dataDirectory.appendingPathComponent("ledger.json").path))
    }

    func testExternalChangeWithSameRevisionConflicts() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        let original = try repository.load()
        var editedOutside = original
        editedOutside.company.name = "Changed outside"
        try JSONEncoder().encode(editedOutside).write(to: dataDirectory.appendingPathComponent("ledger.json"))
        XCTAssertThrowsError(try repository.commit(original))
    }

    func testAttachmentsAreCopiedAndTraversalAndSymlinksRejected() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let source = temporary.appendingPathComponent("receipt.pdf")
        try samplePDF.write(to: source)
        let path = try repository.importAttachment(from: source)
        XCTAssertTrue(path.hasPrefix("Bilag/"))
        let imported = try repository.attachmentURL(for: path)
        XCTAssertEqual(try Data(contentsOf: imported), samplePDF)
        var ledger = try repository.load()
        ledger.attachmentOriginalNames[path] = source.lastPathComponent
        _ = try repository.commit(ledger)
        XCTAssertEqual(try repository.load().attachmentOriginalNames[path], "receipt.pdf")
        try FileManager.default.removeItem(at: source)
        XCTAssertEqual(try Data(contentsOf: imported), samplePDF)
        XCTAssertThrowsError(try repository.attachmentURL(for: "Bilag/../../ledger.json"))
        XCTAssertThrowsError(try repository.attachmentURL(for: "/etc/passwd"))
        try FileManager.default.createSymbolicLink(at: source, withDestinationURL: imported)
        XCTAssertThrowsError(try repository.importAttachment(from: source))
        try FileManager.default.removeItem(at: imported)
        try FileManager.default.createSymbolicLink(at: imported, withDestinationURL: source)
        XCTAssertThrowsError(try repository.attachmentURL(for: path))
    }

    func testDisguisedExecutableIsNotAcceptedAsPDF() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let file = temporary.appendingPathComponent("fake.pdf")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: file)
        XCTAssertThrowsError(try repository.importAttachment(from: file))
    }

    func testReferencedMissingAttachmentStopsLoadAndAppendOnlyEntries() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        var state = try repository.load()
        let file = temporary.appendingPathComponent("receipt.pdf")
        try samplePDF.write(to: file)
        let path = try repository.importAttachment(from: file)
        state.journal = [JournalEntry(number: 1, date: "2027-01-10", memo: "Kjøp", postings: [
            Posting(account: "4000", amountOre: 12_500), Posting(account: "1920", amountOre: -12_500)
        ], attachmentPaths: [path])]
        state.nextVoucherNumber = 2
        state = try repository.commit(state)
        var removed = state
        removed.journal = []
        XCTAssertThrowsError(try repository.commit(removed))
        try FileManager.default.removeItem(at: repository.attachmentURL(for: path))
        XCTAssertThrowsError(try repository.load())
    }

    func testBackupContainsAttachmentsAndPDFAndRejectsTampering() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let source = temporary.appendingPathComponent("receipt.pdf")
        try samplePDF.write(to: source)
        let imported = try repository.importAttachment(from: source)
        let pdf = try repository.archiveDocumentPDF(samplePDF, number: 1)
        XCTAssertEqual(try repository.archiveDocumentPDF(Data("%PDF-1.4\nnew bytes".utf8), number: 1), pdf)
        XCTAssertEqual(try Data(contentsOf: pdf), samplePDF)
        let backup = temporary.appendingPathComponent("Backup")
        try repository.backup(to: backup)
        try LocalRepository.verifyBackup(at: backup)
        XCTAssertEqual(try Data(contentsOf: backup.appendingPathComponent(imported)), samplePDF)
        XCTAssertEqual(try Data(contentsOf: backup.appendingPathComponent("Fakturaer/1.pdf")), samplePDF)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.appendingPathComponent("VEILEDNING.md").path))
        let reportFiles = try FileManager.default.contentsOfDirectory(atPath: backup.appendingPathComponent("Rapporter").path)
        XCTAssertEqual(reportFiles.count, 3)
        XCTAssertTrue(reportFiles.contains { $0.hasPrefix("Bilagsjournal-") && $0.hasSuffix(".csv") })
        XCTAssertThrowsError(try repository.backup(to: backup))
        try Data("tampered".utf8).write(to: backup.appendingPathComponent(imported))
        XCTAssertThrowsError(try LocalRepository.verifyBackup(at: backup))
    }

    func testFolderSyncRestoresNewMacAndRejectsStaleMacWrites() throws {
        let shared = temporary.appendingPathComponent("Shared Folder", isDirectory: true)
        let sourceDirectory = temporary.appendingPathComponent("MacA", isDirectory: true)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let source = try LocalRepository(directory: sourceDirectory)
        var sourceState = try source.load()
        sourceState.company.name = "Test ENK"
        sourceState = try source.commit(sourceState)
        let first = try RepositoryFolderSync.synchronizeForTesting(repository: source, in: shared)
        XCTAssertEqual(first.metadata.revision, sourceState.revision)
        XCTAssertEqual(first.metadata.repositoryID, try source.repositoryIdentifier())

        let secondDirectory = temporary.appendingPathComponent("MacB", isDirectory: true)
        let emptySecondRepository = try LocalRepository(directory: secondDirectory)
        _ = try emptySecondRepository.load()
        emptySecondRepository.releaseLock()
        XCTAssertTrue(LocalRepository.localDataIsPristine(at: secondDirectory))
        let restored = try RepositoryFolderSync.restoreNewestIfNeededForTesting(in: shared, localDirectory: secondDirectory)
        XCTAssertEqual(restored?.metadata.revision, first.metadata.revision)

        let second = try LocalRepository(directory: secondDirectory)
        var secondState = try second.load()
        XCTAssertEqual(secondState.company.name, "Test ENK")
        secondState.company.address = "Storgata 1"
        _ = try second.commit(secondState)
        _ = try RepositoryFolderSync.synchronizeForTesting(repository: second, in: shared)
        XCTAssertThrowsError(try RepositoryFolderSync.ensureCurrentBeforeCommitForTesting(repository: source, in: shared))
    }

    func testFolderSyncFlagsDifferentDataAtSameRevision() throws {
        let shared = temporary.appendingPathComponent("Shared Folder", isDirectory: true)
        let firstDirectory = temporary.appendingPathComponent("MacA", isDirectory: true)
        let secondDirectory = temporary.appendingPathComponent("MacB", isDirectory: true)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let first = try LocalRepository(directory: firstDirectory)
        var firstState = try first.load()
        firstState.company.name = "Test ENK"
        firstState = try first.commit(firstState)
        let base = temporary.appendingPathComponent("Base Snapshot", isDirectory: true)
        try first.backup(to: base)

        try LocalRepository.restoreBackup(at: base, to: secondDirectory)
        let second = try LocalRepository(directory: secondDirectory)
        var secondState = try second.load()
        firstState.company.address = "Adresse A"
        _ = try first.commit(firstState)
        secondState.company.address = "Adresse B"
        _ = try second.commit(secondState)
        _ = try RepositoryFolderSync.synchronizeForTesting(repository: first, in: shared)
        XCTAssertThrowsError(try RepositoryFolderSync.synchronizeForTesting(repository: second, in: shared))
    }

    func testSharedSyncFolderListsAndRestoresSelectedCompanyProfile() throws {
        let shared = temporary.appendingPathComponent("Shared Multi Company", isDirectory: true)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let first = try LocalRepository(directory: temporary.appendingPathComponent("Company One", isDirectory: true))
        var firstState = try first.load()
        firstState.company.name = "Foodtruck AS"
        _ = try first.commit(firstState)
        _ = try RepositoryFolderSync.synchronizeForTesting(repository: first, in: shared)

        let second = try LocalRepository(directory: temporary.appendingPathComponent("Company Two", isDirectory: true))
        var secondState = try second.load()
        secondState.company.name = "Taxi ENK"
        _ = try second.commit(secondState)
        _ = try RepositoryFolderSync.synchronizeForTesting(repository: second, in: shared)

        let available = try RepositoryFolderSync.latestSnapshotsForTesting(in: shared)
        XCTAssertEqual(available.count, 2)
        XCTAssertEqual(Set(available.map(\.metadata.companyName)), Set(["Foodtruck AS", "Taxi ENK"]))
        let selected = try XCTUnwrap(available.first { $0.metadata.companyName == "Taxi ENK" })
        let restoredDirectory = temporary.appendingPathComponent("Connected Taxi Profile", isDirectory: true)
        let restored = try RepositoryFolderSync.restoreNewestIfNeededForTesting(in: shared, localDirectory: restoredDirectory,
                                                                                repositoryID: selected.metadata.repositoryID)
        XCTAssertEqual(restored?.metadata.repositoryID, selected.metadata.repositoryID)
        let connected = try LocalRepository(directory: restoredDirectory)
        XCTAssertEqual(try connected.load().company.name, "Taxi ENK")
    }

    func testCSVQuotesTextAndNeutralizesFormulasAndKeepsHistoricalCutoff() {
        var state = LedgerState()
        state.journal = [JournalEntry(number: 1, date: "2027-01-10", memo: " =HYPERLINK(\"https://example.com\");\nline", postings: [
            Posting(account: "4000", amountOre: 100), Posting(account: "1920", amountOre: -100)
        ])]
        let csv = CSVExporter.journal(state: state, year: 2027)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
        XCTAssertTrue(csv.contains("\"' =HYPERLINK(\"\"https://example.com\"\");\nline\""))
        XCTAssertTrue(csv.contains("\"-1,00\""))
        XCTAssertFalse(CSVExporter.journal(state: state, year: 2028).contains("HYPERLINK"))
    }

    func testCustomerCSVUsesYearEndRatherThanCurrentBalance() throws {
        var state = try preparedLedger()
        state.customers[0].phone = "+47 900 00 000"
        let draft = try draftInvoice(state: &state, quantity: 2)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-12-31", amountOre: 5_000, account: "1920", state: &state)
        _ = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2028-01-02", reason: "Retur året etter", state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2028-01-03", amountOre: 5_000, account: "1920", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        let yearEnd = CSVExporter.customers(state: state, year: 2027)
        XCTAssertTrue(yearEnd.contains("+47 900 00 000"))
        XCTAssertTrue(yearEnd.contains("\"200,00\";\"0,00\";\"50,00\";\"150,00\""))
        let nextYear = CSVExporter.customers(state: state, year: 2028)
        XCTAssertTrue(nextYear.contains("\"200,00\";\"100,00\";\"100,00\";\"0,00\""))
    }

    func testVATApprovalIsLockedAndReopenPreservesSettlementReversal() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, code: .output25)
        _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        state = try repository.commit(state)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        state = try repository.commit(state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        state = try repository.commit(state)
        let approved = state.vatSettlements[0]
        XCTAssertNotNil(approved.journalID)
        var changedJournalLink = state
        changedJournalLink.vatSettlements[0].journalID = nil
        XCTAssertThrowsError(try repository.commit(changedJournalLink))
        var removedHistory = state
        removedHistory.vatSettlements[0].history = []
        XCTAssertThrowsError(try repository.commit(removedHistory))
        var disabled = state
        disabled.vatSettings.enabled = false
        XCTAssertThrowsError(try repository.commit(disabled))
        var lockedPeriodPosting = state
        lockedPeriodPosting.journal.append(JournalEntry(number: state.nextVoucherNumber, date: "2027-01-31", memo: "Endring i låst periode", postings: [
            Posting(account: "4000", amountOre: 100), Posting(account: "1920", amountOre: -100)
        ]))
        lockedPeriodPosting.nextVoucherNumber += 1
        XCTAssertThrowsError(try repository.commit(lockedPeriodPosting))
        var missingReversal = state
        try VATEngine.reopenApproved(period: period, reason: "Ufullstendig endring", on: "2027-03-02", state: &missingReversal)
        missingReversal.journal.removeLast()
        missingReversal.nextVoucherNumber -= 1
        XCTAssertThrowsError(try repository.commit(missingReversal))
        try VATEngine.reopenApproved(period: period, reason: "Kontroll av bilag", on: "2027-03-02", state: &state)
        state = try repository.commit(state)
        XCTAssertEqual(state.vatSettlements[0].status, .draft)
        XCTAssertNil(state.vatSettlements[0].journalID)
        XCTAssertEqual(state.journal.last?.reversesID, approved.journalID)
        XCTAssertEqual(state.vatSettlements[0].history.last?.action, "reopened")
    }

    func testSubmittedVATReceiptIsRequiredOnDiskAndStateCannotBeReopened() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        var state = try preparedLedger(vat: true)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        state = try repository.commit(state)
        let source = temporary.appendingPathComponent("receipt.pdf")
        try samplePDF.write(to: source)
        let receipt = try repository.importAttachment(from: source)
        try VATEngine.markSubmitted(period: period, on: "2027-03-02", externalReference: "RF-2027-123", receiptPath: receipt, state: &state)
        state = try repository.commit(state)
        var tampered = state
        tampered.vatSettlements[0].status = .draft
        XCTAssertThrowsError(try repository.commit(tampered))
        try FileManager.default.removeItem(at: repository.attachmentURL(for: receipt))
        XCTAssertThrowsError(try repository.load())
    }

    func testOrphanVATSettlementPostingCannotBeCommitted() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        var state = try repository.load()
        state.journal.append(JournalEntry(number: 1, date: "2027-02-28", memo: "Forfalsket MVA-oppgjør", postings: [
            Posting(account: "2700", amountOre: 100), Posting(account: "2740", amountOre: -100)
        ], source: .vatSettlement, sourceID: UUID()))
        state.nextVoucherNumber = 2
        XCTAssertThrowsError(try repository.commit(state))
        XCTAssertTrue(try repository.load().journal.isEmpty)
    }
    func testSubmittedVATPaymentAndCompletionPersistWithoutChangingFiledReport() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let period = VATPeriod(year: 2026, term: 4)
        var sale = ManualInput(); sale.kind = .income; sale.account = "3200"; sale.date = "2026-07-15"
        sale.memo = "Test"; sale.amountOre = 12500; sale.taxCode = .output25
        _ = try LedgerEngine.postManual(sale, state: &state)
        _ = try VATEngine.review(period: period, today: "2026-09-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2026-09-01", state: &state)
        state = try repository.commit(state)
        let receiptSource = temporary.appendingPathComponent("receipt.pdf")
        try samplePDF.write(to: receiptSource)
        let receipt = try repository.importAttachment(from: receiptSource)
        try VATEngine.markSubmitted(period: period, on: "2026-09-02", externalReference: "RF-123", receiptPath: receipt, state: &state)
        state = try repository.commit(state)
        let frozen = state.vatSettlements[0].frozenReport
        _ = try VATEngine.registerMovement(period: period, kind: .payment, on: "2026-09-03", amountOre: 2500,
                                           paymentAccount: "1920", reference: "KID-123", attachmentPaths: [receipt], state: &state)
        state = try repository.commit(state)
        try VATEngine.markComplete(period: period, on: "2026-09-03", state: &state)
        state = try repository.commit(state)
        XCTAssertEqual(try repository.load().vatSettlements[0], state.vatSettlements[0])
        XCTAssertEqual(state.vatSettlements[0].frozenReport, frozen)
        var tampered = state
        tampered.vatSettlements[0].movements[0] = VATMovement(kind: .payment, date: "2026-09-03", amountOre: 2500,
                                                               paymentAccount: "1920", reference: "changed", journalID: UUID(), attachmentPaths: [])
        XCTAssertThrowsError(try repository.commit(tampered))
    }
}

/// Round 8B (D8B-1/D8B-2): the assessment history and the security
/// events are append-only AT THE REPOSITORY COMMIT BOUNDARY.
/// Work's Round 8A probe R8A-A deleted the whole history in a
/// candidate state, committed it, and then replayed a superseded
/// eligible assessment into a persisted write-off — commit protected
/// every other append-only collection but not this one. Deletion,
/// in-place rewrite and reordering are all rejected here; a
/// legitimate, well-formed append still commits (Work's regression
/// append case), and a forged append (foreign company) does not.
final class RepositoryRound8BTests: XCTestCase {
    private var temporary: URL!
    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskapRepositoryR8BTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: temporary) }
    private var dataDirectory: URL { temporary.appendingPathComponent("Data") }

    /// A committed state whose history holds the two consumption
    /// records of one identified write-off and whose security events
    /// hold the position the booking was made against. (Round 9
    /// Architecture §4 fixture note: the position is recorded
    /// explicitly before the booking — the Round 8B version let the
    /// booking establish it, a path Work's Round 9 audit removed.
    /// The committed shape is unchanged: two history records, one
    /// security event.)
    private func committedBase(repository: LocalRepository) throws -> (saved: LedgerState, invoice: SalesDocument, vat: VATAdjustmentAssessment) {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let accounting = BadDebtEngine.evaluateAccountingLoss(
            evidence: ["Inkassorapport uten dekning"], asOf: "2027-08-01", invoice: invoice)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: 50_000,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-01")
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: 50_000, effectiveOn: "2027-01-20", recordedOn: "2027-01-20",
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Sikkerhet bekreftet",
            state: &state)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000, on: "2027-08-01",
            accounting: accounting, incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        XCTAssertEqual(state.assessmentHistory.count, 2)
        XCTAssertEqual(state.securityEvents.count, 1)
        let saved = try repository.commit(state)
        return (saved, invoice, vat)
    }

    func testR8BHistoryAndSecurityDeletionRewriteReorderRejectedAppendAccepted() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let (saved, invoice, vat) = try committedBase(repository: repository)

        var deleted = saved
        deleted.assessmentHistory = []
        XCTAssertThrowsError(try repository.commit(deleted))
        XCTAssertEqual(try repository.load(), saved)

        var securityDeleted = saved
        securityDeleted.securityEvents = []
        XCTAssertThrowsError(try repository.commit(securityDeleted))
        XCTAssertEqual(try repository.load(), saved)

        var rewritten = saved
        let first = saved.assessmentHistory[0]
        rewritten.assessmentHistory[0] = AssessmentHistoryEntry(
            id: first.id, recordedOn: first.recordedOn, companyOrganizationNumber: first.companyOrganizationNumber,
            invoiceID: first.invoiceID, caseID: first.caseID, kind: first.kind, assessmentID: first.assessmentID,
            revision: first.revision, decision: first.decision == .eligible ? .notEligible : .eligible,
            assessedOn: first.assessedOn, securedAmountOre: first.securedAmountOre,
            eligibleAmountOre: first.eligibleAmountOre)
        XCTAssertThrowsError(try repository.commit(rewritten))
        XCTAssertEqual(try repository.load(), saved)

        var reordered = saved
        reordered.assessmentHistory.swapAt(0, 1)
        XCTAssertThrowsError(try repository.commit(reordered))
        XCTAssertEqual(try repository.load(), saved)

        var forged = saved
        forged.assessmentHistory.append(AssessmentHistoryEntry(
            recordedOn: "2027-08-20", companyOrganizationNumber: "999999999",
            invoiceID: invoice.id, kind: .vat, assessmentID: try XCTUnwrap(vat.id), revision: 2,
            decision: .notEligible, assessedOn: "2027-08-20", securedAmountOre: 125_000, eligibleAmountOre: 0))
        XCTAssertThrowsError(try repository.commit(forged))
        XCTAssertEqual(try repository.load(), saved)

        // A legitimate append — a newer revision of the same
        // assessment, bound to this company and invoice — commits.
        var appended = saved
        appended.assessmentHistory.append(AssessmentHistoryEntry(
            recordedOn: "2027-08-20", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .vat, assessmentID: try XCTUnwrap(vat.id), revision: 2,
            decision: .notEligible, assessedOn: "2027-08-20", securedAmountOre: 125_000, eligibleAmountOre: 0))
        let savedAppended = try repository.commit(appended)
        XCTAssertEqual(savedAppended.assessmentHistory.count, 3)
        XCTAssertEqual(try repository.load().assessmentHistory.count, 3)
    }

    /// Work's probe R8A-A end to end: a rev2 notEligible record is
    /// appended and committed (valid). Deleting it inside the attack
    /// candidate lets the ENGINE book the stale rev1 — the test
    /// proves the engine alone cannot see the attack — but the
    /// repository commit refuses the candidate and the persisted
    /// state is byte-for-byte the committed one. With the history
    /// intact, the engine itself rejects the replay.
    func testR8BStaleReplayThroughRepositoryRejected() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let rev1 = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-01")
        XCTAssertEqual(rev1.decision, .eligible)
        // Round 9 Architecture (§4) fixture addition: the verified
        // security position (0 øre) is recorded before the first
        // commit, so below, the honest replay is rejected by the
        // HISTORY guard this test isolates, and the attack booking
        // (history deleted, security events intact) still succeeds
        // in memory exactly as the test's premise requires.
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: 0, effectiveOn: "2027-01-20", recordedOn: "2027-01-20",
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Sikkerhet bekreftet",
            state: &state)
        var withRev2 = try repository.commit(state)
        withRev2.assessmentHistory.append(AssessmentHistoryEntry(
            recordedOn: "2027-08-15", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .vat, assessmentID: try XCTUnwrap(rev1.id), revision: 2,
            decision: .notEligible, assessedOn: "2027-08-15",
            securedAmountOre: invoice.totalOre, eligibleAmountOre: 0))
        let saved = try repository.commit(withRev2)
        XCTAssertEqual(saved.assessmentHistory.count, 1)

        // The honest replay is rejected by the engine (history).
        var honest = saved
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: BadDebtEngine.evaluateAccountingLoss(
                evidence: ["Inkassorapport uten dekning"], asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: rev1, state: &honest))

        // The attack: history deleted, then the stale booking made.
        var attack = saved
        attack.assessmentHistory = []
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: BadDebtEngine.evaluateAccountingLoss(
                evidence: ["Inkassorapport uten dekning"], asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: rev1, state: &attack)
        XCTAssertEqual(attack.badDebtCases.count, 1)
        // The commit boundary closes what the engine cannot see.
        XCTAssertThrowsError(try repository.commit(attack))
        XCTAssertEqual(try repository.load(), saved)
        XCTAssertTrue(try repository.load().badDebtCases.isEmpty)
    }
}
