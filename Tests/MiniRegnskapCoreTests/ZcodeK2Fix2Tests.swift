import Foundation
import XCTest
@testable import MiniRegnskapCore

/// FIX2-A…K (K2-F14…F24, K1-F17/F22, FIX-L UI backend, SAF-T stamdata):
/// assertion tests for the 2026-11-01 fix round. Each test asserts the
/// behavior the FIX2 directive requires; synthetic data only. Every result is
/// a claim pending Work's independent retest.
final class ZcodeK2Fix2Tests: XCTestCase {
    private let syntheticBilag = "Bilag/00000000-0000-0000-0000-000000000901.pdf"

    private func writeSyntheticBilag(in dir: URL, relativePath: String, bytes: String = "Synthetic fix2 evidence") throws -> String {
        let fileURL = dir.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes.utf8).write(to: fileURL)
        return relativePath
    }

    private func invoiceFixture(state: inout LedgerState, price: Int64 = 100_000, on date: String) throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: .output25, date: date)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: date, state: &state)
    }

    private func zeroSecurity(invoiceID: UUID, on date: String, state: inout LedgerState) throws {
        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: invoiceID, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: date, recordedOn: date,
            evidence: [syntheticBilag], note: "Kontrollert 0 kr sikkerhet",
            reviewer: "Kontrollør B", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet registrert", state: &state
        )
    }

    private let relUnrelated = K2RelationshipAndFactsInput(
        relationshipStatus: .confirmedUnrelated,
        relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående")

    @discardableResult
    private func committedWriteOff(invoice: SalesDocument, state: inout LedgerState,
                                   amount: Int64, key: String, digests: [String] = []) throws -> BadDebtWriteOffOutcome {
        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: amount, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag],
            evidenceDigests: digests, state: &state)
        return try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: key, companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: amount, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            evidenceDigests: digests,
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state)
    }

    // MARK: - FIX2-A (K2-F14): recovery operation identity

    func testFix2A_TwoIdenticalRealRecoveriesBookTwice_ReplayReturnsReplayedFlag() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)
        let outcome = try committedWriteOff(invoice: invoice, state: &state, amount: invoice.totalOre, key: "fix2a-writeoff")

        // Two REAL recoveries with identical business data — different random
        // operation IDs — both book (Work's F14 probe inverted).
        let first = try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: UUID().uuidString,
            amountOre: 50_000, on: "2026-08-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        let second = try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: UUID().uuidString,
            amountOre: 50_000, on: "2026-08-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        XCTAssertFalse(first.replayed)
        XCTAssertFalse(second.replayed)
        XCTAssertEqual(state.badDebtCases[0].recoveryJournalIDs.count, 2)
        XCTAssertEqual(state.badDebtCases[0].recoveredOre, 100_000)
        XCTAssertEqual(state.journal.filter { $0.source == .badDebtRecovery }.count, 2)

        // Same ID + same payload → replay, explicitly marked.
        let replayID = UUID().uuidString
        let real = try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: replayID,
            amountOre: 10_000, on: "2026-08-05", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        let replay = try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: replayID,
            amountOre: 10_000, on: "2026-08-05", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        XCTAssertFalse(real.replayed)
        XCTAssertTrue(replay.replayed)
        XCTAssertEqual(state.badDebtCases[0].recoveryJournalIDs.count, 3)

        // Same ID + DIFFERENT payload → rejected before any mutation.
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: replayID,
            amountOre: 20_000, on: "2026-08-05", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))
        XCTAssertEqual(state.badDebtCases[0].recoveryJournalIDs.count, 3)
    }

    // MARK: - FIX2-A (K2-F15): write-off operation identity

    func testFix2A_TwoIdenticalPartialWriteOffsBookTwice() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, price: 200_000, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)

        let first = try committedWriteOff(invoice: invoice, state: &state, amount: 50_000, key: UUID().uuidString)
        let second = try committedWriteOff(invoice: invoice, state: &state, amount: 50_000, key: UUID().uuidString)
        XCTAssertFalse(first.replayed)
        XCTAssertFalse(second.replayed)
        XCTAssertEqual(state.badDebtCases.count, 2, "two identical partial write-offs are two cases (Work's F15 probe inverted)")

        // Replay of the FIRST operation: same ID, same payload → replayed.
        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: 50_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag], state: &state)
        let replay = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "fix2a-replay", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 50_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state)
        XCTAssertFalse(replay.replayed)
        let replayAgain = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "fix2a-replay", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 50_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state)
        XCTAssertTrue(replayAgain.replayed)
        XCTAssertEqual(state.badDebtCases.count, 3)
    }

    // MARK: - FIX2-B (K2-F16): receipt binds real evidence content

    func testFix2B_ReceiptRejectsDigestMismatch_MissingReceipt_AndCrossCase() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoiceA = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoiceA.id, on: "2026-03-10", state: &state)

        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoiceA.id, amountOre: invoiceA.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag],
            evidenceDigests: ["aaaa1111"], state: &state)

        // Same evidence COUNT but different content → rejected (Work's F16 core).
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "f2b-1", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceA.id, amountOre: invoiceA.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            evidenceDigests: ["bbbb2222"],
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)

        // No real preview (random receipt id) → rejected.
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "f2b-2", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceA.id, amountOre: invoiceA.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: UUID(),
            evidenceDigests: ["aaaa1111"],
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)

        // Matching digests → succeeds; the receipt is consumed (single use).
        let good = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "f2b-3", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceA.id, amountOre: invoiceA.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            evidenceDigests: ["aaaa1111"],
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state)
        XCTAssertFalse(good.replayed)

        // Case A's receipt cannot serve case B.
        let invoiceB = try invoiceFixture(state: &state, price: 100_000, on: "2026-03-11")
        try zeroSecurity(invoiceID: invoiceB.id, on: "2026-03-11", state: &state)
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "f2b-4", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceB.id, amountOre: invoiceB.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            evidenceDigests: ["aaaa1111"],
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state))
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    // MARK: - FIX2-C (K1-F17): derived anchor, not merely "a real journal"

    func testFix2C_AnchorMustEqualDerivedValue() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Fix2C-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let repo = try LocalRepository(directory: tempDir)
        var state = try repo.load()
        var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
        company.address = "Testveien 1"; company.postalCode = "0150"; company.city = "Oslo"
        company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        state.vatSettings.enabled = true; state.vatSettings.registered = true; state.vatSettings.registrationDate = "2026-01-01"
        var customer = Customer(); customer.name = "C"; customer.organizationNumber = "987654325"
        try LedgerEngine.saveCustomer(customer, state: &state)
        let draft = try draftInvoice(state: &state, price: 300_000, code: .output25, date: "2026-02-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-02-01", state: &state)
        let ev = try writeSyntheticBilag(in: tempDir, relativePath: "Bilag/00000000-0000-0000-0000-000000000902.pdf")
        let receipt = try LedgerEngine.postFreeEntry(
            date: "2026-02-02", memo: "Innbetaling", reference: "F2C",
            postings: [Posting(account: "1920", amountOre: 300_000), Posting(account: "1500", amountOre: -300_000)],
            attachmentPaths: [ev], state: &state)
        _ = try LedgerEngine.attributePosting(
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            counterpartyID: invoice.buyer.id, sourceReference: "F2C", eventType: "receipt",
            provenance: "userVerified", evidencePaths: [ev], verified: true, state: &state)
        // FIX2-C rule: journals persist FIRST; the event anchors to the ledger
        // as persisted before its own transaction.
        state = try repo.commit(state)

        // Work's F17 probe: swap the derived anchor (2) for an older but REAL
        // journal number (1) — rejected. Each probe works on its own copy of
        // the committed state so a rejection never leaks into the next one.
        let derivedAnchor = max(0, state.journal.map(\.number).max() ?? 0)
        XCTAssertEqual(derivedAnchor, 2)
        var forged = state
        var alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            amountOre: 100_000, effectiveDate: "2026-02-05", evidencePaths: [ev], state: &forged)
        forged.openItemAllocations[forged.openItemAllocations.count - 1].anchoredVoucherNumber = derivedAnchor - 1
        XCTAssertThrowsError(try repo.commit(forged))

        // A future journal number that only exists inside the same candidate —
        // rejected as well.
        var future = state
        var allocFuture = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            amountOre: 100_000, effectiveDate: "2026-02-05", evidencePaths: [ev], state: &future)
        future.openItemAllocations[future.openItemAllocations.count - 1].anchoredVoucherNumber = derivedAnchor + 5
        XCTAssertThrowsError(try repo.commit(future))

        // The engine's own value (derived anchor) commits and survives reload.
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            amountOre: 100_000, effectiveDate: "2026-02-05", evidencePaths: [ev], state: &state)
        let persisted = try repo.commit(state)
        XCTAssertEqual(persisted.openItemAllocations.last?.anchoredVoucherNumber, derivedAnchor)
        let reloaded = try repo.load()
        XCTAssertEqual(reloaded.openItemAllocations.last?.anchoredVoucherNumber, derivedAnchor)
    }

    // MARK: - FIX2-D (K2-F18): stable bank identity in recovery

    func testFix2D_RecoveryResolvesBankByID_AndRejectsArchivedBank() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        var bankA = CompanyBankAccount(type: "bank", provider: "DNB", name: "Bank A", accountNumber: "11111111111", accountCode: "1920", isDefault: true)
        let bankB = CompanyBankAccount(type: "bank", provider: "Nordea", name: "Bank B", accountNumber: "22222222222", accountCode: "1920")
        state.company.bankAccounts = [bankA, bankB]
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)
        let outcome = try committedWriteOff(invoice: invoice, state: &state, amount: invoice.totalOre, key: "fix2d-writeoff")

        // Two banks share GL 1920; the user chose B — the event and journal
        // carry B's identity while posting GL 1920 from B's own mapping.
        let recovery = try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: UUID().uuidString,
            amountOre: 50_000, on: "2026-08-01", bankAccount: "1920", bankAccountID: bankB.id,
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        XCTAssertFalse(recovery.replayed)
        let attestation = try XCTUnwrap(state.badDebtCases[0].recoveryAttestations.last)
        XCTAssertEqual(attestation.bankAccountID, bankB.id)
        XCTAssertEqual(attestation.bankAccount, "1920")

        // A bank GL change later does not rewrite the identity of the recorded
        // event (GL stays the historical mapping).
        bankA.accountCode = "1920"
        state.company.bankAccounts[1] = CompanyBankAccount(
            id: bankB.id, type: "bank", provider: bankB.provider, name: bankB.name,
            accountNumber: bankB.accountNumber, accountCode: "1930")
        XCTAssertEqual(state.badDebtCases[0].recoveryAttestations.last?.bankAccount, "1920")

        // Archived (removed) bank → new recording fails closed.
        state.company.bankAccounts.removeAll { $0.id == bankB.id }
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(
            caseID: outcome.updatedCase.id, idempotencyKey: UUID().uuidString,
            amountOre: 10_000, on: "2026-08-02", bankAccount: "1920", bankAccountID: bankB.id,
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))
    }

    // MARK: - FIX2-F (K2-F23): accounting-only commit with unknown relationship

    func testFix2F_UnknownRelationshipAllowsAccountingOnlyCommit_BlocksVAT() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)

        // MVA branch stays blocked with unknown relationship (regression F01).
        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(),
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag], state: &state)
        XCTAssertEqual(preview.evaluation.vat.decision, .notEligible)

        // Without the accounting-only consent the commit refuses (Work's F23).
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "f2f-1", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(),
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            allowAccountingOnlyWhenVATIneligible: false,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)

        // With explicit accounting-only consent: booked, ZERO VAT lines.
        let outcome = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "f2f-2", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(),
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            allowAccountingOnlyWhenVATIneligible: true,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state)
        XCTAssertFalse(outcome.replayed)
        XCTAssertEqual(state.badDebtCases.count, 1)
        XCTAssertEqual(state.badDebtCases[0].vatCorrectionOre, 0)
        let journal = try XCTUnwrap(state.journal.first { $0.id == state.badDebtCases[0].writeOffJournalID })
        XCTAssertTrue(journal.vat.isEmpty, "accounting-only write-off carries no VAT adjustment lines")
    }

    // MARK: - FIX2-I (SAF-T stamdata-only)

    private func stamdataOnlyXML(accounts: [(String, String)], customers: [String]) -> Data {
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:OECD:StandardAuditFile-Tax:Norway_Financial:1.40">
          <Header><AuditFileVersion>1.40</AuditFileVersion><Company><RegistrationNumber>123456785</RegistrationNumber><Name>Stamdata AS</Name></Company></Header>
        <MasterFiles>
        """
        for (code, name) in accounts {
            xml += "<Account><AccountID>\(code)</AccountID><AccountDescription>\(name)</AccountDescription></Account>"
        }
        if !customers.isEmpty {
            xml += "<Customers>"
            for name in customers {
                xml += "<Customer><ID>\(name)</ID><Name>\(name)</Name></Customer>"
            }
            xml += "</Customers>"
        }
        xml += "</MasterFiles></AuditFile>"
        return Data(xml.utf8)
    }

    func testFix2I_StamdataOnlyFileImportsMasterDataWithEmptyLedger() throws {
        // FIX3-E (OD-FIX2-01): Updated to owner policy test.
        // A file carrying master-data only (accounts/customers/suppliers) without accounting figures
        // (zero transactions, zero opening balance) MUST be rejected without mutating state.
        let data = stamdataOnlyXML(accounts: [("1920", "Bank"), ("8100", "Annen kostnad")], customers: ["Kunde A"])
        let preview = try SAFTImportPreview.read(data)
        XCTAssertTrue(preview.isStamdataOnly)
        XCTAssertEqual(preview.accounts.count, 2)
        XCTAssertEqual(preview.extractedCustomers.count, 1)
        XCTAssertEqual(preview.sourceTransactionCount, 0)

        var state = try preparedLedger(vat: true)
        var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
        try LedgerEngine.saveCompany(company, state: &state)
        let stateBefore = state

        // Owner policy: MigrationEngine.commit must reject stamdata-only files
        XCTAssertThrowsError(try MigrationEngine.commit(preview, migrationDate: "2026-07-01", state: &state)) { error in
            let msg = (error as? LedgerError)?.message ?? String(describing: error)
            XCTAssertTrue(msg.contains("bare stamdata"), "Must explain that master data only without accounting figures is rejected: \(msg)")
        }

        // Prove 0-mutation on in-memory state
        XCTAssertEqual(state, stateBefore, "MigrationEngine must not mutate state when rejecting stamdata-only file")

        // A completely empty file is rejected with an honest message.
        let empty = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:OECD:StandardAuditFile-Tax:Norway_Financial:1.40">
          <Header><AuditFileVersion>1.40</AuditFileVersion><Company><RegistrationNumber>123456785</RegistrationNumber><Name>Tom AS</Name></Company></Header>
        </AuditFile>
        """.utf8)
        XCTAssertThrowsError(try SAFTImportPreview.read(empty)) { error in
            let message = (error as? LedgerError)?.message ?? ""
            XCTAssertTrue(message.contains("ingen data som kan migreres"), "honest empty-file message, got: \(message)")
        }
    }

    // MARK: - FIX2-K: reversal of a recorded recovery

    func testFix2K_RecoveryReversalRestoresTotalsAndUnlocksWriteOffReversal() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)
        let outcome = try committedWriteOff(invoice: invoice, state: &state, amount: invoice.totalOre, key: "fix2k-writeoff")
        let caseID = outcome.updatedCase.id

        let recovery = try BadDebtEngine.recordRecovery(
            caseID: caseID, idempotencyKey: "fix2k-rec-1",
            amountOre: 50_000, on: "2026-08-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)

        // Write-off reversal stays blocked while the recovery is active.
        XCTAssertThrowsError(try BadDebtEngine.reverseWriteOff(
            caseID: caseID, on: "2026-09-01", reason: "Feil tapsføring",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag], state: &state))

        // Reverse the recovery — totals return to pre-recovery state.
        let reversed = try BadDebtEngine.reverseRecovery(
            caseID: caseID, recoveryJournalID: try XCTUnwrap(recovery.journalID),
            on: "2026-09-02", reason: "Feil innbetaling bokført",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag],
            idempotencyKey: "fix2k-rev-1", state: &state)
        XCTAssertEqual(reversed.recoveredOre, 0)
        XCTAssertEqual(reversed.status, .writtenOff)

        // Double reversal of the same recovery is refused.
        XCTAssertThrowsError(try BadDebtEngine.reverseRecovery(
            caseID: caseID, recoveryJournalID: try XCTUnwrap(recovery.journalID),
            on: "2026-09-03", reason: "Dobbel reversering",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag],
            idempotencyKey: "fix2k-rev-2", state: &state))

        // With every recovery reversed, the write-off can now be reversed, and
        // the tapPåKrav VAT mirrors back.
        let writeOffJournalID = try XCTUnwrap(state.badDebtCases[0].writeOffJournalID)
        let writeOffJournal = try XCTUnwrap(state.journal.first { $0.id == writeOffJournalID })
        let afterReversal = try BadDebtEngine.reverseWriteOff(
            caseID: caseID, on: "2026-09-05", reason: "Kravet betalte seg likevel",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag], state: &state)
        XCTAssertEqual(afterReversal.writeOffReversalJournalID != nil, true)
        let reversalJournal = try XCTUnwrap(state.journal.first { $0.id == afterReversal.writeOffReversalJournalID })
        XCTAssertEqual(reversalJournal.vat.count, writeOffJournal.vat.count)
        XCTAssertEqual(reversalJournal.vat.map(\.taxOre), writeOffJournal.vat.map { -$0.taxOre })
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre)
    }
}
