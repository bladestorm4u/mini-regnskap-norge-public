import CryptoKit
import Foundation

public enum ExportArchiveKind: String {
    case complete
    case documents
    case invoices
    case attachments
}

/// Packages only files that the repository backup has already verified.
/// This keeps generated invoice PDFs and uploaded vouchers alongside the
/// immutable ledger without reading arbitrary paths from document metadata.
public enum ExportArchive {
    public static func write(kind: ExportArchiveKind, repository: LocalRepository, to destination: URL) throws {
        guard destination.isFileURL, destination.pathExtension.lowercased() == "zip" else {
            throw LedgerError("Velg en lokal ZIP-fil for eksporten.")
        }
        let manager = FileManager.default
        let staging = manager.temporaryDirectory.appendingPathComponent("miniregnskap-eksport-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let backup = staging.appendingPathComponent("Komplett regnskapsarkiv", isDirectory: true)
        try repository.backup(to: backup)
        let source: URL
        if kind == .complete {
            let bundle = staging.appendingPathComponent("Mini Regnskap eksport", isDirectory: true)
            try manager.createDirectory(at: bundle, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try manager.moveItem(at: backup, to: bundle.appendingPathComponent("Komplett regnskapsarkiv", isDirectory: true))
            try copySourceArchives(from: repository.directory, to: bundle)
            let state = try repository.load()
            let years = Set(state.journal.compactMap { Int($0.date.prefix(4)) } +
                            state.openingBalances.compactMap { Int($0.date.prefix(4)) } +
                            state.documents.compactMap { Int($0.issuedOn.prefix(4)) })
            let exportYears = years.isEmpty ? [Calendar(identifier: .gregorian).component(.year, from: Date())] : years.sorted()
            let saftFolder = bundle.appendingPathComponent("SAF-T", isDirectory: true)
            // ASCII ZIP paths remain readable in tools that default to CP437.
            let reportFolder = bundle.appendingPathComponent("Aarsrapporter", isDirectory: true)
            try manager.createDirectory(at: saftFolder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try manager.createDirectory(at: reportFolder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            for year in exportYears {
                let xml = SAFTExporter.export(state: state, year: year, version: "1.40")
                try Data(xml.utf8).write(to: saftFolder.appendingPathComponent("SAF-T-\(year).xml"), options: .atomic)
                for report in ReportingEngine.ReportExportKind.allCases {
                    let csv = ReportingEngine.exportToCSV(kind: report, state: state, year: year)
                    try Data(csv.utf8).write(to: reportFolder.appendingPathComponent("\(report.rawValue)-\(year).csv"), options: .atomic)
                }
            }
            let note = "Komplett regnskapsarkiv er en verifiserbar Mini Regnskap-sikkerhetskopi. SAF-T XML og årsrapporter som CSV ligger i egne mapper. Eventuelle originale Fiken-eksporter ligger uendret i Kildearkiv med SHA-256 i index.json; disse filene er dokumentasjon og er ikke bokført på nytt. CSV kan åpnes i Excel, men er ikke XLSX. Dokumenter som ikke er importert fra kildesystemet er ikke med.\n"
            try Data(note.utf8).write(to: bundle.appendingPathComponent("LES-MEG.txt"), options: .atomic)
            source = bundle
        } else {
            let selected = staging.appendingPathComponent("Dokumenter", isDirectory: true)
            try manager.createDirectory(at: selected, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let groups = kind == .documents ? ["Fakturaer", "Bilag"] : (kind == .invoices ? ["Fakturaer"] : ["Bilag"])
            var copied = 0
            for group in groups {
                let folder = backup.appendingPathComponent(group, isDirectory: true)
                if manager.fileExists(atPath: folder.path) {
                    try manager.copyItem(at: folder, to: selected.appendingPathComponent(group, isDirectory: true))
                    copied += try manager.contentsOfDirectory(atPath: folder.path).count
                }
            }
            guard copied > 0 else { throw LedgerError("Ingen dokumenter finnes i denne eksportgruppen.") }
            let note = "Dokumenter eksportert fra Mini Regnskap. Filnavnene i Bilag er interne; originalnavn og kobling til bilag finnes i komplett regnskapsarkiv.\n"
            try Data(note.utf8).write(to: selected.appendingPathComponent("LES-MEG.txt"), options: .atomic)
            source = selected
        }
        let temporaryZIP = staging.appendingPathComponent("eksport.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--norsrc", "--keepParent", source.path, temporaryZIP.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0, manager.fileExists(atPath: temporaryZIP.path) else {
            throw LedgerError("ZIP-arkivet kunne ikke opprettes.")
        }
        // Prepare the replacement beside the destination. A failed copy or
        // replacement must not delete a previously saved export.
        let sibling = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString)-\(destination.lastPathComponent)")
        defer { try? manager.removeItem(at: sibling) }
        try manager.copyItem(at: temporaryZIP, to: sibling)
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: sibling)
        } else {
            try manager.moveItem(at: sibling, to: destination)
        }
    }

    private struct SourceReference: Decodable {
        let id: UUID
        let byteCount: Int64
        let sha256: String
    }

    private static func copySourceArchives(from companyDirectory: URL, to bundle: URL) throws {
        let folder = companyDirectory.appendingPathComponent("Kildearkiv", isDirectory: true)
        let index = folder.appendingPathComponent("index.json")
        guard FileManager.default.fileExists(atPath: index.path) else { return }
        let records = try JSONDecoder().decode([SourceReference].self, from: Data(contentsOf: index))
        let expected = Set(records.map { $0.id.uuidString.lowercased() + ".zip" } + ["index.json"])
        guard !records.isEmpty, expected.count == records.count + 1,
              Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == expected else {
            throw LedgerError("Kildearkivet har uventede eller manglende filer.")
        }
        for record in records {
            let archive = folder.appendingPathComponent(record.id.uuidString.lowercased() + ".zip")
            let values = try archive.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  Int64(values.fileSize ?? -1) == record.byteCount,
                  try sha256(archive) == record.sha256 else {
                throw LedgerError("Kildearkivet har endret kontrollsum.")
            }
        }
        let target = bundle.appendingPathComponent("Kildearkiv", isDirectory: true)
        try FileManager.default.copyItem(at: folder, to: target)
        for record in records {
            let archive = target.appendingPathComponent(record.id.uuidString.lowercased() + ".zip")
            guard try sha256(archive) == record.sha256 else {
                throw LedgerError("Kildearkivet ble endret under eksporten.")
            }
        }
    }

    private static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while true {
            let bytes = try handle.read(upToCount: 1_048_576) ?? Data()
            if bytes.isEmpty { break }
            digest.update(data: bytes)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
