import XCTest
@testable import MiniRegnskapCore

/// Round 9 Architecture remediation (directive
/// MUSE_ROUND9_ARCHITECTURE_REMEDIATION_DIRECTIVE §§4–9): the
/// mandatory synthetic matrix for Work's Round 9 audit findings —
/// security/reminder/extension facts as ledger records, the two
/// related-party origins, the settlement v1 partial-tamper guard,
/// the FX dependent-payment gate, the bank 1:1 GL policy with
/// recorded legacy assignment, and backup diagnostics. Fixtures
/// replicate Work's probe shapes (EUR purchase at 11.00 revalued to
/// 11.80; banks A/B on GL 1920; the 25 000 øre write-off with its
/// 5 000 øre correction). All synthetic TestBed data. Swift
/// execution is Work's retest; delivered NOT_RUN from the
/// implementation side.

private func archIssued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .output25,
                        on: String = "2027-01-15") throws -> SalesDocument {
    let draft = try draftInvoice(state: &state, price: price, code: code, date: on)
    return try LedgerEngine.issueInvoice(draftID: draft.id, on: on, state: &state)
}

private func archAccounting(asOf: String = "2027-08-01") -> AccountingLossAssessment {
    BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
}

private func archRecordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64,
                                on: String = "2027-01-20", reviewer: String? = "TestBed regnskapsfører") throws {
    _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
        recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
        evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"],
        reviewer: reviewer,
        reviewerRole: reviewer != nil ? "Regnskapsfører" : nil,
        attestationStatement: reviewer != nil ? "Verifisert sikkerhetsposisjon" : nil,
        state: &state)
}

final class BadDebtRound9ArchTests: XCTestCase {

