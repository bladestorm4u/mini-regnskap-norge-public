import AppKit
import XCTest
import UniformTypeIdentifiers
@testable import MiniRegnskapApp

final class FileDropTests: XCTestCase {
    func testFileURLDropIsCopiedBeforeProviderTemporaryFileExpires() throws {
        let sourceDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskapDropTest-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sourceDirectory) }

        let source = sourceDirectory.appendingPathComponent("kvittering.pdf")
        let contents = Data("%PDF-1.4\nMini Regnskap drop test".utf8)
        try contents.write(to: source)

        let provider = NSItemProvider(object: source as NSURL)
        provider.suggestedName = "kvittering.pdf"
        let loaded = expectation(description: "drop file loaded")
        loadDroppedFiles([provider]) { urls in
            XCTAssertEqual(urls.count, 1)
            XCTAssertNotEqual(urls.first?.standardizedFileURL, source.standardizedFileURL)
            XCTAssertEqual(urls.first?.lastPathComponent, "kvittering.pdf")
            XCTAssertEqual(try? Data(contentsOf: try XCTUnwrap(urls.first)), contents)
            loaded.fulfill()
        }

        wait(for: [loaded], timeout: 5)
    }

    func testPDFDataRepresentationFromAnotherAppCanBeImported() throws {
        let contents = Data("%PDF-1.4\nExternal PDF representation".utf8)
        let provider = NSItemProvider()
        provider.suggestedName = "ekstern-kvittering.pdf"
        provider.registerDataRepresentation(forTypeIdentifier: UTType.pdf.identifier, visibility: .all) { completion in
            completion(contents, nil)
            return nil
        }

        XCTAssertTrue(fileDropTypeIdentifiers.contains(UTType.pdf.identifier))
        let loaded = expectation(description: "external PDF representation loaded")
        loadDroppedFiles([provider]) { urls in
            XCTAssertEqual(urls.count, 1)
            XCTAssertEqual(urls.first?.lastPathComponent, "ekstern-kvittering.pdf")
            XCTAssertEqual(try? Data(contentsOf: try XCTUnwrap(urls.first)), contents)
            loaded.fulfill()
        }

        wait(for: [loaded], timeout: 5)
    }
}
