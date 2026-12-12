import CryptoKit
import Foundation
import MiniRegnskapCore

/// Original exports are evidence, never accounting entries. Keep the vendor ZIP
/// unchanged beside the company ledger so a later audit can inspect every file.
struct CompanySourceArchiveRecord: Codable, Equatable {
    let id: UUID
    let sourceSystem: String
    let originalName: String
    let importedAt: String
    let byteCount: Int64
    let sha256: String
    let entries: [String]
}

enum CompanySourceArchive {
    private static let folderName = "Kildearkiv"
    private static let indexName = "index.json"
    private static let maximumArchiveBytes: Int64 = 1_000_000_000
    private static let maximumEntries = 20_000

    static func folder(in companyDirectory: URL) -> URL {
        companyDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    static func records(in companyDirectory: URL) throws -> [CompanySourceArchiveRecord] {
        let root = folder(in: companyDirectory)
        let index = root.appendingPathComponent(indexName)
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        let bytes = try Data(contentsOf: index)
        let records = try JSONDecoder().decode([CompanySourceArchiveRecord].self, from: bytes)
        guard Set(records.map(\.id)).count == records.count else {
            throw LedgerError("Kildearkivet har dupliserte ID-er.")
        }
        for record in records {
            let file = root.appendingPathComponent(record.id.uuidString.lowercased() + ".zip")
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  Int64(values.fileSize ?? -1) == record.byteCount else {
                throw LedgerError("En fil i kildearkivet mangler eller er endret.")
            }
        }
        return records
    }

    @discardableResult
    static func importZIP(_ source: URL, sourceSystem: String, into companyDirectory: URL) throws -> CompanySourceArchiveRecord {
        guard source.isFileURL, source.pathExtension.lowercased() == "zip" else {
            throw LedgerError("Velg en ZIP-eksport fra regnskapssystemet.")
        }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        let size = Int64(values.fileSize ?? -1)
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              size > 0, size <= maximumArchiveBytes else {
            throw LedgerError("ZIP-filen er ugyldig eller for stor.")
        }
        let entries = try zipEntries(at: source)
        guard !entries.isEmpty, entries.count <= maximumEntries else {
            throw LedgerError("ZIP-filen har ingen filer eller for mange oppføringer.")
        }
        try runUnzip(["-tq", source.path])
        let root = folder(in: companyDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let existing = try records(in: companyDirectory)
        let sourceHash = try sha256(source)
        if let already = existing.first(where: { $0.sha256 == sourceHash }) { return already }
        let id = UUID()
        let destination = root.appendingPathComponent(id.uuidString.lowercased() + ".zip")
        let temporary = root.appendingPathComponent(".\(id.uuidString.lowercased()).tmp")
        do {
            try FileManager.default.copyItem(at: source, to: temporary)
            guard try sha256(temporary) == sourceHash else {
                throw LedgerError("Kopien av Fiken-eksporten stemmer ikke med originalen.")
            }
            try FileManager.default.moveItem(at: temporary, to: destination)
            let stamp = ISO8601DateFormatter().string(from: Date())
            let record = CompanySourceArchiveRecord(id: id, sourceSystem: sourceSystem,
                originalName: source.lastPathComponent, importedAt: stamp,
                byteCount: size, sha256: sourceHash, entries: entries)
            let index = root.appendingPathComponent(indexName)
            let encoded = try JSONEncoder().encode(existing + [record])
            try encoded.write(to: index, options: .atomic)
            return record
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    static func archiveURL(for id: UUID, in companyDirectory: URL) throws -> URL {
        guard let record = try records(in: companyDirectory).first(where: { $0.id == id }) else {
            throw LedgerError("Kildearkivet finnes ikke.")
        }
        let url = folder(in: companyDirectory).appendingPathComponent(record.id.uuidString.lowercased() + ".zip")
        guard try sha256(url) == record.sha256 else {
            throw LedgerError("Kildearkivet har endret kontrollsum.")
        }
        return url
    }

    static func extractedFile(id: UUID, entry: String, in companyDirectory: URL) throws -> URL {
        guard let record = try records(in: companyDirectory).first(where: { $0.id == id }),
              record.entries.contains(entry), !entry.hasSuffix("/") else {
            throw LedgerError("Filen finnes ikke i kildearkivet.")
        }
        let allowed = Set(["pdf", "png", "jpg", "jpeg", "xlsx", "xml", "csv", "txt"])
        let name = URL(fileURLWithPath: entry).lastPathComponent
        guard allowed.contains((name as NSString).pathExtension.lowercased()) else {
            throw LedgerError("Denne filtypen kan ikke åpnes direkte.")
        }
        let outputFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("miniregnskap-kilde-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let output = outputFolder.appendingPathComponent(name)
        let file = try FileHandle(forWritingTo: createEmptyFile(at: output))
        defer { try? file.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", try archiveURL(for: id, in: companyDirectory).path, entry]
        process.standardOutput = file
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: outputFolder)
            throw LedgerError("Filen kunne ikke åpnes fra ZIP-arkivet.")
        }
        return output
    }

    private static func createEmptyFile(at url: URL) throws -> URL {
        guard FileManager.default.createFile(atPath: url.path, contents: Data(), attributes: [.posixPermissions: 0o600]) else {
            throw LedgerError("Kunne ikke klargjøre fil fra kildearkivet.")
        }
        return url
    }

    private static func zipEntries(at url: URL) throws -> [String] {
        let output = try runUnzip(["-Z1", url.path])
        let entries = output.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard entries.allSatisfy({ entry in
            !entry.hasPrefix("/") && !entry.contains("\\") && !entry.contains("\r") &&
            !entry.split(separator: "/", omittingEmptySubsequences: false).contains("..")
        }) else { throw LedgerError("ZIP-filen har ugyldige filstier.") }
        return entries
    }

    @discardableResult
    private static func runUnzip(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LedgerError("ZIP-filen kunne ikke kontrolleres.") }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while true {
            let bytes = try handle.read(upToCount: 1_048_576) ?? Data()
            if bytes.isEmpty { break }
            hash.update(data: bytes)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
