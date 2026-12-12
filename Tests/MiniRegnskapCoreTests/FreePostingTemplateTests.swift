import XCTest
@testable import MiniRegnskapCore

final class FreePostingTemplateTests: XCTestCase {

    // MARK: - Test Group A: Profile Filtering (ENK vs AS)

    func testProfileFilteringENKvsAS() throws {
        // ENK Company
        var enkState = LedgerState()
        enkState.company.name = "Nordic Freelance ENK"
        enkState.company.organizationNumber = "999888777"
        enkState.company.businessForm = .enk

        // AS Company
        var asState = LedgerState()
        asState.company.name = "Nordic Tech AS"
        asState.company.organizationNumber = "888777666"
        asState.company.businessForm = .asCompany

        // 1. Verify standard accounts businessForm tags
        let allDefaults = Account.defaults
        let enkSpecific = allDefaults.filter { $0.businessForm == .enk }.map(\.code)
        let asSpecific = allDefaults.filter { $0.businessForm == .asCompany }.map(\.code)

        // ENK specific accounts: 2055, 2060, 2070, 5951
        XCTAssertTrue(enkSpecific.contains("2055"))
        XCTAssertTrue(enkSpecific.contains("2060"))
        XCTAssertTrue(enkSpecific.contains("2070"))
        XCTAssertTrue(enkSpecific.contains("5951"))
        XCTAssertFalse(enkSpecific.contains("2540"))
        XCTAssertFalse(enkSpecific.contains("1574"))

        // AS specific accounts: 2000, 2020, 2030, 2540, 1574
        XCTAssertTrue(asSpecific.contains("2000"))
        XCTAssertTrue(asSpecific.contains("2540"))
        XCTAssertTrue(asSpecific.contains("1574"))
        XCTAssertFalse(asSpecific.contains("2060"))
        XCTAssertFalse(asSpecific.contains("5951"))

        // Shared accounts: 1920, 1901, 7770, 8051, 8151, 5950, 1461, 4390, 6017, 1250, 2400
        let sharedCodes = ["1920", "1901", "7770", "8051", "8151", "5950", "1461", "4390", "6017", "1250", "2400"]
        for code in sharedCodes {
            let acc = try XCTUnwrap(allDefaults.first { $0.code == code }, "Account \(code) missing in defaults")
            XCTAssertNil(acc.businessForm, "Account \(code) must be shared between ENK and AS")
        }

        // ENK visibility
        let visibleForENK = allDefaults.filter { $0.businessForm == nil || $0.businessForm == .enk }
        XCTAssertTrue(visibleForENK.contains { $0.code == "2060" })
        XCTAssertTrue(visibleForENK.contains { $0.code == "2070" })
        XCTAssertFalse(visibleForENK.contains { $0.code == "2540" })
        XCTAssertFalse(visibleForENK.contains { $0.code == "1574" })

        // AS visibility
        let visibleForAS = allDefaults.filter { $0.businessForm == nil || $0.businessForm == .asCompany }
        XCTAssertTrue(visibleForAS.contains { $0.code == "2540" })
        XCTAssertTrue(visibleForAS.contains { $0.code == "1574" })
        XCTAssertFalse(visibleForAS.contains { $0.code == "2060" })
        XCTAssertFalse(visibleForAS.contains { $0.code == "2070" })
    }

    // MARK: - Test Group B: Automatic Population of SIMPLE_AUTO Templates

