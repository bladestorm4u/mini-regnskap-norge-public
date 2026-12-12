import Foundation
import XCTest
@testable import MiniRegnskapCore

/// Round 9 — repository-boundary remediation of the Round 8B audit
/// findings: P0-C2 (fake Bilag evidence), P0-V1 (settlement v2
/// downgrade), P1-C5 (security chronology at commit), P1-FX2 (FX
/// record immutability) and P1-B1 (bank statement identity
/// immutability). Each test replays the corresponding Work probe
/// shape against LocalRepository.commit. Synthetic TestBed data
/// only. Swift execution is Work's Round 9 audit; delivered
/// NOT_RUN from the implementation side.
final class RepositoryRound9Tests: XCTestCase {
    private var temporary: URL!
    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskapRepositoryR9Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: temporary) }
    private var dataDirectory: URL { temporary.appendingPathComponent("Data") }

    /// Committed base: one issued invoice with a documented
    /// security position of 50 000 recorded as a verified security
    /// event and consumed by a real write-off. (Round 9
    /// Architecture §4 fixture note: the Round 9 version let the
    /// write-off itself establish the position; that path is
    /// removed, so the position is recorded first — the committed
    /// result, one security event of 50 000, is unchanged.)
    private func committedBase(repository: LocalRepository) throws -> (saved: LedgerState, invoice: SalesDocument) {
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
        let saved = try repository.commit(state)
        return (saved, invoice)
    }

    // MARK: P0-C2 — fake Bilag evidence (Work probe C2)

    /// Work's probe: a security release "documented" only by the
    /// string Bilag/does-not-exist.pdf, appended directly to the
    /// candidate, persisted in Round 8B. The string has the FORM of
    /// a bilag reference but no such file exists, so the commit is
    /// refused and the persisted state is untouched. The same
    /// release documented by a text reference (no file claimed)
    /// still commits — text evidence remains a text assertion.
    func testR9FakeBilagReleaseEvidenceRejectedAtCommit() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let (saved, invoice) = try committedBase(repository: repository)
        XCTAssertEqual(saved.securityEvents.count, 1)

        var forged = saved
        forged.securityEvents.append(SecurityEvent(recordedOn: "2027-08-15", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .released, recoverableAmountOre: 0,
            effectiveOn: "2027-08-15", evidence: ["Bilag/does-not-exist.pdf"],
            priorEventID: saved.securityEvents.first?.id))
        XCTAssertThrowsError(try repository.commit(forged))
        XCTAssertEqual(try repository.load(), saved)

        var honest = saved
        honest.securityEvents.append(SecurityEvent(recordedOn: "2027-08-15", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .released, recoverableAmountOre: 0,
            effectiveOn: "2027-08-15", evidence: ["Frigivelseserklæring fra panthaver, dok. S-2"],
            priorEventID: saved.securityEvents.first?.id))
        let resaved = try repository.commit(honest)
        XCTAssertEqual(resaved.securityEvents.count, 2)
    }

    // MARK: P1-C5 — chronology at commit (Work probe C5)

    /// A candidate that appends a security event whose effective
    /// date is AFTER its recording date is refused at commit (the
    /// invariant lives in validate, which commit runs), not only
    /// when the recording API is used.
    func testR9FutureEffectiveSecurityEventRejectedAtCommit() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        let (saved, invoice) = try committedBase(repository: repository)
        var forged = saved
        forged.securityEvents.append(SecurityEvent(recordedOn: "2027-01-20", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .established, recoverableAmountOre: 10_000,
            effectiveOn: "2027-08-01", evidence: ["Pant registrert (dok. S-9)"]))
        XCTAssertThrowsError(try repository.commit(forged))
        XCTAssertEqual(try repository.load(), saved)
    }

    // MARK: P0-V1 — settlement v2 downgrade (Work probe R8B_VAT_VERSION_DOWNGRADE)

    /// Work's probe: a persisted v2 approval rewritten in the
    /// candidate to contractVersion nil with approvalRecords
    /// EMPTIED committed in Round 8B and then passed markSubmitted
    /// under the legacy v1 derivation. The downgrade is now refused
    /// at commit. The lawful lifecycle still works end to end:
    /// approve (v2) → reopen to draft (version cleared, records
    /// retained) → re-approve (a second v2 record appended).
    func testR9SettlementV2DowngradeRejectedAtCommitAndLawfulLifecycleCommits() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25)
        _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        let approved = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        XCTAssertEqual(approved.settlementContractVersion, 2)
        XCTAssertEqual(approved.approvalRecords.count, 1)
        let saved = try repository.commit(state)

        var downgraded = saved
        downgraded.vatSettlements[0].settlementContractVersion = nil
        downgraded.vatSettlements[0].approvalRecords = []
        XCTAssertThrowsError(try repository.commit(downgraded))
        XCTAssertEqual(try repository.load(), saved)

        // Records-only tamper (version kept) is refused too.
        var recordsEmptied = saved
        recordsEmptied.vatSettlements[0].approvalRecords = []
        XCTAssertThrowsError(try repository.commit(recordsEmptied))
        XCTAssertEqual(try repository.load(), saved)

        // Lawful lifecycle: reopen, then re-approve.
        var reopened = try repository.load()
        _ = try VATEngine.reopenApproved(period: period, reason: "Syntetisk korreksjon i TestBed", on: "2027-03-05", state: &reopened)
        XCTAssertNil(reopened.vatSettlements[0].settlementContractVersion)
        XCTAssertEqual(reopened.vatSettlements[0].approvalRecords.count, 1)
        let savedReopen = try repository.commit(reopened)
        var reapproved = savedReopen
        _ = try VATEngine.review(period: period, today: "2027-03-06", state: &reapproved)
        let approvedAgain = try VATEngine.approve(period: period, today: "2027-03-06", state: &reapproved)
        XCTAssertEqual(approvedAgain.settlementContractVersion, 2)
        XCTAssertEqual(approvedAgain.approvalRecords.count, 2)
        _ = try repository.commit(reapproved)
    }

    // MARK: P1-B1 — statement bank identity immutability

    /// A persisted statement's bankAccountID cannot be changed (or
    /// retro-stamped) by a later commit; matches may still be added
    /// to the same statement, which keeps its identity.
    func testR9BankStatementIdentityImmutableAtCommit() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        var state = try repository.load()
        let bankID = UUID()
        let bank = CompanyBankAccount(id: bankID, name: "DNB", accountNumber: "11111111113", accountCode: "1920")
        state.company.bankAccounts = [bank]
        let line = BankStatementLine(date: "2026-01-15", description: "Syntetisk innbetaling", amountOre: 10_000)
        let statement = BankStatement(account: "1920", bankAccountID: bankID, fileName: "testbed.csv", lines: [line])
        try state.addBankStatement(statement)
        let saved = try repository.commit(state)
        XCTAssertEqual(saved.bankStatements.first?.bankAccountID, bankID)

        var restamped = saved
        let old = restamped.bankStatements[0]
        restamped.bankStatements[0] = BankStatement(id: old.id, account: old.account, bankAccountID: UUID(),
            fileName: old.fileName, importedAt: old.importedAt, lines: old.lines, matches: old.matches,
            periodStart: old.periodStart, periodEnd: old.periodEnd,
            openingBalanceOre: old.openingBalanceOre, closingBalanceOre: old.closingBalanceOre,
            cancellations: old.cancellations)
        XCTAssertThrowsError(try repository.commit(restamped))
        XCTAssertEqual(try repository.load(), saved)
    }
}

