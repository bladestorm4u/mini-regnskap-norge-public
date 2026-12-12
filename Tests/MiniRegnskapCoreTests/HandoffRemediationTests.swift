import XCTest
@testable import MiniRegnskapCore

/// Regression tests for the WORK -> CLAUDE handoff remediation (2026-10-27).
/// Covers F-03 (evidence integrity), the trusted guided-posting boundary for
/// F-05/F-06/F-07, F-02 historical balances and F-04 reversal coverage.
/// All fixtures are synthetic; no real company data is used.
final class HandoffRemediationTests: XCTestCase {
    private let pdfA = Data("%PDF-1.4\nORIGINAL-EVIDENCE\n%%EOF\n".utf8)
    private let pdfB = Data("%PDF-1.7\nREPLACED-EVIDENCE\n%%EOF\n".utf8)

    private func tempDir(_ label: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("HandoffRemediation-\(label)-\(UUID().uuidString)")
    }

    /// Commits a state whose journal references one imported evidence file.
    /// Returns the repository, the committed state and the attachment path.
    private func committedEvidence(_ label: String) throws -> (LocalRepository, LedgerState, String, URL) {
        let dir = tempDir(label)
        let repo = try LocalRepository(directory: dir)
        var state = try repo.load()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: source) }
        try pdfA.write(to: source)
        let path = try repo.importAttachment(from: source)
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-02",
            memo: "Synthetic evidenced posting",
            reference: "F03",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "4000", amountOre: -100_000)],
            attachmentPaths: [path],
            state: &state
        )
        let committed = try repo.commit(state)
        return (repo, committed, path, dir)
    }

    // MARK: - F-03 evidence integrity

    /// This is ChatGPT Work's confirmed reproduction: a referenced PDF could
    /// be replaced with different bytes after commit and reload did not
    /// detect it. The digest registry must now make reload fail closed.
    func testF03ReplacedEvidenceIsDetectedOnReload() throws {
        let (repo, committed, path, dir) = try committedEvidence("Replace")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertNotNil(committed.attachmentDigests[path], "Commit must record a SHA-256 digest for referenced evidence")
        try pdfB.write(to: repo.attachmentURL(for: path))
        XCTAssertThrowsError(try repo.load(), "Replaced evidence bytes must be detected on reload")
    }

    func testF03TamperingBlocksFurtherCommitsAndLeavesLedgerBytesUnchanged() throws {
        let (repo, committed, path, dir) = try committedEvidence("BlockCommit")
        defer { try? FileManager.default.removeItem(at: dir) }
        try pdfB.write(to: repo.attachmentURL(for: path))
        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let before = try Data(contentsOf: ledgerURL)
        var candidate = committed
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-03",
            memo: "Unrelated later posting",
            postings: [Posting(account: "1920", amountOre: 1_000), Posting(account: "4000", amountOre: -1_000)],
            state: &candidate
        )
        XCTAssertThrowsError(try repo.commit(candidate), "Committing on top of tampered evidence must fail")
        XCTAssertEqual(try Data(contentsOf: ledgerURL), before, "A rejected commit must leave persisted bytes unchanged")
    }

    func testF03DeletedAndSymlinkedEvidenceIsRejected() throws {
        let (repo, _, path, dir) = try committedEvidence("Delete")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try repo.attachmentURL(for: path)
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try repo.load(), "Deleted evidence must stop the load")

        let (repo2, _, path2, dir2) = try committedEvidence("Symlink")
        defer { try? FileManager.default.removeItem(at: dir2) }
        let target = dir2.appendingPathComponent("elsewhere.pdf")
        try pdfB.write(to: target)
        let stored = try repo2.attachmentURL(for: path2)
        try FileManager.default.removeItem(at: stored)
        try FileManager.default.createSymbolicLink(at: stored, withDestinationURL: target)
        XCTAssertThrowsError(try repo2.load(), "Symlinked or replaced evidence must stop the load")
    }

    func testF03TraversalReferenceAndForeignDigestAreRejected() throws {
        let dir = tempDir("Traversal")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        var state = try repo.load()
        var draft = PurchaseDraft()
        draft.attachmentPaths = ["Bilag/../../etc/passwd.pdf"]
        state.purchaseDrafts = [draft]
        XCTAssertThrowsError(try repo.commit(state), "Path traversal in an evidence reference must be rejected")

        // A digest copied from another company's evidence must not validate
        // different bytes in this repository.
        let dir2 = tempDir("ForeignDigest")
        defer { try? FileManager.default.removeItem(at: dir2) }
        let repo2 = try LocalRepository(directory: dir2)
        var state2 = try repo2.load()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("other-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: source) }
        try pdfB.write(to: source)
        let path2 = try repo2.importAttachment(from: source)
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-02",
            memo: "Synthetic",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "4000", amountOre: -100_000)],
            attachmentPaths: [path2],
            state: &state2
        )
        state2.attachmentDigests[path2] = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try repo2.commit(state2), "A digest that does not match the actual bytes must be rejected")
    }

    func testF03BackupAndRestorePreserveEvidenceIntegrity() throws {
        let (repo, _, path, dir) = try committedEvidence("Backup")
        defer { try? FileManager.default.removeItem(at: dir) }
        let backupDir = tempDir("BackupTarget")
        defer { try? FileManager.default.removeItem(at: backupDir) }
        try repo.backup(to: backupDir)
        try LocalRepository.verifyBackup(at: backupDir)
        let restoredDir = tempDir("Restored")
        defer { try? FileManager.default.removeItem(at: restoredDir) }
        try LocalRepository.restoreBackup(at: backupDir, to: restoredDir)
        let restored = try LocalRepository(directory: restoredDir)
        let restoredState = try restored.load()
        XCTAssertNotNil(restoredState.attachmentDigests[path], "Restore must carry the evidence digest registry")
        try pdfB.write(to: restored.attachmentURL(for: path))
        XCTAssertThrowsError(try restored.load(), "Tampering after restore must still be detected")
    }

    /// Legacy policy: a ledger written before digests existed (no
    /// `attachmentDigests` key) must still load with existence checks only;
    /// the next commit records the current bytes as first observed — the
    /// registry never claims the digest proves earlier authenticity.
    func testF03LegacyLedgerWithoutDigestsLoadsAndIsRecordedOnNextCommit() throws {
        let (_, committed, path, dir) = try committedEvidence("Legacy")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertNotNil(committed.attachmentDigests[path])
        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let raw = try Data(contentsOf: ledgerURL)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        json.removeValue(forKey: "attachmentDigests")
        try JSONSerialization.data(withJSONObject: json).write(to: ledgerURL)

        let legacyRepo = try LocalRepository(directory: dir)
        var legacyState = try legacyRepo.load()
        XCTAssertTrue(legacyState.attachmentDigests.isEmpty, "Legacy ledger must load without digests")
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-04",
            memo: "First commit after upgrade",
            postings: [Posting(account: "1920", amountOre: 2_000), Posting(account: "4000", amountOre: -2_000)],
            state: &legacyState
        )
        let upgraded = try legacyRepo.commit(legacyState)
        XCTAssertNotNil(upgraded.attachmentDigests[path], "First commit must record digests for referenced evidence")
        try pdfB.write(to: legacyRepo.attachmentURL(for: path))
        XCTAssertThrowsError(try legacyRepo.load(), "Once recorded, replacement must be detected")
    }

    // MARK: - Guided posting boundary (F-05 bank, F-06 depreciation, F-07 inventory)

    func testF05GuidedBankValidationUsesCompanyConfigurationNotNumberRange() throws {
        var state = try preparedLedger()
        // preparedLedger configures the legacy bank account field, which the
        // company model exposes as one configured bank account: 1920.
        let cashPostings = [Posting(account: "2060", amountOre: 10_000), Posting(account: "1901", amountOre: -10_000)]
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1901"),
            date: "2026-06-02", postings: cashPostings, state: state
        ), "Cash 1901 must never be a guided template bank")
        let bankPostings = [Posting(account: "2060", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)]
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920"),
            date: "2026-06-02", postings: bankPostings, state: state
        ))
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1930"),
            date: "2026-06-02",
            postings: [Posting(account: "2060", amountOre: 10_000), Posting(account: "1930", amountOre: -10_000)],
            state: state
        ), "1930 is not a company bank until it is configured as one")
        state.company.bankAccounts = [CompanyBankAccount(name: "Skattetrekk", accountCode: "1930", isDefault: true)]
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1930"),
            date: "2026-06-02",
            postings: [Posting(account: "2060", amountOre: 10_000), Posting(account: "1930", amountOre: -10_000)],
            state: state
        ), "1930 is valid once configured as the company's bank")
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920"),
            date: "2026-06-02", postings: bankPostings, state: state
        ), "After reconfiguration, an account outside the configured set is no longer a company bank")
    }

    func testF05ManualFreeEntryToCashRemainsPossibleWithoutGuidedContext() throws {
        var state = try preparedLedger()
        // A deliberate manual journal to a cash account is legitimate manual
        // accounting. The guided boundary restricts templates, not the
        // general free-posting capability.
        let before = state.journal.count
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-02",
            memo: "Manual cash correction",
            postings: [Posting(account: "1901", amountOre: 5_000), Posting(account: "4000", amountOre: -5_000)],
            state: &state
        )
        XCTAssertEqual(state.journal.count, before + 1)
    }

    func testF07GuidedInventoryRecomputesAgainstDateSpecificBalance() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01",
            memo: "Synthetic inventory purchase",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "1920", amountOre: -3_000_000)],
            state: &state
        )
        // Oracle from the handoff: booked 30,000 -> counted 22,000 = D4390/K1461 8,000.
        let guided = LedgerEngine.GuidedFreeEntryContext(
            kind: .inventory, templateID: "inventory-resale",
            assetAccount: "1461", changeAccount: "4390", countedOre: 2_200_000)
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            guided, date: "2026-12-31",
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)],
            state: state))
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            guided, date: "2026-12-31",
            postings: [Posting(account: "4390", amountOre: 700_000), Posting(account: "1461", amountOre: -700_000)],
            state: state
        ), "A stale preview amount must not validate against the real balance")
        // The balance is date-specific: before the purchase the booked
        // balance was 0, so the same postings must not validate then.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            guided, date: "2026-05-31",
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)],
            state: state))
        // Equal counted and booked values produce no journal.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .inventory, templateID: "inventory-resale", assetAccount: "1461", changeAccount: "4390", countedOre: 3_000_000),
            date: "2026-12-31",
            postings: [Posting(account: "4390", amountOre: 1), Posting(account: "1461", amountOre: -1)],
            state: state))
        // Second oracle: raw materials booked 10,000 -> counted 14,500 = D1401/K4090 4,500.
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01",
            memo: "Synthetic raw materials",
            postings: [Posting(account: "1401", amountOre: 1_000_000), Posting(account: "1920", amountOre: -1_000_000)],
            state: &state
        )
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .inventory, templateID: "inventory-raw-materials", assetAccount: "1401", changeAccount: "4090", countedOre: 1_450_000),
            date: "2026-12-31",
            postings: [Posting(account: "1401", amountOre: 450_000), Posting(account: "4090", amountOre: -450_000)],
            state: state))
    }

    func testF06GuidedDepreciationValidatesAgainstBookValueAtDate() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01",
            memo: "Synthetic equipment",
            postings: [Posting(account: "1250", amountOre: 100_000), Posting(account: "1920", amountOre: -100_000)],
            state: &state
        )
        let guided = LedgerEngine.GuidedFreeEntryContext(
            kind: .depreciation, templateID: "depreciation-inventar",
            assetAccount: "1250", changeAccount: "6017")
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            guided, date: "2026-12-31",
            postings: [Posting(account: "6017", amountOre: 150_000), Posting(account: "1250", amountOre: -150_000)],
            state: state
        ), "Depreciation above the remaining book value must be rejected at the trusted boundary")
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            guided, date: "2026-12-31",
            postings: [Posting(account: "6017", amountOre: 40_000), Posting(account: "1250", amountOre: -40_000)],
            state: state))
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            guided, date: "2026-12-31",
            postings: [Posting(account: "6017", amountOre: 40_000), Posting(account: "1200", amountOre: -40_000)],
            state: state
        ), "Postings that do not match the guided asset account must be rejected")
        // Remaining book value 0: any positive depreciation is rejected.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .depreciation, templateID: "depreciation-machinery", assetAccount: "1200", changeAccount: "6010"),
            date: "2026-12-31",
            postings: [Posting(account: "6010", amountOre: 150_000), Posting(account: "1200", amountOre: -150_000)],
            state: state
        ), "Depreciation on a fully depreciated asset must be rejected")
    }

    // MARK: - F-02 historical balances

    private func salesScenario(_ repo: LocalRepository, evidence: String) throws -> (LedgerState, SalesDocument, PostingReference) {
        var state = try repo.load()
        let fixture = try preparedLedger(vat: true)
        state.company = fixture.company
        state.customers = fixture.customers
        state.vatSettings = fixture.vatSettings
        state.vatSettings.registrationDate = "2026-01-01"
        var line = InvoiceLine()
        line.description = "Synthetic"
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
            reference: "F02",
            postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
            state: &state
        )
        let ref = PostingReference(journalID: entry.id, postingIndex: 1)
        _ = try LedgerEngine.attributePosting(source: ref, counterpartyID: invoice.buyer.id, evidencePaths: [evidence], state: &state)
        return (state, invoice, ref)
    }

    /// Imports a real evidence file so repository commits can validate it.
    private func realEvidence(_ repo: LocalRepository) throws -> String {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("evidence-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: source) }
        try pdfA.write(to: source)
        return try repo.importAttachment(from: source)
    }

    func testF02SalesPartialAllocationAndSameDayUnlinkHistoricalBalances() throws {
        let dir = tempDir("F02Sales")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let evidence = try realEvidence(repo)
        var (state, invoice, ref) = try salesScenario(repo, evidence: evidence)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref, amountOre: 50_000, effectiveDate: "2026-06-02", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-06-01"), 125_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-06-02"), 75_000)
        _ = try LedgerEngine.unlinkAllocation(allocationID: alloc.id, effectiveDate: "2026-06-02", reason: "Same-day correction", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-06-02"), 125_000,
                       "A same-day unlink restores the same-day historical balance")
        state = try repo.commit(state)
        let reloaded = try repo.load()
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: reloaded, through: "2026-06-02"), 125_000)
        XCTAssertEqual(reloaded.openItemAllocations.count, 1)
        XCTAssertEqual(reloaded.openItemAllocationUnlinks.count, 1)
    }

    func testF02BackdatedAllocationTimeline() throws {
        let dir = tempDir("F02Backdated")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let evidence = try realEvidence(repo)
        var (state, invoice, ref) = try salesScenario(repo, evidence: evidence)
        // A second, independent receipt as the source for the backdated link.
        // Its posting date (06-04) is on or before the link's effective date
        // (06-05): an allocation can never take effect before its source
        // posting exists (see the M-03 negative test below). The scenario is
        // still backdated — the link is recorded after link1 (effective
        // 06-10) but takes effect before it.
        let entry2 = try LedgerEngine.postFreeEntry(
            date: "2026-06-04",
            memo: "Second synthetic receipt",
            reference: "F02-B",
            postings: [Posting(account: "1920", amountOre: 60_000), Posting(account: "1500", amountOre: -60_000)],
            state: &state
        )
        let ref2 = PostingReference(journalID: entry2.id, postingIndex: 1)
        _ = try LedgerEngine.attributePosting(source: ref2, counterpartyID: invoice.buyer.id, evidencePaths: [evidence], state: &state)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let link1 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref, amountOre: 60_000, effectiveDate: "2026-06-10", state: &state)
        _ = try LedgerEngine.unlinkAllocation(allocationID: link1.id, effectiveDate: "2026-06-12", reason: "Rework", state: &state)
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref2, amountOre: 60_000, effectiveDate: "2026-06-05", state: &state)
        let expected: [(String, Int64)] = [
            ("2026-06-04", 125_000), // before any allocation takes effect
            ("2026-06-06", 65_000),  // backdated link2 active
            ("2026-06-11", 5_000),   // both links active
            ("2026-06-13", 65_000),  // link1 unlinked, link2 still active
        ]
        for (date, amount) in expected {
            XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: date), amount, "through \(date)")
        }
        state = try repo.commit(state)
        let reloaded = try repo.load()
        for (date, amount) in expected {
            XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: reloaded, through: date), amount, "reloaded through \(date)")
        }
    }

    func testF02InterestPreviewFollowsHistoricalAllocations() throws {
        let dir = tempDir("F02Interest")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        let evidence = "Bilag/\(UUID().uuidString.lowercased()).pdf"
        var (state, invoice, ref) = try salesScenario(repo, evidence: evidence)
        let historicalBefore = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-06-17", state: state)
        let noLink = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-06-20", state: state)
        XCTAssertGreaterThan(noLink.amountOre, 0)
        let through18 = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-06-18", state: state)
        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref, amountOre: 125_000, effectiveDate: "2026-06-18", state: &state)
        let linked = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-06-20", state: state)
        XCTAssertEqual(linked.amountOre, through18.amountOre,
                       "After full settlement on 06-18, interest through 06-20 equals interest through 06-18")
        XCTAssertLessThan(linked.amountOre, noLink.amountOre)
        _ = try LedgerEngine.unlinkAllocation(allocationID: alloc.id, effectiveDate: "2026-06-19", reason: "Rework", state: &state)
        let unlinked = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-06-20", state: state)
        XCTAssertGreaterThan(unlinked.amountOre, linked.amountOre)
        XCTAssertLessThan(unlinked.amountOre, noLink.amountOre)
        // History before the link/unlink pair is untouched by both operations:
        // the preview through 06-17 (before the link's effective date) must be
        // identical before and after the whole link/unlink sequence.
        let historicalAfter = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-06-17", state: state)
        XCTAssertEqual(historicalAfter.amountOre, historicalBefore.amountOre)
    }

    // MARK: - F-09 test quality

    func testF09DeliberatelyIncorrectJournalIsDetected() throws {
        var state = try preparedLedger()
        let corrupt = JournalEntry(
            number: 999, date: "2026-06-01", memo: "Deliberately corrupt fixture", reference: "",
            postings: [Posting(account: "1920", amountOre: 100), Posting(account: "4000", amountOre: -99)],
            source: .manual, sourceID: nil, reversesID: nil, vat: [])
        state.journal.append(corrupt)
        XCTAssertThrowsError(try LedgerEngine.validate(state),
                             "An unbalanced journal must fail structural validation")
    }

    func testF09RejectedOperationLeavesStateAndDiskUnchanged() throws {
        let dir = tempDir("F09Rejected")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let evidence = try realEvidence(repo)
        var (state, invoice, ref) = try salesScenario(repo, evidence: evidence)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref, amountOre: 50_000, effectiveDate: "2026-06-02", state: &state)
        let committed = try repo.commit(state)
        let stateBeforeAttempt = committed
        var attempt = committed
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref, amountOre: 200_000, effectiveDate: "2026-06-03", state: &attempt
        ), "Over-allocation beyond the source capacity must be rejected")
        XCTAssertEqual(attempt, stateBeforeAttempt, "A rejected operation must not mutate the state")
        XCTAssertEqual(try repo.load(), committed, "Reloaded state must equal the last committed state")
    }

    // MARK: - F-04 purchase reversal sequence

    func testF04PurchaseLinkUnlinkReverseValidateCommitReload() throws {
        let dir = tempDir("F04Purchase")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        var state = try repo.load()
        let fixture = try preparedLedger(vat: true)
        state.company = fixture.company
        state.vatSettings = fixture.vatSettings
        state.vatSettings.registrationDate = "2026-01-01"
        var supplier = Supplier()
        supplier.name = "Synthetic Supplier"
        supplier.organizationNumber = "123456785"
        state.suppliers = [supplier]
        let evidence = try realEvidence(repo)
        var line = PurchaseLine()
        line.description = "Synthetic"
        line.expenseAccount = "4000"
        line.grossOre = 125_000
        line.taxCode = .input25
        var draft = PurchaseDraft()
        draft.supplierName = supplier.name
        draft.supplierOrganizationNumber = supplier.organizationNumber
        draft.invoiceNumber = "F04-P-1"
        draft.invoiceDate = "2026-06-01"
        draft.dueDate = "2026-06-15"
        draft.lines = [line]
        draft.attachmentPaths = [evidence]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let payment = try LedgerEngine.postFreeEntry(
            date: "2026-06-02",
            memo: "Synthetic supplier disbursement",
            reference: "F04",
            postings: [Posting(account: "2400", amountOre: 125_000), Posting(account: "1920", amountOre: -125_000)],
            state: &state
        )
        let ref = PostingReference(journalID: payment.id, postingIndex: 0)
        _ = try LedgerEngine.attributePosting(source: ref, counterpartyID: supplier.id, evidencePaths: [evidence], state: &state)
        func gl(_ account: String) -> Int64 {
            state.journal.flatMap(\.postings).filter { $0.account == account }.reduce(0) { $0 + $1.amountOre }
        }
        // F-02 purchase side: partial historical balances.
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repo.commit(state)
        let partial = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .purchase, targetID: purchase.id,
            source: ref, amountOre: 50_000, effectiveDate: "2026-06-02", state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state, through: "2026-06-01"), 125_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state, through: "2026-06-02"), 75_000)
        let rest = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .purchase, targetID: purchase.id,
            source: ref, amountOre: 75_000, effectiveDate: "2026-06-04", state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state, through: "2026-06-03"), 75_000)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state, through: "2026-06-04"), 0)
        XCTAssertEqual(gl("2400"), 0, "LINK must not move the control account")
        // F-04: an active allocation blocks reversal of the source entry.
        XCTAssertThrowsError(try LedgerEngine.reverseEntry(id: payment.id, on: "2026-06-05", reason: "Too early", state: &state),
                             "Reversal with active allocations must be blocked")
        _ = try LedgerEngine.unlinkAllocation(allocationID: partial.id, effectiveDate: "2026-06-05", reason: "Rework", state: &state)
        _ = try LedgerEngine.unlinkAllocation(allocationID: rest.id, effectiveDate: "2026-06-05", reason: "Rework", state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 125_000)
        let journalCountBeforeReverse = state.journal.count
        _ = try LedgerEngine.reverseEntry(id: payment.id, on: "2026-06-05", reason: "Audit correction", state: &state)
        XCTAssertEqual(state.journal.count, journalCountBeforeReverse + 1)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
        XCTAssertEqual(gl("2400"), -125_000, "Reversal restores the payable: the signed GL 2400 balance is a 125,000 credit (liability); the purchase posting itself is untouched")
        state = try repo.commit(state)
        let reloaded = try repo.load()
        XCTAssertEqual(reloaded, state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: reloaded), 125_000)
        XCTAssertEqual(reloaded.openItemAllocations.count, 2)
        XCTAssertEqual(reloaded.openItemAllocationUnlinks.count, 2)
    }

    // MARK: - Round 2 · M-03 negative allocation date

    /// An allocation whose effective date precedes the source posting's own
    /// date must be rejected by eligibility validation (the engine behaviour
    /// Work confirmed); the M-03 fixture fix must not loosen it.
    func testM03AllocationBeforeSourcePostingDateIsRejected() throws {
        let dir = tempDir("M03Negative")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        _ = try repo.load()
        let evidence = try realEvidence(repo)
        var (state, invoice, _) = try salesScenario(repo, evidence: evidence)
        let late = try LedgerEngine.postFreeEntry(
            date: "2026-06-09",
            memo: "Late synthetic receipt",
            reference: "M03",
            postings: [Posting(account: "1920", amountOre: 60_000), Posting(account: "1500", amountOre: -60_000)],
            state: &state
        )
        let lateRef = PostingReference(journalID: late.id, postingIndex: 1)
        _ = try LedgerEngine.attributePosting(source: lateRef, counterpartyID: invoice.buyer.id, evidencePaths: [evidence], state: &state)
        let before = state
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: lateRef, amountOre: 60_000, effectiveDate: "2026-06-05", state: &state
        ), "An allocation cannot take effect before the source posting exists")
        XCTAssertEqual(state, before, "A rejected allocation must not mutate the state")
    }

    // MARK: - Round 2 · M-02 authoritative guided template mapping

    func testM02ForgedDepreciationAccountsAreRejected() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01", memo: "Synthetic funding",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "2060", amountOre: -100_000)],
            state: &state)
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01", memo: "Synthetic equipment",
            postings: [Posting(account: "1250", amountOre: 100_000), Posting(account: "1920", amountOre: -100_000)],
            state: &state)
        func attempt(asset: String, expense: String, templateID: String = "depreciation-inventar", postings: [Posting]) throws {
            try LedgerEngine.validateGuidedFreeEntry(
                .init(kind: .depreciation, templateID: templateID, assetAccount: asset, changeAccount: expense),
                date: "2026-12-31", postings: postings, state: state)
        }
        let pair: (String, String) -> [Posting] = { expense, asset in
            [Posting(account: expense, amountOre: 40_000), Posting(account: asset, amountOre: -40_000)]
        }
        // Work's forged case: bank account 1920 declared as the asset. The
        // account has a positive balance in this fixture, so only the
        // authoritative mapping can (and must) reject it.
        XCTAssertThrowsError(try attempt(asset: "1920", expense: "6017", postings: pair("6017", "1920")),
                             "A bank account is not a depreciable asset")
        XCTAssertThrowsError(try attempt(asset: "1901", expense: "6017", postings: pair("6017", "1901")),
                             "A cash account is not a depreciable asset")
        XCTAssertThrowsError(try attempt(asset: "1299", expense: "6017", postings: pair("6017", "1299")),
                             "An unknown asset account must be rejected")
        XCTAssertThrowsError(try attempt(asset: "1250", expense: "6020", postings: pair("6020", "1250")),
                             "An unsupported expense account must be rejected")
        XCTAssertThrowsError(try attempt(asset: "1250", expense: "6017", templateID: "depreciation-other", postings: pair("6017", "1250")),
                             "An unsupported template ID must be rejected")
        // Correct pair but reversed posting direction:
        XCTAssertThrowsError(try attempt(asset: "1250", expense: "6017",
                                         postings: [Posting(account: "1250", amountOre: 40_000), Posting(account: "6017", amountOre: -40_000)]),
                             "Reversed direction must be rejected")
        // Kind/template mismatch: a depreciation template used as a bank context.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "depreciation-inventar", bankAccount: "1920"),
            date: "2026-12-31", postings: pair("6017", "1250"), state: state),
            "Kind and template must match")
        // The valid approved pair still validates.
        XCTAssertNoThrow(try attempt(asset: "1250", expense: "6017", postings: pair("6017", "1250")))
    }

    func testM02ForgedInventoryMappingBankDirectionAndCompanyAreRejected() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01", memo: "Synthetic inventory purchase",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "1920", amountOre: -3_000_000)],
            state: &state)
        // Cross-template pair: resale asset with the raw-materials change account.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .inventory, templateID: "inventory-resale", assetAccount: "1461", changeAccount: "4090", countedOre: 2_200_000),
            date: "2026-12-31",
            postings: [Posting(account: "4090", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)],
            state: state), "Accounts from two different templates must not combine")
        // Bank direction: enk-privatuttak must credit the bank, never debit it.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "2060", amountOre: -10_000)],
            state: state), "The bank leg must be a credit for privatuttak")
        // Wrong counter account for the template.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "4000", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: state), "4000 is not an approved counter account for privatuttak")
        // An AS-only template under an ENK company (preparedLedger is ENK).
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "as-forskuddsskatt", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "2540", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: state), "An AS template must not run under an ENK company")
        // Company identity: a guided context claiming another org number.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920", orgNumber: "999999999"),
            date: "2026-06-02",
            postings: [Posting(account: "2060", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: state), "A guided context for another company must be rejected")
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920", orgNumber: "123456785"),
            date: "2026-06-02",
            postings: [Posting(account: "2060", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: state), "The matching org number validates")
    }

    // MARK: - Round 2 · M-04 digest immutability

    func testM04RemovingAuthoritativeDigestIsRejectedWithoutMutation() throws {
        let (repo, committed, path, dir) = try committedEvidence("M04Remove")
        defer { try? FileManager.default.removeItem(at: dir) }
        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let bytesBefore = try Data(contentsOf: ledgerURL)
        var candidate = committed
        candidate.attachmentDigests.removeValue(forKey: path)
        XCTAssertThrowsError(try repo.commit(candidate), "Removing a recorded digest must be rejected, not silently reconciled")
        XCTAssertEqual(try Data(contentsOf: ledgerURL), bytesBefore, "A rejected commit must not change persisted bytes or revision")
        XCTAssertEqual(try repo.load().revision, committed.revision)
    }

    func testM04ChangingAuthoritativeDigestIsRejectedWithoutMutation() throws {
        let (repo, committed, path, dir) = try committedEvidence("M04Change")
        defer { try? FileManager.default.removeItem(at: dir) }
        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let bytesBefore = try Data(contentsOf: ledgerURL)
        var replaced = committed
        replaced.attachmentDigests[path] = String(repeating: "a", count: 64)
        XCTAssertThrowsError(try repo.commit(replaced), "Replacing a recorded digest must be rejected")
        var malformed = committed
        malformed.attachmentDigests[path] = "not-a-sha256"
        XCTAssertThrowsError(try repo.commit(malformed), "A malformed digest for a recorded path must be rejected")
        XCTAssertEqual(try Data(contentsOf: ledgerURL), bytesBefore)
        XCTAssertEqual(try repo.load().revision, committed.revision)
    }

    func testM04UnchangedDigestAllowsCommitAndNewEvidenceCanBeAdded() throws {
        let (repo, committed, path, dir) = try committedEvidence("M04Allow")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertNotNil(committed.attachmentDigests[path])
        // A normal commit carrying the recorded digest unchanged succeeds.
        var candidate = committed
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-03", memo: "Normal follow-up",
            postings: [Posting(account: "1920", amountOre: 3_000), Posting(account: "4000", amountOre: -3_000)],
            state: &candidate)
        let saved = try repo.commit(candidate)
        XCTAssertEqual(saved.revision, committed.revision + 1)
        XCTAssertEqual(saved.attachmentDigests[path], committed.attachmentDigests[path])
        // Adding a digest for newly referenced evidence remains legitimate,
        // and the existing entry stays untouched.
        let second = try realEvidence(repo)
        var candidate2 = saved
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-04", memo: "Second evidenced posting",
            postings: [Posting(account: "1920", amountOre: 4_000), Posting(account: "4000", amountOre: -4_000)],
            attachmentPaths: [second],
            state: &candidate2)
        let saved2 = try repo.commit(candidate2)
        XCTAssertNotNil(saved2.attachmentDigests[second])
        XCTAssertEqual(saved2.attachmentDigests[path], committed.attachmentDigests[path])
    }

    // MARK: - Round 3: skattetrekk fallback + removed template fallbacks

    /// R3-04: with NO bank configuration, the chart's payment flag is the
    /// fallback — but a skattetrekk account (1930/1950, or any account
    /// whose chart name says skattetrekk) must never be silently treated
    /// as the operating bank. From 2026-01-01 the separate
    /// skattetrekkskonto is abolished (Skatteetaten). Explicit company
    /// configuration remains decisive.
    func testR3SkattetrekkAccountsAreNotBanksWithoutConfiguration() throws {
        var state = try preparedLedger()
        state.company.bankAccounts = []
        state.company.bankAccount = ""
        XCTAssertTrue(state.company.effectiveBankAccounts.isEmpty)
        XCTAssertTrue(LedgerEngine.isConfiguredBankAccount("1920", state: state),
                      "An ordinary chart payment account stays eligible without configuration")
        XCTAssertFalse(LedgerEngine.isConfiguredBankAccount("1930", state: state),
                       "1930 is a skattetrekk account and must not pass the silent fallback")
        XCTAssertFalse(LedgerEngine.isConfiguredBankAccount("1950", state: state),
                       "1950 is a skattetrekk account and must not pass the silent fallback")
        // Name-based identification: the code alone is not the signal.
        if let index = state.accounts.firstIndex(where: { $0.code == "1925" }) {
            state.accounts[index] = Account(code: "1925", name: "Tidligere skattetrekk", category: .asset, payment: true)
        }
        XCTAssertTrue(state.accounts.contains { $0.code == "1925" })
        XCTAssertFalse(LedgerEngine.isConfiguredBankAccount("1925", state: state),
                       "An account whose chart name identifies it as skattetrekk is excluded from the fallback")
        // Explicit configuration wins: the company's own decision stands.
        state.company.bankAccounts = [CompanyBankAccount(name: "Drift", accountCode: "1930", isDefault: true)]
        XCTAssertTrue(LedgerEngine.isConfiguredBankAccount("1930", state: state),
                      "A skattetrekk account explicitly configured as the company bank remains eligible")
    }

    /// Round 3 (Fri postering audit §4): the four removed fallbacks —
    /// 2500, 2910, 2061, 6000 — must no longer validate at the trusted
    /// boundary.
    func testR3RemovedTemplateFallbacksAreRejected() throws {
        var asState = try preparedLedger()
        asState.company.businessForm = .asCompany
        asState.company.bankAccounts = [CompanyBankAccount(name: "Drift", accountCode: "1920", isDefault: true)]
        // as-forskuddsskatt against 2500 (betalbar skatt, ikke fastsatt).
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "as-forskuddsskatt", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "2500", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: asState), "2500 is a different tax obligation and must not validate for forskuddsskatt")
        // Owner loan against the undefined 2910.
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "as-laan-fra-eier", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "2910", amountOre: -10_000)],
            state: asState), "2910 is defined in no chart and must not validate")
        // Depreciation of inventar against the buildings account 6000.
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-01", memo: "Synthetic equipment",
            postings: [Posting(account: "1250", amountOre: 100_000), Posting(account: "1920", amountOre: -100_000)],
            state: &asState)
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .depreciation, templateID: "depreciation-inventar", assetAccount: "1250", changeAccount: "6000"),
            date: "2026-12-31",
            postings: [Posting(account: "6000", amountOre: 10_000), Posting(account: "1250", amountOre: -10_000)],
            state: asState), "6000 is buildings-only and must not take inventar depreciation")
        // ENK privatuttak against the undefined 2061.
        let enkState = try preparedLedger()
        XCTAssertThrowsError(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "2061", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: enkState), "2061 is defined in no authoritative chart and must not validate")
        // The primaries still validate exactly as before.
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "as-forskuddsskatt", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "2540", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: asState))
        XCTAssertNoThrow(try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: "enk-privatuttak", bankAccount: "1920"),
            date: "2026-06-02",
            postings: [Posting(account: "2060", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)],
            state: enkState))
    }
}
