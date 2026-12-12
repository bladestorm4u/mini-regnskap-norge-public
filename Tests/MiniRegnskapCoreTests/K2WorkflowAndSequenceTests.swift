import Foundation
import XCTest
@testable import MiniRegnskapCore

final class K2WorkflowAndSequenceTests: XCTestCase {
    private let syntheticBilag = "Bilag/00000000-0000-0000-0000-000000000001.pdf"

    private func writeSyntheticBilag(in dir: URL, relativePath: String) throws -> String {
        let fileURL = dir.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data("Synthetic K2 Evidence \(relativePath)".utf8)
        try data.write(to: fileURL)
        return relativePath
    }

    // MARK: - AG-2: Bad-Debt Write-Off Reversal Preserving VAT Specification (ROUND2-2 / CLOSURE-01)

    func testBadDebtWriteOffReversalPreservesTapPaKravSpecificationAndRestoresReceivable() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-15", state: &state)
        XCTAssertEqual(invoice.totalOre, 125_000)

        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: invoice.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-03-10", recordedOn: "2026-03-10",
            evidence: [syntheticBilag], note: "Kontrollert 0 kr sikkerhet",
            reviewer: "Kontrollør B", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet registrert", state: &state
        )

        let accounting = BadDebtEngine.evaluateAccountingLoss(
            evidence: [syntheticBilag], note: "Konkurs åpnet", asOf: "2026-03-15",
            invoice: invoice, factsEstablishedOn: "2026-03-15"
        )
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(
            finallyLostDocumented: true, relatedParty: false, actuallyClaimed: true,
            claimedTaxYear: 2026, evidence: [syntheticBilag], asOf: "2026-03-15"
        )
        let vat = BadDebtEngine.evaluateVATAdjustment(
            invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            securedAmountOre: 0, vatInvoicedDate: invoice.issuedOn, vatPeriodYear: 2026,
            factsEstablishedOn: "2026-03-15", evidence: [syntheticBilag], asOf: "2026-03-15"
        )
        let writtenOff = try BadDebtEngine.writeOff(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-03-15",
            accounting: accounting, incomeTax: tax, vat: vat,
            attachmentPaths: [syntheticBilag], state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)

        // Same declarant and reviewer must fail closed
        XCTAssertThrowsError(try BadDebtEngine.reverseWriteOff(
            caseID: writtenOff.id, on: "2026-05-10", reason: "Feilaktig tapsført faktura",
            declaredBy: "Anna", reviewedBy: "anna", evidencePaths: [syntheticBilag], state: &state
        ))

        // Reverse in term 3 (2026-05-10) after write-off in term 2 (2026-03-15)
        let reversedCase = try BadDebtEngine.reverseWriteOff(
            caseID: writtenOff.id, on: "2026-05-10", reason: "Feilaktig tapsført faktura",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag], state: &state
        )
        XCTAssertTrue(BadDebtEngine.isWriteOffReversed(reversedCase, in: state))
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-04-01"), 0)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-05-10"), 125_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)
        XCTAssertEqual(BadDebtEngine.totalWrittenOff(invoiceID: invoice.id, state: state), 0)

        let revJournalID = try XCTUnwrap(reversedCase.writeOffReversalJournalID)
        let revEntry = try XCTUnwrap(state.journal.first { $0.id == revJournalID })
        XCTAssertEqual(revEntry.reversesID, writtenOff.writeOffJournalID)
        XCTAssertEqual(revEntry.source, .badDebtWriteOff)
        XCTAssertEqual(revEntry.sourceID, writtenOff.id)
        XCTAssertEqual(revEntry.postings, [
            Posting(account: "7830", amountOre: -100_000),
            Posting(account: "2700", amountOre: -25_000),
            Posting(account: "1500", amountOre: 125_000)
        ])
        XCTAssertEqual(revEntry.vat, [
            VATBreakdown(code: .input25, baseOre: 100_000, taxOre: 25_000, specification: VATSpecification.tapPaKrav)
        ])

        // Term 3 VAT report must carry tapPåKrav with positive amount and mandatory DFØ remark, and pass v2 settlement approval
        let term3Report = try VATEngine.report(period: VATPeriod(year: 2026, term: 3), state: state)
        let tapRow = try XCTUnwrap(term3Report.rows.first { $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(tapRow.code, .input25)
        XCTAssertEqual(tapRow.taxOre, 25_000)
        XCTAssertNotNil(tapRow.remark)
        _ = try VATEngine.review(period: VATPeriod(year: 2026, term: 3), today: "2026-07-05", state: &state)
        _ = try VATEngine.approve(period: VATPeriod(year: 2026, term: 3), today: "2026-07-05", state: &state)

        // Reversing twice must fail closed
        XCTAssertThrowsError(try BadDebtEngine.reverseWriteOff(
            caseID: writtenOff.id, on: "2026-05-12", reason: "Dobbel reversering",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag], state: &state
        ))

        // Recovery on a reversed write-off must fail closed
        XCTAssertThrowsError(try BadDebtEngine.recordRecovery(
            caseID: writtenOff.id, idempotencyKey: "idem-k2-rev-blocked", amountOre: 10_000, on: "2026-05-15", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state
        ))
    }

    func testBadDebtWriteOffReversalBlockedWhenRecoveryExists() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-15", state: &state)

        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: invoice.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-03-10", recordedOn: "2026-03-10",
            evidence: [syntheticBilag], note: "Kontrollert 0 kr sikkerhet",
            reviewer: "Kontrollør B", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet registrert", state: &state
        )
        let accounting = BadDebtEngine.evaluateAccountingLoss(
            evidence: [syntheticBilag], note: "Konkurs", asOf: "2026-03-15",
            invoice: invoice, factsEstablishedOn: "2026-03-15"
        )
        let tax = BadDebtEngine.evaluateIncomeTaxDeduction(
            finallyLostDocumented: true, relatedParty: false, actuallyClaimed: true,
            claimedTaxYear: 2026, evidence: [syntheticBilag], asOf: "2026-03-15"
        )
        let vat = BadDebtEngine.evaluateVATAdjustment(
            invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            securedAmountOre: 0, vatInvoicedDate: invoice.issuedOn, vatPeriodYear: 2026,
            factsEstablishedOn: "2026-03-15", evidence: [syntheticBilag], asOf: "2026-03-15"
        )
        let writtenOff = try BadDebtEngine.writeOff(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-03-15",
            accounting: accounting, incomeTax: tax, vat: vat,
            attachmentPaths: [syntheticBilag], state: &state
        )
        _ = try BadDebtEngine.recordRecovery(
            caseID: writtenOff.id, idempotencyKey: "idem-k2-rev-exists", amountOre: 25_000, on: "2026-04-01", bankAccount: "1920", declaredBy: "Anna", reviewedBy: "Bjørn", state: &state
        )

        let before = try canonicalEncode(state)
        XCTAssertThrowsError(try BadDebtEngine.reverseWriteOff(
            caseID: writtenOff.id, on: "2026-04-10", reason: "Forsøk etter delvis innbetaling",
            declaredBy: "Anna", reviewedBy: "Bjørn", evidencePaths: [syntheticBilag], state: &state
        )) { error in
            XCTAssertTrue(String(describing: error).lowercased().contains("innbetaling"), "\(error)")
        }
        XCTAssertEqual(try canonicalEncode(state), before)
    }

    // MARK: - AG-4: Monotonic Settlement Event Sequence (ROUND2-5 / CLOSURE-02)

    func testSettlementEventSequenceMonotonicitySameDayOrderAndLegacyCompatibility() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, price: 100_000, date: "2026-05-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-05-01", state: &state)
        let receipt = try LedgerEngine.postFreeEntry(
            date: "2026-05-05", memo: "Uallokert innbetaling",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [syntheticBilag], state: &state
        )
        let ref = PostingReference(journalID: receipt.id, postingIndex: 1)
        _ = try LedgerEngine.attributePosting(
            source: ref, counterpartyID: invoice.buyer.id, sourceReference: "Ref-1",
            evidencePaths: [syntheticBilag], verified: true, state: &state
        )

        // Same day: 1) Allocate 100_000 -> 2) Unlink 100_000 -> 3) Record payment 100_000
        var validSameDay = state
        let alloc1 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: ref,
            amountOre: 100_000, effectiveDate: "2026-05-10", evidencePaths: [syntheticBilag], state: &validSameDay
        )
        let unlink1 = try LedgerEngine.unlinkAllocation(
            allocationID: alloc1.id, effectiveDate: "2026-05-10", reason: "Feilkoblet",
            evidencePaths: [syntheticBilag], state: &validSameDay
        )
        let payment1 = try LedgerEngine.recordPayment(
            invoiceID: invoice.id, on: "2026-05-10", amountOre: 100_000, account: "1920", state: &validSameDay
        )
        XCTAssertEqual(alloc1.settlementSequence, 1)
        XCTAssertEqual(unlink1.settlementSequence, 2)
        XCTAssertLessThan(try XCTUnwrap(unlink1.anchoredVoucherNumber), validSameDay.journal.first { $0.id == payment1.journalID }!.number)
        XCTAssertNoThrow(try LedgerEngine.validate(validSameDay))

        // Forged order on same day: Allocation (seq 1, anchor 2) -> Payment (voucher #3) -> Unlink (seq 2, anchor 3)
        // Here payment #3 occurs BEFORE the unlink (anchor 3), so at voucher #3 the balance would be -100_000 -> must fail closed!
        var forgedOrder = validSameDay
        var tamperedUnlink = unlink1
        tamperedUnlink.anchoredVoucherNumber = validSameDay.journal.first { $0.id == payment1.journalID }!.number
        forgedOrder.openItemAllocationUnlinks = [tamperedUnlink]
        XCTAssertThrowsError(try LedgerEngine.validate(forgedOrder))

        // Legacy unsequenced same-day allocation + unlink + payment is ambiguous and must fail closed
        var legacyAmbiguous = validSameDay
        var unseqAlloc = alloc1
        unseqAlloc.settlementSequence = nil
        unseqAlloc.anchoredVoucherNumber = nil
        var unseqUnlink = unlink1
        unseqUnlink.settlementSequence = nil
        unseqUnlink.anchoredVoucherNumber = nil
        legacyAmbiguous.openItemAllocations = [unseqAlloc]
        legacyAmbiguous.openItemAllocationUnlinks = [unseqUnlink]
        XCTAssertThrowsError(try LedgerEngine.validate(legacyAmbiguous))
    }

    // MARK: - AG-1: Complete K2 Workflow (Evaluate / Preview / Commit, Inability Branch, Related-Party 24m Cutoff, Chronology)

    func testK2WorkflowEvaluatePreviewCommitAndIdempotency() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-15", state: &state)

        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: invoice.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-02-01", recordedOn: "2026-02-01",
            evidence: [syntheticBilag], note: "Sikkerhet sjekket",
            reviewer: "Kontrollør B", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet registrert", state: &state
        )

        // 1. Commercial goodwill waiver inquiry routes user to K1 7835 and does not qualify as K2 inability loss
        let relUnrelated = K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående")
        let goodwillEval = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-01",
            factsEstablishedOn: "2026-06-01", ground: .debtRemissionOrComposition,
            isInabilityOrAccordWaiver: false, isCommercialGoodwillWaiver: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"), declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Kommersiell rabatt i etterkant", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(goodwillEval.accounting.decision, .ineligible)
        XCTAssertEqual(goodwillEval.vat.decision, .ineligible)
        XCTAssertTrue(goodwillEval.commercialWaiverGuidance7835?.contains("7835") == true)

        // 2. Ground b (sixMonthsThreeReminders) fails when factsEstablishedOn < 6 months after due date or < 3 reminders
        let prematureGroundB = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-01",
            factsEstablishedOn: "2026-05-01", ground: .sixMonthsThreeReminders,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"), declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "For tidlig konstatering", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(prematureGroundB.vat.decision, .ineligible)
        XCTAssertTrue(prematureGroundB.missingPrerequisites.contains { $0.contains("6 måneder") || $0.contains("3") })

        // 3. Related-party 24-month cutoff (CLOSURE-05):
        // Invoice issued 2026-01-15 -> cutoff deadline is 2028-01-15.
        // Approaching expiry at 2027-12-20 (26 days remaining): eligible with warning.
        let nearExpiryEval = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2027-12-20",
            factsEstablishedOn: "2027-12-20", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .related, invoicingBasis: .issued),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs innen 24-mnd avskjæringsfrist", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(nearExpiryEval.vat.decision, .eligible)
        XCTAssertEqual(nearExpiryEval.relatedPartyCutoff?.deadlineDate, "2028-01-15")
        XCTAssertEqual(nearExpiryEval.relatedPartyCutoff?.isApproachingExpiry, true)
        XCTAssertEqual(nearExpiryEval.relatedPartyCutoff?.isExpired, false)

        // Expired at 2028-02-01 (> 24 months): MVA permanently locked, while non-MVA accounting path stays eligible!
        let expiredEval = try BadDebtEngine.evaluateWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2028-02-01",
            factsEstablishedOn: "2028-02-01", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .related, invoicingBasis: .issued),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Etter 24-mnd avskjæringsfrist", evidencePaths: [syntheticBilag], state: state
        )
        XCTAssertEqual(expiredEval.accounting.decision, .eligible)
        XCTAssertEqual(expiredEval.vat.decision, .ineligible)
        XCTAssertEqual(expiredEval.relatedPartyCutoff?.isExpired, true)

        // 4. Inability / akkord branch: preview does not mutate state, commit books once and is idempotent on idempotencyKey
        let beforePreview = try canonicalEncode(state)
        let preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .debtRemissionOrComposition,
            remissionOrCompositionDocumented: true, isInabilityOrAccordWaiver: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"), finallyLostDocumented: true, actuallyClaimedTax: true,
            claimedTaxYear: 2026, declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Offentlig gjeldsforhandling / manglende betalingsevne dokumentert",
            evidencePaths: [syntheticBilag], state: &state
        )
        // FIX3-F (F29): Restore deep-state equality comparison.
        // The ONLY allowed delta in Core preview is the single persisted preview receipt.
        // Every other part of LedgerState (journal, cases, balances, attestation registries, unlinks, counters, revision)
        // must remain strictly identical to beforePreview.
        let decodedBefore = try JSONDecoder().decode(LedgerState.self, from: beforePreview)
        var normalizedAfter = state
        normalizedAfter.writeOffPreviewReceipts = decodedBefore.writeOffPreviewReceipts
        XCTAssertEqual(normalizedAfter, decodedBefore, "Deep-state equality must hold outside of allowlisted preview receipt delta")
        XCTAssertEqual(state.writeOffPreviewReceipts.count, decodedBefore.writeOffPreviewReceipts.count + 1)
        XCTAssertEqual(state.revision, decodedBefore.revision)
        XCTAssertEqual(state.writeOffPreviewReceipts.first?.id, preview.previewReceiptID)
        XCTAssertEqual(state.badDebtCases.count, 0)
        XCTAssertEqual(preview.evaluation.accounting.decision, .eligible)
        XCTAssertEqual(preview.evaluation.incomeTax.decision, .eligible)
        XCTAssertEqual(preview.evaluation.vat.decision, .eligible)
        XCTAssertEqual(preview.expectedPostings, [
            Posting(account: "7830", amountOre: 100_000),
            Posting(account: "2700", amountOre: 25_000),
            Posting(account: "1500", amountOre: -125_000)
        ])
        XCTAssertEqual(preview.expectedVATBreakdowns, [
            VATBreakdown(code: .input25, baseOre: -100_000, taxOre: -25_000, specification: VATSpecification.tapPaKrav)
        ])

        // Commit with stale revision must fail closed
        XCTAssertThrowsError(try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "idem-k2-1", expectedRevision: state.revision + 99,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .debtRemissionOrComposition,
            remissionOrCompositionDocumented: true, isInabilityOrAccordWaiver: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"), finallyLostDocumented: true, actuallyClaimedTax: true,
            claimedTaxYear: 2026, previewReceiptID: UUID(), declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Offentlig gjeldsforhandling / manglende betalingsevne dokumentert",
            evidencePaths: [syntheticBilag], state: &state
        ))

        // FIX2-B: the commit must carry the RECEIPT Core issued with the
        // preview above — a hand-built token is no longer a valid path.
        let committed = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "idem-k2-1", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .debtRemissionOrComposition,
            remissionOrCompositionDocumented: true, isInabilityOrAccordWaiver: true,
            relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"), finallyLostDocumented: true, actuallyClaimedTax: true,
            claimedTaxYear: 2026, previewReceiptID: try XCTUnwrap(preview.previewReceiptID), declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Offentlig gjeldsforhandling / manglende betalingsevne dokumentert",
            evidencePaths: [syntheticBilag], state: &state
        )
        XCTAssertEqual(state.badDebtCases.count, 1)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)

        // Idempotent replay with same idempotencyKey returns existing case without booking twice
        let replayed = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "idem-k2-1", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .debtRemissionOrComposition,
            remissionOrCompositionDocumented: true, isInabilityOrAccordWaiver: true,
            relationship: relUnrelated, finallyLostDocumented: true, actuallyClaimedTax: true,
            claimedTaxYear: 2026, previewReceiptID: try XCTUnwrap(preview.previewReceiptID), declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Offentlig gjeldsforhandling / manglende betalingsevne dokumentert",
            evidencePaths: [syntheticBilag], state: &state
        )
        XCTAssertEqual(replayed.updatedCase.id, committed.updatedCase.id)
        XCTAssertEqual(state.badDebtCases.count, 1)
    }

    // MARK: - AG-3: VAT-01 Full Cycle + Cross-Period Booking (ROUND2-3)

    func testVAT01FullCycleReloadSupersedeTamperAndCrossPeriodBooking() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("K2VAT01-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repo = try LocalRepository(directory: tempDir)
        let initialLoaded = try repo.load()
        var state = try preparedLedger(vat: true)
        state.revision = initialLoaded.revision
        state.vatSettings.registrationDate = "2025-01-01"
        let ev1 = try writeSyntheticBilag(in: tempDir, relativePath: "Bilag/00000000-0000-0000-0000-000000000101.pdf")
        let ev2 = try writeSyntheticBilag(in: tempDir, relativePath: "Bilag/00000000-0000-0000-0000-000000000102.pdf")

        // Issue invoice in 2026-T2 (2026-03-10), then strip vatPeriod from original journal to simulate legacy unstamped invoice
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-03-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-03-10", state: &state)
        let origIdx = try XCTUnwrap(state.journal.firstIndex { $0.source == .invoice && $0.sourceID == invoice.id })
        let origEntry = state.journal[origIdx]
        state.journal[origIdx] = JournalEntry(
            id: origEntry.id, number: origEntry.number, date: origEntry.date, memo: origEntry.memo,
            reference: origEntry.reference, postings: origEntry.postings, attachmentPaths: origEntry.attachmentPaths,
            source: origEntry.source, sourceID: origEntry.sourceID, reversesID: origEntry.reversesID,
            vat: origEntry.vat, vatPeriod: nil
        )

        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: invoice.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-04-01", recordedOn: "2026-04-01",
            evidence: [ev1], note: "Sikkerhet 0 kr",
            reviewer: "Kontrollør B", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet", state: &state
        )
        state = try repo.commit(state)
        state = try repo.load()

        // Same declarant/reviewer must fail closed even with attached file
        XCTAssertThrowsError(try BadDebtEngine.recordManualVATOriginVerification(
            invoiceID: invoice.id, verifiedPeriod: VATPeriod(year: 2026, term: 2),
            verifiedInvoicedOn: "2026-03-10", declaredBy: "Anna", reviewedBy: "Anna",
            evidence: [ev1], rationale: "Samme person", recordedOn: "2026-04-05", state: &state
        ))

        // Wrong-company ManualVATOriginVerification must fail closed at commit
        var wrongCompanyState = state
        wrongCompanyState.manualVATOriginVerifications.append(ManualVATOriginVerification(
            invoiceID: invoice.id,
            journalID: origEntry.id,
            companyOrganizationNumber: "888888888",
            year: 2026,
            term: 2,
            declaredBy: "Anna",
            reviewedBy: "Bjørn",
            reviewedOn: "2026-04-05",
            evidencePaths: [ev1],
            rationale: "Feil selskap"
        ))
        XCTAssertThrowsError(try repo.commit(wrongCompanyState))

        // Record first ManualVATOriginVerification for 2026-T2
        let v1 = try BadDebtEngine.recordManualVATOriginVerification(
            invoiceID: invoice.id, verifiedPeriod: VATPeriod(year: 2026, term: 2),
            verifiedInvoicedOn: "2026-03-10", declaredBy: "Anna", reviewedBy: "Bjørn",
            evidence: [ev1], rationale: "Kontrollert mot innlevert mva-melding T2",
            recordedOn: "2026-04-05", state: &state
        )
        state = try repo.commit(state)

        // Reload from disk and verify original journal is still NOT re-stamped
        var reloaded = try repo.load()
        XCTAssertNil(reloaded.journal.first { $0.id == origEntry.id }?.vatPeriod)

        // Supersede with a new ManualVATOriginVerification pointing to Cross-Period Y = 2026-T1 (where journal date is in T2!)
        let v2 = try BadDebtEngine.recordManualVATOriginVerification(
            invoiceID: invoice.id, verifiedPeriod: VATPeriod(year: 2026, term: 1),
            verifiedInvoicedOn: "2026-02-28", declaredBy: "Anna", reviewedBy: "Bjørn",
            evidence: [ev2], rationale: "Korrigert: opprinnelig innberettet i T1",
            recordedOn: "2026-04-06", supersedesID: v1.id, state: &reloaded
        )
        reloaded = try repo.commit(reloaded)
        reloaded = try repo.load()

        let resolved = try BadDebtEngine.resolveVATOrigin(for: invoice, in: reloaded)
        XCTAssertEqual(resolved.provenance, .verifiedManual)
        XCTAssertEqual(resolved.vatPeriod, VATPeriod(year: 2026, term: 1))
        XCTAssertEqual(resolved.verificationEventID, v2.id)

        // Conflicting frozen report assigning period Z (2026-T3) to the same journal ID -> must be rejected
        var conflictingPeriodState = reloaded
        let conflictingReport = VATReport(
            period: VATPeriod(year: 2026, term: 3),
            rows: [VATReportLine(code: .output25, baseOre: 100_000, taxOre: 25_000, specification: nil)],
            payableOre: 25_000,
            issues: [],
            sourceJournalIDs: [origEntry.id]
        )
        var conflictingSettlement = VATSettlement(period: VATPeriod(year: 2026, term: 3))
        let settlementDict: [String: Any] = [
            "id": conflictingSettlement.id.uuidString,
            "period": ["year": 2026, "term": 3],
            "status": "approved",
            "frozenReport": try JSONSerialization.jsonObject(with: JSONEncoder().encode(conflictingReport)),
            "externalReference": "",
            "receiptPath": "",
            "history": []
        ]
        conflictingSettlement = try JSONDecoder().decode(VATSettlement.self, from: JSONSerialization.data(withJSONObject: settlementDict))
        conflictingPeriodState.vatSettlements.append(conflictingSettlement)
        XCTAssertThrowsError(try BadDebtEngine.resolveVATOrigin(for: invoice, in: conflictingPeriodState))

        // Book write-off using superseded cross-period Y (2026-T1 != journal date 2026-03-10) -> succeeds!
        let vat01CrossPreview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"),
            finallyLostDocumented: true, actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet",
            evidencePaths: [ev2], state: &reloaded)
        let committed = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "vat01-cross-period", expectedRevision: reloaded.revision,
            companyOrganizationNumber: reloaded.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"),
            finallyLostDocumented: true, actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(vat01CrossPreview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet", evidencePaths: [ev2],
            state: &reloaded
        )
        XCTAssertEqual(committed.updatedCase.vatAssessment.vatPeriodYear, 2026)
        XCTAssertNil(reloaded.journal.first { $0.id == origEntry.id }?.vatPeriod)
        reloaded = try repo.commit(reloaded)

        // Tamper with evidence file on disk -> reload must reject hash mismatch
        let ev2URL = tempDir.appendingPathComponent(ev2)
        try Data("TAMPERED-BYTES".utf8).write(to: ev2URL)
        XCTAssertThrowsError(try repo.load())
    }

    // MARK: - §5 Regression: SAF-T tapPåKrav with MVA + Backup/Restore Roundtrip (including sequence + frozen report v1/v2)

    func testSAFTExportWithTapPaKravMVAAndBackupRestoreRoundtrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("K2SAFTBackup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceDir = root.appendingPathComponent("source")
        var repo: LocalRepository? = try LocalRepository(directory: sourceDir)
        let initialLoaded = try repo!.load()
        var state = try preparedLedger(vat: true)
        state.revision = initialLoaded.revision
        state.vatSettings.registrationDate = "2025-01-01"
        let evPath = try writeSyntheticBilag(in: sourceDir, relativePath: "Bilag/00000000-0000-0000-0000-000000000201.pdf")

        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-10", state: &state)
        let draft2 = try draftInvoice(state: &state, price: 50_000, code: .output25, date: "2026-01-12")
        let invoice2 = try LedgerEngine.issueInvoice(draftID: draft2.id, on: "2026-01-12", state: &state)

        // Add open-item allocation + unlink so settlement sequence (AG-4) is populated
        let creditEntry = try LedgerEngine.postFreeEntry(
            date: "2026-03-20", memo: "Delbetaling", reference: "DEL-1",
            postings: [Posting(account: "1920", amountOre: 62_500), Posting(account: "1500", amountOre: -62_500)],
            attachmentPaths: [evPath], state: &state
        )
        let ref = PostingReference(journalID: creditEntry.id, postingIndex: 1)
        _ = try LedgerEngine.attributePosting(
            source: ref, counterpartyID: invoice2.buyer.id, sourceReference: "DEL-1",
            evidencePaths: [evPath], verified: true, state: &state
        )
        // FIX2-C: journals first — the allocation anchors to the ledger as
        // persisted before its own transaction.
        state = try repo!.commit(state)
        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice2.id,
            source: ref, amountOre: 62_500, effectiveDate: "2026-03-20",
            evidencePaths: [evPath], state: &state
        )
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: alloc.id, effectiveDate: "2026-03-21",
            reason: "Feilaktig koblet", evidencePaths: [evPath], state: &state
        )

        // Establish 0 kr security and commit bad-debt write-off with MVA (tapPåKrav) on invoice 1
        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: invoice.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-03-01", recordedOn: "2026-03-01",
            evidence: [evPath], note: "Anna: 0 kr sikkerhet",
            reviewer: "Bjørn", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet", state: &state
        )
        let saftBackupPreview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-03-15",
            factsEstablishedOn: "2026-03-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"),
            finallyLostDocumented: true, actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet hos skyldner",
            evidencePaths: [evPath], state: &state)
        let writtenOff = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "saft-backup-writeoff-1", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, amountOre: 125_000, on: "2026-03-15",
            factsEstablishedOn: "2026-03-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"),
            finallyLostDocumented: true, actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(saftBackupPreview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet hos skyldner", evidencePaths: [evPath],
            state: &state
        ).updatedCase
        XCTAssertEqual(writtenOff.vatCorrectionOre, 25_000)

        // Add frozen VAT settlement reports v1 (2025-T6) and v2 (2026-T1)
        let draft2025 = try draftInvoice(state: &state, price: 40_000, code: .output25, date: "2025-11-15")
        _ = try LedgerEngine.issueInvoice(draftID: draft2025.id, on: "2025-11-15", state: &state)
        let p2025T6 = VATPeriod(year: 2025, term: 6)
        _ = try VATEngine.review(period: p2025T6, today: "2026-01-05", state: &state)
        _ = try VATEngine.approve(period: p2025T6, today: "2026-01-05", state: &state)
        let idx2025 = try XCTUnwrap(state.vatSettlements.firstIndex { $0.period == p2025T6 })
        state.vatSettlements[idx2025].settlementContractVersion = nil
        state.vatSettlements[idx2025].approvalRecords = []

        let p2026T1 = VATPeriod(year: 2026, term: 1)
        _ = try VATEngine.review(period: p2026T1, today: "2026-03-05", state: &state)
        _ = try VATEngine.approve(period: p2026T1, today: "2026-03-05", state: &state)

        state = try repo!.commit(state)
        XCTAssertEqual(state.nextSettlementSequence, 3)

        // 1. Verify SAF-T 1.40 export with tapPåKrav MVA
        let xml = SAFTExporter.export(state: state, year: 2026, version: "1.40")
        XCTAssertTrue(xml.contains("<AuditFileVersion>1.40</AuditFileVersion>"))
        XCTAssertTrue(xml.contains("<AccountID>7830</AccountID>"))
        let preview = try SAFTImportPreview.read(Data(xml.utf8))
        XCTAssertGreaterThanOrEqual(preview.sourceTransactionCount, 3)
        XCTAssertEqual(preview.unbalancedTransactionCount, 0)
        XCTAssertEqual(preview.invalidTransactionCount, 0)

        // 2. Verify backup/restore roundtrip preserves sequence + frozen reports v1/v2 + badDebtCases
        let backupDir = root.appendingPathComponent("backup")
        try repo!.backup(to: backupDir)
        try LocalRepository.verifyBackup(at: backupDir)
        repo = nil

        let restoredDir = root.appendingPathComponent("restored")
        try LocalRepository.restoreBackup(at: backupDir, to: restoredDir)
        let restoredRepo = try LocalRepository(directory: restoredDir)
        let restoredState = try restoredRepo.load()
        XCTAssertEqual(restoredState, state)
        XCTAssertEqual(restoredState.nextSettlementSequence, 3)
        XCTAssertEqual(restoredState.openItemAllocations.first?.settlementSequence, 1)
        XCTAssertEqual(restoredState.openItemAllocationUnlinks.first?.settlementSequence, 2)
        XCTAssertEqual(restoredState.vatSettlements.count, 2)
        XCTAssertNil(restoredState.vatSettlements.first { $0.period == p2025T6 }?.settlementContractVersion)
        XCTAssertEqual(restoredState.vatSettlements.first { $0.period == p2026T1 }?.settlementContractVersion, 2)
    }

    func testCreateK2NativeGUIFixture() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mini-gui-k2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        // Set MINIREGNSKAP_KEEP_GUI_FIXTURES=1 to keep this fixture for an interactive run.
        if ProcessInfo.processInfo.environment["MINIREGNSKAP_KEEP_GUI_FIXTURES"] == "1" {
            print("Retained K2 fixture for MINIREGNSKAP_DATA_DIR: \(dir.path)")
        } else {
            addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        }
        let repo = try LocalRepository(directory: dir)
        let initialLoaded = try repo.load()
        var state = try preparedLedger(vat: true)
        state.revision = initialLoaded.revision
        state.vatSettings.registrationDate = "2025-01-01"

        var company = Company()
        company.name = "TestBed AS"
        company.businessForm = .asCompany
        company.organizationNumber = "123456785"
        company.address = "Testveien 1"
        company.postalCode = "0150"
        company.city = "Oslo"
        company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)

        let evPath = try writeSyntheticBilag(in: dir, relativePath: "Bilag/00000000-0000-0000-0000-000000000301.pdf")

        func makeCustomer(_ name: String, _ org: String) throws -> Customer {
            var c = Customer()
            c.name = name
            c.organizationNumber = org
            c.address = "Testgate 10"
            c.postalCode = "0160"
            c.city = "Oslo"
            try LedgerEngine.saveCustomer(c, state: &state)
            return state.customers.last!
        }

        func makeInvoice(_ customer: Customer, _ desc: String, _ date: String) throws -> SalesDocument {
            var line = InvoiceLine()
            line.description = desc
            line.quantity = 1
            line.unitPriceOre = 100_000
            line.revenueAccount = "3000"
            line.taxCode = .output25
            var draft = InvoiceDraft()
            draft.customerID = customer.id
            draft.invoiceDate = date
            draft.deliveryDate = date
            draft.dueDate = DateOnly.addDays(14, to: date)
            draft.lines = [line]
            draft.attachmentPaths = [evPath]
            try LedgerEngine.saveDraft(draft, state: &state)
            return try LedgerEngine.issueInvoice(draftID: draft.id, on: date, state: &state)
        }

        let c1 = try makeCustomer("Debtor Akkord AS", "987654325")
        let inv1 = try makeInvoice(c1, "Konsulentoppdrag (betalingsudyktighet / akkord)", "2026-01-10")
        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: inv1.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-02-01", recordedOn: "2026-02-01",
            evidence: [evPath], note: "Anna: Ingen sikkerhet",
            reviewer: "Bjørn", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet stilt", state: &state
        )

        let c2 = try makeCustomer("Nærstående Datter AS", "")
        let inv2 = try makeInvoice(c2, "Konsernleveranse (nærstående >= 90% 24-mnd avskjæring)", "2026-01-12")
        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: inv2.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-02-01", recordedOn: "2026-02-01",
            evidence: [evPath], note: "Anna: Ingen sikkerhet",
            reviewer: "Bjørn", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet stilt", state: &state
        )

        let c3 = try makeCustomer("Eldre MVA-Opprinnelse AS", "")
        let inv3 = try makeInvoice(c3, "Eldre faktura uten stemplet MVA-termin (VAT-01)", "2026-03-10")
        if let jIdx = state.journal.firstIndex(where: { $0.source == .invoice && $0.sourceID == inv3.id }) {
            let orig = state.journal[jIdx]
            state.journal[jIdx] = JournalEntry(
                id: orig.id, number: orig.number, date: orig.date, memo: orig.memo,
                reference: orig.reference, postings: orig.postings, attachmentPaths: orig.attachmentPaths,
                source: orig.source, sourceID: orig.sourceID, reversesID: orig.reversesID,
                vat: orig.vat, vatPeriod: nil
            )
        }

        let c4 = try makeCustomer("Tapsført Reversering AS", "")
        let inv4 = try makeInvoice(c4, "Krav tapsført med tapPåKrav MVA (klar for reversering)", "2026-01-15")
        _ = try BadDebtEngine.recordSecurityEvent(
            invoiceID: inv4.id, kind: .established, securityType: "Ingen sikkerhet",
            recoverableAmountOre: 0, effectiveOn: "2026-02-01", recordedOn: "2026-02-01",
            evidence: [evPath], note: "Anna: Ingen sikkerhet",
            reviewer: "Bjørn", reviewerRole: "Autorisert regnskapsfører",
            attestationStatement: "Ingen sikkerhet stilt", state: &state
        )
        let gui4Preview = try BadDebtEngine.previewWriteOffWorkflow(
            invoiceID: inv4.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"),
            finallyLostDocumented: true, actuallyClaimedTax: true, claimedTaxYear: 2026,
            declaredBy: "Anna", reviewedBy: "Bjørn", rationale: "Konkurs åpnet hos skyldner",
            evidencePaths: [evPath], state: &state)
        _ = try BadDebtEngine.commitWriteOffWorkflow(
            idempotencyKey: "k2-gui-fixture-writeoff-4", expectedRevision: state.revision,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: inv4.id, amountOre: 125_000, on: "2026-06-15",
            factsEstablishedOn: "2026-06-10", ground: .insolvencyProceedings,
            insolvencyDocumented: true, relationship: K2RelationshipAndFactsInput(relationshipStatus: .confirmedUnrelated, relatedPartyBasisText: "Egen attestasjon: eierforhold kontrollert, ikke nærstående"),
            finallyLostDocumented: true, actuallyClaimedTax: true, claimedTaxYear: 2026,
            previewReceiptID: try XCTUnwrap(gui4Preview.previewReceiptID),
            declaredBy: "Anna", reviewedBy: "Bjørn",
            rationale: "Konkurs åpnet hos skyldner", evidencePaths: [evPath],
            state: &state
        )

        _ = try repo.commit(state)
    }
}