/// Round 9 — FX provenance at the repository boundary (P1-FX1/FX2)
/// and the dependent-activity gate (engine level).
final class FXRound9Tests: XCTestCase {
    private var temporary: URL!
    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskapFXR9Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: temporary) }
    private var dataDirectory: URL { temporary.appendingPathComponent("Data") }

    private func foreignPurchase(state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        // Round 9 Architecture (§9.8) fixture correction: the
        // attachment path must be a real bilag path (UUID file name)
        // — "Bilag/example.pdf" is not an importable attachment
        // shape, and Work's Round 9 run failed
        // testR9FXProvenanceErasureRejectedAtCommit at its FIRST
        // commit with "Bilagsstien er ugyldig" before the erasure
        // assertion was ever reached. The file itself is created in
        // the repository's Bilag folder by the committing test.
        draft.attachmentPaths = ["Bilag/11111111-1111-4111-8111-111111111111.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "EUR", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Synthetic documented rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        return try PurchaseEngine.post(draft, in: &state)
    }

    /// Books one real v2 revaluation, then replaces the stored
    /// record with its pre-v2 twin (same amounts and journal, no
    /// provenance version, blank source) — the persisted shape a
    /// legacy ledger actually holds.
    private func stateWithLegacyRecord() throws -> (state: LedgerState, purchase: PurchaseRecord, legacy: FXRevaluation) {
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let booked = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(booked.rateSourceVersion, 2)
        let legacy = FXRevaluation(id: booked.id, purchaseID: booked.purchaseID, date: booked.date,
            currencyCode: booked.currencyCode, foreignRemainingMinor: booked.foreignRemainingMinor,
            closingRateTenThousandths: booked.closingRateTenThousandths, rateSource: "",
            previousCarryingOre: booked.previousCarryingOre, newCarryingOre: booked.newCarryingOre,
            differenceOre: booked.differenceOre, journalID: booked.journalID, rateSourceVersion: nil)
        state.fxRevaluations = [legacy]
        try LedgerEngine.validate(state) // legacy records stay valid — never bricked
        return (state, purchase, legacy)
    }

    /// P1-FX1: the legacy record loads, but a NEW revaluation on
    /// the same purchase is refused until the source review is
    /// recorded as its own append-only event; the review never
    /// edits the legacy record, and a v2 record cannot be
    /// "reviewed" (it needs none).
    func testR9LegacyRecordBlocksNewRevaluationUntilReviewed() throws {
        var (state, purchase, legacy) = try stateWithLegacyRecord()
        XCTAssertEqual(FXRevaluationEngine.recordsNeedingSourceReview(state).map(\.id), [legacy.id])
        XCTAssertEqual(FXRevaluationEngine.recordsBlockingNewActivity(state).map(\.id), [legacy.id])
        XCTAssertThrowsError(try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2027-01-31",
            closingRateTenThousandths: 120_000, rateSource: "Synthetic closing rate", state: &state))

        let review = try FXRevaluationEngine.recordSourceReview(revaluationID: legacy.id,
            reviewer: "TestBed regnskapsfører",
            supplementalSource: "Norges Bank valutakursarkiv EUR per 2026-12-31, kontrollert mot arkivutskrift",
            on: "2027-01-15", state: &state)
        XCTAssertEqual(review.revaluationID, legacy.id)
        XCTAssertEqual(state.fxRevaluations.first?.rateSource, "") // the record itself is untouched
        XCTAssertTrue(FXRevaluationEngine.recordsBlockingNewActivity(state).isEmpty)
        XCTAssertThrowsError(try FXRevaluationEngine.recordSourceReview(revaluationID: legacy.id,
            reviewer: "TestBed regnskapsfører", supplementalSource: "Samme kilde", on: "2027-01-16", state: &state))

        let second = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2027-01-31",
            closingRateTenThousandths: 120_000, rateSource: "Synthetic closing rate", state: &state)
        XCTAssertEqual(second.rateSourceVersion, 2)
        XCTAssertThrowsError(try FXRevaluationEngine.recordSourceReview(revaluationID: second.id,
            reviewer: "TestBed regnskapsfører", supplementalSource: "Unødvendig", on: "2027-02-01", state: &state))
        try LedgerEngine.validate(state)
    }

    /// P1-FX2 (Work probe): a persisted v2 record whose provenance
    /// is erased in the candidate (version and source removed)
    /// committed in Round 8B because validate alone accepts a
    /// legacy-shaped record. The commit-boundary immutability rule
    /// refuses it; the untouched state commits normally.
    func testR9FXProvenanceErasureRejectedAtCommit() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()
        // The purchase's bilag must exist in the repository folder
        // for the commit's attachment checks (see foreignPurchase).
        let bilagFolder = dataDirectory.appendingPathComponent("Bilag")
        try FileManager.default.createDirectory(at: bilagFolder, withIntermediateDirectories: true)
        try Data("%PDF-1.4 synthetic TestBed bilag".utf8)
            .write(to: bilagFolder.appendingPathComponent("11111111-1111-4111-8111-111111111111.pdf"))
        var state = LedgerState()
        let purchase = try foreignPurchase(state: &state)
        let booked = try FXRevaluationEngine.revalue(purchaseID: purchase.id, on: "2026-12-31",
            closingRateTenThousandths: 118_000, rateSource: "Synthetic closing rate", state: &state)
        let saved = try repository.commit(state)

        var erased = saved
        erased.fxRevaluations[0] = FXRevaluation(id: booked.id, purchaseID: booked.purchaseID, date: booked.date,
            currencyCode: booked.currencyCode, foreignRemainingMinor: booked.foreignRemainingMinor,
            closingRateTenThousandths: booked.closingRateTenThousandths, rateSource: "",
            previousCarryingOre: booked.previousCarryingOre, newCarryingOre: booked.newCarryingOre,
            differenceOre: booked.differenceOre, journalID: booked.journalID, rateSourceVersion: nil)
        XCTAssertThrowsError(try repository.commit(erased))
        XCTAssertEqual(try repository.load(), saved)
    }
}

