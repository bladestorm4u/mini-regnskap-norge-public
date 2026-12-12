import XCTest
@testable import MiniRegnskapCore

final class ExportTests: XCTestCase {
    func testSupplementaryClaimAccountsUseBusinessStatementGroupingCodes() throws {
        let xml = SAFTExporter.export(state: LedgerState(), year: 2026)
        func accountBlock(_ code: String) throws -> String {
            let start = try XCTUnwrap(xml.range(of: "<AccountID>\(code)</AccountID>"))
            let end = try XCTUnwrap(xml.range(of: "</Account>", range: start.upperBound..<xml.endIndex))
            return String(xml[start.lowerBound..<end.upperBound])
        }
        XCTAssertTrue(try accountBlock("8055").contains("<GroupingCode>8050</GroupingCode>"))
        XCTAssertTrue(try accountBlock("2915").contains("<GroupingCategory>kortsiktigGjeld</GroupingCategory>"))
        XCTAssertTrue(try accountBlock("2915").contains("<GroupingCode>2910</GroupingCode>"))
        XCTAssertTrue(try accountBlock("8155").contains("<GroupingCode>8150</GroupingCode>"))
        XCTAssertTrue(try accountBlock("7798").contains("<GroupingCode>7700</GroupingCode>"))
        XCTAssertTrue(try accountBlock("3900").contains("<GroupingCategory>annenDriftsinntekt</GroupingCategory>"))
        XCTAssertTrue(try accountBlock("3900").contains("<GroupingCode>3900</GroupingCode>"))
    }
    func testCompleteArchiveRestoresLedgerFromZIP() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("export-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = try LocalRepository(directory: root.appendingPathComponent("book", isDirectory: true))
        defer { repository.releaseLock() }
        var state = try repository.load()
        state.company.name = "Arkiv Test AS"
        state = try repository.commit(state)
        let zip = root.appendingPathComponent("komplett.zip")
        try ExportArchive.write(kind: .complete, repository: repository, to: zip)
        XCTAssertGreaterThan(try Data(contentsOf: zip).count, 100)
        // Saving a newer export to the same path must keep a readable archive.
        try ExportArchive.write(kind: .complete, repository: repository, to: zip)
        XCTAssertGreaterThan(try Data(contentsOf: zip).count, 100)
        let extracted = root.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, extracted.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let bundle = extracted.appendingPathComponent("Mini Regnskap eksport", isDirectory: true)
        let backup = bundle.appendingPathComponent("Komplett regnskapsarkiv", isDirectory: true)
        try LocalRepository.verifyBackup(at: backup)
        let year = Calendar.current.component(.year, from: Date())
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("SAF-T/SAF-T-\(year).xml").path))
        let bytes = try Data(contentsOf: backup.appendingPathComponent("ledger.json"))
        XCTAssertEqual(try JSONDecoder().decode(LedgerState.self, from: bytes).company.name, "Arkiv Test AS")
    }
    private func makePopulatedState() throws -> LedgerState {
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        state.company.name = "Fjord Tech AS"
        state.company.organizationNumber = "998877665"
        state.company.address = "Havnegata 12"
        state.company.postalCode = "0150"
        state.company.city = "Oslo"

        state.customers.append(Customer(
            id: UUID(),
            name: "Nordic Media AS",
            organizationNumber: "912345678",
            address: "Storgata 1",
            postalCode: "0180",
            city: "Oslo",
            email: "post@nordicmedia.example",
            phone: "22334455"
        ))

        state.suppliers.append(Supplier(
            id: UUID(),
            name: "Sky Cloud Services AS",
            organizationNumber: "987654321",
            address: "Teknologiveien 3",
            postalCode: "7030",
            city: "Trondheim",
            email: "billing@skycloud.example",
            phone: "73001122"
        ))

        // Opening balance for 2026
        state.openingBalances = [
            OpeningBalanceLine(account: "1920", amountOre: 100_000_00, date: "2026-01-01", source: "SAF-T", memo: "IB Bank"),
            OpeningBalanceLine(account: "2050", amountOre: -100_000_00, date: "2026-01-01", source: "SAF-T", memo: "IB Egenkapital")
        ]

        // Transactions in 2026
        _ = try LedgerEngine.postFreeEntry(
            date: "2026-03-15",
            memo: "Programvarelisens",
            reference: "INV-101",
            postings: [
                Posting(account: "6553", amountOre: 50_000_00),
                Posting(account: "1920", amountOre: -50_000_00)
            ],
            state: &state
        )

        _ = try LedgerEngine.postFreeEntry(
            date: "2026-06-20",
            memo: "Konsulenttjenester salg",
            reference: "SALG-201",
            postings: [
                Posting(account: "1920", amountOre: 80_000_00),
                Posting(account: "3000", amountOre: -80_000_00)
            ],
            state: &state
        )

        return state
    }

    func testSAFTExporterGeneratesValidXMLAndRoundTripsThroughPreviewReader() throws {
        let state = try makePopulatedState()
        let xml = SAFTExporter.export(state: state, year: 2026, version: "1.40")
        if let output = ProcessInfo.processInfo.environment["MINIREGNSKAP_SYNTHETIC_SAFT_OUTPUT"] {
            try xml.write(toFile: output, atomically: true, encoding: .utf8)
        }

        XCTAssertTrue(xml.contains("<AuditFileVersion>1.40</AuditFileVersion>"))
        XCTAssertTrue(xml.contains("<Name>Fjord Tech AS</Name>"))
        XCTAssertTrue(xml.contains("<RegistrationNumber>998877665</RegistrationNumber>"))
        XCTAssertTrue(xml.contains("<AccountID>1920</AccountID>"))
        XCTAssertTrue(xml.contains("<Name>Nordic Media AS</Name>"))
        XCTAssertTrue(xml.contains("<Name>Sky Cloud Services AS</Name>"))
        XCTAssertTrue(xml.contains("<TransactionID>1</TransactionID>"))
        XCTAssertTrue(xml.contains("<TransactionID>2</TransactionID>"))

        // Round-trip test: Feed exported XML directly to SAFTImportPreview.read
        let preview = try SAFTImportPreview.read(Data(xml.utf8))
        XCTAssertEqual(preview.version, "1.40")
        XCTAssertEqual(preview.companyName, "Fjord Tech AS")
        XCTAssertEqual(preview.organizationNumber, "998877665")
        XCTAssertEqual(preview.sourceTransactionCount, 2)
        XCTAssertEqual(preview.unbalancedTransactionCount, 0)
        XCTAssertEqual(preview.invalidTransactionCount, 0)
        XCTAssertEqual(preview.extractedCustomers.count, 1)
        XCTAssertEqual(preview.extractedCustomers.first?.name, "Nordic Media AS")
        XCTAssertEqual(preview.extractedSuppliers.count, 1)
        XCTAssertEqual(preview.extractedSuppliers.first?.name, "Sky Cloud Services AS")
        XCTAssertTrue(preview.extractedOpeningBalances.contains { $0.account == "1920" && $0.amountOre == 100_000_00 })
        XCTAssertTrue(preview.extractedOpeningBalances.contains { $0.account == "2050" && $0.amountOre == -100_000_00 })
    }

    func testZippedSAFTPreservesSourceAccountIdentifier() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("saft-zip-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let xml = SAFTExporter.export(state: try makePopulatedState(), year: 2026)
            .replacingOccurrences(of: "<SoftwareID>MiniRegnskap</SoftwareID>", with: "<SoftwareID>Tripletex</SoftwareID>")
            .replacingOccurrences(of: "<AccountID>1920</AccountID>", with: "<AccountID>1920:10007</AccountID>")
        let source = root.appendingPathComponent("tripletex-synthetic.xml")
        try Data(xml.utf8).write(to: source)
        let archive = root.appendingPathComponent("tripletex-synthetic.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--norsrc", source.path, archive.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let unpacked = try SAFTInputFile.xml(from: Data(contentsOf: archive), fileName: archive.lastPathComponent)
        let preview = try SAFTImportPreview.read(unpacked)
        XCTAssertEqual(preview.softwareID, "Tripletex")
        XCTAssertTrue(preview.accounts.contains { $0.code == "1920:10007" })
        XCTAssertTrue(preview.extractedOpeningBalances.contains { $0.account == "1920:10007" && $0.amountOre == 100_000_00 })
        var target = LedgerState()
        target.company.organizationNumber = preview.organizationNumber
        _ = try MigrationEngine.commit(preview, migrationDate: "2027-01-01", state: &target)
        XCTAssertTrue(target.accounts.contains { $0.code == "1920:10007" && $0.payment })
    }

    func testReportingEngineExportToCSVGeneratesCorrectSemicolonDelimitedTables() throws {
        let state = try makePopulatedState()

        // 1. Saldobalanse CSV
        let saldoCSV = ReportingEngine.exportToCSV(kind: .saldobalanse, state: state, year: 2026)
        XCTAssertTrue(saldoCSV.hasPrefix("\u{FEFF}")) // UTF-8 BOM
        XCTAssertTrue(saldoCSV.contains("Konto;Kontonavn;Kategori;Inngående debet;Inngående kredit;Debet bevegelse;Kredit bevegelse;Netto bevegelse;Utgående debet;Utgående kredit"))
        XCTAssertTrue(saldoCSV.contains("1920;Bankinnskudd;asset;100000,00;0,00;80000,00;50000,00;30000,00;130000,00;0,00"))
        XCTAssertTrue(saldoCSV.contains("Sum;;;"))

        // 2. Resultatregnskap CSV
        let resultatCSV = ReportingEngine.exportToCSV(kind: .resultat, state: state, year: 2026)
        XCTAssertTrue(resultatCSV.contains("Seksjon;Konto;Kontonavn;Beløp NOK"))
        XCTAssertTrue(resultatCSV.contains("Driftsinntekter;3000;Salgsinntekt varer, høy MVA-sats;80000,00"))
        XCTAssertTrue(resultatCSV.contains("Driftsresultat;;;30000,00"))
        XCTAssertTrue(resultatCSV.contains("Årsresultat;;;30000,00"))

        // 3. Balanserapport CSV
        let balanseCSV = ReportingEngine.exportToCSV(kind: .balanse, state: state, year: 2026)
        XCTAssertTrue(balanseCSV.contains("Gruppe;Konto;Kontonavn;Beløp NOK"))
        XCTAssertTrue(balanseCSV.contains("Sum eiendeler;;;130000,00"))
        XCTAssertTrue(balanseCSV.contains("Sum egenkapital og gjeld;;;130000,00"))

        // 4. Hovedbok CSV
        let hovedbokCSV = ReportingEngine.exportToCSV(kind: .hovedbok, state: state, year: 2026)
        XCTAssertTrue(hovedbokCSV.contains("Konto;Kontonavn;Dato;Bilagsnummer;Kilde;Tekst;Referanse;Debet NOK;Kredit NOK;Beløp NOK;Saldo NOK"))
        XCTAssertTrue(hovedbokCSV.contains("1920;Bankinnskudd;2026-01-01;;IB;Inngående balanse;;;;;100000,00"))
        XCTAssertTrue(hovedbokCSV.contains("1920;Bankinnskudd;2026-03-15;1;manual;Programvarelisens;INV-101;;50000,00;-50000,00;50000,00"))
        XCTAssertTrue(hovedbokCSV.contains("1920;Bankinnskudd;2026-06-20;2;manual;Konsulenttjenester salg;SALG-201;80000,00;;80000,00;130000,00"))

        // The voucher journal is exported from posted journal lines, not from
        // dashboard cards or draft invoices.
        let bilagsjournalCSV = ReportingEngine.exportToCSV(kind: .bilagsjournal, state: state, year: 2026)
        XCTAssertTrue(bilagsjournalCSV.hasPrefix("\u{FEFF}"))
        XCTAssertTrue(bilagsjournalCSV.contains("Bilagsnummer"))
        XCTAssertTrue(bilagsjournalCSV.contains("Konsulenttjenester salg"))
    }
}