    /// Directive §9.1, the core Round 9 probe: an eligible
    /// assessment issued from ZERO security with no independent
    /// fact booked the full correction in Round 9 (the booking
    /// established "no security" from the assessment itself).
    /// Now the VAT leg fails closed until the position — including
    /// a zero position — is a recorded, verified ledger fact; the
    /// positive twin (same facts, position recorded) books the
    /// 25 000 øre write-off with its 5 000 øre correction.
    func testArchFirstSecurityAssertionBlockedAndRecordedTwinBooks() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: 0,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-01")
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 25_000,
            on: "2027-08-01", accounting: archAccounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)

        try archRecordSecurity(state: &state, invoice: invoice, amount: 0)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 25_000,
            on: "2027-08-01", accounting: archAccounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 5_000)
        try LedgerEngine.validate(state)
    }

    /// Work's text-only release probe, at the booking boundary: a
    /// release recorded with text evidence and NO reviewer is
    /// lawful history, but it is not a verified fact — a booking
    /// that relies on it fails closed. The same release recorded
    /// with a named reviewer carries the booking.
    func testArchTextOnlyReleaseCannotCarryBooking() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state)
        try archRecordSecurity(state: &state, invoice: invoice, amount: 50_000)
        let initialEvent = try XCTUnwrap(state.securityEvents.last)
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-15", recordedOn: "2027-08-15",
            evidence: ["Frigivelseserklæring fra panthaver, dok. S-2"],
            priorEventID: initialEvent.id, state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: 0,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-20")
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-20", accounting: archAccounting(asOf: "2027-08-20"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)

        let unverifiedEvent = try XCTUnwrap(state.securityEvents.last)
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .released,
            recoverableAmountOre: 0, effectiveOn: "2027-08-16", recordedOn: "2027-08-16",
            evidence: ["Frigivelseserklæring fra panthaver, dok. S-2"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Frigivelse bekreftet av panthaver",
            priorEventID: unverifiedEvent.id, state: &state)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-20", accounting: archAccounting(asOf: "2027-08-20"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
        try LedgerEngine.validate(state)
    }

    /// Directive §4.2 / Work's extension probe: 90 bare days plus
    /// generic text moved the deadline in Round 9. The evaluator
    /// now denies a bare day count outright; the extension exists
    /// only as documented periods, computed with overlaps counted
    /// once; and a legacy-style assessment object carrying days
    /// without periods fails closed at booking.
    func testArchExtensionRequiresDocumentedPeriods() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state)
        let bare = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionDays: 90,
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-02-01")
        XCTAssertEqual(bare.decision, .notEligible)

        // Two overlapping periods: 1 Jan–15 Feb and 1 Feb–3 Mar
        // 2029 — the union is 1 Jan–3 Mar = 61 days, not 45 + 30.
        let periods = [
            VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2029-01-01", endOn: "2029-02-15",
                evidence: ["Bobehandling dokumentert (dok. B-1)"], reviewer: "TestBed regnskapsfører"),
            VATDeadlineExtensionPeriod(kind: .bobehandling, startOn: "2029-02-01", endOn: "2029-03-03",
                evidence: ["Bobehandling forlenget (dok. B-2)"], reviewer: "TestBed regnskapsfører"),
        ]
        XCTAssertEqual(BadDebtEngine.computedExtensionDays(periods: periods), 61)
        let documented = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionPeriods: periods,
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-03-03")
        XCTAssertEqual(documented.decision, .eligible)
        XCTAssertEqual(documented.extensionDays, 61)
        XCTAssertEqual(documented.deadlineDate, "2029-03-17")
        try archRecordSecurity(state: &state, invoice: invoice, amount: 0)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2029-03-03", accounting: archAccounting(asOf: "2029-03-03"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: documented, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)

        // A legacy-shaped object (hand-built, days but no periods)
        // fails closed at booking even with correct origins.
        var state2 = try preparedLedger(vat: true)
        let invoice2 = try archIssued(state: &state2)
        try archRecordSecurity(state: &state2, invoice: invoice2, amount: 0)
        let legacy = VATAdjustmentAssessment(decision: .eligible, ground: .insolvencyProceedings,
            eligibleAmountOre: invoice2.totalOre, insolvencyDocumented: true, relatedParty: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027, extensionDays: 90,
            evidence: ["Konkursåpning dokumentert"], assessedOn: "2029-02-01", invoiceID: invoice2.id)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice2.id, amountOre: invoice2.totalOre,
            on: "2029-02-01", accounting: archAccounting(asOf: "2029-02-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: legacy, state: &state2))
        XCTAssertTrue(state2.badDebtCases.isEmpty)
    }

    /// Directive §5: the two origins are verified separately. The
    /// claimed invoiced date must equal the INVOICE's issued date
    /// (the clock's source), independently of the term year taken
    /// from the original posting. A one-day-off date claim — right
    /// year, wrong date — is refused at booking.
    func testArchRelatedPartyClockStartIsTheInvoiceDate() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try archIssued(state: &state)
        try archRecordSecurity(state: &state, invoice: invoice, amount: 0)
        let wrongDate = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-16", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-01")
        XCTAssertEqual(wrongDate.decision, .eligible)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: archAccounting(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: wrongDate, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)
    }
}

final class FXRound9ArchTests: XCTestCase {

    /// Work's Round 9 FX fixture: EUR 100 purchase at 11.00
    /// (110 000 øre carrying), a legacy blank-source revaluation to
    /// 11.80 (carrying 118 000). Returns the state holding the
    /// legacy record in its persisted shape.
    private func legacyState() throws -> (state: LedgerState, purchase: PurchaseRecord, legacy: FXRevaluation) {
        var state = try preparedLedger()
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/11111111-1111-4111-8111-111111111111.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let booked = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        let legacy = FXRevaluation(id: booked.id, purchaseID: booked.purchaseID, date: booked.date,
            currencyCode: booked.currencyCode, foreignRemainingMinor: booked.foreignRemainingMinor,
            closingRateTenThousandths: booked.closingRateTenThousandths, rateSource: "",
            previousCarryingOre: booked.previousCarryingOre, newCarryingOre: booked.newCarryingOre,
            differenceOre: booked.differenceOre, journalID: booked.journalID, rateSourceVersion: nil)
        state.fxRevaluations = [legacy]
        try LedgerEngine.validate(state)
        return (state, purchase, legacy)
    }