/// Round 9 — bank identity model rules (P1-B1/B2), pure unit level.
final class BankRound9Tests: XCTestCase {

    /// The legacy fallback identity is deterministic: same company
    /// and account number → same id on every read; a different
    /// account number → a different bank; formatting differences in
    /// the number do not create a second bank.
    func testR9DeterministicLegacyBankID() {
        let a = Company.deterministicLegacyBankAccountID(organizationNumber: "123456785", accountNumber: "12345678903")
        let b = Company.deterministicLegacyBankAccountID(organizationNumber: "123456785", accountNumber: "1234 56 78903")
        let c = Company.deterministicLegacyBankAccountID(organizationNumber: "123456785", accountNumber: "98765432109")
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        var company = Company()
        company.organizationNumber = "123456785"; company.bankAccount = "12345678903"
        XCTAssertEqual(company.effectiveBankAccounts.first?.id, a)
        XCTAssertEqual(company.effectiveBankAccounts.first?.id, company.effectiveBankAccounts.first?.id)
    }

    /// Attribution: stamped statements belong to their bank; legacy
    /// statements belong to NO bank by inference — Round 9's
    /// sole-bank rule rebound the same statement A → B when the
    /// configuration changed (Work Round 9 audit), so Round 9
    /// Architecture (§7) attributes a legacy statement only through
    /// a recorded assignment.
    func testR9StatementAttribution() {
        let bankA = CompanyBankAccount(name: "DNB", accountNumber: "111", accountCode: "1920")
        let bankB = CompanyBankAccount(name: "Sbanken", accountNumber: "222", accountCode: "1920")
        let line = BankStatementLine(date: "2026-01-15", description: "Syntetisk", amountOre: 100)
        let stamped = BankStatement(account: "1920", bankAccountID: bankA.id, fileName: "a.csv", lines: [line])
        let legacy = BankStatement(account: "1920", fileName: "legacy.csv", lines: [line])
        XCTAssertTrue(BankReconciliation.belongs(stamped, to: bankA, among: [bankA, bankB]))
        XCTAssertFalse(BankReconciliation.belongs(stamped, to: bankB, among: [bankA, bankB]))
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankA, among: [bankA, bankB]))
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankB, among: [bankA, bankB]))
        // Not even to the only bank on the code — no inference.
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankA, among: [bankA]))
        // A recorded assignment attributes it, to exactly that bank.
        let assignment = BankStatementAssignment(statementID: legacy.id, bankAccountID: bankB.id,
            companyOrganizationNumber: "123456785", reviewedOn: "2026-02-01",
            reviewer: "TestBed regnskapsfører", rationale: "Kontoutskriften er fra Sbanken-kontoen")
        XCTAssertTrue(BankReconciliation.belongs(legacy, to: bankB, among: [bankA, bankB], assignments: [assignment]))
        XCTAssertFalse(BankReconciliation.belongs(legacy, to: bankA, among: [bankA, bankB], assignments: [assignment]))
    }

    /// Legacy JSON without the new fields decodes with the safe
    /// defaults: statement bankAccountID nil, bank hide flag false.
    func testR9LegacyBankJSONDecodesWithDefaults() throws {
        let statementJSON = Data(#"{"id":"3F2504E0-4F89-41D3-9A0C-0305E82C3301","account":"1920","fileName":"legacy.csv","importedAt":"2026-01-31","lines":[],"matches":[]}"#.utf8)
        let statement = try JSONDecoder().decode(BankStatement.self, from: statementJSON)
        XCTAssertNil(statement.bankAccountID)
        let bankJSON = Data(#"{"id":"3F2504E0-4F89-41D3-9A0C-0305E82C3302","type":"bank","name":"DNB","accountNumber":"12345678903","accountCode":"1920","isDefault":true}"#.utf8)
        let bank = try JSONDecoder().decode(CompanyBankAccount.self, from: bankJSON)
        XCTAssertFalse(bank.hideFromReconciliation)
        XCTAssertTrue(bank.supportsBankStatementReconciliation)
        let vipps = CompanyBankAccount(type: "betalingstjeneste", name: "Vipps", accountNumber: "", accountCode: "1925")
        XCTAssertFalse(vipps.supportsBankStatementReconciliation)
    }
}
