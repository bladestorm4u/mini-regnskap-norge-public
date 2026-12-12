import XCTest
@testable import MiniRegnskapCore

final class SandboxE2ETests: XCTestCase {
    func testEndToEndSandboxFlow() throws {
        let sandboxFolder = URL(fileURLWithPath: "/private/tmp/TestBed-AS-Sandbox-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandboxFolder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: sandboxFolder)
        }

        let ledgerURL = sandboxFolder.appendingPathComponent("ledger.json")

        // STEP 1: INITIALIZE EMPTY COMPANY "TestBed AS"
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        state.company.name = "TestBed AS"
        state.company.organizationNumber = "999000111"
        state.company.businessForm = .asCompany
        state.company.address = "Testveien 1"
        state.company.postalCode = "0100"
        state.company.city = "Oslo"

        // Ensure state is completely empty of transactions and opening balances
        state.openingBalances = []
        state.journal = []
        state.customers = []
        state.suppliers = []

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        try encoder.encode(state).write(to: ledgerURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: ledgerURL.path))
        XCTAssertEqual(state.company.name, "TestBed AS")
        XCTAssertEqual(state.journal.count, 0)
        XCTAssertEqual(state.openingBalances.count, 0)

        // STEP 2: TEST SAF-T MIGRERING
        let saftXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:OECD:StandardAuditFile-Tax:Norway_Financial:1.30">
          <Header>
            <AuditFileVersion>1.30</AuditFileVersion>
            <Company>
              <RegistrationNumber>999000111</RegistrationNumber>
              <Name>TestBed AS</Name>
            </Company>
            <SelectionCriteria>
              <PeriodStart>2026-01-01</PeriodStart>
              <PeriodEnd>2026-12-31</PeriodEnd>
            </SelectionCriteria>
          </Header>
          <MasterFiles>
            <GeneralLedgerAccounts>
              <Account>
                <AccountID>1920</AccountID>
                <AccountDescription>Driftskonto</AccountDescription>
                <OpeningDebitBalance>100000.00</OpeningDebitBalance>
                <OpeningCreditBalance>0.00</OpeningCreditBalance>
              </Account>
              <Account>
                <AccountID>2050</AccountID>
                <AccountDescription>Annen egenkapital</AccountDescription>
                <OpeningDebitBalance>0.00</OpeningDebitBalance>
                <OpeningCreditBalance>100000.00</OpeningCreditBalance>
              </Account>
            </GeneralLedgerAccounts>
            <Customers>
              <Customer>
                <CustomerID>CUST-001</CustomerID>
                <Name>Kunde Alpha AS</Name>
                <RegistrationNumber>911222333</RegistrationNumber>
                <City>Oslo</City>
              </Customer>
            </Customers>
            <Suppliers>
              <Supplier>
                <SupplierID>SUPP-001</SupplierID>
                <Name>Leverandør Beta AS</Name>
                <RegistrationNumber>988777666</RegistrationNumber>
                <City>Bergen</City>
              </Supplier>
            </Suppliers>
          </MasterFiles>
        </AuditFile>
        """

        let saftData = Data(saftXML.utf8)
        let preview = try SAFTImportPreview.read(saftData)

        XCTAssertEqual(preview.companyName, "TestBed AS")
        XCTAssertEqual(preview.extractedOpeningBalances.count, 2)
        XCTAssertEqual(preview.extractedCustomers.count, 1)
        XCTAssertEqual(preview.extractedSuppliers.count, 1)

        let summary = try MigrationEngine.commit(preview, migrationDate: "2026-01-01", state: &state)
        XCTAssertEqual(summary.openingBalanceCount, 2)
        XCTAssertEqual(summary.addedCustomers, 1)
        XCTAssertEqual(summary.addedSuppliers, 1)
        XCTAssertEqual(summary.totalDebitOre, 10_000_000)
        XCTAssertEqual(summary.totalCreditOre, 10_000_000)

        // Save committed state to ledger.json
        try encoder.encode(state).write(to: ledgerURL)

        // Verify re-read from disk
        let savedStateAfterMigration = try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: ledgerURL))
        XCTAssertEqual(savedStateAfterMigration.openingBalances.count, 2)
        XCTAssertEqual(savedStateAfterMigration.customers.first?.name, "Kunde Alpha AS")
        XCTAssertEqual(savedStateAfterMigration.suppliers.first?.name, "Leverandør Beta AS")

        // STEP 3: TEST FRI POSTERING (ATTACHMENTS & UNBALANCED REJECTION)
        // 3.1 Unbalanced entry test (differs by 1 kr / 100 øre)
        let unbalancedPostings = [
            Posting(account: "2060", amountOre: 1_000_000), // 10.000 kr
            Posting(account: "1920", amountOre: -999_900)   // 9.999 kr -> Lệch 1 kr!
        ]
        XCTAssertThrowsError(try LedgerEngine.postFreeEntry(
            date: "2026-03-01",
            memo: "Ubalansert uttak",
            postings: unbalancedPostings,
            state: &state
        ), "Systemet MẢI từ chối bút toán lệch")

        // 3.2 Balanced entry test: Egenuttak 10.000 kr with attachment
        let balancedPostings = [
            Posting(account: "2060", amountOre: 1_000_000), // Debet 2060: 10.000 kr
            Posting(account: "1920", amountOre: -1_000_000)  // Kredit 1920: 10.000 kr
        ]
        let virtualAttachment = "attachments/egenuttak-bilag-101.pdf"
        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-03-01",
            memo: "Egenuttak mars 2026",
            reference: "UTTAK-01",
            postings: balancedPostings,
            attachmentPaths: [virtualAttachment],
            state: &state
        )

        XCTAssertEqual(entry.number, 1)
        XCTAssertEqual(entry.attachmentPaths, [virtualAttachment])
        XCTAssertEqual(state.journal.count, 1)

        // Save entry to ledger.json
        try encoder.encode(state).write(to: ledgerURL)

        // STEP 4: TEST REPORTING (ACCUMULATED BALANCE VERIFICATION)
        let savedState = try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: ledgerURL))
        let saldoReport = ReportingEngine.generateSaldobalanse(state: savedState, year: 2026)

        XCTAssertTrue(saldoReport.isBalanced, "Saldobalanse må gå opp (Debet == Kredit)")

        let bankRow = try XCTUnwrap(saldoReport.rows.first { $0.accountCode == "1920" })
        XCTAssertEqual(bankRow.inngaendeBalanseOre, 10_000_000, "TK 1920 inngående balanse må være 100 000 kr")
        XCTAssertEqual(bankRow.kreditBevegelseOre, 1_000_000, "TK 1920 kredit bevegelse må være 10 000 kr")
        XCTAssertEqual(bankRow.utgaendeBalanseOre, 9_000_000, "TK 1920 utgående balanse må være 90 000 kr (100k - 10k)")

        let egenuttakRow = try XCTUnwrap(saldoReport.rows.first { $0.accountCode == "2060" })
        XCTAssertEqual(egenuttakRow.inngaendeBalanseOre, 0, "TK 2060 inngående balanse må være 0 kr")
        XCTAssertEqual(egenuttakRow.debetBevegelseOre, 1_000_000, "TK 2060 debet bevegelse må være 10 000 kr")
        XCTAssertEqual(egenuttakRow.utgaendeBalanseOre, 1_000_000, "TK 2060 utgående balanse må være 10 000 kr")

        let egenkapitalRow = try XCTUnwrap(saldoReport.rows.first { $0.accountCode == "2050" })
        XCTAssertEqual(egenkapitalRow.inngaendeBalanseOre, -10_000_000, "TK 2050 inngående balanse må være -100 000 kr")
        XCTAssertEqual(egenkapitalRow.utgaendeBalanseOre, -10_000_000, "TK 2050 utgående balanse må være -100 000 kr")

        // STEP 5: CLEANUP VERIFICATION
        // (Cleaned up by defer block, but let's assert cleanup here explicitly)
        try FileManager.default.removeItem(at: sandboxFolder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sandboxFolder.path), "Sandbox folder må slettes fullstendig")
    }
}
