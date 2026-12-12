import XCTest
@testable import MiniRegnskapCore

private func archIssued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .output25,
                        on: String = "2027-01-15") throws -> SalesDocument {
    let draft = try draftInvoice(state: &state, price: price, code: code, date: on)
    return try LedgerEngine.issueInvoice(draftID: draft.id, on: on, state: &state)
}

private func archAccounting(asOf: String = "2027-08-01") -> AccountingLossAssessment {
    BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
}

private func archRecordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64 = 0,
                                on: String = "2027-01-20", reviewer: String? = "TestBed regnskapsfører") throws -> SecurityEvent {
    try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
        recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
        evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"],
        reviewer: reviewer,
        reviewerRole: reviewer != nil ? "Regnskapsfører" : nil,
        attestationStatement: reviewer != nil ? "Verifisert sikkerhetsposisjon" : nil,
        state: &state)
}

final class Round9ArchitectureFixesTests: XCTestCase {

    // MARK: - W9A-01 / W9A-02: Extension periods: elapsed time & assertion behavior

    func testW9A01_FuturePeriodContributesZeroAndElapsedPeriodClippedToAnchor() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state, on: "2027-01-15")
        // Future period: 2030-01-01 to 2031-01-01 tested as of 2029-02-01 (write-off anchor)
        let futurePeriod = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2030-01-01", endOn: "2031-01-01",
            evidence: ["Fremtidig bobehandling"], reviewer: "TestBed regnskapsfører")
        let evaluatedFuture = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionPeriods: [futurePeriod],
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-02-01")
        // 24 months from 2027-01-15 expired 2029-01-15. As of 2029-02-01, future period contributes 0 days, so deadline passed.
        XCTAssertEqual(evaluatedFuture.extensionDays, 0)
        XCTAssertEqual(evaluatedFuture.decision, .notEligible)

        // Ongoing period (endOn == nil): counts elapsed time up to anchor
        let ongoingPeriod = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2029-01-01", endOn: nil,
            evidence: ["Pågående bobehandling"], reviewer: "TestBed regnskapsfører")
        let evaluatedOngoing = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionPeriods: [ongoingPeriod],
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-02-01")
        // 2029-01-01 to 2029-02-01 is 31 days elapsed
        XCTAssertEqual(evaluatedOngoing.extensionDays, 31)
        XCTAssertEqual(evaluatedOngoing.decision, .eligible)
        XCTAssertEqual(evaluatedOngoing.deadlineDate, "2029-02-15")

        // Overlapping periods clipped at anchor:
        // Period 1: 2029-01-01 to 2029-02-15
        // Period 2: 2029-02-01 to 2029-03-03
        // At asOf 2029-02-01, overlap union clipped to anchor is 2029-01-01..2029-02-01 = 31 days
        let p1 = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2029-01-01", endOn: "2029-02-15",
            evidence: ["Bobehandling del 1"], reviewer: "TestBed regnskapsfører")
        let p2 = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2029-02-01", endOn: "2029-03-03",
            evidence: ["Bobehandling del 2"], reviewer: "TestBed regnskapsfører")
        let evaluatedOverlapAtFeb = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionPeriods: [p1, p2],
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-02-01")
        XCTAssertEqual(evaluatedOverlapAtFeb.extensionDays, 31)

        // At asOf 2029-03-03, both periods have elapsed: union 2029-01-01..2029-03-03 is 61 days
        let evaluatedOverlapAtMar = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionPeriods: [p1, p2],
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-03-03")
        XCTAssertEqual(evaluatedOverlapAtMar.extensionDays, 61)
        XCTAssertEqual(evaluatedOverlapAtMar.deadlineDate, "2029-03-17")

        // Period straddling clock start:
        // Clock starts 2027-01-15; proceeding started 2026-12-01 and ended 2027-02-01.
        // Pre-clock portion (2026-12-01..2027-01-14) is excluded -> only 2027-01-15..2027-02-01 counts (17 days)
        let straddling = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2026-12-01", endOn: "2027-02-01",
            evidence: ["Forhandling straddling"], reviewer: "TestBed regnskapsfører")
        let straddlingDays = BadDebtEngine.computedExtensionDays(periods: [straddling], asOf: "2029-01-01", clockStart: "2027-01-15")
        XCTAssertEqual(straddlingDays, 17)

        // Leap year boundary:
        // 2028 is a leap year (Feb has 29 days)
        let leapPeriod = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2028-02-01", endOn: "2028-03-01",
            evidence: ["Skuddår"], reviewer: "TestBed regnskapsfører")
        let leapDays = BadDebtEngine.computedExtensionDays(periods: [leapPeriod], asOf: "2028-04-01", clockStart: "2028-01-01")
        XCTAssertEqual(leapDays, 29)

        // Non-leap year: 2029 (Feb has 28 days)
        let nonLeapPeriod = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2029-02-01", endOn: "2029-03-01",
            evidence: ["Vanlig år"], reviewer: "TestBed regnskapsfører")
        let nonLeapDays = BadDebtEngine.computedExtensionDays(periods: [nonLeapPeriod], asOf: "2029-04-01", clockStart: "2029-01-01")
        XCTAssertEqual(nonLeapDays, 28)
    }

    func testW9A02_ExtensionDaysAssertionOptionalAndVerified() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state, on: "2027-01-15")
        let period = VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2028-01-01", endOn: "2028-01-31",
            evidence: ["Bobehandling 30 dager"], reviewer: "TestBed regnskapsfører")

        // 1. Omitted extensionDays (nil) -> automatically uses computed value (30 days)
        let autoEvaluated = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionDays: nil,
            extensionPeriods: [period], evidence: ["Konkursåpning"], asOf: "2029-01-20")
        XCTAssertEqual(autoEvaluated.decision, .eligible)
        XCTAssertEqual(autoEvaluated.extensionDays, 30)

        // 2. Caller asserts matching extensionDays (30) -> accepted
        let matchingEvaluated = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionDays: 30,
            extensionPeriods: [period], evidence: ["Konkursåpning"], asOf: "2029-01-20")
        XCTAssertEqual(matchingEvaluated.decision, .eligible)

        // 3. Caller asserts mismatched extensionDays (50 != 30) -> denied
        let mismatchedEvaluated = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionDays: 50,
            extensionPeriods: [period], evidence: ["Konkursåpning"], asOf: "2029-01-20")
        XCTAssertEqual(mismatchedEvaluated.decision, .notEligible)
    }

    // MARK: - W9A-03: Unattributed statement blocks matching and completion

    func testW9A03_UnattributedStatementBlocksMatchingAndCompletionPositiveTwinWorks() throws {
        var state = try preparedLedger()
        let bankA = CompanyBankAccount(name: "DNB", accountNumber: "12345678901", accountCode: "1920")
        state.company.bankAccounts = [bankA]
        let entry = JournalEntry(number: 1, date: "2026-06-15", memo: "Innbetaling",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "1500", amountOre: -10_000)])
        state.journal = [entry]
        state.nextVoucherNumber = 2

        let line = BankStatementLine(date: "2026-06-15", description: "Innbetaling", amountOre: 10_000)
        let unattributed = BankStatement(account: "1920", bankAccountID: nil, fileName: "bank.csv",
            lines: [line], periodStart: "2026-06-01", periodEnd: "2026-06-30",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        try state.addBankStatement(unattributed)

        // 1. Attribution is .unattributed
        XCTAssertEqual(BankReconciliation.attribution(statement: unattributed, state: state), .unattributed)

        // 2. Matching throws
        XCTAssertThrowsError(try state.matchBankLine(statementID: unattributed.id, lineID: line.id, journalID: entry.id)) { error in
            XCTAssertTrue(error.localizedDescription.contains("uavklart bank"))
        }

        // 3. isComplete and isReconciled return false
        XCTAssertFalse(BankReconciliation.isComplete(unattributed, state: state))
        XCTAssertFalse(BankReconciliation.isReconciled(unattributed, state: state))

        // 4. Positive twin: assign statement with reviewer attestation
        _ = try BankReconciliation.assignStatement(statementID: unattributed.id, to: bankA.id,
            reviewedOn: "2026-06-16", reviewer: "TestBed regnskapsfører",
            rationale: "Bekreftet drift bank", reviewerRole: "Regnskapsfører", state: &state)
        XCTAssertEqual(BankReconciliation.attribution(statement: unattributed, state: state), .assigned(bankA.id))

        // Now matching succeeds
        XCTAssertNoThrow(try state.matchBankLine(statementID: unattributed.id, lineID: line.id, journalID: entry.id))
        XCTAssertTrue(BankReconciliation.isComplete(state.bankStatements[0], state: state))
        XCTAssertTrue(BankReconciliation.isReconciled(state.bankStatements[0], state: state))

        // 5. Stamped statement is unaffected from the start
        let stampedLine = BankStatementLine(date: "2026-06-15", description: "Innbetaling 2", amountOre: 10_000)
        let stamped = BankStatement(account: "1920", bankAccountID: bankA.id, fileName: "stamped.csv",
            lines: [stampedLine], periodStart: "2026-06-01", periodEnd: "2026-06-30",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        try state.addBankStatement(stamped)
        XCTAssertEqual(BankReconciliation.attribution(statement: stamped, state: state), .stamped(bankA.id))
    }

    // MARK: - W9A-04 (OD-1): Historical shared-GL ambiguity

    func testW9A04_HistoricalSharedGLPolicyNeverUnblocksOnBankRemoval() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniRegnskapArchBankOD1-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let dataDir = temporary.appendingPathComponent("Data")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)

        let bankA = CompanyBankAccount(name: "DNB", accountNumber: "111", accountCode: "1920")
        let bankB = CompanyBankAccount(name: "Nordea", accountNumber: "222", accountCode: "1920")
        var base = try preparedLedger()
        base.company.bankAccounts = [bankA, bankB]
        let entryA = JournalEntry(number: 1, date: "2026-01-15", memo: "A",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "2055", amountOre: -10_000)])
        base.journal = [entryA]
        base.nextVoucherNumber = 2

        let line = BankStatementLine(date: "2026-01-15", description: "A", amountOre: 10_000)
        let statement = BankStatement(account: "1920", bankAccountID: bankA.id, fileName: "a.csv",
            lines: [line], periodStart: "2026-01-01", periodEnd: "2026-01-31",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        try base.addBankStatement(statement)

        // Write legacy ledger with both banks on 1920
        let markerData = try JSONSerialization.data(withJSONObject: [
            "format": 1,
            "id": UUID().uuidString,
            "createdAt": "2026-01-01T00:00:00Z"
        ])
        try markerData.write(to: dataDir.appendingPathComponent("repository.json"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let baseData = try encoder.encode(base)
        try baseData.write(to: dataDir.appendingPathComponent("ledger.json"))

        let repository = try LocalRepository(directory: dataDir)
        var saved = try repository.load()
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(statement, state: saved))
        XCTAssertThrowsError(try saved.matchBankLine(statementID: statement.id, lineID: line.id, journalID: entryA.id))

        // Now remove Bank B
        saved.company.bankAccounts = [bankA]
        var updated = try repository.commit(saved)

        // Event log recorded removal
        XCTAssertTrue(updated.bankConfigurationEvents.contains { $0.kind == .bankRemoved && $0.bankAccountID == bankB.id })

        // Historical check: statement period overlaps the window where A and B both operated on 1920.
        // Ambiguity is NOT rewritten: statement STILL has shared GL code and matching is STILL blocked!
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(statement, state: updated))
        XCTAssertThrowsError(try updated.matchBankLine(statementID: statement.id, lineID: line.id, journalID: entryA.id))

        // Tampering with bank configuration events fails commit
        var tampered = updated
        tampered.bankConfigurationEvents.removeLast()
        XCTAssertThrowsError(try repository.commit(tampered)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Bankkonfigurasjonshistorikk"))
        }
    }

    // MARK: - W9A-05: Authoritative stamped bank ID validation

    func testW9A05_StampedBankIDValidatedAgainstConfiguredGLAndConflictedLegacyHandled() throws {
        var state = try preparedLedger()
        let bankA = CompanyBankAccount(name: "DNB 1920", accountNumber: "111", accountCode: "1920")
        let bankB = CompanyBankAccount(name: "DNB 1930", accountNumber: "222", accountCode: "1930")
        state.company.bankAccounts = [bankA, bankB]

        let line = BankStatementLine(date: "2026-01-15", description: "Line", amountOre: 10_000)

        // 1. Statement on GL 1920 stamped with Bank B (configured for 1930) is rejected at addBankStatement
        let mismatched = BankStatement(account: "1920", bankAccountID: bankB.id, fileName: "mismatched.csv",
            lines: [line], periodStart: "2026-01-01", periodEnd: "2026-01-31",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        XCTAssertThrowsError(try state.addBankStatement(mismatched)) { error in
            XCTAssertTrue(error.localizedDescription.contains("samsvarer ikke"))
        }

        // 2. Unknown bank ID rejected
        let unknown = BankStatement(account: "1920", bankAccountID: UUID(), fileName: "unknown.csv",
            lines: [line], periodStart: "2026-01-01", periodEnd: "2026-01-31",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        XCTAssertThrowsError(try state.addBankStatement(unknown))

        // 3. Correct pair accepted
        let correct = BankStatement(account: "1920", bankAccountID: bankA.id, fileName: "correct.csv",
            lines: [line], periodStart: "2026-01-01", periodEnd: "2026-01-31",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        XCTAssertNoThrow(try state.addBankStatement(correct))

        // 4. Legacy safety: if a pre-existing statement's bank is removed, state loads without bricking,
        // and attribution is classified as .conflicted
        var legacyState = state
        legacyState.company.bankAccounts = [bankB] // bankA removed
        XCTAssertEqual(BankReconciliation.attribution(statement: correct, state: legacyState), .conflicted)
        XCTAssertFalse(BankReconciliation.isComplete(correct, state: legacyState))
        XCTAssertFalse(BankReconciliation.isReconciled(correct, state: legacyState))
    }

    // MARK: - W9A-07: Effective invoicing date & provenance & related party tri-state

    func testW9A07_EffectiveInvoicingDateProvenanceAndRelatedPartyTriState() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state, on: "2027-11-15") // issued Nov 2027

        // 1. shouldHaveBeenInvoicedOn with valid reviewable provenance -> clock starts from that date
        let validProvenance = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-10-01", vatPeriodYear: 2027,
            shouldHaveBeenInvoicedOn: "2027-10-01",
            shouldHaveBeenInvoicedOnReviewer: "TestBed regnskapsfører",
            shouldHaveBeenInvoicedOnEvidence: ["Leveringsbevis september 2027"],
            relatedPartyBasis: .related(evidence: ["Eierandel 95%"]),
            evidence: ["Konkursåpning"], asOf: "2028-05-01")
        XCTAssertEqual(validProvenance.decision, .eligible)
        XCTAssertEqual(validProvenance.invoicingBasis, .shouldHaveBeen)
        XCTAssertEqual(validProvenance.vatInvoicedDate, "2027-10-01")
        // 24 months from 2027-10-01 is 2029-10-01 (not Nov 2029)
        XCTAssertEqual(validProvenance.deadlineDate, "2029-10-01")

        // 2. shouldHaveBeenInvoicedOn without reviewer or evidence -> denied
        let noReviewer = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-10-01", vatPeriodYear: 2027,
            shouldHaveBeenInvoicedOn: "2027-10-01",
            shouldHaveBeenInvoicedOnReviewer: nil,
            shouldHaveBeenInvoicedOnEvidence: ["Bevis"],
            evidence: ["Konkursåpning"], asOf: "2028-05-01")
        XCTAssertEqual(noReviewer.decision, .notEligible)

        // 3. Related-party tri-state:
        // .unknown -> fails closed (requires manual clarification, not silent pass)
        let unknownRP = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-11-15", vatPeriodYear: 2027,
            relatedPartyBasis: .unknown,
            evidence: ["Konkursåpning"], asOf: "2028-05-01")
        XCTAssertEqual(unknownRP.decision, .notEligible)
        XCTAssertTrue(unknownRP.note.contains("Krever manuell avklaring"))

        // .confirmedUnrelated with basis and reviewer -> proceeds as unrelated
        let confirmedUnrelated = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-11-15", vatPeriodYear: 2027,
            relatedPartyBasis: .confirmedUnrelated(basisText: "Aksjonærregister gjennomgått for fordringens levetid, 0% eierskap", reviewer: "TestBed regnskapsfører"),
            evidence: ["Konkursåpning"], asOf: "2028-05-01")
        XCTAssertEqual(confirmedUnrelated.decision, AssessmentDecision.eligible)
        XCTAssertFalse(confirmedUnrelated.relatedParty)
        XCTAssertNil(confirmedUnrelated.deadlineDate)

        // 4. OD-2: Related-party deadline anchor tests factsEstablishedOn, not assessedOn
        // Loss fact established inside 24 months (2029-01-10 <= 2029-11-15), assessment run later (2030-01-01)
        _ = try archRecordSecurity(state: &state, invoice: invoice, amount: 0)
        let factAnchored = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, directBasisPoints: 9_500,
            vatInvoicedDate: "2027-11-15", vatPeriodYear: 2027,
            factsEstablishedOn: "2029-01-10",
            relatedPartyBasis: .related(evidence: ["Eierandel 95%"]),
            evidence: ["Bostyrets sluttinnberetning 2029-01-10"], asOf: "2030-01-01")
        XCTAssertEqual(factAnchored.decision, .eligible)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2030-01-01", accounting: archAccounting(asOf: "2030-01-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: factAnchored, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
    }

    // MARK: - W9A-08: Security lineage & verification standard

    func testW9A08_SecurityLineageAndVerificationStandard() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state)
        let first = try archRecordSecurity(state: &state, invoice: invoice, amount: 50_000)

        // 1. Release without priorEventID is rejected
        XCTAssertThrowsError(try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-15", recordedOn: "2027-08-15",
            evidence: ["Frigitt"], priorEventID: nil, state: &state)) { error in
            XCTAssertTrue(error.localizedDescription.contains("priorEventID"))
        }

        // 2. Release with wrong priorEventID (random UUID) is rejected
        XCTAssertThrowsError(try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-15", recordedOn: "2027-08-15",
            evidence: ["Frigitt"], priorEventID: UUID(), state: &state))

        // 3. Release continuing valid chain head with reviewer attestation succeeds
        let validRelease = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-15", recordedOn: "2027-08-15",
            evidence: ["Frigivelseserklæring"],
            reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører",
            attestationStatement: "Frigivelse bekreftet av banken",
            priorEventID: first.id, state: &state)
        XCTAssertEqual(validRelease.priorEventID, first.id)

        // 4. Verification standard: bare reviewer name without role/statement does not verify
        let bareEvent = SecurityEvent(recordedOn: "2027-08-16", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, kind: .released, recoverableAmountOre: 0, effectiveOn: "2027-08-16",
            evidence: ["Bare text"], reviewer: "Bare Name", reviewerRole: nil, attestationStatement: nil)
        XCTAssertFalse(BadDebtEngine.securityEventIsVerified(bareEvent))

        // Fully attested event verifies
        let attestedEvent = SecurityEvent(recordedOn: "2027-08-16", companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoice.id, kind: .released, recoverableAmountOre: 0, effectiveOn: "2027-08-16",
            evidence: ["Bare text"], reviewer: "TestBed", reviewerRole: "Revisor", attestationStatement: "Bekreftet")
        XCTAssertTrue(BadDebtEngine.securityEventIsVerified(attestedEvent))
    }

    // MARK: - W9A-09: Bank statement assignment evidence & attestation

    func testW9A09_BankStatementAssignmentEvidenceAndAttestation() throws {
        var state = try preparedLedger()
        let bankA = CompanyBankAccount(name: "DNB", accountNumber: "111", accountCode: "1920")
        state.company.bankAccounts = [bankA]

        let line = BankStatementLine(date: "2026-06-15", description: "L1", amountOre: 10_000)
        let statement1 = BankStatement(account: "1920", bankAccountID: nil, fileName: "s1.csv",
            lines: [line], periodStart: "2026-06-01", periodEnd: "2026-06-30",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        try state.addBankStatement(statement1)

        // 1. Empty evidence without reviewer attestation (reviewerRole == nil) is rejected
        XCTAssertThrowsError(try BankReconciliation.assignStatement(statementID: statement1.id, to: bankA.id,
            reviewedOn: "2026-06-16", reviewer: "TestBed", rationale: "Begrunnelse", evidence: [],
            reviewerRole: nil, state: &state)) { error in
            XCTAssertTrue(error.localizedDescription.contains("etterprøvbart bilagsbevis eller bekreftet attestasjon"))
        }

        // 2. Reviewer attestation (reviewer + reviewerRole + rationale) succeeds even with empty evidence
        let assignment1 = try BankReconciliation.assignStatement(statementID: statement1.id, to: bankA.id,
            reviewedOn: "2026-06-16", reviewer: "TestBed regnskapsfører", rationale: "Bekreftet drift", evidence: [],
            reviewerRole: "Regnskapsfører", state: &state)
        XCTAssertEqual(assignment1.reviewerRole, "Regnskapsfører")
        XCTAssertEqual(assignment1.evidence, [])

        // 3. Bilag-form evidence succeeds
        let line2 = BankStatementLine(date: "2026-06-16", description: "L2", amountOre: 10_000)
        let statement2 = BankStatement(account: "1920", bankAccountID: nil, fileName: "s2.csv",
            lines: [line2], periodStart: "2026-06-01", periodEnd: "2026-06-30",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        try state.addBankStatement(statement2)

        let assignment2 = try BankReconciliation.assignStatement(statementID: statement2.id, to: bankA.id,
            reviewedOn: "2026-06-16", reviewer: "TestBed", rationale: "Med bilagsfil",
            evidence: ["Bilag/11111111-1111-1111-1111-111111111111.pdf"],
            reviewerRole: nil, state: &state)
        XCTAssertEqual(assignment2.evidence.count, 1)
    }
}
