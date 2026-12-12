import Foundation

/// Reads either a SAF-T XML file or the ZIP envelope used by some accounting systems.
/// ZIP contents are streamed from unzip without extracting paths onto disk.
public enum SAFTInputFile {
    public static func xml(from data: Data, fileName: String, maximumBytes: Int = 100 * 1024 * 1024) throws -> Data {
        guard !data.isEmpty, data.count <= maximumBytes else {
            throw LedgerError("SAF-T-filen er tom eller større enn 100 MB.")
        }
        guard fileName.lowercased().hasSuffix(".zip") else { return data }
        guard data.starts(with: [0x50, 0x4b]) else { throw LedgerError("ZIP-filen er ugyldig.") }

        let location = FileManager.default.temporaryDirectory.appendingPathComponent("saft-\(UUID().uuidString).zip")
        try data.write(to: location, options: .atomic)
        defer { try? FileManager.default.removeItem(at: location) }

        let names = try runUnzip(["-Z1", location.path], maximumBytes: 1024 * 1024)
        guard let listing = String(data: names, encoding: .utf8) else {
            throw LedgerError("ZIP-filen har ugyldige filnavn.")
        }
        let xmlNames = listing.split(separator: "\n").map(String.init).filter {
            $0.lowercased().hasSuffix(".xml") && !$0.hasPrefix("__MACOSX/")
        }
        guard xmlNames.count == 1, let name = xmlNames.first else {
            throw LedgerError("ZIP-filen må inneholde nøyaktig én SAF-T XML-fil.")
        }
        return try runUnzip(["-p", location.path, name], maximumBytes: maximumBytes)
    }

    private static func runUnzip(_ arguments: [String], maximumBytes: Int) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        var result = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 64 * 1024), !chunk.isEmpty {
            if result.count > maximumBytes - chunk.count {
                process.terminate()
                process.waitUntilExit()
                throw LedgerError("SAF-T-innholdet er større enn 100 MB.")
            }
            result.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LedgerError("ZIP-filen kunne ikke leses.") }
        return result
    }
}