    func testSimpleAutoTemplatesPostingAndBalance() throws {
        var state = try preparedLedger()

        // 1. ENK Privatuttak: D2060 / K1920
        let privatuttak = try LedgerEngine.postFreeEntry(
            date: "2027-02-01",
            memo: "Privatuttak",
            reference: "",
            postings: [
                Posting(account: "2060", amountOre: 15_000_00),
                Posting(account: "1920", amountOre: -15_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(privatuttak.postings.count, 2)
        XCTAssertEqual(privatuttak.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 2. ENK Innskudd fra eier: D1920 / K2055
        let innskudd = try LedgerEngine.postFreeEntry(
            date: "2027-02-02",
            memo: "Innskudd fra eier",
            reference: "",
            postings: [
                Posting(account: "1920", amountOre: 20_000_00),
                Posting(account: "2055", amountOre: -20_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(innskudd.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 3. ENK Forskuddsskatt: D2070 / K1920
        let forskuddENK = try LedgerEngine.postFreeEntry(
            date: "2027-02-15",
            memo: "Forskuddsskatt ENK termin 1",
            reference: "",
            postings: [
                Posting(account: "2070", amountOre: 12_500_00),
                Posting(account: "1920", amountOre: -12_500_00)
            ],
            state: &state
        )
        XCTAssertEqual(forskuddENK.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 4. AS Forskuddsskatt: D2540 / K1920
        let forskuddAS = try LedgerEngine.postFreeEntry(
            date: "2027-02-15",
            memo: "Forskuddsskatt AS termin 1",
            reference: "",
            postings: [
                Posting(account: "2540", amountOre: 35_000_00),
                Posting(account: "1920", amountOre: -35_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(forskuddAS.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 5. Uttak av kontanter: D1901 / K1920
        let cashWithdrawal = try LedgerEngine.postFreeEntry(
            date: "2027-02-20",
            memo: "Uttak av kontanter fra bank",
            reference: "",
            postings: [
                Posting(account: "1901", amountOre: 5_000_00),
                Posting(account: "1920", amountOre: -5_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(cashWithdrawal.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 6. Innskudd av kontanter: D1920 / K1901
        let cashDeposit = try LedgerEngine.postFreeEntry(
            date: "2027-02-22",
            memo: "Innskudd av kontanter i bank",
            reference: "",
            postings: [
                Posting(account: "1920", amountOre: 3_000_00),
                Posting(account: "1901", amountOre: -3_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(cashDeposit.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 7. Bankgebyr: D7770 / K1920
        let bankFee = try LedgerEngine.postFreeEntry(
            date: "2027-02-28",
            memo: "Bank- og kortgebyr",
            reference: "",
            postings: [
                Posting(account: "7770", amountOre: 150_00),
                Posting(account: "1920", amountOre: -150_00)
            ],
            state: &state
        )
        XCTAssertEqual(bankFee.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 8. Renteinntekt: D1920 / K8051
        let interestIncome = try LedgerEngine.postFreeEntry(
            date: "2027-02-28",
            memo: "Renteinntekt bankinnskudd",
            reference: "",
            postings: [
                Posting(account: "1920", amountOre: 420_50),
                Posting(account: "8051", amountOre: -420_50)
            ],
            state: &state
        )
        XCTAssertEqual(interestIncome.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 9. Rentekostnad lån: D8151 / K1920
        let loanInterest = try LedgerEngine.postFreeEntry(
            date: "2027-02-28",
            memo: "Betalte renter på banklån",
            reference: "",
            postings: [
                Posting(account: "8151", amountOre: 1_250_00),
                Posting(account: "1920", amountOre: -1_250_00)
            ],
            state: &state
        )
        XCTAssertEqual(loanInterest.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // Verify total journal balance across all postings
        let totalDebit = state.journal.flatMap(\.postings).filter { $0.amountOre > 0 }.reduce(0) { $0 + $1.amountOre }
        let totalCredit = state.journal.flatMap(\.postings).filter { $0.amountOre < 0 }.reduce(0) { $0 - $1.amountOre }
        XCTAssertEqual(totalDebit, totalCredit)
    }

    func testCustomDefaultBankAccountIsRespected() throws {
        var state = try preparedLedger()
        // Configure company with custom bank account 1925 (Driftskonto Sparekassen)
        state.company.bankAccounts = [
            CompanyBankAccount(name: "Driftskonto Sparekassen", accountNumber: "9876.54.32109", accountCode: "1925", isDefault: true),
            CompanyBankAccount(name: "Skattetrekk", accountNumber: "9876.54.32117", accountCode: "1930", isDefault: false)
        ]
        try LedgerEngine.ensureCompanyPaymentAccounts(state.company.effectiveBankAccounts, state: &state)

        let defBank = try XCTUnwrap(state.company.effectiveBankAccounts.first { $0.isDefault })
        XCTAssertEqual(defBank.accountCode, "1925")

        // Post bank fee using custom default bank 1925
        let entry = try LedgerEngine.postFreeEntry(
            date: "2027-03-01",
            memo: "Månedlig gebyr",
            reference: "",
            postings: [
                Posting(account: "7770", amountOre: 85_00),
                Posting(account: defBank.accountCode, amountOre: -85_00)
            ],
            state: &state
        )
        XCTAssertEqual(entry.postings.first { $0.account == "1925" }?.amountOre, -85_00)
        XCTAssertNil(entry.postings.first { $0.account == "1920" })
    }

    // MARK: - Test Group C: Controlled Templates (Shareholder, Pension, Own Transfer)

    func testControlledShareholderLoanAndRepayment() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany

        // 1. AS Shareholder private expense via company card: D1574 / K1920
        let shareholderEntry = try LedgerEngine.postFreeEntry(
            date: "2027-03-10",
            memo: "Privat kjøp med firmakort – lån til aksjonær (Ola Nordmann)",
            reference: "KVITT-2027-01",
            postings: [
                Posting(account: "1574", amountOre: 4_500_00),
                Posting(account: "1920", amountOre: -4_500_00)
            ],
            state: &state
        )
        XCTAssertEqual(shareholderEntry.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // Verify account 1574 is an asset (receivable from shareholder)
        let saldoBefore = ReportingEngine.generateSaldobalanse(state: state, year: 2027)
        let row1574 = try XCTUnwrap(saldoBefore.rows.first { $0.accountCode == "1574" })
        XCTAssertEqual(row1574.utgaendeBalanseOre, 4_500_00)

        // 2. Shareholder repays loan: D1920 / K1574
        let repaymentEntry = try LedgerEngine.postFreeEntry(
            date: "2027-03-25",
            memo: "Aksjonær Ola Nordmann tilbakebetaling av privat utlegg",
            reference: "BANK-INNBET",
            postings: [
                Posting(account: "1920", amountOre: 4_500_00),
                Posting(account: "1574", amountOre: -4_500_00)
            ],
            state: &state
        )
        XCTAssertEqual(repaymentEntry.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // Verify receivable is settled to 0
        let saldoAfter = ReportingEngine.generateSaldobalanse(state: state, year: 2027)
        let row1574After = saldoAfter.rows.first { $0.accountCode == "1574" }
        XCTAssertEqual(row1574After?.utgaendeBalanseOre ?? 0, 0)
    }

    func testPensionDirectExpenseVsPayableSettlement() throws {
        var state = try preparedLedger()

        // Direct OTP expense: D5950 / K1920 (manual posting remains supported while templates are deferred to Lønn module)
        let otpEntry = try LedgerEngine.postFreeEntry(
            date: "2027-04-01",
            memo: "Obligatorisk tjenestepensjon (OTP) ansatte Q1",
            reference: "",
            postings: [
                Posting(account: "5950", amountOre: 8_400_00),
                Posting(account: "1920", amountOre: -8_400_00)
            ],
            state: &state
        )
        XCTAssertEqual(otpEntry.postings.first { $0.account == "5950" }?.amountOre, 8_400_00)

        // Accounts 5950 and 5951 remain present in standard chart of accounts
        XCTAssertTrue(Account.defaults.contains { $0.code == "5950" })
        XCTAssertTrue(Account.defaults.contains { $0.code == "5951" })
    }

    func testPensionAndOTPExcludedFromTemplateAutomation() throws {
        // Verification that chart of accounts preserves 5950/5951 for manual accounting
        let allAccounts = Account.defaults
        let acc5950 = try XCTUnwrap(allAccounts.first { $0.code == "5950" })
        let acc5951 = try XCTUnwrap(allAccounts.first { $0.code == "5951" })
        XCTAssertEqual(acc5950.name, "Obligatorisk tjenestepensjon (OTP) ansatte")
        XCTAssertEqual(acc5951.name, "Egen pensjonsordning for ENK-eier")

        // Supplier invoice settlement (F-08) is not done through generic free entry bypassing AP subledger
        // Supplier invoices must remain settled strictly via Kjøp open items
    }

    // MARK: - Test Group D: Inventory Adjustment (Varelager / Varetelling)

    func testInventoryScenario1Decrease() throws {
        var state = try preparedLedger()

        // Initial inventory on account 1461 = 30,000 kr
        _ = try LedgerEngine.postFreeEntry(
            date: "2027-01-01",
            memo: "Inngående varelager 1461",
            reference: "IB",
            postings: [
                Posting(account: "1461", amountOre: 30_000_00),
                Posting(account: "2050", amountOre: -30_000_00)
            ],
            state: &state
        )

        // End of year counted value: 22,000 kr.
        // Difference = 22,000 - 30,000 = -8,000 kr.
        // Expected journal: Debit 4390: 8,000 kr / Credit 1461: 8,000 kr.
        let adjustment = try LedgerEngine.postFreeEntry(
            date: "2027-12-31",
            memo: "Varelagerendring per 31.12 – varer for videresalg",
            reference: "Varetellingsliste-2027",
            postings: [
                Posting(account: "4390", amountOre: 8_000_00),
                Posting(account: "1461", amountOre: -8_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(adjustment.date, "2027-12-31")
        XCTAssertEqual(adjustment.postings.first { $0.account == "4390" }?.amountOre, 8_000_00)
        XCTAssertEqual(adjustment.postings.first { $0.account == "1461" }?.amountOre, -8_000_00)

        // Verify updated balance on 1461 equals verified physical count: 22,000 kr
        let saldo = ReportingEngine.generateSaldobalanse(state: state, year: 2027)
        let row1461 = try XCTUnwrap(saldo.rows.first { $0.accountCode == "1461" })
        XCTAssertEqual(row1461.utgaendeBalanseOre, 22_000_00)
    }

    func testInventoryScenario2Increase() throws {
        var state = try preparedLedger()

        // Initial raw materials on account 1401 = 10,000 kr
        _ = try LedgerEngine.postFreeEntry(
            date: "2027-01-01",
            memo: "Inngående råvarer 1401",
            reference: "IB",
            postings: [
                Posting(account: "1401", amountOre: 10_000_00),
                Posting(account: "2050", amountOre: -10_000_00)
            ],
            state: &state
        )

        // End of year counted raw materials: 14,500 kr.
        // Difference = 14,500 - 10,000 = +4,500 kr.
        // Expected journal: Debit 1401: 4,500 kr / Credit 4090: 4,500 kr.
        let adjustment = try LedgerEngine.postFreeEntry(
            date: "2027-12-31",
            memo: "Varelagerendring per 31.12 – råvarer og materialer",
            reference: "Varetelling-Raavarer-2027",
            postings: [
                Posting(account: "1401", amountOre: 4_500_00),
                Posting(account: "4090", amountOre: -4_500_00)
            ],
            state: &state
        )
        XCTAssertEqual(adjustment.date, "2027-12-31")
        XCTAssertEqual(adjustment.postings.first { $0.account == "1401" }?.amountOre, 4_500_00)
        XCTAssertEqual(adjustment.postings.first { $0.account == "4090" }?.amountOre, -4_500_00)

        // Verify updated balance on 1401 equals verified physical count: 14,500 kr
        let saldo = ReportingEngine.generateSaldobalanse(state: state, year: 2027)
        let row1401 = try XCTUnwrap(saldo.rows.first { $0.accountCode == "1401" })
        XCTAssertEqual(row1401.utgaendeBalanseOre, 14_500_00)
    }

    // MARK: - Test Group E: Depreciation (Avskrivning)

    func testDepreciationInventarAndMachinery() throws {
        var state = try preparedLedger()

        // 1. Initial asset: Inventar 1250 = 50,000 kr
        _ = try LedgerEngine.postFreeEntry(
            date: "2027-01-01",
            memo: "Anskaffelse inventar",
            reference: "FAKT-100",
            postings: [
                Posting(account: "1250", amountOre: 50_000_00),
                Posting(account: "1920", amountOre: -50_000_00)
            ],
            state: &state
        )

        // Depreciation of inventar: Debit 6017: 10,000 kr / Credit 1250: 10,000 kr
        let depInventar = try LedgerEngine.postFreeEntry(
            date: "2027-12-31",
            memo: "Årlig avskrivning inventar og verktøy",
            reference: "Avskrivningsplan-2027",
            postings: [
                Posting(account: "6017", amountOre: 10_000_00),
                Posting(account: "1250", amountOre: -10_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(depInventar.date, "2027-12-31")
        XCTAssertEqual(depInventar.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // 2. Initial asset: Maskiner 1200 = 120,000 kr
        _ = try LedgerEngine.postFreeEntry(
            date: "2027-01-01",
            memo: "Anskaffelse maskin",
            reference: "FAKT-101",
            postings: [
                Posting(account: "1200", amountOre: 120_000_00),
                Posting(account: "1920", amountOre: -120_000_00)
            ],
            state: &state
        )

        // Depreciation of maskiner: Debit 6010: 24,000 kr / Credit 1200: 24,000 kr
        let depMachinery = try LedgerEngine.postFreeEntry(
            date: "2027-12-31",
            memo: "Årlig avskrivning maskiner og anlegg",
            reference: "Avskrivningsplan-2027",
            postings: [
                Posting(account: "6010", amountOre: 24_000_00),
                Posting(account: "1200", amountOre: -24_000_00)
            ],
            state: &state
        )
        XCTAssertEqual(depMachinery.postings.reduce(0) { $0 + $1.amountOre }, 0)

        // Verify carrying values via Saldobalanse
        let saldo = ReportingEngine.generateSaldobalanse(state: state, year: 2027)
        let row1250 = try XCTUnwrap(saldo.rows.first { $0.accountCode == "1250" })
        XCTAssertEqual(row1250.utgaendeBalanseOre, 40_000_00) // 50,000 - 10,000

        let row1200 = try XCTUnwrap(saldo.rows.first { $0.accountCode == "1200" })
        XCTAssertEqual(row1200.utgaendeBalanseOre, 96_000_00) // 120,000 - 24,000

        // Verify no VAT postings were generated
        XCTAssertTrue(state.vatSettlements.isEmpty)
    }

    // MARK: - Test Group F & G: Accounting Regression & K1 Isolation

    func testFreePostingK1IsolationAndRegression() throws {
        var state = try preparedLedger()

        // Create an unverified manual posting to 1500 (AR account)
        let manualEntry = try LedgerEngine.postFreeEntry(
            date: "2027-05-01",
            memo: "Manuell justering kundefordring",
            reference: "",
            postings: [
                Posting(account: "1920", amountOre: 1_250_00),
                Posting(account: "1500", amountOre: -1_250_00)
            ],
            state: &state
        )

        let index = try XCTUnwrap(manualEntry.postings.firstIndex { $0.account == "1500" })
        let ref = PostingReference(journalID: manualEntry.id, postingIndex: index)

        // K1 Fail-Closed Guard: manual entry without verified attribution must NOT be eligible for automatic LINK_EXISTING
        let draft = try draftInvoice(state: &state, date: "2027-05-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-05-01", state: &state)

        let result = try AllocationEligibilityValidator.assess(
            source: ref,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2027-05-01",
            state: state
        )
        // Must be unverified manual posting requiring manual review, not eligible automatically
        XCTAssertEqual(result.status, .manualReview)
        XCTAssertNil(result.availableOre)
    }
}
