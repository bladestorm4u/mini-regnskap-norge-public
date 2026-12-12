import XCTest
@testable import MiniRegnskapCore

final class SAFTImportPreviewTests: XCTestCase {
    private func sample(version: String = "1.40", secondCredit: String = "100.00") -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:OECD:StandardAuditFile-Tax:Norway_Financial:\(version)">
          <Header><AuditFileVersion>\(version)</AuditFileVersion><Company><RegistrationNumber>987654321</RegistrationNumber><Name>Test AS</Name></Company><SelectionCriteria><SelectionStartDate>2026-01-01</SelectionStartDate><SelectionEndDate>2026-12-31</SelectionEndDate></SelectionCriteria></Header>
          <MasterFiles>
            <Account><AccountID>1920</AccountID><AccountDescription>Bank</AccountDescription></Account>
            <Account><AccountID>3000</AccountID><AccountDescription>Salgsinntekt</AccountDescription></Account>
          </MasterFiles>
          <GeneralLedgerEntries><Journal><Transaction>
            <TransactionID>voucher-1</TransactionID><TransactionDate>2026-11-01</TransactionDate><Description>Test sale</Description>
            <Lines>
              <Line><AccountID>1920</AccountID><DebitAmount>100.00</DebitAmount><CreditAmount>0</CreditAmount></Line>
              <Line><AccountID>3000</AccountID><DebitAmount>0</DebitAmount><CreditAmount>\(secondCredit)</CreditAmount></Line>
            </Lines>
          </Transaction></Journal></GeneralLedgerEntries>
        </AuditFile>
        """.utf8)
    }

    func testReadsHeaderAccountsAndBalancedTransactionsWithoutWritingLedger() throws {
        let preview = try SAFTImportPreview.read(sample())

        XCTAssertEqual(preview.version, "1.40")
        XCTAssertEqual(preview.companyName, "Test AS")
        XCTAssertEqual(preview.organizationNumber, "987654321")
        XCTAssertEqual(preview.accounts.map(\.code), ["1920", "3000"])
        XCTAssertEqual(preview.accounts.map(\.name), ["Bank", "Salgsinntekt"])
        XCTAssertEqual(preview.sourceTransactionCount, 1)
        XCTAssertEqual(preview.startDate, "2026-01-01")
        XCTAssertEqual(preview.endDate, "2026-12-31")
        XCTAssertEqual(preview.transactionStartDate, "2026-11-01")
        XCTAssertEqual(preview.transactionEndDate, "2026-11-01")
        XCTAssertEqual(preview.unbalancedTransactionCount, 0)
        XCTAssertEqual(preview.invalidTransactionCount, 0)
    }

    func testPreservesSourceSubaccountIdentifierVerbatimForFutureMapping() throws {
        let source = String(decoding: sample(), as: UTF8.self)
            .replacingOccurrences(of: "<AccountID>1920</AccountID>", with: "<AccountID>1920:10001</AccountID>")
        let preview = try SAFTImportPreview.read(Data(source.utf8))

        XCTAssertEqual(preview.accounts.first?.code, "1920:10001")
        XCTAssertTrue(preview.accountCodesUsed.contains("1920:10001"))
        XCTAssertTrue(preview.transactions.first?.accountCodes.contains("1920:10001") == true)
    }

    func testReportsUnbalancedSourceTransactionForManualReview() throws {
        let preview = try SAFTImportPreview.read(sample(secondCredit: "99.99"))

        XCTAssertEqual(preview.unbalancedTransactionCount, 1)
        XCTAssertEqual(preview.transactions.first?.debitOre, 10_000)
        XCTAssertEqual(preview.transactions.first?.creditOre, 9_999)
    }

    func testRejectsUnsupportedVersionAndExternalEntityDeclarations() {
        XCTAssertThrowsError(try SAFTImportPreview.read(sample(version: "1.20")))
        XCTAssertThrowsError(try SAFTImportPreview.read(Data("<!DOCTYPE x [<!ENTITY e SYSTEM 'file:///etc/passwd'>]><AuditFile/>".utf8)))
    }

    func testReadsLegacyDescriptionElementForAccounts() throws {
        let legacy = String(decoding: sample(), as: UTF8.self)
            .replacingOccurrences(of: "AccountDescription", with: "Description")
        let preview = try SAFTImportPreview.read(Data(legacy.utf8))
        XCTAssertEqual(preview.accounts.map(\.name), ["Bank", "Salgsinntekt"])
    }

    func testFallsBackToTransactionCoverageWhenSelectionPeriodIsMissing() throws {
        let withoutSelection = String(decoding: sample(), as: UTF8.self)
            .replacingOccurrences(of: "<SelectionCriteria><SelectionStartDate>2026-01-01</SelectionStartDate><SelectionEndDate>2026-12-31</SelectionEndDate></SelectionCriteria>", with: "")
        let preview = try SAFTImportPreview.read(Data(withoutSelection.utf8))

        XCTAssertEqual(preview.startDate, "2026-11-01")
        XCTAssertEqual(preview.endDate, "2026-11-01")
        XCTAssertEqual(preview.transactionStartDate, "2026-11-01")
        XCTAssertEqual(preview.transactionEndDate, "2026-11-01")
    }

    func testReadsNestedSAFTTaxInformationIntoHistoricalVAT() throws {
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:OECD:StandardAuditFile-Tax:Norway_Financial:1.30">
          <Header><AuditFileVersion>1.30</AuditFileVersion><Company><RegistrationNumber>987654321</RegistrationNumber><Name>Test AS</Name></Company><SelectionCriteria><SelectionStartDate>2026-01-01</SelectionStartDate></SelectionCriteria></Header>
          <MasterFiles><TaxTable><TaxCodeDetails><TaxCode>10</TaxCode><StandardTaxCode>1</StandardTaxCode></TaxCodeDetails></TaxTable></MasterFiles>
          <GeneralLedgerEntries><Journal>
            <Transaction><TransactionID>S-1</TransactionID><TransactionDate>2026-02-01</TransactionDate><Description>Salg</Description>
              <Line><AccountID>1500</AccountID><DebitAmount><Amount>125.00</Amount></DebitAmount></Line>
              <Line><AccountID>3020</AccountID><CreditAmount><Amount>100.00</Amount></CreditAmount><TaxInformation><TaxCode>3</TaxCode><TaxBase>100.00</TaxBase><DebitTaxAmount><Amount>25.00</Amount></DebitTaxAmount></TaxInformation></Line>
              <Line><AccountID>2700</AccountID><CreditAmount><Amount>25.00</Amount></CreditAmount></Line>
            </Transaction>
            <Transaction><TransactionID>K-1</TransactionID><TransactionDate>2026-02-02</TransactionDate><Description>Kjøp</Description>
              <Line><AccountID>6553</AccountID><DebitAmount><Amount>100.00</Amount></DebitAmount><TaxInformation><TaxCode>10</TaxCode><TaxBase>100.00</TaxBase><DebitTaxAmount><Amount>25.00</Amount></DebitTaxAmount></TaxInformation></Line>
              <Line><AccountID>2710</AccountID><DebitAmount><Amount>25.00</Amount></DebitAmount></Line>
              <Line><AccountID>2400</AccountID><CreditAmount><Amount>125.00</Amount></CreditAmount></Line>
            </Transaction>
          </Journal></GeneralLedgerEntries>
        </AuditFile>
        """.utf8)
        let preview = try SAFTImportPreview.read(xml)
        XCTAssertEqual(preview.extractedJournalEntries.count, 2)
        XCTAssertEqual(preview.extractedJournalEntries[0].vat, [VATBreakdown(code: .output25, baseOre: 10_000, taxOre: 2_500)])
        XCTAssertEqual(preview.extractedJournalEntries[1].vat, [VATBreakdown(code: .input25, baseOre: 10_000, taxOre: -2_500)])
        XCTAssertEqual(preview.unsupportedTaxCodes, [])
    }

    func testClosingSupplierBalanceNetsOpeningAndMovementsBeforeInferringOpenItems() throws {
        let xml = Data("""
        <AuditFile xmlns="urn:StandardAuditFile-Taxation-Financial:NO">
          <Header><AuditFileVersion>1.30</AuditFileVersion><Company><RegistrationNumber>987654321</RegistrationNumber><Name>Test AS</Name></Company><SelectionCriteria><SelectionStartDate>2026-01-01</SelectionStartDate></SelectionCriteria></Header>
          <MasterFiles><Suppliers>
            <Supplier><SupplierID>S-CREDIT</SupplierID><Name>Credit supplier</Name><BalanceAccount><AccountID>2400</AccountID><OpeningDebitBalance>0.02</OpeningDebitBalance></BalanceAccount></Supplier>
            <Supplier><SupplierID>S-PAID</SupplierID><Name>Paid supplier</Name><BalanceAccount><AccountID>2400</AccountID><OpeningCreditBalance>547.00</OpeningCreditBalance></BalanceAccount></Supplier>
            <Supplier><SupplierID>S-A</SupplierID><Name>Supplier A</Name></Supplier>
            <Supplier><SupplierID>S-B</SupplierID><Name>Supplier B</Name></Supplier>
          </Suppliers></MasterFiles>
          <GeneralLedgerEntries><Journal>
            <Transaction><TransactionID>PAY-1</TransactionID><TransactionDate>2026-02-01</TransactionDate>
              <Line><AccountID>2400</AccountID><SupplierID>S-PAID</SupplierID><DebitAmount>547.00</DebitAmount></Line>
              <Line><AccountID>1920</AccountID><CreditAmount>547.00</CreditAmount></Line>
            </Transaction>
            <Transaction><TransactionID>BUY-1</TransactionID><TransactionDate>2026-03-01</TransactionDate>
              <Line><AccountID>6553</AccountID><DebitAmount>264.00</DebitAmount></Line>
              <Line><AccountID>2400</AccountID><SupplierID>S-A</SupplierID><CreditAmount>264.00</CreditAmount></Line>
            </Transaction>
            <Transaction><TransactionID>BUY-2</TransactionID><TransactionDate>2026-04-01</TransactionDate>
              <Line><AccountID>6553</AccountID><DebitAmount>573.32</DebitAmount></Line>
              <Line><AccountID>2400</AccountID><SupplierID>S-B</SupplierID><CreditAmount>573.32</CreditAmount></Line>
            </Transaction>
          </Journal></GeneralLedgerEntries>
        </AuditFile>
        """.utf8)
        let preview = try SAFTImportPreview.read(xml)
        let payable = preview.extractedOpenItems.filter { $0.type == .payable }
        XCTAssertEqual(payable.count, 2)
        XCTAssertEqual(payable.reduce(0) { $0 + $1.remainingAmountOre }, 83_732)
        XCTAssertEqual(Set(payable.map(\.partyName)), ["Supplier A", "Supplier B"])
        XCTAssertTrue(payable.allSatisfy { $0.dueDate.isEmpty && $0.invoiceNumber.hasPrefix("Saldo-") })
    }

    func testIndustryAndReducedVATAccountsAreAvailableForBothBusinessForms() {
        let requiredAccounts: [String: AccountCategory] = [
            "1920": .asset, "1960": .asset, "2390": .liability, "2701": .liability, "2711": .liability, "3020": .income,
            "4030": .expense, "4130": .expense, "4230": .expense, "4330": .expense,
            "6553": .expense, "7740": .expense, "7798": .expense, "8160": .expense,
            "3030": .income, "3040": .income, "3050": .income
        ]
        let byCode = Dictionary(uniqueKeysWithValues: Account.defaults.map { ($0.code, $0) })

        for (code, category) in requiredAccounts {
            XCTAssertEqual(byCode[code]?.category, category, "Unexpected or missing category for account \(code)")
            XCTAssertNil(byCode[code]?.businessForm, "Industry account \(code) must be available to both ENK and AS")
        }
        XCTAssertEqual(byCode["3030"]?.name, "Salgsinntekt varer, middels MVA-sats")
        XCTAssertEqual(byCode["3050"]?.name, "Salgsinntekt tjenester, lav MVA-sats")
        XCTAssertEqual(Set(Account.defaults.map(\.code)).count, Account.defaults.count)

        var olderLedger = LedgerState()
        olderLedger.accounts.removeAll { requiredAccounts[$0.code] != nil }
        LedgerEngine.installMissingDefaultAccounts(in: &olderLedger)
        XCTAssertTrue(requiredAccounts.keys.allSatisfy { code in olderLedger.accounts.contains { $0.code == code } })
    }
}