    /// Directive §6: full AND partial payments on the unreviewed
    /// carrying are refused at the engine (Work's probe booked
    /// D2400 118 000 / D8160 2 000 / K1920 120 000 and the partial
    /// twin). After the source review is recorded, the same full
    /// payment books with exactly those postings — the review, not
    /// the payment, was the missing fact.
    func testArchPaymentOnUnreviewedCarryingBlockedUntilReview() throws {
        var (state, purchase, legacy) = try legacyState()
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-20",
            amountOre: 118_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 10_000, actualDebitOre: 120_000), in: &state))
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-20",
            amountOre: 59_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 5_000, actualDebitOre: 60_000), in: &state))
        XCTAssertTrue(state.purchasePayments.isEmpty)

        _ = try FXRevaluationEngine.recordSourceReview(revaluationID: legacy.id,
            reviewer: "TestBed regnskapsfører",
            supplementalSource: "Norges Bank valutakursarkiv EUR per 2026-12-31",
            on: "2027-01-15", state: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2027-01-20",
            amountOre: 118_000, account: "1920",
            foreign: ForeignPaymentDetails(paidForeignMinor: 10_000, actualDebitOre: 120_000), in: &state)
        let entry = try XCTUnwrap(state.journal.first { $0.id == payment.journalID })
        XCTAssertEqual(entry.postings, [Posting(account: "2400", amountOre: 118_000),
                                        Posting(account: "8160", amountOre: 2_000),
                                        Posting(account: "1920", amountOre: -120_000)])
        try LedgerEngine.validate(state)
    }

    /// The same gate at the repository boundary: a payment appended
    /// directly to the candidate (bypassing the engine API) is
    /// refused at commit while the purchase is still blocked.
    func testArchPaymentGateEnforcedAtCommit() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniRegnskapArchFX-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let dataDirectory = temporary.appendingPathComponent("Data")
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let bilagFolder = dataDirectory.appendingPathComponent("Bilag")
        try FileManager.default.createDirectory(at: bilagFolder, withIntermediateDirectories: true)
        try Data("%PDF-1.4 synthetic TestBed bilag".utf8)
            .write(to: bilagFolder.appendingPathComponent("11111111-1111-4111-8111-111111111111.pdf"))
        let (state, purchase, _) = try legacyState()
        let saved = try repository.commit(state)

        var candidate = saved
        let payment = PurchasePayment(id: UUID(), purchaseID: purchase.id, date: "2027-01-20",
            amountOre: 118_000, account: "1920", reference: "", journalID: UUID(),
            foreignDetails: ForeignPaymentDetails(paidForeignMinor: 10_000, actualDebitOre: 120_000),
            claimAllocations: [])
        candidate.purchasePayments.append(payment)
        candidate.journal.append(JournalEntry(id: payment.journalID, number: candidate.nextVoucherNumber,
            date: "2027-01-20", memo: "Betaling kjøp · Example supplier", reference: "",
            postings: [Posting(account: "2400", amountOre: 118_000),
                       Posting(account: "8160", amountOre: 2_000),
                       Posting(account: "1920", amountOre: -120_000)],
            source: .purchasePayment, sourceID: payment.id))
        candidate.nextVoucherNumber += 1
        XCTAssertThrowsError(try repository.commit(candidate))
        XCTAssertEqual(try repository.load(), saved)
    }
}

final class BankRound9ArchTests: XCTestCase {

    private func bankPair() -> (CompanyBankAccount, CompanyBankAccount) {
        (CompanyBankAccount(name: "DNB", accountNumber: "00000000019", accountCode: "1920"),
         CompanyBankAccount(name: "Sbanken", accountNumber: "00000000027", accountCode: "1920"))
    }

