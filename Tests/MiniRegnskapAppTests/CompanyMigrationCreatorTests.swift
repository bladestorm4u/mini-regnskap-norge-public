import XCTest
@testable import MiniRegnskapCore
@testable import MiniRegnskapApp

final class CompanyMigrationCreatorTests: XCTestCase {
    private func preview() throws -> SAFTImportPreview {
        var source = LedgerState()
        source.company.name = "Migration Test AS"
        source.company.organizationNumber = "123456785"
        source.openingBalances = [
            OpeningBalanceLine(account: "1920", amountOre: 1_234_567, date: "2026-01-01", source: "SAF-T"),
            OpeningBalanceLine(account: "2050", amountOre: -1_234_567, date: "2026-01-01", source: "SAF-T")
        ]
        return try SAFTImportPreview.read(Data(SAFTExporter.export(state: source, year: 2026).utf8))
    }

    func testCreatesSeparateCompanyOnlyAfterFullPreflight() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("profile-import-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = try CompanyMigrationCreator.create(
            preview: preview(), businessForm: .asCompany, migrationDate: "2027-01-01",
            vatRegistered: false, vatRegistrationDate: "", paymentAccountCodes: ["1920"], profilesRoot: root)
        let repository = try LocalRepository(directory: URL(fileURLWithPath: profile.dataDirectoryPath, isDirectory: true))
        defer { repository.releaseLock() }
        let saved = try repository.load()
        XCTAssertEqual(profile.name, "Migration Test AS")
        XCTAssertEqual(saved.company.organizationNumber, "123456785")
        XCTAssertEqual(saved.company.businessForm, .asCompany)
        XCTAssertEqual(saved.openingBalances.count, 2)
        XCTAssertTrue(saved.accounts.contains { $0.code == "1920" && $0.payment })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 1)
    }

    func testInvalidVATDateLeavesNoCompanyDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("profile-import-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try CompanyMigrationCreator.create(
            preview: preview(), businessForm: .asCompany, migrationDate: "2027-01-01",
            vatRegistered: true, vatRegistrationDate: "", paymentAccountCodes: ["1920"], profilesRoot: root))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testLatestFikenImportThenExportPreservesJournalAndBalances() throws {
        guard let fixturePath = ProcessInfo.processInfo.environment["MINIREGNSKAP_FIKEN_SAFT_FIXTURE"],
              FileManager.default.fileExists(atPath: fixturePath) else {
            throw XCTSkip("Set MINIREGNSKAP_FIKEN_SAFT_FIXTURE to run the private round-trip check.")
        }
        let source = URL(fileURLWithPath: fixturePath)
        let input = try SAFTImportPreview.read(Data(contentsOf: source))
        XCTAssertEqual(MigrationEngine.suggestedMigrationDate(for: input), "2026-11-01")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fiken-roundtrip-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = Set(input.accounts.filter { MigrationEngine.isImportedPaymentAccount($0.code) }.map(\.code))
        let profile = try CompanyMigrationCreator.create(
            preview: input, businessForm: .enk, migrationDate: "2026-11-01",
            vatRegistered: true, vatRegistrationDate: "2018-09-01",
            paymentAccountCodes: selected, profilesRoot: root)
        let repository = try LocalRepository(directory: URL(fileURLWithPath: profile.dataDirectoryPath, isDirectory: true))
        defer { repository.releaseLock() }
        let saved = try repository.load()
        XCTAssertEqual(saved.company.organizationNumber, input.organizationNumber)
        XCTAssertEqual(saved.journal.count, input.extractedJournalEntries.count)
        XCTAssertEqual(saved.openingBalances.count, input.extractedOpeningBalances.filter { $0.amountOre != 0 }.count)
        XCTAssertEqual(saved.customers.count, input.extractedCustomers.count)
        XCTAssertEqual(saved.suppliers.count, input.extractedSuppliers.count)

        let xml = SAFTExporter.export(state: saved, year: 2026, version: "1.40")
        let output = try SAFTImportPreview.read(Data(xml.utf8))
        XCTAssertEqual(output.sourceTransactionCount, input.sourceTransactionCount)
        XCTAssertEqual(output.invalidTransactionCount, 0)
        XCTAssertEqual(output.unbalancedTransactionCount, 0)
        XCTAssertEqual(output.extractedCustomers.count, input.extractedCustomers.count)
        XCTAssertEqual(output.extractedSuppliers.count, input.extractedSuppliers.count)
        XCTAssertTrue(Set(input.accounts.map(\.code)).isSubset(of: Set(output.accounts.map(\.code))))
        func totals(_ entries: [JournalEntry]) -> [String: Int64] {
            Dictionary(grouping: entries.flatMap(\.postings), by: \.account).mapValues { $0.reduce(0) { $0 + $1.amountOre } }
        }
        XCTAssertEqual(totals(output.extractedJournalEntries), totals(input.extractedJournalEntries))
        let openingInput = Dictionary(grouping: input.extractedOpeningBalances.filter { $0.amountOre != 0 }, by: \.account)
            .mapValues { $0.reduce(0) { $0 + $1.amountOre } }
        let openingOutput = Dictionary(grouping: output.extractedOpeningBalances.filter { $0.amountOre != 0 }, by: \.account)
            .mapValues { $0.reduce(0) { $0 + $1.amountOre } }
        XCTAssertEqual(openingOutput, openingInput)

        let archive = root.appendingPathComponent("komplett.zip")
        try ExportArchive.write(kind: .complete, repository: repository, to: archive)
        XCTAssertGreaterThan(try Data(contentsOf: archive).count, 100)
        let extracted = root.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, extracted.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let bundle = extracted.appendingPathComponent("Mini Regnskap eksport", isDirectory: true)
        let backup = bundle.appendingPathComponent("Komplett regnskapsarkiv", isDirectory: true)
        try LocalRepository.verifyBackup(at: backup)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("SAF-T/SAF-T-2026.xml").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Aarsrapporter/saldobalanse-2026.csv").path))
        let archivedSAFT = try SAFTImportPreview.read(Data(contentsOf: bundle.appendingPathComponent("SAF-T/SAF-T-2026.xml")))
        XCTAssertEqual(totals(archivedSAFT.extractedJournalEntries), totals(input.extractedJournalEntries))
        let restored = try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: backup.appendingPathComponent("ledger.json")))
        XCTAssertEqual(restored.journal.count, saved.journal.count)
        XCTAssertEqual(restored.openingBalances, saved.openingBalances)
        let csv = ReportingEngine.exportToCSV(kind: .saldobalanse, state: saved, year: 2026)
        XCTAssertTrue(csv.contains("1920:10001"))
        XCTAssertGreaterThan(csv.utf8.count, 100)
    }
}
