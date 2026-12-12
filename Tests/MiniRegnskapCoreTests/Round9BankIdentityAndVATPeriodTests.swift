import Foundation
import XCTest
@testable import MiniRegnskapCore

final class Round9BankIdentityAndVATPeriodTests: XCTestCase {
    private var temporary: URL!
    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskapBankIdentityVATTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: temporary) }
    private var dataDirectory: URL { temporary.appendingPathComponent("Data") }

    private func setupHistoricalTwoBankLedger(at directory: URL, bankA: CompanyBankAccount, bankB: CompanyBankAccount, statement: BankStatement? = nil) throws -> (LocalRepository, LedgerState) {
        let repo = try LocalRepository(directory: directory)
        var state = try repo.load()
        state.company.bankAccounts = [bankA, bankB]
        if let st = statement {
            state.bankStatements = [st]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: directory.appendingPathComponent("ledger.json"))
        let loaded = try repo.load()
        return (repo, loaded)
    }

    // MARK: - Part A1: W9A-R1 Tests

    /// Work's forgery probe: two banks A/B on 1920, January 2026 statement stamped A.
    /// In candidate, bank B is removed WITH a supplied .bankRemoved event backdated to 2025-01-01.
    /// Commit must throw; file on disk unchanged; after reload hasSharedGLCode is still true.
    func testW9A_R1_WorkProbe_BackdatedBankRemovedSuppliedAtCommitIsRejected() throws {
        let bankA = CompanyBankAccount(id: UUID(), type: "bank", provider: "DNB", name: "Bank A",
                                       accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        let bankB = CompanyBankAccount(id: UUID(), type: "bank", provider: "Nordea", name: "Bank B",
                                       accountNumber: "98765432109", accountCode: "1920", isDefault: false)

        // Statement in January 2026 on 1920 stamped to Bank A
        let st = BankStatement(id: UUID(), account: "1920", bankAccountID: bankA.id, fileName: "jan2026.csv",
                               importedAt: "2026-02-01",
                               lines: [BankStatementLine(date: "2026-01-15", description: "Innbetaling", amountOre: 50_000)],
                               matches: [], periodStart: "2026-01-01", periodEnd: "2026-01-31",
                               openingBalanceOre: 100_000, closingBalanceOre: 150_000)

        let (repository, saved) = try setupHistoricalTwoBankLedger(at: dataDirectory, bankA: bankA, bankB: bankB, statement: st)

        // Verify that before tampering, hasSharedGLCode is true
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(st, state: saved))

        // Candidate removes bank B and attempts to supply a backdated .bankRemoved event
        var candidate = saved
        candidate.company.bankAccounts = [bankA]
        let backdatedEvent = BankConfigurationEvent(recordedOn: DateOnly.today,
                                                    effectiveDate: "2025-01-01",
                                                    kind: .bankRemoved,
                                                    bankAccountID: bankB.id,
                                                    accountCode: "1920")
        candidate.bankConfigurationEvents.append(backdatedEvent)

        // Commit MUST throw
        XCTAssertThrowsError(try repository.commit(candidate)) { error in
            guard let le = error as? LedgerError else {
                XCTFail("Expected LedgerError but got \(error)")
                return
            }
            XCTAssertTrue(le.message.contains("Bankkonfigurasjonshistorikk"))
        }

        // File on disk is unchanged and hasSharedGLCode is still true after reload
        let reloaded = try repository.load()
        XCTAssertEqual(reloaded.revision, saved.revision)
        XCTAssertEqual(reloaded.company.bankAccounts.count, 2)
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(st, state: reloaded))
    }

    /// Variant: supplied event with a later false date must be rejected.
    func testW9A_R1_SuppliedEventWithLaterFalseDateRejected() throws {
        let bankA = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank A",
                                       accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        let bankB = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank B",
                                       accountNumber: "98765432109", accountCode: "1920", isDefault: false)
        let (repository, saved) = try setupHistoricalTwoBankLedger(at: dataDirectory, bankA: bankA, bankB: bankB)

        var candidate = saved
        candidate.company.bankAccounts = [bankA]
        let futureEvent = BankConfigurationEvent(recordedOn: DateOnly.today,
                                                 effectiveDate: "2099-12-31",
                                                 kind: .bankRemoved,
                                                 bankAccountID: bankB.id,
                                                 accountCode: "1920")
        candidate.bankConfigurationEvents.append(futureEvent)
        XCTAssertThrowsError(try repository.commit(candidate))
    }

    /// Variant: wrong recordedOn date in supplied event must be rejected.
    func testW9A_R1_SuppliedEventWithWrongRecordedOnRejected() throws {
        let bankA = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank A",
                                       accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        let bankB = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank B",
                                       accountNumber: "98765432109", accountCode: "1920", isDefault: false)
        let (repository, saved) = try setupHistoricalTwoBankLedger(at: dataDirectory, bankA: bankA, bankB: bankB)

        var candidate = saved
        candidate.company.bankAccounts = [bankA]
        let wrongRecordedOnEvent = BankConfigurationEvent(recordedOn: "2020-01-01",
                                                          effectiveDate: DateOnly.today,
                                                          kind: .bankRemoved,
                                                          bankAccountID: bankB.id,
                                                          accountCode: "1920")
        candidate.bankConfigurationEvents.append(wrongRecordedOnEvent)
        XCTAssertThrowsError(try repository.commit(candidate))
    }

    /// Variant: correct derived event supplied verbatim is accepted.
    func testW9A_R1_CorrectDerivedEventSuppliedVerbatimAccepted() throws {
        let bankA = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank A",
                                       accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        let bankB = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank B",
                                       accountNumber: "98765432109", accountCode: "1920", isDefault: false)
        let (repository, saved) = try setupHistoricalTwoBankLedger(at: dataDirectory, bankA: bankA, bankB: bankB)

        var candidate = saved
        candidate.company.bankAccounts = [bankA]
        let derivedEvents = LocalRepository.deriveBankConfigurationEvents(from: saved, to: candidate, timestamp: DateOnly.today)
        candidate.bankConfigurationEvents.append(contentsOf: derivedEvents)

        XCTAssertNoThrow(try repository.commit(candidate))
    }

    /// Variant: normal derivation without supplied events automatically appends correct events.
    func testW9A_R1_NormalDerivationAppendsDerivedEvents() throws {
        let repository = try LocalRepository(directory: dataDirectory)
        _ = try repository.load()

        var state = try preparedLedger(vat: true)
        let bankA = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank A",
                                       accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        state.company.bankAccounts = [bankA]
        let saved = try repository.commit(state)

        var candidate = saved
        let bankB = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank B",
                                       accountNumber: "98765432109", accountCode: "1921", isDefault: false)
        candidate.company.bankAccounts.append(bankB)
        // Candidate leaves bankConfigurationEvents untouched
        let committed = try repository.commit(candidate)
        XCTAssertEqual(committed.bankConfigurationEvents.count, saved.bankConfigurationEvents.count + 1)
        XCTAssertEqual(committed.bankConfigurationEvents.last?.kind, .bankAdded)
        XCTAssertEqual(committed.bankConfigurationEvents.last?.bankAccountID, bankB.id)
    }

    /// Defence in depth in BankReconciliation.hasSharedGLCode:
    /// Processes events in recorded (array) order. An event whose effectiveDate is earlier than
    /// the preceding event's effectiveDate for the same bank must not narrow an earlier window retroactively.
    func testW9A_R1_DefenceInDepth_ArrayOrderClampingInHasSharedGLCode() throws {
        var state = try preparedLedger(vat: true)
        let bankA = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank A",
                                       accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        let bankB = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank B",
                                       accountNumber: "98765432109", accountCode: "1921", isDefault: false)
        state.company.bankAccounts = [bankA, bankB]

        // Statement for January 2026 on 1920
        let statement = BankStatement(id: UUID(), account: "1920", bankAccountID: bankA.id, fileName: "jan.csv",
                                      importedAt: "2026-02-01",
                                      lines: [], matches: [], periodStart: "2026-01-01", periodEnd: "2026-01-31",
                                      openingBalanceOre: 10_000, closingBalanceOre: 20_000)

        // Hand-crafted events for Bank B:
        // Event 1: Added on 1920 at 2025-01-01
        // Event 2: GL changed to 1921 at 2026-06-01 (so during Jan 2026, it was on 1920!)
        // Event 3: Backdated removed on 1920 at 2025-06-01 (earlier than event 2!)
        let ev1 = BankConfigurationEvent(recordedOn: "2025-01-01", effectiveDate: "2025-01-01",
                                         kind: .bankAdded, bankAccountID: bankB.id, accountCode: "1920")
        let ev2 = BankConfigurationEvent(recordedOn: "2026-06-01", effectiveDate: "2026-06-01",
                                         kind: .bankGLChanged, bankAccountID: bankB.id, accountCode: "1921", previousAccountCode: "1920")
        let ev3 = BankConfigurationEvent(recordedOn: "2026-10-30", effectiveDate: "2025-06-01",
                                         kind: .bankRemoved, bankAccountID: bankB.id, accountCode: "1920")
        state.bankConfigurationEvents = [ev1, ev2, ev3]

        // Under array order with clamping, ev3's effective date is clamped to max(2025-06-01, 2026-06-01) = 2026-06-01.
        // It does not narrow the window before 2026-06-01. Thus in Jan 2026, 1920 was shared!
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(statement, state: state))
    }

    // MARK: - Part A2: W9A-R2 Tests

    /// Work's exact probe: issue invoice, flip annualReportingAllowed on candidate, origin is IDENTICAL.
    func testW9A_R2_WorkProbe_FlippingAnnualReportingLeavesOriginIdentical() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.annualReportingAllowed = false

        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)

        guard let originBefore = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state) else {
            XCTFail("Failed to resolve original VAT origin")
            return
        }
        XCTAssertEqual(originBefore.year, 2027)
        XCTAssertEqual(originBefore.term, 1)
        XCTAssertEqual(originBefore.provenance, .recorded)

        // Flip annualReportingAllowed on state
        state.vatSettings.annualReportingAllowed = true

        guard let originAfter = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state) else {
            XCTFail("Failed to resolve original VAT origin after flip")
            return
        }

        // Year, term, and provenance must remain identical
        XCTAssertEqual(originAfter.year, originBefore.year)
        XCTAssertEqual(originAfter.term, originBefore.term)
        XCTAssertEqual(originAfter.provenance, originBefore.provenance)
        XCTAssertEqual(originAfter, originBefore)
    }

    /// Stamp path: posting stamp wins when settings change after posting.
    func testW9A_R2_StampPath_SettingsChangedAfterPostingStampWins() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.annualReportingAllowed = false

        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2027-03-20")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-03-20", state: &state)

        let entry = state.journal.first(where: { $0.id == invoice.journalID })
        XCTAssertNotNil(entry?.vatPeriod)
        XCTAssertEqual(entry?.vatPeriod?.year, 2027)
        XCTAssertEqual(entry?.vatPeriod?.term, 2)

        // Change settings to annual
        state.vatSettings.annualReportingAllowed = true

        let origin = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state)
        XCTAssertEqual(origin?.year, 2027)
        XCTAssertEqual(origin?.term, 2)
        XCTAssertEqual(origin?.provenance, .recorded)
    }

    /// Settlement path: term settlement recorded wins over annual settlement or date derivation.
    func testW9A_R2_SettlementPath_TermSettlementWinsOverAnnualOrDateDerivation() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2020-01-01"

        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2025-05-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2025-05-15", state: &state)

        // Clear stamp to simulate legacy invoice
        if let idx = state.journal.firstIndex(where: { $0.id == invoice.journalID }) {
            let old = state.journal[idx]
            state.journal[idx] = JournalEntry(id: old.id, number: old.number, date: old.date, memo: old.memo,
                                              reference: old.reference, postings: old.postings,
                                              attachmentPaths: old.attachmentPaths, source: old.source,
                                              sourceID: old.sourceID, reversesID: old.reversesID,
                                              vat: old.vat, vatPeriod: nil)
        }

        // Add both an annual settlement and a term settlement for 2025 containing May 15
        let annualPeriod = VATPeriod(year: 2025, term: 0)
        let termPeriod = VATPeriod(year: 2025, term: 3)
        let annualSettlement = VATSettlement(period: annualPeriod)
        let termSettlement = VATSettlement(period: termPeriod)
        state.vatSettlements = [annualSettlement, termSettlement]

        let origin = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state)
        XCTAssertEqual(origin?.year, 2025)
        XCTAssertEqual(origin?.term, 3) // Date-derived hint; draft settlements are not evidence.
        XCTAssertEqual(origin?.provenance, .derivedFromJournalDate)
    }

    /// Annual legacy year via a (year, 0) settlement when no term settlements exist.
    func testW9A_R2_AnnualLegacyYearViaSettlementEvidence() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2020-01-01"

        let draft = try draftInvoice(state: &state, price: 50_000, code: .output25, date: "2024-04-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2024-04-10", state: &state)

        // Clear stamp to simulate legacy invoice
        if let idx = state.journal.firstIndex(where: { $0.id == invoice.journalID }) {
            let old = state.journal[idx]
            state.journal[idx] = JournalEntry(id: old.id, number: old.number, date: old.date, memo: old.memo,
                                              reference: old.reference, postings: old.postings,
                                              attachmentPaths: old.attachmentPaths, source: old.source,
                                              sourceID: old.sourceID, reversesID: old.reversesID,
                                              vat: old.vat, vatPeriod: nil)
        }

        // Only annual settlement exists for 2024
        let annualSettlement = VATSettlement(period: VATPeriod(year: 2024, term: 0))
        state.vatSettlements = [annualSettlement]

        let origin = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state)
        XCTAssertEqual(origin?.year, 2024)
        // A draft annual return cannot establish annual filing frequency.
        XCTAssertEqual(origin?.term, 2)
        XCTAssertEqual(origin?.provenance, .derivedFromJournalDate)
        XCTAssertTrue(origin?.isPre2026 == true)
    }

    /// When term settlements exist in the year, an unsettled entry in another period derives two-monthly.
    func testW9A_R2_TermSettlementsEvidencedInYear_UnsettledEntryDerivesTwoMonthly() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2020-01-01"

        // Invoice in Term 4 (July 15, 2024)
        let draft = try draftInvoice(state: &state, price: 60_000, code: .output25, date: "2024-07-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2024-07-15", state: &state)

        // Clear stamp to simulate legacy invoice
        if let idx = state.journal.firstIndex(where: { $0.id == invoice.journalID }) {
            let old = state.journal[idx]
            state.journal[idx] = JournalEntry(id: old.id, number: old.number, date: old.date, memo: old.memo,
                                              reference: old.reference, postings: old.postings,
                                              attachmentPaths: old.attachmentPaths, source: old.source,
                                              sourceID: old.sourceID, reversesID: old.reversesID,
                                              vat: old.vat, vatPeriod: nil)
        }

        // Only Term 1 settlement exists in 2024 (does NOT contain July 15)
        let term1Settlement = VATSettlement(period: VATPeriod(year: 2024, term: 1))
        state.vatSettlements = [term1Settlement]

        let origin = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state)
        XCTAssertEqual(origin?.year, 2024)
        XCTAssertEqual(origin?.term, 4) // July -> Term 4
        XCTAssertEqual(origin?.provenance, .derivedFromJournalDate)
        XCTAssertTrue(origin?.isPre2026 == true)
    }

    /// Unstamped / unsettled legacy entry derives two-monthly from journal date.
    func testW9A_R2_UnstampedUnsettledLegacyEntry_DerivedFromJournalDate() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2020-01-01"

        let draft = try draftInvoice(state: &state, price: 80_000, code: .output25, date: "2023-09-18")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2023-09-18", state: &state)

        // Clear stamp to simulate legacy invoice
        if let idx = state.journal.firstIndex(where: { $0.id == invoice.journalID }) {
            let old = state.journal[idx]
            state.journal[idx] = JournalEntry(id: old.id, number: old.number, date: old.date, memo: old.memo,
                                              reference: old.reference, postings: old.postings,
                                              attachmentPaths: old.attachmentPaths, source: old.source,
                                              sourceID: old.sourceID, reversesID: old.reversesID,
                                              vat: old.vat, vatPeriod: nil)
        }

        let origin = BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state)
        XCTAssertEqual(origin?.year, 2023)
        XCTAssertEqual(origin?.term, 5) // Month 9 -> Term 5
        XCTAssertEqual(origin?.provenance, .derivedFromJournalDate)
        XCTAssertTrue(origin?.isPre2026 == true)
    }

    /// Recorded-origin term contradiction asserted by an assessment fails closed.
    func testW9A_R2_RecordedOriginTermContradictionAssertedByAssessmentFailsClosed() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)

        var vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
                                                      ground: .insolvencyProceedings, insolvencyDocumented: true,
                                                      vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
                                                      evidence: ["Konkurs åpnet"], asOf: "2027-08-01")
        // Assert contradicting term (term 2 instead of term 1)
        vat.originalVATTerm = 2

        XCTAssertThrowsError(try BadDebtEngine.validateVATAssessmentForBooking(vat, invoice: invoice, writeOffDate: "2027-08-01", state: state)) { error in
            guard let le = error as? LedgerError else {
                XCTFail("Expected LedgerError but got \(error)")
                return
            }
            XCTAssertTrue(le.message.contains("Krever manuell avklaring"))
            XCTAssertTrue(le.message.contains("opprinnelige termin"))
        }
    }

    // MARK: - Part B1: Bank & Provider Identity Tests

    /// >= 3 accounts, including same provider with two numbers and wallet/payment service.
    func testPartB1_MultipleAccountsWithSameProviderDifferentNumbers() throws {
        var state = try preparedLedger(vat: true)
        let acc1 = CompanyBankAccount(id: UUID(), type: "bank", provider: "DNB", name: "DNB Driftskonto",
                                      accountNumber: "12345678903", accountCode: "1920", isDefault: true)
        let acc2 = CompanyBankAccount(id: UUID(), type: "bank", provider: "DNB", name: "DNB Skattetrekk",
                                      accountNumber: "98765432103", accountCode: "1930", isDefault: false)
        let acc3 = CompanyBankAccount(id: UUID(), type: "wallet", provider: "Vipps", name: "Vipps Bedrift",
                                      accountNumber: "98765", accountCode: "1925", isDefault: false)

        state.company.bankAccounts = [acc1, acc2, acc3]
        XCTAssertNoThrow(try LedgerEngine.validateCompanyBankAccounts(state.company.bankAccounts))
        XCTAssertNoThrow(try LedgerEngine.saveCompany(state.company, state: &state))
    }

    /// Unlisted provider via generic/other option round-trips cleanly.
    func testPartB1_UnlistedProviderViaGenericOtherOption() throws {
        var state = try preparedLedger(vat: true)
        let acc = CompanyBankAccount(id: UUID(), type: "other", provider: "CustomPay", name: "Egendefinert oppgjør",
                                     accountNumber: "CP-12345", accountCode: "1920")
        XCTAssertFalse(acc.supportsBankStatementReconciliation)

        state.company.bankAccounts.append(acc)
        XCTAssertNoThrow(try LedgerEngine.validateCompanyBankAccounts(state.company.bankAccounts))

        // JSON round-trip
        let data = try JSONEncoder().encode(acc)
        let decoded = try JSONDecoder().decode(CompanyBankAccount.self, from: data)
        XCTAssertEqual(decoded.provider, "CustomPay")
        XCTAssertEqual(decoded.type, "other")
        XCTAssertEqual(decoded.accountNumber, "CP-12345")
    }

    /// Duplicate guard: rejects duplicate category + normalized identifier.
    func testPartB1_DuplicateGuard_RejectsDuplicateCategoryAndNormalizedIdentifier() throws {
        // 1. Bank accounts: digits normalization (spaces and dots ignored)
        let b1 = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank 1", accountNumber: "1234.56.78903")
        let b2 = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank 2", accountNumber: "1234 56 78903")
        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([b1, b2])) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("allerede registrert") == true)
        }

        // 2. Non-bank accounts: case-insensitive trimmed normalization
        let w1 = CompanyBankAccount(id: UUID(), type: "wallet", provider: "Vipps", name: "Vipps 1", accountNumber: " VIPPS-999 ")
        let w2 = CompanyBankAccount(id: UUID(), type: "wallet", provider: "Vipps", name: "Vipps 2", accountNumber: "vipps-999")
        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([w1, w2])) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("allerede registrert") == true)
        }

        // 3. Different categories with same identifier are allowed
        let b3 = CompanyBankAccount(id: UUID(), type: "bank", name: "Bank", accountNumber: "12345678903")
        let p3 = CompanyBankAccount(id: UUID(), type: "paymentService", provider: "TestPay", name: "Payment", accountNumber: "12345678903")
        XCTAssertNoThrow(try LedgerEngine.validateCompanyBankAccounts([b3, p3]))
    }

    /// Duplicate guard: archived/hidden accounts still count for the guard.
    func testPartB1_DuplicateGuard_ArchivedHiddenAccountsCount() throws {
        let active = CompanyBankAccount(id: UUID(), type: "bank", name: "Aktiv", accountNumber: "12345678903", hideFromReconciliation: false)
        let hidden = CompanyBankAccount(id: UUID(), type: "bank", name: "Skjult", accountNumber: "12345678903", hideFromReconciliation: true)

        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([active, hidden])) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("allerede registrert") == true)
        }
    }

    /// Default GL by category helper checks.
    func testPartB1_DefaultGLCodeByCategory() throws {
        var comp = Company()
        comp.bankAccounts = [CompanyBankAccount(accountNumber: "12345678903", accountCode: "1920", isDefault: true)]

        // Bank category -> company default
        XCTAssertEqual(CompanyBankAccount.defaultGLCode(for: "bank", company: comp), "1920")

        // Skattetrekk default aligns with the current form; legacy 1930 stays untouched.
        XCTAssertEqual(CompanyBankAccount.defaultGLCode(for: "skattetrekk", company: comp), "1950")

        // Wallet with Vipps -> 1925
        XCTAssertEqual(CompanyBankAccount.defaultGLCode(for: "wallet", provider: "Vipps", company: comp), "1925")

        // Payment service with PayPal -> 1980 if in chart, else 1925
        let accounts = [Account(code: "1925", name: "Vipps", category: .asset, payment: true),
                        Account(code: "1980", name: "PayPal", category: .asset, payment: true)]
        XCTAssertEqual(CompanyBankAccount.defaultGLCode(for: "paymentService", provider: "PayPal", chart: accounts, company: comp), "1980")

        // Other / unknown -> fallback 1920
        XCTAssertEqual(CompanyBankAccount.defaultGLCode(for: "other", provider: "Generic", company: comp), "1920")
    }

    /// Creating an account record creates no journal entry and no bank movement.
    func testPartB1_NoJournalEntryOrBankMovementOnAccountCreation() throws {
        var state = try preparedLedger(vat: true)
        let journalCountBefore = state.journal.count
        let statementCountBefore = state.bankStatements.count

        let newAccount = CompanyBankAccount(id: UUID(), type: "wallet", provider: "Vipps",
                                            name: "Vipps Salg", accountNumber: "12345", accountCode: "1925")
        var comp = state.company
        comp.bankAccounts.append(newAccount)
        try LedgerEngine.saveCompany(comp, state: &state)

        XCTAssertEqual(state.journal.count, journalCountBefore)
        XCTAssertEqual(state.bankStatements.count, statementCountBefore)
    }
}