    /// Directive §7: the A → A+B → B sequence from Work's probe.
    /// The legacy statement is attributed to NO bank at any step by
    /// inference; a recorded assignment attributes it to A, and
    /// removing A later never lands it on B.
    func testArchLegacyStatementNeverRebindsAndAssignmentIsExplicit() throws {
        let (bankA, bankB) = bankPair()
        var state = try preparedLedger()
        let line = BankStatementLine(date: "2026-01-15", description: "Syntetisk", amountOre: 100)
        let legacy = BankStatement(account: "1920", fileName: "legacy.csv", lines: [line])
        state.company.bankAccounts = [bankA]
        try state.addBankStatement(legacy)
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankA, among: state.company.effectiveBankAccounts,
                                                  assignments: state.bankStatementAssignments))
        state.company.bankAccounts = [bankA, bankB]
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankA, among: state.company.effectiveBankAccounts,
                                                  assignments: state.bankStatementAssignments))
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankB, among: state.company.effectiveBankAccounts,
                                                  assignments: state.bankStatementAssignments))

        _ = try BankReconciliation.assignStatement(statementID: legacy.id, to: bankA.id,
            reviewedOn: "2026-02-01", reviewer: "TestBed regnskapsfører",
            rationale: "Kontoutskriften er fra DNB-kontoen",
            reviewerRole: "Regnskapsfører", state: &state)
        XCTAssertTrue(BankReconciliation.belongs(legacy, to: bankA, among: state.company.effectiveBankAccounts,
                                                 assignments: state.bankStatementAssignments))
        XCTAssertEqual(BankReconciliation.attributedBank(for: legacy, state: state)?.id, bankA.id)

        state.company.bankAccounts = [bankB]
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankB, among: state.company.effectiveBankAccounts,
                                                  assignments: state.bankStatementAssignments))
        XCTAssertNil(BankReconciliation.attributedBank(for: legacy, state: state))
    }

    /// Two capable banks sharing GL 1920: matching is blocked and
    /// no statement on the shared GL can be complete — even one
    /// constructed fully matched with correct aggregate balances
    /// (Work's probe: each bank matched its own journal, book
    /// balance 300 covered both, neither could complete). The
    /// separate-GL twin reconciles normally.
    func testArchSharedGLBlocksMatchingAndCompletionSeparateGLTwinWorks() throws {
        let (bankA, bankB) = bankPair()
        var state = try preparedLedger()
        state.company.bankAccounts = [bankA, bankB]
        let entryA = JournalEntry(number: 1, date: "2026-01-15", memo: "A",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "2055", amountOre: -10_000)])
        let entryB = JournalEntry(number: 2, date: "2026-01-16", memo: "B",
            postings: [Posting(account: "1920", amountOre: 20_000), Posting(account: "2055", amountOre: -20_000)])
        state.journal = [entryA, entryB]
        state.nextVoucherNumber = 3
        let lineA = BankStatementLine(date: "2026-01-15", description: "A", amountOre: 10_000)
        let lineB = BankStatementLine(date: "2026-01-16", description: "B", amountOre: 20_000)
        let statement = BankStatement(account: "1920", bankAccountID: bankA.id, fileName: "a.csv",
            lines: [lineA, lineB], periodStart: "2026-01-01", periodEnd: "2026-01-31",
            openingBalanceOre: 0, closingBalanceOre: 30_000)
        try state.addBankStatement(statement)
        XCTAssertThrowsError(try state.matchBankLine(statementID: statement.id, lineID: lineA.id, journalID: entryA.id))
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(statement, state: state))
        XCTAssertFalse(BankReconciliation.isComplete(statement, state: state))
        XCTAssertFalse(BankReconciliation.isReconciled(statement, state: state))

        // Separate-GL twin: B moved to 1930 — the same statement
        // shape on 1920 now matches and reconciles.
        var twin = try preparedLedger()
        let bankB1930 = CompanyBankAccount(name: "Sbanken", accountNumber: "00000000027", accountCode: "1930")
        twin.company.bankAccounts = [bankA, bankB1930]
        twin.journal = [JournalEntry(number: 1, date: "2026-01-15", memo: "A",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "2055", amountOre: -10_000)])]
        twin.nextVoucherNumber = 2
        let twinStatement = BankStatement(account: "1920", bankAccountID: bankA.id, fileName: "a.csv",
            lines: [lineA], periodStart: "2026-01-01", periodEnd: "2026-01-31",
            openingBalanceOre: 0, closingBalanceOre: 10_000)
        try twin.addBankStatement(twinStatement)
        try twin.matchBankLine(statementID: twinStatement.id, lineID: lineA.id, journalID: twin.journal[0].id)
        XCTAssertTrue(BankReconciliation.isReconciled(twin.bankStatements[0], state: twin))
    }

    /// The commit boundary refuses to CREATE a shared-GL pairing,
    /// while an existing legacy pairing stays committable and a
    /// separate-GL configuration commits normally.
    func testArchCommitRefusesNewSharedGLPairing() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniRegnskapArchBank-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let repository = try LocalRepository(directory: temporary.appendingPathComponent("Data"))
        _ = try repository.load()
        let (bankA, bankB) = bankPair()
        var base = try preparedLedger()
        base.company.bankAccounts = [bankA]
        let saved = try repository.commit(base)

        var shared = saved
        shared.company.bankAccounts = [bankA, bankB]
        XCTAssertThrowsError(try repository.commit(shared))
        XCTAssertEqual(try repository.load(), saved)

        var separate = saved
        separate.company.bankAccounts = [bankA, CompanyBankAccount(name: "Sbanken", accountNumber: "00000000027", accountCode: "1930")]
        _ = try repository.commit(separate)
    }
}

