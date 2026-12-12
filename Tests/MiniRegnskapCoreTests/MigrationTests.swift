import XCTest
@testable import MiniRegnskapCore

final class MigrationTests: XCTestCase {
    func testSuggestedPaymentAccountsExcludeAdvancesAndCashDifferences() {
        XCTAssertTrue(MigrationEngine.isImportedPaymentAccount("1920:10001"))
        XCTAssertTrue(MigrationEngine.isImportedPaymentAccount("1960:10001"))
        XCTAssertTrue(MigrationEngine.isImportedPaymentAccount("1901"))
        XCTAssertFalse(MigrationEngine.isImportedPaymentAccount("1571"))
        XCTAssertFalse(MigrationEngine.isImportedPaymentAccount("1572"))
        XCTAssertFalse(MigrationEngine.isImportedPaymentAccount("1909"))
    }
    func testOpeningBalanceLineWithPartyID() {
        let partyID = UUID()
        let line = OpeningBalanceLine(
            account: "1500",
            amountOre: 125_000,
            date: "2026-11-01",
            source: "SAF-T",
            memo: "Utestående faktura",
            partyID: partyID
        )
        XCTAssertEqual(line.account, "1500")
        XCTAssertEqual(line.amountOre, 125_000)
        XCTAssertEqual(line.partyID, partyID)
        XCTAssertEqual(line.date, "2026-11-01")
    }

    func testMigratedOpenItemCreationAndSettlement() {
        let itemID = UUID()
        let partyID = UUID()
        var item = MigratedOpenItem(
            id: itemID,
            type: .payable,
            partyID: partyID,
            partyName: "Leverandør AS",
            partyOrgnr: "912345678",
            invoiceNumber: "INV-2026-99",
            invoiceDate: "2026-10-15",
            dueDate: "2026-11-15",
            originalAmountOre: 50_000,
            remainingAmountOre: 50_000,
            kid: "12345678"
        )
        XCTAssertEqual(item.type, .payable)
        XCTAssertFalse(item.settled)
        XCTAssertEqual(item.remainingAmountOre, 50_000)

        let journalID = UUID()
        item.settled = true
        item.settlementJournalID = journalID
        item.remainingAmountOre = 0
        XCTAssertTrue(item.settled)
        XCTAssertEqual(item.settlementJournalID, journalID)
    }

    func testLedgerStateDecodesWithoutMigrationFieldsBackwardCompatibility() throws {
        let legacyJSON = """
        {
            "company": {
                "name": "Test AS",
                "businessForm": "as",
                "organizationNumber": "987654321",
                "address": "Gate 1",
                "postalCode": "0100",
                "city": "Oslo",
                "bankAccount": "1234.56.78903",
                "email": "test@as.example",
                "registeredInForetaksregisteret": true
            },
            "customers": [],
            "drafts": [],
            "documents": [],
            "journal": [],
            "payments": [],
            "accounts": [],
            "nextDocumentNumber": 1,
            "nextVoucherNumber": 1,
            "schemaVersion": 1,
            "revision": 0
        }
        """.data(using: .utf8)!

        let state = try JSONDecoder().decode(LedgerState.self, from: legacyJSON)
        XCTAssertEqual(state.company.name, "Test AS")
        XCTAssertEqual(state.openingBalances, [])
        XCTAssertEqual(state.migratedOpenItems, [])
    }

