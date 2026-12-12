import Foundation
import XCTest
@testable import MiniRegnskapCore

final class BankIdentityWorkFixTests: XCTestCase {
    func testLegacyDuplicateLoadsAndUnrelatedChangesCommitButNewDuplicateIsRejected() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bank-legacy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try LocalRepository(directory: dir)
        var legacy = try repo.load()
        let a = CompanyBankAccount(type: "bank", name: "A", accountNumber: "12345678903", accountCode: "1920")
        let b = CompanyBankAccount(type: "vanlig", name: "B", accountNumber: "12345678903", accountCode: "1920:1")
        legacy.company.bankAccounts = [a, b]
        try JSONEncoder().encode(legacy).write(to: dir.appendingPathComponent("ledger.json"))
        var loaded = try repo.load()
        XCTAssertEqual(loaded.company.bankAccounts.count, 2)
        loaded.company.name = "TestBed AS"
        let saved = try repo.commit(loaded)
        XCTAssertEqual(saved.company.bankAccounts.count, 2)
        var bad = saved
        bad.company.bankAccounts.append(CompanyBankAccount(type: "bank", name: "C", accountNumber: "12345678903", accountCode: "1920:2"))
        XCTAssertThrowsError(try repo.commit(bad))
        XCTAssertEqual(try repo.load().company.bankAccounts.count, 2)
    }

    func testBankAliasDuplicateAndMissingProviderIdentifierAreRejected() throws {
        let a = CompanyBankAccount(type: "bank", name: "A", accountNumber: "12345678903", accountCode: "1920")
        let b = CompanyBankAccount(type: "vanlig", name: "B", accountNumber: "123 45 678903", accountCode: "1920:1")
        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([a, b]))
        let ibanOnly = CompanyBankAccount(type: "utenlandsk", name: "Same account", accountNumber: "", accountCode: "1920:3", iban: "NO7112345678903")
        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([a, ibanOnly]))
        let unknownForeign = CompanyBankAccount(type: "utenlandsk", provider: "Foreign Bank", name: "Foreign", accountNumber: "GB-ABCD", accountCode: "1920:4")
        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([unknownForeign]))
        XCTAssertTrue(LedgerEngine.ibanIsValid("NO71 1234 5678 903"))
        XCTAssertFalse(LedgerEngine.ibanIsValid("NO00 1234 5678 903"))
        let missing = CompanyBankAccount(type: "betalingstjeneste", provider: "Stripe", name: "Stripe", accountNumber: "", accountCode: "1925")
        XCTAssertThrowsError(try LedgerEngine.validateCompanyBankAccounts([missing]))
        let stripe = CompanyBankAccount(type: "betalingstjeneste", provider: "Stripe", name: "Stripe", accountNumber: "example@example.invalid", accountCode: "1925")
        let paypal = CompanyBankAccount(type: "betalingstjeneste", provider: "PayPal", name: "PayPal", accountNumber: "example@example.invalid", accountCode: "1980")
        XCTAssertNoThrow(try LedgerEngine.validateCompanyBankAccounts([stripe, paypal]))
    }

    func testNewBankSubaccountsAreUnusedAndRemainDistinct() throws {
        var state = LedgerState()
        let a = try LedgerEngine.nextAvailableBankAccountCode(in: state)
        state.accounts.append(Account(code: a, name: "Test account", category: .asset, payment: true))
        let b = try LedgerEngine.nextAvailableBankAccountCode(in: state, reserved: ["1920:2"])
        XCTAssertNotEqual(a, b)
        XCTAssertNotEqual(b, "1920:2")
        XCTAssertEqual(CompanyBankAccount.defaultGLCode(for: "skattetrekk"), "1950")
    }
    func testAllocatedBankSubaccountIsIncludedInBalanceAndSAFT() throws {
        var state = try preparedLedger(vat: false)
        let code = try LedgerEngine.nextAvailableBankAccountCode(in: state)
        let bank = CompanyBankAccount(type: "bank", name: "Synthetic Bank", accountNumber: "12345678903", accountCode: code)
        try LedgerEngine.ensureCompanyPaymentAccounts([bank], state: &state)
        _ = try LedgerEngine.postFreeEntry(date: "2026-06-01", memo: "Synthetic bank deposit", postings: [
            Posting(account: code, amountOre: 10_000), Posting(account: "3000", amountOre: -10_000)
        ], state: &state)
        let balance = ReportingEngine.generateBalanserapport(state: state, year: 2026)
        XCTAssertTrue(balance.omlopsmidler.rows.contains { $0.accountCode == code && $0.utgaendeBalanseOre == 10_000 })
        XCTAssertTrue(balance.isBalanced)
        XCTAssertTrue(SAFTExporter.export(state: state, year: 2026).contains(code))
    }

}