final class RepositoryRound9ArchTests: XCTestCase {

    /// Directive §5 / Work's V1 probe: a v2 settlement tampered to
    /// version = nil with its approval records KEPT progressed
    /// markSubmitted in memory in Round 9. The partial tamper is
    /// now refused by the approval-integrity guard itself; the
    /// lawful v2 settlement passes it.
    func testArchV1PartialTamperRejectedByApprovalIntegrity() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25)
        _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        let approved = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        XCTAssertEqual(approved.settlementContractVersion, 2)
        XCTAssertNoThrow(try VATEngine.requireApprovalIntegrity(approved, state: state))

        var tampered = approved
        tampered.settlementContractVersion = nil // records retained
        XCTAssertFalse(tampered.approvalRecords.isEmpty)
        XCTAssertThrowsError(try VATEngine.requireApprovalIntegrity(tampered, state: state))
    }

    /// Directive §8: a backup whose manifest does not contain a
    /// referenced bilag (the backup was made after the file was
    /// already missing) is refused at verify WITH recovery
    /// guidance, and backupDiagnostics reports the same folder
    /// read-only: manifest and ledger readable, the missing
    /// attachment named. A complete backup verifies and diagnoses
    /// clean. Opening a repository through an UNHINTED URL (no
    /// isDirectory) works — Work's fixture-level defect.
    func testArchBackupMissingAttachmentGuidanceDiagnosticsAndUnhintedURL() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniRegnskapArchBackup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let dataDirectory = temporary.appendingPathComponent("Data")
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let source = temporary.appendingPathComponent("receipt.pdf")
        try Data("%PDF-1.4 synthetic TestBed bilag".utf8).write(to: source)
        let path = try repository.importAttachment(from: source)
        var state = try repository.load()
        state.journal.append(JournalEntry(number: 1, date: "2027-01-15", memo: "Syntetisk kjøp",
            postings: [Posting(account: "4000", amountOre: 1_000), Posting(account: "1920", amountOre: -1_000)],
            attachmentPaths: [path]))
        state.nextVoucherNumber = 2
        _ = try repository.commit(state)

        let backup = temporary.appendingPathComponent("Backup")
        try repository.backup(to: backup)
        XCTAssertNoThrow(try LocalRepository.verifyBackup(at: backup))
        let clean = LocalRepository.backupDiagnostics(at: backup)
        XCTAssertTrue(clean.manifestReadable)
        XCTAssertTrue(clean.ledgerReadable)
        XCTAssertTrue(clean.ledgerStructurallyValid)
        XCTAssertTrue(clean.missingReferencedAttachments.isEmpty)

        // Simulate the incomplete backup: the bilag file and its
        // manifest entry are both gone (the backup was made from a
        // data folder where the file was already missing).
        try FileManager.default.removeItem(at: backup.appendingPathComponent(path))
        let manifestURL = backup.appendingPathComponent("manifest.json")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [String: Any]
        var files = manifest["files"] as! [[String: Any]]
        files.removeAll { ($0["path"] as? String) == path }
        manifest["files"] = files
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)

        XCTAssertThrowsError(try LocalRepository.verifyBackup(at: backup)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Slik går du videre"),
                          "guidance missing: \(error.localizedDescription)")
        }
        let diagnostics = LocalRepository.backupDiagnostics(at: backup)
        XCTAssertTrue(diagnostics.manifestReadable)
        XCTAssertTrue(diagnostics.ledgerReadable)
        XCTAssertEqual(diagnostics.missingReferencedAttachments, [path])

        // The same data folder opens through an unhinted URL.
        repository.releaseLock()
        let unhinted = URL(fileURLWithPath: dataDirectory.path)
        let reopened = try LocalRepository(directory: unhinted)
        _ = try reopened.load()
        let source2 = temporary.appendingPathComponent("receipt2.pdf")
        try Data("%PDF-1.4 second synthetic bilag".utf8).write(to: source2)
        XCTAssertNoThrow(try reopened.importAttachment(from: source2))
    }
}
