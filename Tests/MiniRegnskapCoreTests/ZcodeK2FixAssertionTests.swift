import Foundation
import XCTest
@testable import MiniRegnskapCore

/// FIX-A…L (K2-F01…K2-F13, K1-F05/F06, SAFT-F07): assertion tests for the
/// 2026-10-31 fix round. Each test turns Work's adversarial probe into an
/// assertion of the CORRECT behavior. Baseline expectations per the fix
/// directive; synthetic data only.
final class ZcodeK2FixAssertionTests: XCTestCase {
    private let syntheticBilag = "Bilag/00000000-0000-0000-0000-000000000901.pdf"

    private func writeSyntheticBilag(in dir: URL, relativePath: String) throws -> String {
        let fileURL = dir.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Synthetic fix-round evidence \(relativePath)".utf8).write(to: fileURL)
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

    // MARK: - FIX-A (K2-F01): tri-state relationship

    func testFixA_UnknownRelationshipBlocksVATBranchButAllowsAccountingBranch() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)

        // Work's probe: a payload WITHOUT the relationship field. The new API
        // decodes that as unknown — never a silently confirmed unrelated party.
        let eval = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true,
            relationship: K2RelationshipAndFactsInput(),  // unknown — the default
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(eval.vat.decision, .notEligible, "unknown must close the VAT branch")
        XCTAssertTrue(eval.vat.relatedPartyBasis == nil || eval.vat.relatedPartyBasis == .unknown)
        XCTAssertTrue(eval.missingPrerequisites.contains { $0.contains("nærstående") || $0.contains("Nærstående") })
        // Accounting stays open with the accounting-only path
        XCTAssertEqual(eval.accounting.decision, .eligible)
        // The stored basis marks attestation so the case list can trust it
        XCTAssertFalse(eval.vat.relationshipAttested == true && eval.vat.relatedPartyBasis != nil && eval.vat.relatedPartyBasis != .unknown)
    }

    func testFixA_ConfirmedUnrelatedRequiresItsOwnBasisText() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)

        // Empty ownership rationale: rejected, VAT closed, never silently confirmed
        let noBasis = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "   "),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(noBasis.vat.decision, .notEligible)
        XCTAssertTrue(noBasis.vat.relatedPartyBasis == nil || noBasis.vat.relatedPartyBasis == .unknown)

        // A real attested basis keeps the unrelated path open
        let attested = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(attested.vat.decision, .eligible)
        XCTAssertEqual(attested.vat.relationshipAttested, true)
    }

    // MARK: - FIX-B (K2-F02 / K2-F13): idempotent recovery + persisted attestation

    func testFixB_RecoveryIdempotentReplayAndAttestationPersisted() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)
        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [syntheticBilag], state: &state
        )
        let badCase = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "fixb-writeoff", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [syntheticBilag], state: &state
        ).updatedCase

        // Work's probe: same key, same payload submitted TWICE — exactly one journal.
        let first = try BadDebtEngine.recordRecovery(
            caseID: badCase.id, idempotencyKey: "fixb-recovery-1",
            amountOre: 50_000, on: "2026-08-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        let second = try BadDebtEngine.recordRecovery(
            caseID: badCase.id, idempotencyKey: "fixb-recovery-1",
            amountOre: 50_000, on: "2026-08-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        XCTAssertEqual(first.updatedCase.id, second.updatedCase.id)
        guard let fixbCase = state.badDebtCases.first else { return XCTFail("case missing") }
        XCTAssertEqual(fixbCase.recoveryJournalIDs.count, 1)
        XCTAssertEqual(fixbCase.recoveredOre, 50_000)
        // Attestation persisted (F13)
        XCTAssertEqual(fixbCase.recoveryAttestations.count, 1)
        XCTAssertEqual(fixbCase.recoveryAttestations.first?.declaredBy, "Anna")
        XCTAssertEqual(fixbCase.recoveryAttestations.first?.reviewedBy, "Bjørn")
        XCTAssertEqual(fixbCase.recoveryAttestations.first?.amountOre, 50_000)

        // Same key + DIFFERENT payload: rejected
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(
            caseID: badCase.id, idempotencyKey: "fixb-recovery-1",
            amountOre: 10_000, on: "2026-08-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))

        // Two real recoveries with different keys: two journals
        _ = try BadDebtEngine.recordRecovery(
            caseID: badCase.id, idempotencyKey: "fixb-recovery-2",
            amountOre: 20_000, on: "2026-09-01", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state)
        let fixbCase2 = try XCTUnwrap(state.badDebtCases.first)
        XCTAssertEqual(fixbCase2.recoveryJournalIDs.count, 2)
        XCTAssertEqual(fixbCase2.recoveredOre, 70_000)

        // Missing idempotency key: rejected
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(
            caseID: badCase.id, idempotencyKey: "  ",
            amountOre: 10_000, on: "2026-09-02", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))
        // Stale revision: rejected without mutation
        let revisionBefore = state.revision
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(
            caseID: badCase.id, idempotencyKey: "fixb-recovery-3", expectedRevision: revisionBefore + 5,
            amountOre: 10_000, on: "2026-09-02", bankAccount: "1920",
            declaredBy: "Anna", reviewedBy: "Bjørn", state: &state))
        XCTAssertEqual(state.badDebtCases.first?.recoveryJournalIDs.count, 2)
    }

    // MARK: - FIX-C (K2-F03): 24-month clock from the attested invoicing basis

    func testFixC_ClockStartsFromAttestedShouldHaveBeenInvoicedDate() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2024-01-01"
        // Work's probe: should-have-been invoiced 2024-01-01, actually issued 2026-01-10,
        // related, loss 2026-10-01. The clock starts at the ATTESTED date → expired.
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-10", state: &state)
        try zeroSecurity(invoiceID: invoice.id, on: "2026-01-10", state: &state)

        let relationship = K2RelationshipAndFactsInput(
            relationshipStatus: .related, invoicingBasis: .shouldHaveBeen,
            invoicedOnAttested: "2024-01-01",
            invoicedOnEvidence: [syntheticBilag], invoicedOnReviewer: "Bjørn")
        let eval = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-10-01",
            factsEstablishedOn: "2026-10-01", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relationship,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(eval.vat.decision, .notEligible, "24 months from 2024-01-01 expired at 2026-01-01; loss at 2026-10-01 is out of time")
        XCTAssertEqual(eval.vat.shouldHaveBeenInvoicedOn, "2024-01-01")
        XCTAssertEqual(eval.relatedPartyCutoff?.isExpired, true)
        XCTAssertEqual(eval.relatedPartyCutoff?.vatInvoicedDate, "2024-01-01")

        // A related claim with NO answered invoicing basis: VAT branch closed (no silent issuedOn default)
        let noBasis = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-10-01",
            factsEstablishedOn: "2026-10-01", ground: .insolvencyProceedings,
            insolvencyDocumented: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .related),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(noBasis.vat.decision, .notEligible)
        XCTAssertTrue(noBasis.missingPrerequisites.contains { $0.contains("faktureringsgrunnlag") || $0.contains("Faktureringsgrunnlaget") || $0.contains("skulle vært fakturert") })

        // Issued basis within time: eligible (issued 2026-01-10 + 24m = 2028-01-10)
        let issued = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-10-01",
            factsEstablishedOn: "2026-10-01", ground: .insolvencyProceedings,
            insolvencyDocumented: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .related, invoicingBasis: .issued),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(issued.vat.decision, .eligible)
        XCTAssertEqual(issued.relatedPartyCutoff?.vatInvoicedDate, "2026-01-10")
    }

    // MARK: - FIX-D (K2-F04): no 3-reminder inference

    func testFixD_ThreeRemindersAloneDoNotDocumentCollectionActivity() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-15", state: &state)
        try zeroSecurity(invoiceID: invoice.id, on: "2026-01-15", state: &state)
        // Three documented reminders after due date (2026-01-29)
        for (i, day) in ["2026-03-01", "2026-04-01", "2026-05-01"].enumerated() {
            _ = try BadDebtEngine.recordCollectionReminder(
                invoiceID: invoice.id, sentOn: day, recordedOn: day,
                evidence: [syntheticBilag], note: "Purring \(i + 1)",
                reviewer: "Kontrollør B", reviewerRole: "Autorisert regnskapsfører",
                attestationStatement: "Sendt", state: &state)
        }

        // Ground b, facts 2026-08-01 (> 6 months), 3 reminders, but NO attested
        // collection activity / interval review: VAT must NOT be eligible.
        let bare = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-08-01",
            factsEstablishedOn: "2026-08-01", ground: .sixMonthsThreeReminders,
            relationship: relUnrelated,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Tre purringer", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(bare.vat.decision, .notEligible)
        XCTAssertTrue(bare.missingPrerequisites.contains { $0.contains("intervall") || $0.contains("Intervall") || $0.contains("innkrevingsaktivitet") })

        // With the separately attested interval review: eligible
        let withReview = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-08-01",
            factsEstablishedOn: "2026-08-01", ground: .sixMonthsThreeReminders,
            collectionActivityDocumented: true,
            relationship: K2RelationshipAndFactsInput(
                relationshipStatus: .confirmedUnrelated,
                relatedPartyBasisText: "Egen attestasjon: ikke nærstående",
                intervalReviewReviewer: "Kontrollør C",
                intervalReviewReviewedOn: "2026-08-01",
                intervalReviewRationale: "Purringer sendt med ca. én måneds mellomrom; ingen ytterligere innkreving var aktuell for debitor uten inntekt."),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Tre purringer med normale mellomrom", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(withReview.vat.decision, .eligible)
        XCTAssertEqual(withReview.vat.collectionActivityDocumented, true)
        XCTAssertNotNil(withReview.vat.intervalReview)
    }

    // MARK: - FIX-E (K2-F08): preview token binds the commit

    func testFixE_StaleOrMissingPreviewTokenIsRejected() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)

        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: &state
        )
        XCTAssertFalse(preview.payloadToken.isEmpty)
        // FIX2-B: the receipt is valid for the revision its own commit persists.
        XCTAssertEqual(preview.stateRevision, state.revision + 1)

        let base: [String: Any] = [
            "key": "fixe-1", "company": state.company.organizationNumber]

        // Missing/empty token: rejected before any mutation
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: base["key"] as! String, expectedRevision: state.revision,
            companyOrganizationNumber: base["company"] as! String,
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            previewReceiptID: UUID(),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs",
            evidencePaths: [syntheticBilag], state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)

        // Work's probe: preview 1 250,00 kr then submit 500,00 kr with the OLD
        // token — the mismatch is rejected.
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "fixe-2", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 50_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs",
            evidencePaths: [syntheticBilag], state: &state))
        XCTAssertEqual(state.badDebtCases.count, 0)

        // The correct token for the changed payload succeeds
        let newPreview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: 50_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: &state
        )
        _ = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "fixe-2", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 50_000, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            previewReceiptID: try XCTUnwrap(newPreview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs",
            evidencePaths: [syntheticBilag], state: &state)
        XCTAssertEqual(state.badDebtCases.count, 1)
        XCTAssertEqual(state.badDebtCases[0].writtenOffOre, 50_000)
    }

    // MARK: - FIX-F (K2-F09): tax fact no longer defaults

    func testFixF_ClaimedTaxYearHasNoDefault() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)
        let eval = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: nil, claimedTaxYear: nil,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertNil(eval.incomeTax.deductionActuallyClaimed)
        XCTAssertNil(eval.incomeTax.deductionTaxYear, "no year is invented when the fact is not recorded")
        XCTAssertNil(eval.incomeTax.deductionClaimAttested)

        // Explicit fact: recorded and attested
        let claimed = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-06-10",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            actuallyClaimedTax: true, claimedTaxYear: 2027,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(claimed.incomeTax.deductionActuallyClaimed, true)
        XCTAssertEqual(claimed.incomeTax.deductionTaxYear, 2027)
        XCTAssertEqual(claimed.incomeTax.deductionClaimAttested, true)
    }

    // MARK: - FIX-H (K1-F05): a period containing an allocation can be approved

    func testFixH_PeriodWithAllocationApprovesAndSurvivesReload() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FixH-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let repo = try LocalRepository(directory: tempDir)
        var state = try repo.load()
        var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
        company.address = "Testveien 1"; company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        state.vatSettings.enabled = true; state.vatSettings.registered = true; state.vatSettings.registrationDate = "2026-01-01"
        var customer = Customer(); customer.name = "Synthetic Customer A"; customer.organizationNumber = "987654325"
        customer.address = "Kundegata 10"; customer.postalCode = "0160"; customer.city = "Oslo"
        try LedgerEngine.saveCustomer(customer, state: &state)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-02-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-02-01", state: &state)
        let ev = try writeSyntheticBilag(in: tempDir, relativePath: "Bilag/00000000-0000-0000-0000-000000000902.pdf")
        let receipt = try LedgerEngine.postFreeEntry(
            date: "2026-02-02", memo: "Innbetaling", reference: "FIXH-1",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [ev], state: &state)
        _ = try LedgerEngine.attributePosting(
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            counterpartyID: invoice.buyer.id, sourceReference: "FIXH-1", eventType: "receipt",
            provenance: "userVerified", evidencePaths: [ev], verified: true, state: &state)
        // FIX2-C: journals first — a settlement event anchors to the ledger
        // as persisted BEFORE its own transaction.
        state = try repo.commit(state)
        // Allocation inside term 1 (2026-01-01…02-28) — Work's probe scenario
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            amountOre: 100_000, effectiveDate: "2026-02-05", evidencePaths: [ev], state: &state)
        state = try repo.commit(state)

        // Approve the period that contains the allocation: must succeed now
        _ = try VATEngine.review(period: VATPeriod(year: 2026, term: 1), today: "2026-03-05", state: &state)
        _ = try VATEngine.approve(period: VATPeriod(year: 2026, term: 1), today: "2026-03-05", state: &state)
        state = try repo.commit(state)
        var reloaded = try repo.load()
        XCTAssertEqual(reloaded.vatSettlements.first?.status, .approved, "approval survives reload (FIX-H)")

        // NEW events into the now-locked period are still rejected at the command layer
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            amountOre: 10_000, effectiveDate: "2026-02-10", evidencePaths: [ev], state: &reloaded))
        XCTAssertEqual(reloaded.journal.count, state.journal.count)
    }

    // MARK: - FIX-I (K1-F06): forged sequence/anchor on a new event is rejected

    func testFixI_ForgedSequenceAndAnchorOnNewEventRejected() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FixI-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let repo = try LocalRepository(directory: tempDir)
        var state = try repo.load()
        var company = Company(); company.name = "TestBed AS"; company.organizationNumber = "123456785"
        company.address = "Testveien 1"; company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        state.vatSettings.enabled = true; state.vatSettings.registered = true; state.vatSettings.registrationDate = "2026-01-01"
        var customer = Customer(); customer.name = "Synthetic Customer A"; customer.organizationNumber = "987654325"
        customer.address = "Kundegata 10"; customer.postalCode = "0160"; customer.city = "Oslo"
        try LedgerEngine.saveCustomer(customer, state: &state)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-03-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-03-01", state: &state)
        let ev = try writeSyntheticBilag(in: tempDir, relativePath: "Bilag/00000000-0000-0000-0000-000000000903.pdf")
        let receipt = try LedgerEngine.postFreeEntry(
            date: "2026-03-02", memo: "Innbetaling", reference: "FIXI-1",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [ev], state: &state)
        _ = try LedgerEngine.attributePosting(
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            counterpartyID: invoice.buyer.id, sourceReference: "FIXI-1", eventType: "receipt",
            provenance: "userVerified", evidencePaths: [ev], verified: true, state: &state)
        state = try repo.commit(state)

        // Forge the sequence of the FIRST new event (anchor 0 / 99999 both rejected)
        for forged in [0, 99_999] {
            var candidate = state
            candidate.openItemAllocations.append(OpenItemAllocation(
                id: UUID(), idempotencyKey: UUID(), companyOrganizationNumber: state.company.organizationNumber,
                openItemKind: .invoice, openItemID: invoice.id,
                source: PostingReference(journalID: receipt.id, postingIndex: 1),
                amountOre: 40_000, effectiveDate: "2026-03-05",
                counterpartyID: invoice.buyer.id, evidencePaths: [ev],
                settlementSequence: forged, anchoredVoucherNumber: 0))
            XCTAssertThrowsError(try repo.commit(candidate),
                "forged sequence \(forged) and anchor 0 must both be rejected (FIX-I)")
        }
        // A real journal number as anchor with the DERIVED sequence is accepted
        var ok = state
        ok.openItemAllocations.append(OpenItemAllocation(
            id: UUID(), idempotencyKey: UUID(), companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice, openItemID: invoice.id,
            source: PostingReference(journalID: receipt.id, postingIndex: 1),
            amountOre: 40_000, effectiveDate: "2026-03-05",
            counterpartyID: invoice.buyer.id, evidencePaths: [ev],
            settlementSequence: state.nextSettlementSequence, anchoredVoucherNumber: receipt.number))
        ok = try repo.commit(ok)
        XCTAssertEqual(ok.openItemAllocations.count, 1)
        XCTAssertEqual(ok.openItemAllocations[0].anchoredVoucherNumber, receipt.number)
    }

    // MARK: - FIX-J (SAFT-F07): no empty <Suppliers/> container

    func testFixJ_NoEmptyOptionalContainersInSAFTExport() throws {
        var state = try preparedLedger(vat: true)
        state.suppliers = []
        state.customers = []
        let xml = SAFTExporter.export(state: state, year: 2026)
        XCTAssertFalse(xml.contains("<Suppliers>"), "the optional Suppliers container is omitted when empty")
        XCTAssertFalse(xml.contains("<Customers>"), "the optional Customers container is omitted when empty")

        // With a supplier present the container and its record appear
        state.suppliers = [Supplier(name: "Synthetic Supplier S", organizationNumber: "876543214",
            address: "Leverandørveien 5", postalCode: "5000", city: "Bergen")]
        let xml2 = SAFTExporter.export(state: state, year: 2026)
        XCTAssertTrue(xml2.contains("<Suppliers>"))
        XCTAssertTrue(xml2.contains("Synthetic Supplier S"))
    }

    // MARK: - FIX-L: reopenApproved rejects a bad-debt journal before any mutation

    func testFixL_ReopenApprovedRejectsBadDebtJournalSource() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let invoice = try invoiceFixture(state: &state, on: "2026-03-10")
        try zeroSecurity(invoiceID: invoice.id, on: "2026-03-10", state: &state)
        // A genuine write-off journal
        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-03-15",
            factsEstablishedOn: "2026-03-15", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs", evidencePaths: [syntheticBilag], state: &state
        )
        _ = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "fixl-1", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: invoice.totalOre, on: "2026-03-15",
            factsEstablishedOn: "2026-03-15", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: relUnrelated,
            previewReceiptID: try XCTUnwrap(preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs",
            evidencePaths: [syntheticBilag], state: &state)

        // Forge: point a draft settlement's journalID at the bad-debt journal, approve,
        // then try to reopen — the operation-level guard fires before any mutation.
        let badDebtJournal = try XCTUnwrap(state.journal.first { $0.source == .badDebtWriteOff })
        var settlement = VATSettlement(period: VATPeriod(year: 2026, term: 2))
        settlement.status = .approved
        settlement.approvedOn = "2026-06-01"
        settlement.journalID = badDebtJournal.id
        state.vatSettlements.append(settlement)
        let journalsBefore = state.journal.count
        XCTAssertThrowsError(try VATEngine.reopenApproved(
            period: VATPeriod(year: 2026, term: 2), reason: "test", on: "2026-06-05", state: &state))
        XCTAssertEqual(state.journal.count, journalsBefore, "no reversal journal was created (no mutation)")
        XCTAssertEqual(state.vatSettlements.last?.status, .approved, "settlement untouched")
    }
}
