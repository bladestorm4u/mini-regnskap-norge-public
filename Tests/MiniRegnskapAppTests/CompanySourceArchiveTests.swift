import Foundation
import XCTest
@testable import MiniRegnskapApp
@testable import MiniRegnskapCore

final class CompanySourceArchiveTests: XCTestCase {
    func testOriginalZIPIsPreservedBrowseableAndIncludedInCompleteExport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("source-archive-test-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("%PDF-1.4\nSynthetic invoice".utf8).write(to: source.appendingPathComponent("invoice.pdf"))
        try Data("<AuditFile/>".utf8).write(to: source.appendingPathComponent("saft.xml"))
        let original = root.appendingPathComponent("fiken-complete.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = source
        zip.arguments = ["-q", original.path, "invoice.pdf", "saft.xml"]
        try zip.run()
        zip.waitUntilExit()
        XCTAssertEqual(zip.terminationStatus, 0)

        let company = root.appendingPathComponent("company", isDirectory: true)
        let repository = try LocalRepository(directory: company)
        defer { repository.releaseLock() }
        _ = try repository.load()
        let record = try CompanySourceArchive.importZIP(original, sourceSystem: "Fiken", into: company)
        XCTAssertEqual(record.entries.sorted(), ["invoice.pdf", "saft.xml"])
        XCTAssertEqual(try CompanySourceArchive.importZIP(original, sourceSystem: "Fiken", into: company).id, record.id)
        XCTAssertEqual(try Data(contentsOf: CompanySourceArchive.archiveURL(for: record.id, in: company)), try Data(contentsOf: original))
        let invoice = try CompanySourceArchive.extractedFile(id: record.id, entry: "invoice.pdf", in: company)
        XCTAssertEqual(try Data(contentsOf: invoice), Data("%PDF-1.4\nSynthetic invoice".utf8))
        XCTAssertThrowsError(try CompanySourceArchive.extractedFile(id: record.id, entry: "../invoice.pdf", in: company))

        let destination = root.appendingPathComponent("complete.zip")
        try ExportArchive.write(kind: .complete, repository: repository, to: destination)
        let extracted = root.appendingPathComponent("exported", isDirectory: true)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", destination.path, extracted.path]
        try unzip.run()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0)
        let exported = extracted.appendingPathComponent("Mini Regnskap eksport/Kildearkiv/\(record.id.uuidString.lowercased()).zip")
        XCTAssertEqual(try Data(contentsOf: exported), try Data(contentsOf: original))
    }
}