    func testSAFTReaderExtractsCustomersSuppliersAndOpeningBalances() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:OECD:StandardAuditFile-Tax:Norway_Financial:1.40">
          <Header>
            <AuditFileVersion>1.40</AuditFileVersion>
            <Company><RegistrationNumber>987654321</RegistrationNumber><Name>Nordic AS</Name></Company>
            <SelectionCriteria>
              <SelectionStartDate>2026-01-01</SelectionStartDate>
              <SelectionEndDate>2026-12-31</SelectionEndDate>
            </SelectionCriteria>
          </Header>
          <MasterFiles>
            <GeneralLedgerAccounts>
              <Account>
                <AccountID>1920</AccountID>
                <AccountDescription>Driftskonto</AccountDescription>
                <OpeningDebitBalance>50000.00</OpeningDebitBalance>
                <OpeningCreditBalance>0.00</OpeningCreditBalance>
              </Account>
              <Account>
                <AccountID>2050</AccountID>
                <AccountDescription>Annen egenkapital</AccountDescription>
                <OpeningDebitBalance>0.00</OpeningDebitBalance>
                <OpeningCreditBalance>50000.00</OpeningCreditBalance>
              </Account>
            </GeneralLedgerAccounts>
            <Customers>
              <Customer>
                <CustomerID>CUST-1</CustomerID>
                <Name>Kunde Nord AS</Name>
                <RegistrationNumber>999111222</RegistrationNumber>
                <PostalAddress>
                  <AddressDetail>Storgata 1</AddressDetail>
                  <PostalCode>0150</PostalCode>
                  <City>Oslo</City>
                </PostalAddress>
                <Telephone>22001122</Telephone>
                <Email>post@kundenord.example</Email>
              </Customer>
            </Customers>
            <Suppliers>
              <Supplier>
                <SupplierID>SUP-1</SupplierID>
                <Name>Leverandør Vest AS</Name>
                <RegistrationNumber>888222333</RegistrationNumber>
                <PostalAddress>
                  <AddressDetail>Strandveien 5</AddressDetail>
                  <PostalCode>5003</PostalCode>
                  <City>Bergen</City>
                </PostalAddress>
                <Telephone>55009988</Telephone>
                <Email>faktura@vest.example</Email>
              </Supplier>
            </Suppliers>
          </MasterFiles>
          <GeneralLedgerEntries>
            <Journal>
              <Transaction>
                <TransactionID>T1</TransactionID>
                <TransactionDate>2026-02-01</TransactionDate>
                <Description>Salg</Description>
                <Lines>
                  <Line><AccountID>1920</AccountID><DebitAmount>1000.00</DebitAmount><CreditAmount>0.00</CreditAmount></Line>
                  <Line><AccountID>2050</AccountID><DebitAmount>0.00</DebitAmount><CreditAmount>1000.00</CreditAmount></Line>
                </Lines>
              </Transaction>
            </Journal>
          </GeneralLedgerEntries>
        </AuditFile>
        """.data(using: .utf8)!

        let preview = try SAFTImportPreview.read(xml)

        XCTAssertEqual(preview.companyName, "Nordic AS")
        XCTAssertEqual(preview.extractedCustomers.count, 1)
        XCTAssertEqual(preview.extractedCustomers.first?.name, "Kunde Nord AS")
        XCTAssertEqual(preview.extractedCustomers.first?.organizationNumber, "999111222")
        XCTAssertEqual(preview.extractedCustomers.first?.city, "Oslo")

        XCTAssertEqual(preview.extractedSuppliers.count, 1)
        XCTAssertEqual(preview.extractedSuppliers.first?.name, "Leverandør Vest AS")
        XCTAssertEqual(preview.extractedSuppliers.first?.organizationNumber, "888222333")
        XCTAssertEqual(preview.extractedSuppliers.first?.city, "Bergen")

        XCTAssertEqual(preview.extractedOpeningBalances.count, 2)
        let bankOpening = preview.extractedOpeningBalances.first { $0.account == "1920" }
        let equityOpening = preview.extractedOpeningBalances.first { $0.account == "2050" }
        XCTAssertEqual(bankOpening?.amountOre, 5_000_000)
        XCTAssertEqual(equityOpening?.amountOre, -5_000_000)

        XCTAssertEqual(preview.extractedJournalEntries.count, 1)
        XCTAssertEqual(preview.extractedJournalEntries.first?.postings.count, 2)

        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        state.company.organizationNumber = "987654321"
        let summary = try MigrationEngine.commit(preview, migrationDate: "2026-02-02", state: &state)

        XCTAssertEqual(summary.openingBalanceCount, 2)
        XCTAssertEqual(summary.importedJournalCount, 1)
        XCTAssertEqual(state.journal.count, 1)
        XCTAssertEqual(state.journal.first?.memo, "Salg")
        XCTAssertEqual(state.journal.first?.postings.first?.account, "1920")
        XCTAssertTrue(state.openingBalances.allSatisfy { $0.date == "2026-01-01" })
    }

    func testPreservesSeparateBankSubaccountsAsPaymentAccounts() throws {
        let preview = SAFTImportPreview(
            version: "1.30", companyName: "TestBed AS", organizationNumber: "999000111",
            accounts: [SAFTAccountSummary(code: "1920:10001", name: "Bank A"),
                       SAFTAccountSummary(code: "1920:10002", name: "Bank B"),
                       SAFTAccountSummary(code: "2050", name: "Egenkapital")],
            transactions: [], invalidTransactionCount: 0, missingAccountLineCount: 0,
            startDate: "2026-01-01", endDate: "2026-12-31", transactionStartDate: nil, transactionEndDate: nil,
            extractedOpeningBalances: [
                OpeningBalanceLine(account: "1920:10001", amountOre: 10_001, date: "2026-01-01", source: "SAF-T"),
                OpeningBalanceLine(account: "1920:10002", amountOre: 20_002, date: "2026-01-01", source: "SAF-T"),
                OpeningBalanceLine(account: "2050", amountOre: -30_003, date: "2026-01-01", source: "SAF-T")
            ]
        )
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        state.company.organizationNumber = "999000111"
        let summary = try MigrationEngine.commit(preview, migrationDate: "2026-01-01", state: &state)
        XCTAssertEqual(summary.totalDebitOre, 30_003)
        XCTAssertEqual(state.openingBalances.filter { $0.account.hasPrefix("1920:") }.count, 2)
        XCTAssertEqual(state.accounts.filter { $0.code.hasPrefix("1920:") && $0.payment }.count, 2)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
    }

    func testRejectsWrongFirmAndUnreconciledOpenItemsWithoutMutatingLedger() {
        let preview = SAFTImportPreview(
            version: "1.30", companyName: "Other AS", organizationNumber: "999000111",
            accounts: [SAFTAccountSummary(code: "1920", name: "Bank"),
                       SAFTAccountSummary(code: "2400", name: "Leverandørgjeld")],
            transactions: [], invalidTransactionCount: 0, missingAccountLineCount: 0,
            startDate: "2026-01-01", endDate: "2026-12-31", transactionStartDate: nil, transactionEndDate: nil,
            extractedOpeningBalances: [
                OpeningBalanceLine(account: "1920", amountOre: 83_730, date: "2026-01-01", source: "SAF-T"),
                OpeningBalanceLine(account: "2400", amountOre: -83_730, date: "2026-01-01", source: "SAF-T")
            ],
            extractedOpenItems: [MigratedOpenItem(type: .payable, partyID: nil, partyName: "Leverandør",
                                                 partyOrgnr: "", invoiceNumber: "A-1", invoiceDate: "2026-01-01",
                                                 dueDate: "", originalAmountOre: 138_432, remainingAmountOre: 138_432)]
        )
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        state.company.organizationNumber = "888000111"
        let original = state
        XCTAssertThrowsError(try MigrationEngine.commit(preview, migrationDate: "2026-11-01", state: &state)) {
            XCTAssertTrue($0.localizedDescription.contains("Organisasjonsnummeret"))
        }
        XCTAssertEqual(state, original)
        state.company.organizationNumber = "999000111"
        let matchedFirm = state
        XCTAssertThrowsError(try MigrationEngine.commit(preview, migrationDate: "2026-11-01", state: &state)) {
            XCTAssertTrue($0.localizedDescription.contains("Åpne poster"))
        }
        XCTAssertEqual(state, matchedFirm)
    }

    func testRejectsPartyBalancePlaceholderEvenWhenControlAccountMatches() {
        let preview = SAFTImportPreview(
            version: "1.30", companyName: "Test AS", organizationNumber: "999000111",
            accounts: [SAFTAccountSummary(code: "1920", name: "Bank"),
                       SAFTAccountSummary(code: "2400", name: "Leverandørgjeld")],
            transactions: [], invalidTransactionCount: 0, missingAccountLineCount: 0,
            startDate: "2026-01-01", endDate: "2026-12-31", transactionStartDate: nil, transactionEndDate: nil,
            extractedOpeningBalances: [
                OpeningBalanceLine(account: "1920", amountOre: 83_730, date: "2026-01-01", source: "SAF-T"),
                OpeningBalanceLine(account: "2400", amountOre: -83_730, date: "2026-01-01", source: "SAF-T")
            ],
            extractedOpenItems: [MigratedOpenItem(type: .payable, partyID: nil, partyName: "Supplier",
                                                 invoiceNumber: "Saldo-S1", invoiceDate: "2026-01-01", dueDate: "",
                                                 originalAmountOre: 83_730, remainingAmountOre: 83_730)]
        )
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        state.company.organizationNumber = "999000111"
        let original = state
        XCTAssertThrowsError(try MigrationEngine.commit(preview, migrationDate: "2026-01-02", state: &state)) {
            XCTAssertTrue($0.localizedDescription.contains("fakturanummer eller forfallsdato"))
        }
        XCTAssertEqual(state, original)
    }
}
