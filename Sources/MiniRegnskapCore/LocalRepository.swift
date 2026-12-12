import CryptoKit
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

private func closeRepositoryDescriptor(_ descriptor: Int32) {
    #if canImport(Darwin)
    _ = Darwin.close(descriptor)
    #else
    _ = Glibc.close(descriptor)
    #endif
}

/// A single-writer local ledger. The lock is held for the lifetime of this object.
/// A save never replaces the in-memory state until the complete file is on disk.
public final class LocalRepository {
    public let directory: URL
    private let manager = FileManager.default
    private var lockDescriptor: Int32 = -1
    private var loadedBytes: Data?
    private var hasObservedLedger = false
    private let ledgerName = "ledger.json"
    private let markerName = "repository.json"
    private static let attachmentExtensions = Set(["pdf", "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"])
    private static let maximumFileSize = 100 * 1024 * 1024

    public func releaseLock() {
        guard lockDescriptor >= 0 else { return }
        _ = flock(lockDescriptor, LOCK_UN)
        closeRepositoryDescriptor(lockDescriptor)
        lockDescriptor = -1
    }

    public init(directory: URL) throws {
        guard directory.isFileURL else { throw LedgerError("Datamappen må ligge på denne Macen.") }
        let supplied = directory.standardizedFileURL
        if manager.fileExists(atPath: supplied.path) {
            try Self.requireDirectory(supplied)
        } else {
            try manager.createDirectory(at: supplied, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        }
        // Round 9 Architecture (§8): normalise the stored directory
        // URL with an explicit directory hint. Work's Round 9 backup
        // probes opened the SAME restored folder successfully when
        // the URL carried isDirectory: true, but the unhinted URL
        // for the identical folder failed the subdirectory safety
        // comparison ("usikker mappekobling") — URL equality is
        // sensitive to the hint, the filesystem is not. The stored
        // URL is therefore rebuilt from its resolved path with the
        // hint set, and subdirectory() compares paths, not URLs.
        self.directory = URL(fileURLWithPath: supplied.resolvingSymlinksInPath().path, isDirectory: true)
        let lockURL = self.directory.appendingPathComponent(".repository.lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw LedgerError("Kan ikke åpne låsefilen i datamappen.") }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), info.st_nlink == 1 else {
            close(descriptor); throw LedgerError("Låsefilen er ikke en vanlig lokal fil.")
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor); throw LedgerError("Datamappen brukes allerede av en annen Mini Regnskap-prosess. Lukk den andre appen først.")
        }
        self.lockDescriptor = descriptor
    }

    deinit {
        releaseLock()
    }

    public func load() throws -> LedgerState {
        let ledger = directory.appendingPathComponent(ledgerName)
        let marker = directory.appendingPathComponent(markerName)
        let hasLedger = manager.fileExists(atPath: ledger.path)
        let hasMarker = manager.fileExists(atPath: marker.path)
        if !hasLedger && !hasMarker {
            guard !hasObservedLedger else { throw LedgerError("Regnskapsfilene er fjernet siden åpning. Ingen tomme data opprettes. Kontroller sikkerhetskopien.") }
            let names = try manager.contentsOfDirectory(atPath: directory.path).filter { $0 != ".repository.lock" }
            guard names.isEmpty else {
                throw LedgerError("Datamappen inneholder filer, men mangler regnskapsfilen. Ingen tomt regnskap opprettes. Kontroller sikkerhetskopien.")
            }
            let markerBytes = try Self.encode(RepositoryMarker(format: 1, id: UUID(), createdAt: Self.timestamp()))
            // A crash during first setup must leave evidence of initialization, never a silent reset.
            try atomicWrite(markerBytes, to: marker)
            hasObservedLedger = true
            let state = LedgerState()
            try LedgerEngine.validate(state)
            let bytes = try Self.encode(state)
            try atomicWrite(bytes, to: ledger)
        } else if !hasLedger || !hasMarker {
            hasObservedLedger = true
            throw LedgerError("Regnskapsfilen eller datamarkøren mangler. Ingen data er nullstilt. Gjenopprett en kontrollert sikkerhetskopi.")
        }
        hasObservedLedger = true
        let (state, bytes) = try readState()
        loadedBytes = bytes
        return state
    }

    /// Stable identity copied with the ledger so another Mac can tell the same company book apart from a new one.
    public func repositoryIdentifier() throws -> UUID {
        let marker = try Self.readRegularFile(directory.appendingPathComponent(markerName), maximum: 16_384)
        let decoded = try JSONDecoder().decode(RepositoryMarker.self, from: marker)
        guard decoded.format == 1 else { throw LedgerError("Datamarkørens format støttes ikke.") }
        return decoded.id
    }

    public func currentBackupMetadata() throws -> RepositoryBackupMetadata {
        let (state, bytes) = try readState()
        return RepositoryBackupMetadata(repositoryID: try repositoryIdentifier(), revision: state.revision,
                                        createdAt: ISO8601DateFormatter().string(from: Date()), ledgerSHA256: Self.hash(bytes))
    }

    /// Uses both a revision and the exact previously loaded bytes to detect outside edits.
    public func commit(_ candidate: LedgerState) throws -> LedgerState {
        guard let loadedBytes else { throw LedgerError("Åpne regnskapet før du lagrer endringer.") }
        let (previous, currentBytes) = try readState()
        guard loadedBytes == currentBytes, candidate.revision == previous.revision else {
            throw LedgerError("Regnskapet er endret på disken siden det ble åpnet. Lukk og åpne appen igjen før du fortsetter.")
        }
        var candidate = candidate
        guard candidate.schemaVersion == previous.schemaVersion else { throw LedgerError("Dataformatet kan ikke endres ved lagring.") }
        try Self.requireAppendOnly(previous.documents, candidate.documents, label: "Utstedte fakturaer og kreditnotaer")
        try Self.requireAppendOnly(previous.journal, candidate.journal, label: "Bokførte bilag")
        try Self.requireAppendOnly(previous.payments, candidate.payments, label: "Registrerte betalinger")
        try Self.requireAppendOnly(previous.reminderEvents, candidate.reminderEvents, label: "Fristbekreftelser")
        try Self.requireAppendOnly(previous.purchases, candidate.purchases, label: "Bokførte kjøp")
        try Self.requireAppendOnly(previous.purchasePayments, candidate.purchasePayments, label: "Betalinger av kjøp")
        try Self.requireAppendOnly(previous.purchasePaymentReversals, candidate.purchasePaymentReversals, label: "Tilbakeføringer av kjøpsbetalinger")
        try Self.requireAppendOnly(previous.supplementaryClaims, candidate.supplementaryClaims, label: "Tilleggskrav")
        try Self.requireAppendOnly(previous.nonCashSettlements, candidate.nonCashSettlements, label: "Oppgjør uten bankbetaling")
        try Self.requireAppendOnly(previous.openItemAllocations, candidate.openItemAllocations, label: "Fordeling av åpne poster")
        try Self.requireAppendOnly(previous.openItemAllocationUnlinks, candidate.openItemAllocationUnlinks, label: "Historikk for fjerning av fordeling")
        try Self.reconcileAndValidateSettlementSequences(from: previous, to: &candidate)
        try Self.requireAppendOnly(previous.postingAttributions, candidate.postingAttributions, label: "Kildeposteringsattribusjoner")
        // Round 8B (D8B-1/D8B-2): the assessment history and the
        // security events are authoritative decision records, not
        // ordinary state. Work's Round 8A audit (R8A-A) committed a
        // full deletion of the assessment history and then replayed
        // a superseded eligible assessment into a persisted
        // write-off, because commit protected every other append-only
        // collection but not this one. Both collections now get the
        // same exact-prefix protection, and every APPENDED entry is
        // additionally validated against the candidate state (company
        // binding, invoice binding, fresh identity, revision
        // monotonicity, valid dates, reviewable evidence) — a prefix
        // check alone would still let a forged NEW entry in.
        // Honest limit (D8B-1): this compares against the state the
        // repository itself loaded; a ledger file rewritten wholesale
        // while the app is stopped, hash and all, is not detectable
        // by any in-file check and is not claimed to be.
        try Self.requireAppendOnly(previous.assessmentHistory, candidate.assessmentHistory, label: "Vurderingshistorikk")
        try Self.requireAppendOnly(previous.securityEvents, candidate.securityEvents, label: "Sikkerhetshistorikk")
        try Self.requireAppendOnly(previous.manualVATOriginVerifications, candidate.manualVATOriginVerifications, label: "MVA-opprinnelseshistorikk")
        try Self.requireAppendOnly(previous.collectionWorkflowEvents, candidate.collectionWorkflowEvents, label: "Innfordringshistorikk")
        try Self.requireAppendOnly(previous.forgivenessAssessments, candidate.forgivenessAssessments, label: "Ettergivelsesvurderinger")
        try Self.requireAppendOnly(previous.debtForgiveness, candidate.debtForgiveness, label: "Ettergivelser")
        try Self.validateK2Events(from: previous, to: candidate)
        try ForgivenessEngine.validateTransition(from: previous, to: candidate)
        try Self.validateAppendedAssessmentHistory(from: previous, to: candidate)
        try Self.validateAppendedSecurityEvents(from: previous, to: candidate)
        // Round 9 Architecture (§§4.2, 7): the collection-reminder
        // events and the bank-statement assignments are decision
        // records of the same kind — exact-prefix append-only, with
        // every appended entry validated against the candidate.
        try Self.requireAppendOnly(previous.collectionReminderEvents, candidate.collectionReminderEvents, label: "Purringshistorikk")
        try Self.requireAppendOnly(previous.bankStatementAssignments, candidate.bankStatementAssignments, label: "Kontoutskriftstildelinger")
        try Self.requireAppendOnly(previous.bankConfigurationEvents, candidate.bankConfigurationEvents, label: "Bankkonfigurasjonshistorikk")
        // FIX2-A (K2-F14/F15): the committed-operation registry is an
        // append-only decision record; every appended entry is bound to
        // this ledger's company and carries a unique (company, operation
        // ID) — a duplicate ID can only ever be an idempotent replay,
        // which never appends.
        try Self.requireAppendOnly(previous.committedOperations, candidate.committedOperations, label: "K2-operasjonsregisteret")
        try Self.validateAppendedOperationRecords(from: previous, to: candidate)
        // FIX2-B (K2-F16): preview receipts may be appended and may only
        // move their single-use markers (consumed / superseded) from nil
        // to a real journal/receipt id; every other field is immutable
        // and entries are never removed.
        try Self.validatePreviewReceiptTransition(from: previous, to: candidate)
        try Self.validateAppendedCollectionReminders(from: previous, to: candidate)
        try Self.validateAppendedBankStatementAssignments(from: previous, to: candidate)
        let derivedBankEvents = Self.deriveBankConfigurationEvents(from: previous, to: candidate, timestamp: DateOnly.today)
        if candidate.bankConfigurationEvents.count == previous.bankConfigurationEvents.count {
            candidate.bankConfigurationEvents.append(contentsOf: derivedBankEvents)
        } else {
            let appended = Array(candidate.bankConfigurationEvents.dropFirst(previous.bankConfigurationEvents.count))
            guard appended.count == derivedBankEvents.count &&
                  zip(appended, derivedBankEvents).allSatisfy({ a, b in
                      a.kind == b.kind &&
                      a.bankAccountID == b.bankAccountID &&
                      a.accountCode == b.accountCode &&
                      a.previousAccountCode == b.previousAccountCode &&
                      a.recordedOn == b.recordedOn &&
                      a.effectiveDate == b.effectiveDate
                  }) else {
                throw LedgerError("Bankkonfigurasjonshistorikk stemmer ikke med foretakets bankendringer.")
            }
        }
        for (path, name) in previous.attachmentOriginalNames {
            guard candidate.attachmentOriginalNames[path] == name else {
                throw LedgerError("Opprinnelige filnavn for bilag kan ikke endres eller fjernes.")
            }
        }
        try Self.validateBankStatements(from: previous.bankStatements, to: candidate.bankStatements, state: candidate)
        try Self.validateBankConfigurationTransition(from: previous, to: candidate)
        try Self.validateBankIdentityHistoryTransition(from: previous, to: candidate)
        try LedgerEngine.validateCompanyBankIdentityTransition(previous: previous.company.bankAccounts, candidate: candidate.company.bankAccounts)
        // During the first, empty-ledger import the user may identify existing
        // standard asset accounts as payment accounts. Once anything is booked,
        // the classification remains immutable for audit consistency.
        let initialCompanySetup = previous.revision == 0 && previous.company.organizationNumber.isEmpty &&
            previous.openingBalances.isEmpty && previous.journal.isEmpty && previous.documents.isEmpty &&
            previous.purchases.isEmpty && previous.bankStatements.isEmpty
        for old in previous.accounts {
            guard let updated = candidate.accounts.first(where: { $0.code == old.code }),
                  updated.category == old.category,
                  (updated.payment == old.payment || (initialCompanySetup && old.category == .asset)) else {
                throw LedgerError("Eksisterende kontokoder, kontokategorier og betalingskontotyper kan ikke slettes eller endres.")
            }
        }
        try Self.validateVATTransition(from: previous, to: candidate)
        try Self.validateFXTransition(from: previous, to: candidate)
        guard candidate.nextDocumentNumber >= previous.nextDocumentNumber,
              candidate.nextVoucherNumber >= previous.nextVoucherNumber else {
            throw LedgerError("Nummersekvenser kan ikke settes tilbake.")
        }
        try LedgerEngine.validate(candidate)
        try validateEvidenceBilagReferences(in: candidate)
        try validateAttachments(in: candidate)
        guard previous.revision < Int.max else { throw LedgerError("Regnskapets revisjonsnummer er for stort.") }
        var saved = candidate
        saved.attachmentDigests = try reconciledAttachmentDigests(for: candidate, previous: previous)
        saved.revision = previous.revision + 1
        let bytes = try Self.encode(saved)
        do { try atomicWrite(bytes, to: directory.appendingPathComponent(ledgerName)) }
        catch is WriteUncertainty {
            self.loadedBytes = nil
            throw LedgerError("Regnskapsfilen kan være lagret, men disken bekreftet ikke hele lagringen. Videre lagring er sperret. Lukk og åpne appen igjen for å lese den faktiske filen før du fortsetter.")
        }
        self.loadedBytes = bytes
        return saved
    }

    /// Round 9 Architecture (§7): the bank-configuration transition
    /// guard. Short-term policy is one reconciliation-capable bank
    /// ↔ one distinct GL account per company. A configuration that
    /// ALREADY shares a GL code (legacy) stays committable — its
    /// statements remain viewable, with matching / "Avstemt" blocked
    /// for the ambiguous part — but a commit may not CREATE a new
    /// shared-GL pairing: neither by adding a bank onto a GL another
    /// capable bank already uses, nor by moving a bank onto one.
    /// Pairs are compared by bank identity, so re-saving an existing
    /// legacy configuration is not a new pairing. Separating banks
    /// onto distinct GL accounts stays a user-previewed, separately
    /// approved process; nothing here moves balances, journals or
    /// statement ownership automatically.
    /// A statement's immutable bank ID must never silently acquire a new real
    /// account number. There is no historical identity snapshot today, so a
    /// removed, referenced ID cannot safely be reused either. Name/formatting
    /// edits are allowed; identity corrections require a future audited workflow.
    private static func validateBankIdentityHistoryTransition(from previous: LedgerState, to candidate: LedgerState) throws {
        let referenced = Set(previous.bankStatements.compactMap(\.bankAccountID))
            .union(previous.bankStatementAssignments.map(\.bankAccountID))
        guard !referenced.isEmpty else { return }
        let oldBanks = previous.company.effectiveBankAccounts
        let newBanks = candidate.company.effectiveBankAccounts
        func normalize(_ value: String?) -> String {
            (value ?? "").uppercased().filter { !$0.isWhitespace && $0 != "." && $0 != "-" }
        }
        for bank in newBanks where referenced.contains(bank.id) {
            let originals = oldBanks.filter { $0.id == bank.id }
            guard originals.count == 1, let original = originals.first else {
                throw LedgerError("Konto-ID med historiske kontoutskrifter kan ikke gjenbrukes uten dokumentert manuell avklaring.")
            }
            guard normalize(original.accountNumber) == normalize(bank.accountNumber),
                  normalize(original.iban) == normalize(bank.iban) else {
                throw LedgerError("Kontonummer eller IBAN kan ikke endres på en bank med historiske kontoutskrifter. Opprett en ny bankkonto eller kontakt regnskapsfører for manuell avklaring.")
            }
        }
    }

    private static func validateBankConfigurationTransition(from previous: LedgerState, to candidate: LedgerState) throws {
        func sharedPairs(_ banks: [CompanyBankAccount]) -> Set<String> {
            let capable = banks.filter { $0.supportsBankStatementReconciliation }
            var pairs = Set<String>()
            for i in capable.indices {
                for j in capable.indices where j > i && capable[i].accountCode == capable[j].accountCode {
                    // The same legacy pair moved to a different shared GL is
                    // a new conflict, not preservation of the old one.
                    pairs.insert([capable[i].id.uuidString, capable[j].id.uuidString].sorted().joined(separator: "|") + "|" + capable[i].accountCode)
                }
            }
            return pairs
        }
        let newPairs = sharedPairs(candidate.company.effectiveBankAccounts)
            .subtracting(sharedPairs(previous.company.effectiveBankAccounts))
        guard newPairs.isEmpty else {
            throw LedgerError("Bankkonfigurasjonen kan ikke lagres: to avstemmingsbanker ville delt samme føringskonto. Hver bank som skal avstemmes mot kontoutskrifter må ha sin egen føringskonto (én bank ↔ én hovedbokskonto).")
        }
    }

    private static func validateBankStatements(from previous: [BankStatement], to candidate: [BankStatement], state: LedgerState) throws {
        guard candidate.count >= previous.count else { throw LedgerError("Importerte kontoutskrifter kan ikke slettes.") }
        let previousIDs = Set(previous.map(\.id))
        for index in previous.indices {
            let old = previous[index], new = candidate[index]
            guard old.id == new.id, old.account == new.account, old.bankAccountID == new.bankAccountID, old.fileName == new.fileName,
                  old.importedAt == new.importedAt, old.lines == new.lines,
                  old.periodStart == new.periodStart, old.periodEnd == new.periodEnd,
                  old.openingBalanceOre == new.openingBalanceOre, old.closingBalanceOre == new.closingBalanceOre,
                  new.matches.count >= old.matches.count,
                  Array(new.matches.prefix(old.matches.count)) == old.matches,
                  (new.cancellations ?? []).count >= (old.cancellations ?? []).count,
                  Array((new.cancellations ?? []).prefix((old.cancellations ?? []).count)) == (old.cancellations ?? []) else {
                throw LedgerError("Kontoutskriften og registrerte treff kan ikke endres eller fjernes.")
            }
        }
        // Round 9 Architecture (W9A-05 / directive §5): validate stamped bank ID on NEW statements
        for statement in candidate where !previousIDs.contains(statement.id) {
            if let bankAccountID = statement.bankAccountID {
                guard let bank = state.company.effectiveBankAccounts.first(where: { $0.id == bankAccountID }),
                      bank.accountCode == statement.account else {
                    throw LedgerError("Kontoutskriftens bankidentitet finnes ikke blant foretakets bankkontoer, eller føringskontoen (\(statement.account)) samsvarer ikke med bankens konto.")
                }
            }
        }
        for statement in candidate {
            let previousMatchCount = previous.first(where: { $0.id == statement.id })?.matches.count ?? 0
            if statement.matches.count > previousMatchCount {
                // Enforce the same fail-closed rule as matchBankLine at the
                // authoritative repository boundary. Historic matches and
                // cancellations remain readable and can still be undone.
                let attribution = BankReconciliation.attribution(statement: statement, state: state)
                guard attribution != .unattributed && attribution != .conflicted else {
                    throw LedgerError("Kobling er sperret: kontoutskriftens bankidentitet krever manuell avklaring.")
                }
                guard !BankReconciliation.hasSharedGLCode(statement, state: state) else {
                    throw LedgerError("Kobling er sperret fordi bankens føringskonto deles av flere banker.")
                }
            }
            try BankReconciliation.validate(statement, state: state)
        }
    }

    public func importAttachment(from source: URL) throws -> String {
        guard loadedBytes != nil else { throw LedgerError("Åpne regnskapet før du importerer bilag.") }
        let ext = source.pathExtension.lowercased()
        guard Self.attachmentExtensions.contains(ext) else {
            throw LedgerError("Bilag må være PDF eller et støttet bilde (PNG, JPEG, HEIC, TIFF, GIF, BMP eller WebP).")
        }
        let bytes = try Self.readRegularFile(source, maximum: Self.maximumFileSize)
        guard Self.matchesFileType(bytes, extension: ext) else { throw LedgerError("Filinnholdet stemmer ikke med PDF-/bildeformatet.") }
        let folder = try subdirectory("Bilag", create: true)
        let name = "\(UUID().uuidString.lowercased()).\(ext)"
        try atomicWrite(bytes, to: folder.appendingPathComponent(name), mustBeNew: true)
        return "Bilag/\(name)"
    }

    /// Rollback support for staged attachment imports (Round 3, R3-01).
    /// Removes Bilag files that the given (persisted) ledger state does
    /// not reference. A path is deleted only when ALL of the following
    /// hold: the repository has a confirmed view of the persisted ledger
    /// (`loadedBytes` is set — after a write-uncertainty failure nothing
    /// is deleted, because the uncertain write may have persisted
    /// references to the files), the path is not referenced by the given
    /// state, and the path resolves to a regular Bilag file. Referenced
    /// files are never deleted. Deletion is best-effort: a file that
    /// cannot be removed stays behind as an inert, unreferenced orphan
    /// rather than failing the operation that is already being rejected.
    public func removeUnreferencedAttachments(_ relativePaths: [String], referencedIn state: LedgerState) {
        guard loadedBytes != nil else { return }
        let referenced = Set(Self.referencedAttachments(in: state))
        for path in relativePaths where !referenced.contains(path) {
            guard let url = try? attachmentURL(for: path) else { continue }
            try? manager.removeItem(at: url)
        }
        removeBilagDirectoryIfEmpty()
    }

    /// Directory hygiene after a rollback (Round 5, R4-A.1): staging a
    /// file creates the Bilag folder, so a rejected operation whose
    /// staged files were all rolled back could leave an empty folder
    /// behind. An empty folder holds no evidence; remove it when — and
    /// only when — it contains nothing at all. The folder is recreated
    /// on demand by the next import (`subdirectory(_:create:)`), and no
    /// persisted state references the folder itself, only files in it.
    public func removeBilagDirectoryIfEmpty() {
        guard let folder = try? subdirectory("Bilag", create: false),
              let contents = try? manager.contentsOfDirectory(atPath: folder.path),
              contents.isEmpty else { return }
        try? manager.removeItem(at: folder)
    }

    public func attachmentURL(for relativePath: String) throws -> URL {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts[0] == "Bilag", !parts[1].contains("\\"),
              UUID(uuidString: (parts[1] as NSString).deletingPathExtension) != nil,
              Self.attachmentExtensions.contains((parts[1] as NSString).pathExtension.lowercased()) else {
            throw LedgerError("Bilagsstien er ugyldig. Kun lokale bilag i datamappen er tillatt.")
        }
        let folder = try subdirectory("Bilag", create: false)
        let url = folder.appendingPathComponent(parts[1])
        try Self.requireRegularFile(url)
        return url
    }

    /// PDFs are derived from frozen sales-document snapshots. Existing PDFs are never replaced.
    @discardableResult
    public func archiveDocumentPDF(_ data: Data, number: Int) throws -> URL {
        guard number > 0, data.starts(with: Data("%PDF-".utf8)) else { throw LedgerError("Faktura-PDFen er ugyldig.") }
        let folder = try subdirectory("Fakturaer", create: true)
        let url = folder.appendingPathComponent("\(number).pdf")
        if manager.fileExists(atPath: url.path) {
            let existing = try Self.readRegularFile(url, maximum: Self.maximumFileSize)
            guard existing.starts(with: Data("%PDF-".utf8)) else { throw LedgerError("Den arkiverte faktura-PDFen er skadet.") }
            return url
        }
        try atomicWrite(data, to: url, mustBeNew: true)
        return url
    }

    public func documentPDFURL(number: Int) throws -> URL {
        guard number > 0 else { throw LedgerError("Fakturanummeret er ugyldig.") }
        let folder = try subdirectory("Fakturaer", create: true)
        let url = folder.appendingPathComponent("\(number).pdf")
        if manager.fileExists(atPath: url.path) { try Self.requireRegularFile(url) }
        return url
    }

    /// Creates a new integrity-checked handover folder without replacing an existing one.
    public func backup(to destination: URL) throws {
        let (state, _) = try readState()
        guard destination.isFileURL else { throw LedgerError("Velg en lokal mappe for sikkerhetskopien.") }
        let parent = destination.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        try Self.requireDirectory(parent)
        let target = parent.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        guard !manager.fileExists(atPath: target.path), target.path != directory.path,
              !target.path.hasPrefix(directory.path + "/") else {
            throw LedgerError("Sikkerhetskopien må være en ny mappe utenfor datamappen.")
        }
        let temporary = parent.appendingPathComponent(".miniregnskap-backup-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: temporary, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            var files = [ledgerName, markerName]
            for name in ["Bilag", "Fakturaer"] {
                let folder = directory.appendingPathComponent(name, isDirectory: true)
                if manager.fileExists(atPath: folder.path) {
                    try Self.requireDirectory(folder)
                    for child in try manager.contentsOfDirectory(atPath: folder.path).filter({ $0 != ".DS_Store" }).sorted() {
                        guard !child.contains("/") else { throw LedgerError("Ugyldig fil i datamappen.") }
                        try Self.requireRegularFile(folder.appendingPathComponent(child))
                        files.append("\(name)/\(child)")
                    }
                }
            }
            var entries: [BackupFile] = []
            for path in files.sorted() {
                let bytes = try Self.readRegularFile(directory.appendingPathComponent(path), maximum: Self.maximumFileSize)
                let output = temporary.appendingPathComponent(path)
                if path.contains("/") {
                    try manager.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
                }
                try atomicWrite(bytes, to: output, mustBeNew: true)
                entries.append(BackupFile(path: path, bytes: bytes.count, sha256: Self.hash(bytes)))
            }
            let years = Set(state.journal.compactMap { Int($0.date.prefix(4)) }).sorted()
            let reportYears = years.isEmpty ? [Calendar(identifier: .gregorian).component(.year, from: Date())] : years
            let reportsFolder = temporary.appendingPathComponent("Rapporter", isDirectory: true)
            try manager.createDirectory(at: reportsFolder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            for year in reportYears {
                let reports: [(String, String)] = [
                    ("Bilagsjournal-\(year).csv", CSVExporter.journal(state: state, year: year)),
                    ("Kontobevegelser-\(year).csv", CSVExporter.summary(state: state, year: year)),
                    ("Kundefordringer-\(year).csv", CSVExporter.customers(state: state, year: year))
                ]
                for (name, content) in reports {
                    let path = "Rapporter/\(name)"
                    let bytes = Data(content.utf8)
                    try atomicWrite(bytes, to: reportsFolder.appendingPathComponent(name), mustBeNew: true)
                    entries.append(BackupFile(path: path, bytes: bytes.count, sha256: Self.hash(bytes)))
                }
            }
            let guide = """
            Mini Regnskap · overleveringspakke

            Innhold:
            - ledger.json: full datamodell for Mini Regnskap. Formatet er proprietært og krever adapter for import i et annet regnskapssystem.
            - Bilag/ og Fakturaer/: opprinnelige vedlegg og arkiverte faktura-PDF-er.
            - Rapporter/: CSV-uttrekk for hvert regnskapsår som finnes i journalen.
            - manifest.json: filstørrelser og SHA-256-kontrollsummer.

            CSV-filene er rapporter, ikke SAF-T. De kan brukes som arbeidsgrunnlag, men overfører ikke alene reskontro, MVA-koder, fakturavedlegg eller full historikk til et annet regnskapssystem. Kontroller alltid at mottakende system har importert dataene riktig.
            """
            let guideBytes = Data(guide.utf8)
            try atomicWrite(guideBytes, to: temporary.appendingPathComponent("VEILEDNING.md"), mustBeNew: true)
            entries.append(BackupFile(path: "VEILEDNING.md", bytes: guideBytes.count, sha256: Self.hash(guideBytes)))
            let manifest = BackupManifest(format: 1, createdAt: Self.timestamp(), revision: state.revision,
                                          repositoryID: try repositoryIdentifier(), companyName: state.company.name,
                                          organizationNumber: state.company.organizationNumber, files: entries)
            try atomicWrite(try Self.encode(manifest), to: temporary.appendingPathComponent("manifest.json"), mustBeNew: true)
            try Self.verifyBackup(at: temporary)
            guard rename(temporary.path, target.path) == 0 else { throw LedgerError("Kunne ikke fullføre sikkerhetskopien: \(Self.systemError()).") }
            try Self.syncDirectory(parent)
        } catch {
            try? manager.removeItem(at: temporary)
            throw error
        }
    }

    /// Verify before restoring manually while the app is closed. No files are modified.
    public static func verifyBackup(at directory: URL) throws {
        try requireDirectory(directory)
        let raw = try readRegularFile(directory.appendingPathComponent("manifest.json"), maximum: maximumFileSize)
        let manifest = try JSONDecoder().decode(BackupManifest.self, from: raw)
        guard manifest.format == 1, !manifest.files.isEmpty,
              Set(manifest.files.map(\.path)).count == manifest.files.count,
              manifest.files.contains(where: { $0.path == "ledger.json" }),
              manifest.files.contains(where: { $0.path == "repository.json" }) else { throw LedgerError("Sikkerhetskopiens manifest er ugyldig.") }
        var actualFiles = Set<String>()
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) where name != "manifest.json" {
            if ["Bilag", "Fakturaer", "Rapporter"].contains(name) {
                let folder = directory.appendingPathComponent(name)
                try requireDirectory(folder)
                for child in try FileManager.default.contentsOfDirectory(atPath: folder.path) { actualFiles.insert("\(name)/\(child)") }
            } else { actualFiles.insert(name) }
        }
        guard actualFiles == Set(manifest.files.map(\.path)) else { throw LedgerError("Sikkerhetskopien har manglende eller uventede filer.") }
        for file in manifest.files {
            let components = file.path.split(separator: "/", omittingEmptySubsequences: false)
            let isKnownRootFile = components.count == 1 && ["ledger.json", "repository.json", "VEILEDNING.md"].contains(file.path)
            let isSafeBilag = components.count == 2 && String(components[0]) == "Bilag" && Self.isSafeAttachmentName(String(components[1]))
            let invoiceName = components.count == 2 ? String(components[1]) : ""
            let isSafeInvoicePDF = components.count == 2 && String(components[0]) == "Fakturaer" &&
                Int((invoiceName as NSString).deletingPathExtension) != nil && (invoiceName as NSString).pathExtension.lowercased() == "pdf"
            let isSafeReport = components.count == 2 && String(components[0]) == "Rapporter" && Self.isSafeHandoverReportName(String(components[1]))
            guard isKnownRootFile || isSafeBilag || isSafeInvoicePDF || isSafeReport else {
                throw LedgerError("Sikkerhetskopien inneholder en ugyldig filsti.")
            }
            let bytes = try readRegularFile(directory.appendingPathComponent(file.path), maximum: maximumFileSize)
            guard bytes.count == file.bytes, hash(bytes) == file.sha256 else { throw LedgerError("Kontrollsummen stemmer ikke for \(file.path).") }
        }
        let ledger = try JSONDecoder().decode(LedgerState.self, from: readRegularFile(directory.appendingPathComponent("ledger.json"), maximum: maximumFileSize))
        guard ledger.revision == manifest.revision else { throw LedgerError("Sikkerhetskopiens revisjon stemmer ikke.") }
        try LedgerEngine.validate(ledger)
        for path in referencedAttachments(in: ledger) {
            // Round 9 Architecture (§8): a backup created while a
            // referenced bilag was ALREADY missing from the data
            // folder is itself incomplete — Work's Round 9 probes
            // verified that the genuine R8B backup (file present)
            // restores, while such a backup is refused here. The
            // refusal stays fail-closed, but it now tells the user
            // exactly what is missing and what the safe paths are,
            // instead of a bare failure; the backup folder itself is
            // never modified, and backupDiagnostics(at:) can inspect
            // it read-only for manual review of its history.
            guard manifest.files.contains(where: { $0.path == path }) else {
                throw LedgerError("Et referert bilag mangler i sikkerhetskopien: \(path). Sikkerhetskopien ble laget etter at bilaget allerede manglet i datamappen, og kan ikke gjenopprettes automatisk. Slik går du videre: (1) gjenopprett fra en annen, fullstendig sikkerhetskopi om du har en; (2) finn bilagsfilen på disken (for eksempel i en eldre datamappe eller eksport) og legg den tilbake i Bilag-mappen med nøyaktig dette filnavnet, og prøv igjen; eller (3) behold sikkerhetskopien urørt som historikk og avklar saken manuelt — ikke endre eller slett filer i sikkerhetskopien.")
            }
        }
    }

    /// Round 9 Architecture (§8): a read-only inspection of a
    /// backup folder, for the manual-review path. Unlike
    /// verifyBackup it never throws and never modifies anything:
    /// it reports what could be read — manifest, ledger, structural
    /// validity — and exactly which referenced attachments the
    /// backup does not contain, so an incomplete legacy backup can
    /// be examined as history even though it cannot be restored.
    public struct BackupDiagnostics: Equatable {
        public var manifestReadable = false
        public var ledgerReadable = false
        public var ledgerStructurallyValid = false
        public var revision: Int?
        public var companyName: String?
        public var organizationNumber: String?
        public var missingReferencedAttachments: [String] = []
        public var problems: [String] = []
    }

    public static func backupDiagnostics(at directory: URL) -> BackupDiagnostics {
        var result = BackupDiagnostics()
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else {
            result.problems.append("Mappen finnes ikke.")
            return result
        }
        var manifest: BackupManifest?
        do {
            let raw = try readRegularFile(directory.appendingPathComponent("manifest.json"), maximum: maximumFileSize)
            manifest = try JSONDecoder().decode(BackupManifest.self, from: raw)
            result.manifestReadable = true
        } catch {
            result.problems.append("Manifestet kan ikke leses: \(error.localizedDescription)")
        }
        do {
            let bytes = try readRegularFile(directory.appendingPathComponent("ledger.json"), maximum: maximumFileSize)
            let ledger = try JSONDecoder().decode(LedgerState.self, from: bytes)
            result.ledgerReadable = true
            result.revision = ledger.revision
            result.companyName = ledger.company.name
            result.organizationNumber = ledger.company.organizationNumber
            do {
                try LedgerEngine.validate(ledger)
                result.ledgerStructurallyValid = true
            } catch {
                result.problems.append("Regnskapet i sikkerhetskopien er strukturelt ugyldig: \(error.localizedDescription)")
            }
            if let manifest {
                let present = Set(manifest.files.map(\.path))
                result.missingReferencedAttachments = Array(Set(referencedAttachments(in: ledger).filter { !present.contains($0) })).sorted()
                if !result.missingReferencedAttachments.isEmpty {
                    result.problems.append("Refererte bilag mangler i sikkerhetskopien: \(result.missingReferencedAttachments.joined(separator: ", ")).")
                }
            }
        } catch {
            result.problems.append("Regnskapsfilen kan ikke leses: \(error.localizedDescription)")
        }
        return result
    }

    /// Metadata is exposed only after every file and ledger reference has passed the normal backup checks.
    public static func backupMetadata(at directory: URL) throws -> RepositoryBackupMetadata {
        try verifyBackup(at: directory)
        let manifest = try JSONDecoder().decode(BackupManifest.self,
            from: readRegularFile(directory.appendingPathComponent("manifest.json"), maximum: maximumFileSize))
        guard let ledger = manifest.files.first(where: { $0.path == "ledger.json" }) else {
            throw LedgerError("Sikkerhetskopien mangler regnskapsfilen.")
        }
        return RepositoryBackupMetadata(repositoryID: manifest.repositoryID, revision: manifest.revision,
                                        createdAt: manifest.createdAt, ledgerSHA256: ledger.sha256,
                                        companyName: manifest.companyName ?? "", organizationNumber: manifest.organizationNumber ?? "")
    }

    public static func localMetadata(at directory: URL) throws -> RepositoryBackupMetadata? {
        let manager = FileManager.default
        let ledgerURL = directory.appendingPathComponent("ledger.json")
        let markerURL = directory.appendingPathComponent("repository.json")
        let hasLedger = manager.fileExists(atPath: ledgerURL.path)
        let hasMarker = manager.fileExists(atPath: markerURL.path)
        guard hasLedger || hasMarker else { return nil }
        guard hasLedger && hasMarker else { throw LedgerError("Den lokale datamappen mangler en regnskapsfil eller markør.") }
        let (state, bytes) = try readRestoredState(at: directory)
        try LedgerEngine.validate(state)
        try verifyRestoredAttachments(in: state, directory: directory)
        let marker = try JSONDecoder().decode(RepositoryMarker.self,
            from: readRegularFile(markerURL, maximum: 16_384))
        return RepositoryBackupMetadata(repositoryID: marker.id, revision: state.revision,
                                        createdAt: marker.createdAt, ledgerSHA256: hash(bytes),
                                        companyName: state.company.name, organizationNumber: state.company.organizationNumber)
    }

    public static func localDataIsPristine(at directory: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: directory.path) else { return true }
        do {
            guard let _ = try localMetadata(at: directory) else {
                return try FileManager.default.contentsOfDirectory(atPath: directory.path).allSatisfy { $0 == ".repository.lock" || $0 == ".DS_Store" }
            }
            let bytes = try readRegularFile(directory.appendingPathComponent("ledger.json"), maximum: maximumFileSize)
            let state = try JSONDecoder().decode(LedgerState.self, from: bytes)
            return state.company == Company() && state.customers.isEmpty && state.suppliers.isEmpty && state.drafts.isEmpty &&
                state.purchaseDrafts.isEmpty && state.purchases.isEmpty && state.purchasePayments.isEmpty && state.documents.isEmpty &&
                state.journal.isEmpty && state.payments.isEmpty && state.vatSettlements.isEmpty && state.bankStatements.isEmpty &&
                state.inboxDocuments.isEmpty && state.editingSessions.isEmpty && state.reminderEvents.isEmpty && state.favoritePurchaseAccounts.isEmpty &&
                state.favoriteSalesAccounts.isEmpty && state.nextDocumentNumber == 1 && state.nextVoucherNumber == 1
        } catch { return false }
    }

    /// Restores a verified package into a new or empty local folder, leaving any existing non-empty data untouched.
    public static func restoreBackup(at source: URL, to destination: URL) throws {
        try verifyBackup(at: source)
        // Round 9 Architecture (§8): the same-folder check compares
        // resolved paths — URL inequality is sensitive to the
        // isDirectory hint and could let source == destination slip
        // through (or refuse two genuinely different folders).
        guard source.standardizedFileURL.resolvingSymlinksInPath().path
                != destination.standardizedFileURL.resolvingSymlinksInPath().path,
              destination.isFileURL, source.isFileURL else { throw LedgerError("Velg en annen lokal mappe for gjenopprettingen.") }
        let manager = FileManager.default
        let parent = destination.deletingLastPathComponent().standardizedFileURL
        try requireDirectory(parent)
        if manager.fileExists(atPath: destination.path) {
            try requireDirectory(destination)
            guard try manager.contentsOfDirectory(atPath: destination.path).isEmpty else {
                throw LedgerError("Den lokale datamappen er ikke tom. De eksisterende filene beholdes.")
            }
        }
        let staging = parent.appendingPathComponent(".miniregnskap-restore-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let raw = try readRegularFile(source.appendingPathComponent("manifest.json"), maximum: maximumFileSize)
            let manifest = try JSONDecoder().decode(BackupManifest.self, from: raw)
            for item in manifest.files where ["ledger.json", "repository.json"].contains(item.path) || item.path.hasPrefix("Bilag/") || item.path.hasPrefix("Fakturaer/") {
                let bytes = try readRegularFile(source.appendingPathComponent(item.path), maximum: maximumFileSize)
                let output = staging.appendingPathComponent(item.path)
                if item.path.contains("/") {
                    try manager.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
                }
                try bytes.write(to: output, options: .atomic)
            }
            let (state, _) = try readRestoredState(at: staging)
            try LedgerEngine.validate(state)
            try Self.verifyRestoredAttachments(in: state, directory: staging)
            if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
            guard rename(staging.path, destination.path) == 0 else { throw LedgerError("Kunne ikke åpne den gjenopprettede datamappen: \(Self.systemError()).") }
            try syncDirectory(parent)
        } catch {
            try? manager.removeItem(at: staging)
            throw error
        }
    }

    private static func readRestoredState(at directory: URL) throws -> (LedgerState, Data) {
        let marker = try readRegularFile(directory.appendingPathComponent("repository.json"), maximum: 16_384)
        guard try JSONDecoder().decode(RepositoryMarker.self, from: marker).format == 1 else {
            throw LedgerError("Datamarkørens format støttes ikke.")
        }
        let bytes = try readRegularFile(directory.appendingPathComponent("ledger.json"), maximum: maximumFileSize)
        let state = try JSONDecoder().decode(LedgerState.self, from: bytes)
        guard state.schemaVersion == 1 else { throw LedgerError("Dette dataformatet støttes ikke.") }
        return (state, bytes)
    }

    private static func verifyRestoredAttachments(in state: LedgerState, directory: URL) throws {
        for path in Set(referencedAttachments(in: state)) {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, parts[0] == "Bilag", isSafeAttachmentName(parts[1]) else {
                throw LedgerError("Et bilag i sikkerhetskopien har en ugyldig filsti.")
            }
            try requireRegularFile(directory.appendingPathComponent(path))
            // F-03: a restored attachment with a recorded digest must match it,
            // in addition to the backup manifest's own per-file checksums.
            if let recorded = state.attachmentDigests[path] {
                let bytes = try readRegularFile(directory.appendingPathComponent(path), maximum: maximumFileSize)
                guard hash(bytes) == recorded else {
                    throw LedgerError("Et bilag i sikkerhetskopien er endret etter at kontrollsummen ble registrert.")
                }
            }
        }
    }

    private func readState() throws -> (LedgerState, Data) {
        let marker = try Self.readRegularFile(directory.appendingPathComponent(markerName), maximum: 16_384)
        guard (try JSONDecoder().decode(RepositoryMarker.self, from: marker)).format == 1 else { throw LedgerError("Datamarkørens format støttes ikke.") }
        let bytes = try Self.readRegularFile(directory.appendingPathComponent(ledgerName), maximum: Self.maximumFileSize)
        let state: LedgerState
        do { state = try JSONDecoder().decode(LedgerState.self, from: bytes) }
        catch { throw LedgerError("Regnskapsfilen kunne ikke leses. Ingen data er nullstilt. Kontroller sikkerhetskopien. Detalj: \(error.localizedDescription)") }
        guard state.schemaVersion == 1 else { throw LedgerError("Denne appen støtter ikke regnskapets dataformat. Behold originalfilene.") }
        try LedgerEngine.validate(state)
        try validateEvidenceBilagReferences(in: state)
        try validateAttachments(in: state)
        return (state, bytes)
    }

    private func validateAttachments(in state: LedgerState) throws {
        for path in Set(Self.referencedAttachments(in: state)) {
            let url = try attachmentURL(for: path)
            // F-03: when a content digest is recorded for this attachment, the
            // bytes on disk must still match it. A digest-less reference is a
            // legacy attachment (see LedgerState.attachmentDigests) and is
            // checked for existence and path safety only.
            if let recorded = state.attachmentDigests[path] {
                let bytes = try Self.readRegularFile(url, maximum: Self.maximumFileSize)
                guard Self.hash(bytes) == recorded else {
                    throw LedgerError("Bilaget \(path) er endret etter at kontrollsummen ble registrert. Regnskapet kan ikke åpnes eller lagres før det opprinnelige bilaget er gjenopprettet.")
                }
            }
        }
    }

    /// Builds the digest registry for a state about to be committed (F-03).
    /// Digests already recorded in the persisted state are **immutable**
    /// through candidate commits (M-04): a candidate that removes one,
    /// replaces one, or supplies a malformed/different value for an
    /// already-recorded path is rejected outright, before anything is
    /// written — silently restoring the old value is not acceptable. A
    /// digest the candidate supplies for a *newly* referenced attachment is
    /// accepted only when it matches the actual bytes; a referenced
    /// attachment without any recorded digest gets its current bytes
    /// recorded (first observed). Every recorded digest is verified against
    /// the file on disk, so committing after an evidence file has been
    /// replaced fails without touching the persisted ledger.
    ///
    /// Legacy distinction: when the persisted state has no digest for a
    /// path (a ledger written before digests existed, or a first commit
    /// after upgrade), recording the current bytes is the documented
    /// first-observed policy — not a removal attempt. The immutability rule
    /// applies only to entries the persisted state actually holds.
    private func reconciledAttachmentDigests(for candidate: LedgerState, previous: LedgerState) throws -> [String: String] {
        for (path, recorded) in previous.attachmentDigests {
            guard let supplied = candidate.attachmentDigests[path] else {
                throw LedgerError("Kontrollsummen for bilaget \(path) kan ikke fjernes. Regnskapet er ikke lagret.")
            }
            guard supplied == recorded else {
                throw LedgerError("Kontrollsummen for bilaget \(path) kan ikke endres. Regnskapet er ikke lagret.")
            }
        }
        var digests = previous.attachmentDigests
        for path in Set(Self.referencedAttachments(in: candidate)) {
            let url = try attachmentURL(for: path)
            let bytes = try Self.readRegularFile(url, maximum: Self.maximumFileSize)
            let actual = Self.hash(bytes)
            if let recorded = digests[path] {
                guard recorded == actual else {
                    throw LedgerError("Bilaget \(path) er endret etter at kontrollsummen ble registrert. Regnskapet er ikke lagret.")
                }
            } else if let supplied = candidate.attachmentDigests[path] {
                guard supplied == actual else {
                    throw LedgerError("Kontrollsummen for bilaget \(path) samsvarer ikke med filens innhold. Regnskapet er ikke lagret.")
                }
            }
            digests[path] = actual
        }
        return digests
    }

    private static func referencedAttachments(in state: LedgerState) -> [String] {
        var paths: [String] = []
        paths.append(contentsOf: state.journal.flatMap(\.attachmentPaths))
        paths.append(contentsOf: state.vatSettlements.map(\.receiptPath).filter { !$0.isEmpty })
        paths.append(contentsOf: state.purchaseDrafts.flatMap(\.attachmentPaths))
        paths.append(contentsOf: state.purchases.flatMap(\.attachmentPaths))
        paths.append(contentsOf: state.inboxDocuments.map(\.attachmentPath))
        paths.append(contentsOf: state.drafts.flatMap(\.attachmentPaths))
        paths.append(contentsOf: state.editingSessions.flatMap(\.attachmentPaths))
        paths.append(contentsOf: state.postingAttributions.flatMap(\.evidencePaths))
        paths.append(contentsOf: state.openItemAllocations.flatMap(\.evidencePaths))
        paths.append(contentsOf: state.openItemAllocationUnlinks.flatMap(\.evidencePaths))
        paths.append(contentsOf: state.nonCashSettlements.flatMap(\.attachmentPaths))
        paths.append(contentsOf: state.manualVATOriginVerifications.flatMap(\.evidencePaths))
        paths.append(contentsOf: state.collectionWorkflowEvents.flatMap(\.evidencePaths))
        paths.append(contentsOf: state.forgivenessAssessments.flatMap(\.evidencePaths))
        paths.append(contentsOf: ([state.company.logoPath] + state.documents.map { $0.seller.logoPath }).compactMap { $0 })
        // Round 9 (P0-C2): bad-debt evidence that names an imported
        // bilag file joins the attachment machinery — the file must
        // exist, and once its digest is recorded it must not change.
        // Round 8B left security-event evidence and case-assessment
        // evidence outside this collection entirely, so a release
        // "documented" by the string Bilag/does-not-exist.pdf
        // committed and reloaded. Only strings that ARE resolvable
        // bilag references (Bilag/<uuid>.<allowed ext>) are
        // collected here; strings that merely have the FORM of a
        // bilag reference but cannot resolve are rejected at
        // commit/load by validateEvidenceBilagReferences, and
        // free-text evidence remains a text assertion (documented
        // limit: a text claim is not a file).
        paths.append(contentsOf: state.securityEvents.flatMap(\.evidence).filter { Self.isResolvableBilagReference($0) })
        for badCase in state.badDebtCases {
            var caseRefs: [String] = []
            caseRefs.append(contentsOf: badCase.vat.evidence)
            caseRefs.append(contentsOf: badCase.accounting.evidence)
            caseRefs.append(contentsOf: badCase.incomeTax.evidence)
            if let reminderRefs = badCase.vat.reminderDocumentRefs {
                caseRefs.append(contentsOf: reminderRefs)
            }
            caseRefs.append(contentsOf: badCase.writeOffReversalEvidence)
            paths.append(contentsOf: caseRefs.filter { Self.isResolvableBilagReference($0) })
        }
        return paths
    }

    /// A string has the FORM of a bilag reference when it is exactly
    /// "Bilag/<name>.<allowed extension>" — the shape an imported
    /// attachment path always has.
    private static func isBilagReferenceForm(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts[0] == "Bilag", !parts[1].isEmpty, !parts[1].contains("\\") else { return false }
        return Self.attachmentExtensions.contains((parts[1] as NSString).pathExtension.lowercased())
    }

    /// A bilag reference is RESOLVABLE when it also names a file the
    /// repository's own path rules accept (UUID file name).
    private static func isResolvableBilagReference(_ value: String) -> Bool {
        isBilagReferenceForm(value) && isSafeAttachmentName(String(value.dropFirst("Bilag/".count)))
    }

    /// Round 9 (P0-C2): every evidence string — on security events
    /// and on stored bad-debt assessments (all three legs, plus the
    /// reminder document references) — that has the FORM of a bilag
    /// reference must resolve to a real file in the Bilag folder.
    /// Before this check, the repository never looked at these
    /// strings at all: Work's Round 8B probes persisted a full
    /// write-off whose security release was "documented" by a
    /// nonexistent Bilag/does-not-exist.pdf, and a six-months
    /// ground whose three reminders all cited that same missing
    /// file. Evidence that does not claim to be a bilag file is
    /// left as the text assertion it is.
    private func validateEvidenceBilagReferences(in state: LedgerState) throws {
        var evidence: [String] = []
        evidence.append(contentsOf: state.securityEvents.flatMap(\.evidence))
        // Round 9 Architecture (§§4.2, 7): the reminder events, the
        // extension periods and the statement assignments carry
        // evidence strings of the same kind — a bilag-form reference
        // in any of them must resolve to a real file too.
        evidence.append(contentsOf: state.collectionReminderEvents.flatMap(\.evidence))
        evidence.append(contentsOf: state.bankStatementAssignments.flatMap(\.evidence))
        for badCase in state.badDebtCases {
            evidence.append(contentsOf: badCase.vat.evidence)
            evidence.append(contentsOf: badCase.accounting.evidence)
            evidence.append(contentsOf: badCase.incomeTax.evidence)
            evidence.append(contentsOf: badCase.vat.reminderDocumentRefs ?? [])
            evidence.append(contentsOf: (badCase.vat.extensionPeriods ?? []).flatMap(\.evidence))
            evidence.append(contentsOf: badCase.writeOffReversalEvidence)
        }
        for value in evidence where Self.isBilagReferenceForm(value) {
            guard (try? attachmentURL(for: value)) != nil else {
                throw LedgerError("Et bevis i en tapssak eller sikkerhetshendelse viser til bilaget \(value), som ikke finnes i datamappen. Bevis som navngir en bilagsfil må være en fil som er importert i regnskapet.")
            }
        }
    }

    private static func isSafeAttachmentName(_ name: String) -> Bool {
        let path = name as NSString
        return UUID(uuidString: path.deletingPathExtension) != nil && Self.attachmentExtensions.contains(path.pathExtension.lowercased())
    }

    private static func isSafeHandoverReportName(_ name: String) -> Bool {
        name.range(of: #"^(Bilagsjournal|Kontobevegelser|Kundefordringer)-[0-9]{4}\.csv$"#, options: .regularExpression) != nil
    }

    private static func validateVATTransition(from previous: LedgerState, to candidate: LedgerState) throws {
        let hasProtectedVAT = previous.journal.contains(where: { !$0.vat.isEmpty }) || previous.vatSettlements.contains(where: { $0.status != .draft })
        if hasProtectedVAT {
            guard candidate.vatSettings.registered == previous.vatSettings.registered,
                  candidate.vatSettings.registrationDate == previous.vatSettings.registrationDate,
                  candidate.vatSettings.enabled else {
                throw LedgerError("MVA-registreringen og virkningsdatoen er låst etter MVA-føringer eller intern kontroll. MVA-ready kan ikke slås av.")
            }
        }
        if previous.vatSettlements.contains(where: { $0.period.term == 0 && $0.status != .draft }) {
            guard candidate.vatSettings.annualReportingAllowed else { throw LedgerError("Tillatelsen til årstermin kan ikke fjernes etter kontroll av et årsoppgjør.") }
        }
        for old in previous.vatSettlements {
            guard let updated = candidate.vatSettlements.first(where: { $0.id == old.id }), updated.period == old.period else {
                throw LedgerError("MVA-oppgjør og kontrollhistorikk kan ikke slettes eller flyttes.")
            }
            try requireAppendOnly(old.history, updated.history, label: "MVA-kontrollhistorikken")
            try requireAppendOnly(old.movements, updated.movements, label: "MVA-betalingene")
            // Round 9 (P0-V1): the v2 approval lineage is immutable.
            // Round 8B validated a v2 settlement through its frozen
            // approval record, but the COMMIT boundary never compared
            // the lineage itself: Work's probe took a persisted v2
            // approval, rewrote settlementContractVersion to nil and
            // EMPTIED approvalRecords in the candidate, and the
            // downgraded settlement committed, reloaded and passed
            // markSubmitted under the legacy v1 derivation — the
            // engine cannot distinguish a genuine v1 settlement from
            // a downgraded v2 one, so the transition guard is the
            // only place the downgrade is visible. Approval records
            // are therefore exact-prefix append-only in EVERY
            // transition (approval appends; reopen RETAINS the
            // records — see reopenApproved), and the contract version
            // may change only along the two transitions the engine
            // itself performs: nil → 2 when a draft/reviewed
            // settlement is approved, and 2 → nil when an approved
            // settlement is reopened to draft (that transition is
            // separately guarded below by the reopened-history and
            // reversal-journal requirements).
            try requireAppendOnly(old.approvalRecords, updated.approvalRecords, label: "MVA-godkjenningshistorikken")
            if updated.settlementContractVersion != old.settlementContractVersion {
                let lawfulApproval = (old.status == .draft || old.status == .reviewed)
                    && updated.status == .approved && old.settlementContractVersion == nil
                    && updated.settlementContractVersion == 2
                let lawfulReopen = old.status == .approved && updated.status == .draft
                    && old.settlementContractVersion == 2 && updated.settlementContractVersion == nil
                guard lawfulApproval || lawfulReopen else {
                    throw LedgerError("MVA-oppgjørets kontraktsversjon kan ikke endres. En v2-godkjenning kan ikke nedgraderes til eldre kontraktsform.")
                }
            }
            if old.status == .reviewed && updated.status == .approved {
                guard updated.frozenReport == old.frozenReport, updated.reviewedOn == old.reviewedOn else {
                    throw LedgerError("Godkjenning kan ikke endre det kontrollerte MVA-grunnlaget.")
                }
            }
            if old.status == .reviewed && updated.status == .reviewed &&
                (updated.frozenReport != old.frozenReport || updated.reviewedOn != old.reviewedOn) {
                guard updated.history.count == old.history.count + 1,
                      updated.history.last?.action == "reviewed" else {
                    throw LedgerError("Endret MVA-grunnlag krever ny dokumentert kontroll.")
                }
            }
            if old.status == .submittedExternal {
                guard updated.status == .submittedExternal, updated.frozenReport == old.frozenReport,
                      updated.journalID == old.journalID, updated.reviewedOn == old.reviewedOn,
                      updated.approvedOn == old.approvedOn, updated.submittedOn == old.submittedOn,
                      updated.externalReference == old.externalReference, updated.receiptPath == old.receiptPath,
                      (old.completedOn == nil || updated.completedOn == old.completedOn || updated.completedOn == nil) else {
                    throw LedgerError("Et innsendt MVA-grunnlag kan ikke endres. Bare nye betalinger og fullføring kan legges til.")
                }
                if updated.completedOn != old.completedOn {
                    guard updated.movements == old.movements, updated.history.count == old.history.count + 1,
                          ((old.completedOn == nil && updated.completedOn != nil && updated.history.last?.action == "completed") ||
                           (old.completedOn != nil && updated.completedOn == nil && updated.history.last?.action == "followUpReopened" &&
                            !(updated.history.last?.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true))) else {
                        throw LedgerError("Fullføring og gjenåpning må være sporbare.")
                    }
                } else if updated.movements.count > old.movements.count {
                    guard updated.completedOn == nil,
                          updated.movements.count == old.movements.count + 1,
                          updated.history.count == old.history.count + 1,
                          updated.history.last?.action == updated.movements.last?.kind.rawValue,
                          candidate.journal.dropFirst(previous.journal.count).contains(where: { $0.id == updated.movements.last?.journalID }) else {
                        throw LedgerError("MVA-bevegelsen må bokføres og loggføres samtidig.")
                    }
                } else {
                    guard updated == old else { throw LedgerError("MVA-oppgjøret kan ikke endres uten ny bevegelse.") }
                }
            }
            if old.status == .approved {
                switch updated.status {
                case .approved:
                    guard updated == old else { throw LedgerError("Det godkjente MVA-oppgjøret er låst. Gjenåpne det med en begrunnelse først.") }
                case .submittedExternal:
                    guard updated.frozenReport == old.frozenReport, updated.reviewedOn == old.reviewedOn,
                          updated.approvedOn == old.approvedOn, updated.journalID == old.journalID,
                          updated.history.count > old.history.count,
                          updated.history.last?.action == "submittedExternal" else {
                        throw LedgerError("Innsending kan ikke endre det godkjente MVA-grunnlaget.")
                    }
                case .draft:
                    guard updated.history.count > old.history.count, updated.history.last?.action == "reopened",
                          !(updated.history.last?.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                          updated.frozenReport == nil, updated.journalID == nil else { throw LedgerError("Gjenåpning krever en sporbar begrunnelse.") }
                    if let journalID = old.journalID {
                        guard candidate.journal.dropFirst(previous.journal.count).filter({ $0.source == .vatSettlement && $0.reversesID == journalID }).count == 1 else {
                            throw LedgerError("MVA-oppgjørsbilaget må tilbakeføres ved gjenåpning.")
                        }
                    }
                case .reviewed: throw LedgerError("Gjenåpne det godkjente MVA-oppgjøret før ny kontroll.")
                }
            }
            if old.status == .submittedExternal || (old.status == .approved && updated.status != .draft) {
                guard !candidate.journal.dropFirst(previous.journal.count).contains(where: { old.period.contains($0.date) }) else {
                    throw LedgerError("Nye bilag kan ikke legges i en låst MVA-periode.")
                }
            }
        }
        for entry in candidate.journal.dropFirst(previous.journal.count) where entry.source == .vatSettlement {
            guard let settlement = candidate.vatSettlements.first(where: { $0.id == entry.sourceID }),
                  entry.date == settlement.period.endDate, entry.vat.isEmpty, entry.attachmentPaths.isEmpty else {
                throw LedgerError("MVA-oppgjørsbilaget mangler et gyldig oppgjør.")
            }
            if let originalID = entry.reversesID {
                guard let old = previous.vatSettlements.first(where: { $0.id == settlement.id }), old.status == .approved,
                      settlement.status == .draft, old.journalID == originalID,
                      let original = previous.journal.first(where: { $0.id == originalID }),
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }) else {
                    throw LedgerError("MVA-tilbakeføringen stemmer ikke med det låste oppgjørsbilaget.")
                }
            } else {
                let oldStatus = previous.vatSettlements.first(where: { $0.id == settlement.id })?.status
                guard settlement.status == .approved || settlement.status == .submittedExternal,
                      oldStatus == nil || oldStatus == .draft || oldStatus == .reviewed,
                      settlement.journalID == entry.id else {
                    throw LedgerError("MVA-oppgjørsbilag kan bare opprettes ved intern godkjenning.")
                }
            }
        }
    }

    /// Round 9 (P1-FX1/FX2): FX decision records are immutable at
    /// the commit boundary. Work's Round 8B probes showed both
    /// halves of the gap: a persisted v2 revaluation whose
    /// rateSourceVersion and rateSource were ERASED in the
    /// candidate committed and reloaded (LedgerEngine.validate
    /// alone accepts the result — a legacy record with a blank
    /// source is lawful), and nothing stopped a candidate from
    /// rewriting a revaluation record outright. Every previously
    /// persisted revaluation must therefore survive into the
    /// candidate byte-for-byte (Equatable over all stored fields);
    /// corrections remain new records, never edits. Source reviews
    /// are exact-prefix append-only like the other decision
    /// histories; their shape is validated in
    /// FXRevaluationEngine.validate.
    private static func validateFXTransition(from previous: LedgerState, to candidate: LedgerState) throws {
        for old in previous.fxRevaluations {
            guard let updated = candidate.fxRevaluations.first(where: { $0.id == old.id }), updated == old else {
                throw LedgerError("En valutarevaluering kan ikke endres eller slettes. Kurs, kurskilde og beløp i en bokført revaluering er låst; en korreksjon må skje som en ny, sporbar postering.")
            }
        }
        try requireAppendOnly(previous.fxSourceReviews, candidate.fxSourceReviews, label: "Kildekontroller for valutakurser")
        // Round 9 Architecture (§6): the dependent-payment gate also
        // lives at this boundary. PurchaseEngine.recordPayment
        // refuses a payment whose purchase's carrying rests on an
        // unreviewed legacy revaluation, but a candidate assembled
        // outside that API could append the payment directly; the
        // commit therefore refuses any NEW purchase payment whose
        // purchase is still blocked in the CANDIDATE state. The
        // candidate is judged as a whole: a source review appended
        // in the same commit unblocks the payment it accompanies,
        // and payments already persisted are never re-judged.
        let previousPaymentIDs = Set(previous.purchasePayments.map(\.id))
        let blockedPurchases = Set(FXRevaluationEngine.recordsBlockingNewActivity(candidate).map(\.purchaseID))
        if !blockedPurchases.isEmpty {
            for payment in candidate.purchasePayments
            where !previousPaymentIDs.contains(payment.id) && blockedPurchases.contains(payment.purchaseID) {
                throw LedgerError("En ny betaling på kjøpet kan ikke lagres: kjøpets bokførte balanse bygger på en valutarevaluering uten dokumentert kurskilde. Registrer kildekontrollen for revalueringen først — betalingen kan allerede være utført i banken, men bokføringen av den venter på grunnlagskontrollen.")
            }
        }
    }

    private func subdirectory(_ name: String, create: Bool) throws -> URL {
        let folder = directory.appendingPathComponent(name, isDirectory: true)
        if !manager.fileExists(atPath: folder.path), create {
            try manager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        try Self.requireDirectory(folder)
        // Round 9 Architecture (§8): compare resolved PATHS, not
        // URLs — URL equality is sensitive to the isDirectory hint
        // the caller happened to construct the folder URL with,
        // which rejected a genuine data folder (see init).
        guard folder.resolvingSymlinksInPath().deletingLastPathComponent().path == directory.path else { throw LedgerError("Datamappen inneholder en usikker mappekobling.") }
        return folder
    }

    private static func requireAppendOnly<T: Equatable>(_ before: [T], _ after: [T], label: String) throws {
        guard after.count >= before.count, Array(after.prefix(before.count)) == before else {
            throw LedgerError("\(label) er låst og kan ikke slettes, flyttes eller overskrives. Bruk en sporbar korrigering.")
        }
    }

    /// FIX2-A (K2-F14/F15): each APPENDED operation record must be bound to
    /// this ledger's company, carry a non-empty operation ID, and use an ID
    /// that is unique within (company, operation ID) across the whole
    /// registry — a repeated ID is only legitimate as an in-engine replay,
    /// which appends nothing.
    private static func validateAppendedOperationRecords(from previous: LedgerState, to candidate: LedgerState) throws {
        let appended = candidate.committedOperations.dropFirst(previous.committedOperations.count)
        // Uniqueness is checked against the records that ALREADY exist plus
        // the earlier appended ones — not against the candidate itself.
        var seen = Set(previous.committedOperations.map { "\($0.companyOrganizationNumber)|\($0.operationID)" })
        for record in appended {
            guard !record.operationID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LedgerError("K2-operasjonsregisteret: en ny oppføring mangler operasjons-ID.")
            }
            guard record.companyOrganizationNumber == candidate.company.organizationNumber else {
                throw LedgerError("K2-operasjonsregisteret: en ny oppføring er bundet til et annet foretak enn regnskapets eget.")
            }
            let key = "\(record.companyOrganizationNumber)|\(record.operationID)"
            guard !seen.contains(key) else {
                throw LedgerError("K2-operasjonsregisteret: operasjons-ID-en «\(record.operationID)» er allerede registrert.")
            }
            seen.insert(key)
        }
    }

    /// FIX2-B (K2-F16): preview-receipt transition rules. Entries are never
    /// removed or reordered; an existing entry may ONLY gain a
    /// single-use marker (`consumedByJournalID` / `supersededByReceiptID`
    /// moving from nil to a real id), never lose or change one, and never
    /// change anything else. Appended entries must be bound to this
    /// company and reference an issued invoice of the candidate state.
    private static func validatePreviewReceiptTransition(from previous: LedgerState, to candidate: LedgerState) throws {
        guard candidate.writeOffPreviewReceipts.count >= previous.writeOffPreviewReceipts.count else {
            throw LedgerError("Forhåndsvisningskvitteringer kan ikke slettes.")
        }
        for (index, old) in previous.writeOffPreviewReceipts.enumerated() {
            let new = candidate.writeOffPreviewReceipts[index]
            guard old.id == new.id,
                  old.companyOrganizationNumber == new.companyOrganizationNumber,
                  old.invoiceID == new.invoiceID,
                  old.payloadFingerprint == new.payloadFingerprint,
                  old.stateRevision == new.stateRevision,
                  old.evidenceDigests == new.evidenceDigests,
                  old.issuedOn == new.issuedOn else {
                throw LedgerError("En utstedt forhåndsvisningskvittering kan ikke endres.")
            }
            if let consumed = old.consumedByJournalID {
                guard new.consumedByJournalID == consumed else {
                    throw LedgerError("En brukt forhåndsvisningskvittering kan ikke gjenbrukes eller frigjøres.")
                }
            } else if let newConsumed = new.consumedByJournalID {
                guard candidate.journal.contains(where: { $0.id == newConsumed }) else {
                    throw LedgerError("Forhåndsvisningskvitteringen kan bare forbrukes av et reelt bilag i samme lagring.")
                }
            }
            if let superseded = old.supersededByReceiptID {
                guard new.supersededByReceiptID == superseded else {
                    throw LedgerError("En erstattet forhåndsvisningskvittering kan ikke endres.")
                }
            }
        }
        for receipt in candidate.writeOffPreviewReceipts.dropFirst(previous.writeOffPreviewReceipts.count) {
            guard receipt.companyOrganizationNumber == candidate.company.organizationNumber else {
                throw LedgerError("Forhåndsvisningskvitteringen er bundet til et annet foretak enn regnskapets eget.")
            }
            guard candidate.documents.contains(where: { $0.id == receipt.invoiceID && $0.kind == .invoice }) else {
                throw LedgerError("Forhåndsvisningskvitteringen peker på en faktura som ikke finnes i regnskapet.")
            }
            // A receipt appended in THIS transaction may already carry a
            // single-use marker when a direct Core caller composed its preview
            // and its commit (or a newer preview) into one transaction — the
            // marker must then point at something real in this candidate.
            if let consumed = receipt.consumedByJournalID {
                guard candidate.journal.contains(where: { $0.id == consumed }) else {
                    throw LedgerError("Forhåndsvisningskvitteringen kan bare forbrukes av et reelt bilag i samme lagring.")
                }
            }
            if let superseded = receipt.supersededByReceiptID {
                guard superseded != receipt.id,
                      candidate.writeOffPreviewReceipts.contains(where: { $0.id == superseded }) else {
                    throw LedgerError("Forhåndsvisningskvitteringen kan bare erstattes av en reell kvittering i samme lagring.")
                }
            }
        }
    }

    /// Round 8B (D8B-1): validation of the assessment-history entries
    /// a commit APPENDS. The prefix check (requireAppendOnly) proves
    /// old entries survive untouched; this proves each new entry is a
    /// legitimate decision record for THIS ledger: bound to the
    /// ledger's own company and to an issued invoice in the candidate
    /// state, carrying a fresh entry identity, real dates, and a
    /// revision that never moves an assessment backwards (an appended
    /// entry at an already-recorded revision must record exactly the
    /// same facts — the idempotent re-consumption case).
    private static func validateK2Events(from previous: LedgerState, to candidate: LedgerState) throws {
        var prior = previous
        // Check all known settlements, including new ones, against origin assertions.
        prior.vatSettlements = candidate.vatSettlements
        for event in candidate.manualVATOriginVerifications.dropFirst(previous.manualVATOriginVerifications.count) {
            try BadDebtEngine.validateManualVATOriginAppend(event, state: prior)
            let revision = prior.manualVATOriginVerifications.filter { $0.invoiceID == event.invoiceID }.count + 1
            guard candidate.assessmentHistory.filter({ $0.id == event.id && $0.kind == .vatOriginVerification &&
                $0.assessmentID == event.invoiceID && $0.invoiceID == event.invoiceID &&
                $0.companyOrganizationNumber == event.companyOrganizationNumber && $0.revision == revision &&
                $0.assessedOn == event.reviewedOn && $0.recordedOn == event.reviewedOn }).count == 1 else {
                throw LedgerError("MVA-opprinnelse mangler kontrollhistorikk.")
            }
            prior.manualVATOriginVerifications.append(event)
        }
        for entry in candidate.assessmentHistory.dropFirst(previous.assessmentHistory.count) where entry.kind == .vatOriginVerification {
            guard candidate.manualVATOriginVerifications.contains(where: { $0.id == entry.id }) else {
                throw LedgerError("Kontrollhistorikken mangler MVA-opprinnelse.")
            }
        }
        for event in candidate.collectionWorkflowEvents.dropFirst(previous.collectionWorkflowEvents.count) {
            try BadDebtEngine.validateCollectionWorkflowAppend(event, state: prior)
            if event.kind == .reminder {
                guard let reminder = candidate.collectionReminderEvents.first(where: { $0.id == event.id }),
                      reminder.invoiceID == event.invoiceID, reminder.sentOn == event.occurredOn,
                      reminder.evidence == event.evidencePaths, reminder.reviewer == event.reviewedBy else {
                    throw LedgerError("Purringen mangler samsvarende historikk.")
                }
                prior.collectionReminderEvents.append(reminder)
            }
            prior.collectionWorkflowEvents.append(event)
        }
        // Existing bad-debt cases cannot be deleted or have their booked write-off / reversal history altered.
        for oldCase in previous.badDebtCases {
            guard let updatedCase = candidate.badDebtCases.first(where: { $0.id == oldCase.id }),
                  updatedCase.invoiceID == oldCase.invoiceID else {
                throw LedgerError("Eksisterende tapssaker kan ikke slettes eller flyttes til en annen faktura.")
            }
            if oldCase.writeOffJournalID != nil {
                guard updatedCase.writeOffJournalID == oldCase.writeOffJournalID,
                      updatedCase.writeOffDate == oldCase.writeOffDate,
                      updatedCase.writtenOffOre == oldCase.writtenOffOre,
                      updatedCase.allowanceUsedOre == oldCase.allowanceUsedOre,
                      updatedCase.expenseOre == oldCase.expenseOre,
                      updatedCase.vatCorrectionOre == oldCase.vatCorrectionOre,
                      updatedCase.vatCorrectionBreakdown == oldCase.vatCorrectionBreakdown else {
                    throw LedgerError("En bokført tapsføring kan ikke endres direkte; bruk reversering av tapsføring.")
                }
            }
            if oldCase.writeOffReversalJournalID != nil {
                guard updatedCase.writeOffReversalJournalID == oldCase.writeOffReversalJournalID,
                      updatedCase.writeOffReversedOn == oldCase.writeOffReversedOn,
                      updatedCase.writeOffReversalReason == oldCase.writeOffReversalReason,
                      updatedCase.writeOffReversalEvidence == oldCase.writeOffReversalEvidence,
                      updatedCase.writeOffReversalDeclaredBy == oldCase.writeOffReversalDeclaredBy,
                      updatedCase.writeOffReversalReviewedBy == oldCase.writeOffReversalReviewedBy else {
                    throw LedgerError("En bokført reversering av tapsføring kan ikke fjernes eller endres.")
                }
            }
            guard updatedCase.recoveryJournalIDs.count >= oldCase.recoveryJournalIDs.count,
                  Array(updatedCase.recoveryJournalIDs.prefix(oldCase.recoveryJournalIDs.count)) == oldCase.recoveryJournalIDs else {
                throw LedgerError("Registrert inngang på tapsført krav kan ikke slettes eller flyttes.")
            }
            // FIX2-K: the recovered total may DECREASE only through a
            // traceable reversing journal (source badDebtRecovery,
            // reversesID pointing at one of the case's recovery journals,
            // appended in THIS commit) — a reversal, never a silent removal.
            if updatedCase.recoveredOre < oldCase.recoveredOre {
                let newJournals = candidate.journal.dropFirst(previous.journal.count)
                let hasReversal = newJournals.contains { entry in
                    entry.source == .badDebtRecovery && entry.reversesID != nil && entry.sourceID == oldCase.id
                }
                guard hasReversal else {
                    throw LedgerError("Registrert inngang på tapsført krav kan ikke reduseres uten en sporbar reversering.")
                }
            }
            guard updatedCase.recoveredOre >= 0 else {
                throw LedgerError("Registrert inngang på tapsført krav kan ikke reduseres under null.")
            }
        }
        // A new origin assertion cannot authorize a VAT correction in the same transaction.
        for item in candidate.badDebtCases {
            let oldCorrection = previous.badDebtCases.first(where: { $0.id == item.id })?.vatCorrectionOre ?? 0
            if item.vatCorrectionOre > oldCorrection,
               BadDebtEngine.originalVATOrigin(invoiceID: item.invoiceID, state: candidate)?.provenance == .verifiedManual {
                guard let old = previous.manualVATOriginVerifications.last(where: { $0.invoiceID == item.invoiceID }),
                      old.id == candidate.manualVATOriginVerifications.last(where: { $0.invoiceID == item.invoiceID })?.id,
                      old.reviewedOn <= (item.writeOffDate ?? "") else {
                    throw LedgerError("MVA-opprinnelse må kontrolleres og lagres før tapsføring.")
                }
            }
        }
    }

    private static func reconcileAndValidateSettlementSequences(from previous: LedgerState, to candidate: inout LedgerState) throws {
        guard candidate.nextSettlementSequence >= previous.nextSettlementSequence else {
            throw LedgerError("Oppgjørssekvensen kan ikke settes tilbake.")
        }
        var maxAssigned = previous.nextSettlementSequence - 1
        for item in previous.openItemAllocations {
            if let seq = item.settlementSequence { maxAssigned = max(maxAssigned, seq) }
        }
        for item in previous.openItemAllocationUnlinks {
            if let seq = item.settlementSequence { maxAssigned = max(maxAssigned, seq) }
        }
        let firstNewSeq = max(previous.nextSettlementSequence, maxAssigned + 1)
        // FIX-I (K1-F06): the repository re-derives the sequence and anchor of
        // every NEW settlement event from the persisted state and the actual
        // journals. The engine records allocations and unlinks under ONE global
        // counter, so the NEW events across both collections must together occupy
        // exactly the contiguous range [firstNewSeq, firstNewSeq + newCount - 1]:
        // a caller-supplied sequence is accepted only when it belongs to that
        // range, has not been used, and keeps the per-collection order strictly
        // increasing; a caller-supplied anchor only when it references a real
        // journal. Fabricated, duplicated or out-of-order metadata is rejected
        // before anything is written; events without a sequence get the smallest
        // remaining values in collection order.
        //
        // FIX2-C (K1-F17): the anchor is no longer satisfied by "the number
        // exists among real journals". DERIVATION RULE (AG-4 semantics: the
        // anchor is the highest voucher number present in the ledger at the
        // moment the event was recorded): the repository derives, from the
        // PREVIOUS state at the start of this transaction, the value
        //   derivedAnchor = max(0, previous.nextVoucherNumber - 1, highest
        //   actual journal number in previous)
        // A caller-supplied anchor must EQUAL that value exactly. Consequences:
        // an old-but-real journal number at the wrong position (Work's probe:
        // swapping #2 for #1) is rejected; a future journal number that only
        // exists in the same candidate (journal + event in one commit) is
        // rejected — no production flow appends journals and settlement events
        // in one commit, and if one ever does it must define its own explicit
        // rule instead of slipping past this check. All new events of one
        // commit share the same derived anchor, so the per-event ordering of
        // settlement events rests on the settlement sequence alone, which stays
        // strictly increasing per collection; an unlink of a NEW allocation
        // still requires a later sequence than that allocation. Legacy events
        // already persisted are never rewritten — the rule applies to NEW
        // events only.
        let derivedAnchor = max(0, max(previous.nextVoucherNumber - 1, previous.journal.map(\.number).max() ?? 0))
        let newAllocStart = previous.openItemAllocations.count
        let newUnlinkStart = previous.openItemAllocationUnlinks.count
        let newAllocCount = candidate.openItemAllocations.count - newAllocStart
        let newUnlinkCount = candidate.openItemAllocationUnlinks.count - newUnlinkStart
        let newCount = newAllocCount + newUnlinkCount
        let validRange = Set(firstNewSeq..<(firstNewSeq + newCount))
        var used = Set<Int>()

        var lastAllocSeq = previous.openItemAllocations.last?.settlementSequence ?? (firstNewSeq - 1)
        for idx in newAllocStart..<candidate.openItemAllocations.count {
            if let supplied = candidate.openItemAllocations[idx].settlementSequence {
                guard validRange.contains(supplied), !used.contains(supplied), supplied > lastAllocSeq else {
                    throw LedgerError("Fordeling av åpne poster: ny hendelse oppgir sekvensnummer \(supplied), som ikke er i det tildelte området \(firstNewSeq)–\(firstNewSeq + newCount - 1), er brukt allerede eller bryter rekkefølgen. Sekvensen kan ikke velges av kallet.")
                }
                used.insert(supplied)
                lastAllocSeq = supplied
            }
            if let suppliedAnchor = candidate.openItemAllocations[idx].anchoredVoucherNumber {
                guard suppliedAnchor == derivedAnchor else {
                    throw LedgerError("Fordeling av åpne poster: bilagsankringen \(suppliedAnchor) stemmer ikke med det avledede ankeret \(derivedAnchor) (høyeste bilagsnummer i regnskapet da hendelsen ble registrert). Ankeret kan ikke velges av kallet.")
                }
            } else {
                candidate.openItemAllocations[idx].anchoredVoucherNumber = derivedAnchor
            }
        }
        var lastUnlinkSeq = previous.openItemAllocationUnlinks.last?.settlementSequence ?? (firstNewSeq - 1)
        for idx in newUnlinkStart..<candidate.openItemAllocationUnlinks.count {
            if let org = candidate.openItemAllocationUnlinks[idx].companyOrganizationNumber {
                guard org == candidate.company.organizationNumber else {
                    throw LedgerError("Historikk for fjerning av fordeling: en ny hendelse tilhører et annet foretak.")
                }
            } else {
                candidate.openItemAllocationUnlinks[idx].companyOrganizationNumber = candidate.company.organizationNumber
            }
            if let supplied = candidate.openItemAllocationUnlinks[idx].settlementSequence {
                guard validRange.contains(supplied), !used.contains(supplied), supplied > lastUnlinkSeq else {
                    throw LedgerError("Historikk for fjerning av fordeling: ny hendelse oppgir sekvensnummer \(supplied), som ikke er i det tildelte området \(firstNewSeq)–\(firstNewSeq + newCount - 1), er brukt allerede eller bryter rekkefølgen. Sekvensen kan ikke velges av kallet.")
                }
                // An unlink of a NEW allocation must postdate that allocation.
                if let allocIdx = candidate.openItemAllocations.firstIndex(where: { $0.id == candidate.openItemAllocationUnlinks[idx].allocationID }),
                   allocIdx >= newAllocStart, let allocSeq = candidate.openItemAllocations[allocIdx].settlementSequence {
                    guard supplied > allocSeq else {
                        throw LedgerError("Historikk for fjerning av fordeling: sekvensnummer \(supplied) må ligge etter fordelingens sekvensnummer \(allocSeq).")
                    }
                }
                used.insert(supplied)
                lastUnlinkSeq = supplied
            }
            if let suppliedAnchor = candidate.openItemAllocationUnlinks[idx].anchoredVoucherNumber {
                guard suppliedAnchor == derivedAnchor else {
                    throw LedgerError("Historikk for fjerning av fordeling: bilagsankringen \(suppliedAnchor) stemmer ikke med det avledede ankeret \(derivedAnchor) (høyeste bilagsnummer i regnskapet da hendelsen ble registrert). Ankeret kan ikke velges av kallet.")
                }
            } else {
                candidate.openItemAllocationUnlinks[idx].anchoredVoucherNumber = derivedAnchor
            }
        }
        // Fill in sequences for events that did not supply one, in array order,
        // with the smallest remaining values that keep each collection increasing.
        var remaining = validRange.subtracting(used).sorted()
        for idx in newAllocStart..<candidate.openItemAllocations.count where candidate.openItemAllocations[idx].settlementSequence == nil {
            guard let nextVal = remaining.first, nextVal > lastAllocSeq else {
                throw LedgerError("Fordeling av åpne poster: kunne ikke tildele oppgjørssekvens i rekkefølge.")
            }
            candidate.openItemAllocations[idx].settlementSequence = nextVal
            used.insert(nextVal)
            remaining.removeAll { $0 == nextVal }
            lastAllocSeq = nextVal
        }
        for idx in newUnlinkStart..<candidate.openItemAllocationUnlinks.count where candidate.openItemAllocationUnlinks[idx].settlementSequence == nil {
            if let allocIdx = candidate.openItemAllocations.firstIndex(where: { $0.id == candidate.openItemAllocationUnlinks[idx].allocationID }),
               allocIdx >= newAllocStart, let allocSeq = candidate.openItemAllocations[allocIdx].settlementSequence {
                remaining = remaining.filter { $0 > allocSeq }
            }
            guard let nextVal = remaining.first, nextVal > lastUnlinkSeq else {
                throw LedgerError("Historikk for fjerning av fordeling: kunne ikke tildele oppgjørssekvens i rekkefølge.")
            }
            candidate.openItemAllocationUnlinks[idx].settlementSequence = nextVal
            used.insert(nextVal)
            remaining.removeAll { $0 == nextVal }
            lastUnlinkSeq = nextVal
        }
        maxAssigned = max(maxAssigned, (validRange.max() ?? (firstNewSeq - 1)))
        candidate.nextSettlementSequence = max(candidate.nextSettlementSequence, maxAssigned + 1)
    }

    private static func validateAppendedAssessmentHistory(from previous: LedgerState, to candidate: LedgerState) throws {
        guard candidate.assessmentHistory.count > previous.assessmentHistory.count else { return }
        let previousIDs = Set(previous.assessmentHistory.map(\.id))
        let appended = Array(candidate.assessmentHistory.dropFirst(previous.assessmentHistory.count))
        for (offset, entry) in appended.enumerated() {
            guard !previousIDs.contains(entry.id) else {
                throw LedgerError("Vurderingshistorikk: en ny oppføring gjenbruker identiteten til en eksisterende oppføring.")
            }
            guard entry.companyOrganizationNumber == candidate.company.organizationNumber else {
                throw LedgerError("Vurderingshistorikk: en ny oppføring er bundet til et annet foretak enn regnskapets eget.")
            }
            guard candidate.documents.contains(where: { $0.id == entry.invoiceID && $0.kind == .invoice }) else {
                throw LedgerError("Vurderingshistorikk: en ny oppføring er bundet til en faktura som ikke finnes i regnskapet.")
            }
            guard DateOnly.isValid(entry.recordedOn), DateOnly.isValid(entry.assessedOn), entry.revision >= 1 else {
                throw LedgerError("Vurderingshistorikk: en ny oppføring har ugyldig dato eller revisjon.")
            }
            if let caseID = entry.caseID {
                guard candidate.badDebtCases.contains(where: { $0.id == caseID && $0.invoiceID == entry.invoiceID }) else {
                    throw LedgerError("Vurderingshistorikk: en ny oppføring viser til en tapssak som ikke finnes eller gjelder en annen faktura.")
                }
            }
            // Monotonicity is checked against what was recorded
            // BEFORE this entry — the previous state plus any entries
            // appended earlier in the same commit, in order — so one
            // commit may legitimately record revision 1 and then
            // revision 2 of the same assessment, but never a lower or
            // conflicting revision after a higher one exists.
            let prior = previous.assessmentHistory + appended[..<offset]
            for earlier in prior where earlier.assessmentID == entry.assessmentID && earlier.kind == entry.kind {
                if earlier.revision > entry.revision {
                    throw LedgerError("Vurderingshistorikk: en ny oppføring har lavere revisjon enn en allerede registrert revisjon av samme vurdering.")
                }
                if earlier.revision == entry.revision,
                   (earlier.decision != entry.decision
                    || earlier.securedAmountOre != entry.securedAmountOre
                    || earlier.eligibleAmountOre != entry.eligibleAmountOre) {
                    throw LedgerError("Vurderingshistorikk: en ny oppføring er i konflikt med den registrerte revisjonen av samme vurdering.")
                }
            }
        }
    }

    /// Round 8B (D8B-2): validation of the security events a commit
    /// APPENDS — same principle as the assessment history: bound to
    /// this ledger's company and an issued invoice in it, fresh
    /// identity, real dates, a non-negative recoverable amount and
    /// reviewable evidence (a security position without documented
    /// evidence is exactly the failure Work's R8A-B probe exploited).
    /// Round 9 Architecture (§4.2): validation of the
    /// collection-reminder events a commit APPENDS — bound to this
    /// ledger's company and an issued invoice in it, fresh identity,
    /// real dates, never recorded before it was sent, and reviewable
    /// evidence (a reminder without documentation is the assertion
    /// Work's Round 9 probe booked on).
    private static func validateAppendedCollectionReminders(from previous: LedgerState, to candidate: LedgerState) throws {
        guard candidate.collectionReminderEvents.count > previous.collectionReminderEvents.count else { return }
        let previousIDs = Set(previous.collectionReminderEvents.map(\.id))
        for event in candidate.collectionReminderEvents.dropFirst(previous.collectionReminderEvents.count) {
            guard !previousIDs.contains(event.id) else {
                throw LedgerError("Purringshistorikk: en ny hendelse gjenbruker identiteten til en eksisterende hendelse.")
            }
            guard event.companyOrganizationNumber == candidate.company.organizationNumber else {
                throw LedgerError("Purringshistorikk: en ny hendelse er bundet til et annet foretak enn regnskapets eget.")
            }
            guard candidate.documents.contains(where: { $0.id == event.invoiceID && $0.kind == .invoice }) else {
                throw LedgerError("Purringshistorikk: en ny hendelse er bundet til en faktura som ikke finnes i regnskapet.")
            }
            guard DateOnly.isValid(event.recordedOn), DateOnly.isValid(event.sentOn),
                  event.sentOn <= event.recordedOn,
                  BadDebtEngine.hasReviewableEvidence(event.evidence) else {
                throw LedgerError("Purringshistorikk: en ny hendelse har ugyldig dato eller mangler dokumentert bevismateriale.")
            }
        }
    }

    /// Round 9 Architecture (§7): validation of the bank-statement
    /// assignments a commit APPENDS — the statement must exist in
    /// the candidate and still be unattributed (an assignment never
    /// re-attributes a stamped statement), the bank must be a
    /// configured bank of this company whose GL code matches the
    /// statement's account, and the assignment must carry a named
    /// reviewer, a real review date and a non-blank rationale.
    private static func validateAppendedBankStatementAssignments(from previous: LedgerState, to candidate: LedgerState) throws {
        guard candidate.bankStatementAssignments.count > previous.bankStatementAssignments.count else { return }
        let previousIDs = Set(previous.bankStatementAssignments.map(\.id))
        var assignedStatements = Set(previous.bankStatementAssignments.map(\.statementID))
        for assignment in candidate.bankStatementAssignments.dropFirst(previous.bankStatementAssignments.count) {
            guard !previousIDs.contains(assignment.id) else {
                throw LedgerError("Kontoutskriftstildelinger: en ny tildeling gjenbruker identiteten til en eksisterende tildeling.")
            }
            guard assignment.companyOrganizationNumber == candidate.company.organizationNumber else {
                throw LedgerError("Kontoutskriftstildelinger: en ny tildeling er bundet til et annet foretak enn regnskapets eget.")
            }
            guard let statement = candidate.bankStatements.first(where: { $0.id == assignment.statementID }),
                  statement.bankAccountID == nil else {
                throw LedgerError("Kontoutskriftstildelinger: kontoutskriften finnes ikke, eller har allerede en bankidentitet fra importen.")
            }
            guard let bank = candidate.company.effectiveBankAccounts.first(where: { $0.id == assignment.bankAccountID }),
                  bank.accountCode == statement.account else {
                throw LedgerError("Kontoutskriftstildelinger: banken finnes ikke i foretakets konfigurasjon, eller føringskontoen samsvarer ikke med kontoutskriftens konto.")
            }
            guard !assignedStatements.contains(assignment.statementID) else {
                throw LedgerError("Kontoutskriftstildelinger: kontoutskriften er allerede tildelt en bank.")
            }
            assignedStatements.insert(assignment.statementID)
            guard DateOnly.isValid(assignment.reviewedOn),
                  !assignment.reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !assignment.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LedgerError("Kontoutskriftstildelinger: en ny tildeling mangler gyldig dato, navngitt kontrollør eller begrunnelse.")
            }
        }
    }

    private static func validateAppendedSecurityEvents(from previous: LedgerState, to candidate: LedgerState) throws {
        guard candidate.securityEvents.count > previous.securityEvents.count else { return }
        let previousIDs = Set(previous.securityEvents.map(\.id))
        var runningEvents = previous.securityEvents
        for event in candidate.securityEvents.dropFirst(previous.securityEvents.count) {
            guard !previousIDs.contains(event.id) else {
                throw LedgerError("Sikkerhetshistorikk: en ny hendelse gjenbruker identiteten til en eksisterende hendelse.")
            }
            guard event.companyOrganizationNumber == candidate.company.organizationNumber else {
                throw LedgerError("Sikkerhetshistorikk: en ny hendelse er bundet til et annet foretak enn regnskapets eget.")
            }
            guard candidate.documents.contains(where: { $0.id == event.invoiceID && $0.kind == .invoice }) else {
                throw LedgerError("Sikkerhetshistorikk: en ny hendelse er bundet til en faktura som ikke finnes i regnskapet.")
            }
            guard DateOnly.isValid(event.recordedOn), DateOnly.isValid(event.effectiveOn),
                  event.recoverableAmountOre >= 0,
                  BadDebtEngine.hasReviewableEvidence(event.evidence) else {
                throw LedgerError("Sikkerhetshistorikk: en ny hendelse har ugyldig dato, negativt beløp eller mangler dokumentert bevismateriale.")
            }
            // Round 9 Architecture (W9A-08 / directive §8.1): lineage check
            if event.kind == .released || event.kind == .revalued || event.kind == .realised {
                let existing = runningEvents.filter { $0.invoiceID == event.invoiceID }
                if !existing.isEmpty {
                    guard let pid = event.priorEventID, let prior = existing.first(where: { $0.id == pid }) else {
                        throw LedgerError("Sikkerhetshistorikk: en frigivelse krever gyldig referanse til tidligere sikkerhetshendelse (priorEventID).")
                    }
                    guard prior.recordedOn <= event.recordedOn, existing.last?.id == pid else {
                        throw LedgerError("Sikkerhetshistorikk: en frigivelse må referere til den nyeste registrerte posisjonen.")
                    }
                }
            }
            runningEvents.append(event)
        }
    }

    /// Round 9 Architecture (OD-1 / directive §4): derives bank configuration events
    /// by comparing the effective bank accounts between states.
    internal static func deriveBankConfigurationEvents(from previous: LedgerState, to candidate: LedgerState, timestamp: String) -> [BankConfigurationEvent] {
        var events: [BankConfigurationEvent] = []
        let prevBanks = previous.company.effectiveBankAccounts
        let candBanks = candidate.company.effectiveBankAccounts
        let prevMap = Dictionary(uniqueKeysWithValues: prevBanks.map { ($0.id, $0) })
        let candMap = Dictionary(uniqueKeysWithValues: candBanks.map { ($0.id, $0) })

        for bank in candBanks where prevMap[bank.id] == nil {
            events.append(BankConfigurationEvent(recordedOn: timestamp, effectiveDate: timestamp, kind: .bankAdded, bankAccountID: bank.id, accountCode: bank.accountCode))
        }
        for bank in prevBanks where candMap[bank.id] == nil {
            events.append(BankConfigurationEvent(recordedOn: timestamp, effectiveDate: timestamp, kind: .bankRemoved, bankAccountID: bank.id, accountCode: bank.accountCode))
        }
        for bank in candBanks {
            if let old = prevMap[bank.id], old.accountCode != bank.accountCode {
                events.append(BankConfigurationEvent(recordedOn: timestamp, effectiveDate: timestamp, kind: .bankGLChanged, bankAccountID: bank.id, accountCode: bank.accountCode, previousAccountCode: old.accountCode))
            }
        }
        return events
    }

    private static func requireDirectory(_ url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            throw LedgerError("Mappen mangler eller er en symbolsk lenke: \(url.lastPathComponent).")
        }
    }

    private static func requireRegularFile(_ url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), info.st_nlink == 1 else {
            throw LedgerError("Filen mangler eller er en usikker filkobling: \(url.lastPathComponent). Ingen data er nullstilt.")
        }
    }

    private static func readRegularFile(_ url: URL, maximum: Int) throws -> Data {
        guard url.isFileURL else { throw LedgerError("Kun lokale filer støttes.") }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw LedgerError("Filen kunne ikke åpnes: \(url.lastPathComponent). Ingen data er nullstilt.") }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_nlink == 1, info.st_size >= 0, info.st_size <= maximum else {
            throw LedgerError("Filen er ikke en vanlig fil, eller er større enn \(maximum / 1_048_576) MB: \(url.lastPathComponent).")
        }
        var result = Data()
        while let chunk = try handle.read(upToCount: 65_536), !chunk.isEmpty {
            guard result.count <= maximum - chunk.count else { throw LedgerError("Filen er for stor.") }
            result.append(chunk)
        }
        return result
    }

    private func atomicWrite(_ bytes: Data, to destination: URL, mustBeNew: Bool = false) throws {
        if manager.fileExists(atPath: destination.path) {
            guard !mustBeNew else { throw LedgerError("Filen finnes allerede og blir ikke overskrevet.") }
            try Self.requireRegularFile(destination)
        }
        let parent = destination.deletingLastPathComponent()
        try Self.requireDirectory(parent)
        let temporary = parent.appendingPathComponent(".save-\(UUID().uuidString).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw LedgerError("Kan ikke opprette midlertidig datafil: \(Self.systemError()).") }
        var closed = false
        defer { if !closed { _ = close(descriptor) }; _ = unlink(temporary.path) }
        try bytes.withUnsafeBytes { buffer in
            guard let start = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let count = write(descriptor, start.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw LedgerError("Lagring mislyktes: \(Self.systemError()). Den forrige filen beholdes.") }
                offset += count
            }
        }
        guard fsync(descriptor) == 0 else { throw LedgerError("Lagring kunne ikke bekreftes på disken: \(Self.systemError()).") }
        guard close(descriptor) == 0 else { closed = true; throw LedgerError("Kunne ikke lukke datafilen etter lagring.") }
        closed = true
        if mustBeNew {
            // link is exclusive: even an unexpected competing file cannot be replaced.
            guard link(temporary.path, destination.path) == 0 else { throw LedgerError("Filen kunne ikke opprettes uten overskriving: \(Self.systemError()).") }
            guard unlink(temporary.path) == 0 else { throw LedgerError("Kunne ikke fullføre den nye filen.") }
        } else {
            guard rename(temporary.path, destination.path) == 0 else { throw LedgerError("Kunne ikke fullføre lagringen: \(Self.systemError()).") }
        }
        do { try Self.syncDirectory(parent) }
        catch { throw WriteUncertainty() }
    }

    private static func syncDirectory(_ directory: URL) throws {
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw LedgerError("Kan ikke kontrollere lagringsmappen.") }
        defer { _ = close(descriptor) }
        guard fsync(descriptor) == 0 else { throw LedgerError("Mappen kunne ikke synkroniseres til disken.") }
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    private static func hash(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    private static func timestamp() -> String { ISO8601DateFormatter().string(from: Date()) }
    private static func systemError() -> String { String(cString: strerror(errno)) }

    private static func matchesFileType(_ data: Data, extension ext: String) -> Bool {
        let bytes = [UInt8](data.prefix(32))
        switch ext {
        case "pdf": return data.starts(with: Data("%PDF-".utf8))
        case "png": return bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case "jpg", "jpeg": return bytes.starts(with: [0xFF, 0xD8, 0xFF])
        case "gif": return data.starts(with: Data("GIF87a".utf8)) || data.starts(with: Data("GIF89a".utf8))
        case "bmp": return bytes.starts(with: [0x42, 0x4D])
        case "tif", "tiff": return bytes.starts(with: [0x49, 0x49, 0x2A, 0]) || bytes.starts(with: [0x4D, 0x4D, 0, 0x2A])
        case "webp": return bytes.count >= 12 && String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF" && String(bytes: bytes[8..<12], encoding: .ascii) == "WEBP"
        case "heic", "heif":
            guard bytes.count >= 12, String(bytes: bytes[4..<8], encoding: .ascii) == "ftyp" else { return false }
            return ["heic", "heix", "hevc", "hevx", "mif1", "msf1"].contains(String(bytes: bytes[8..<12], encoding: .ascii) ?? "")
        default: return false
        }
    }
}

private struct RepositoryMarker: Codable {
    let format: Int
    let id: UUID
    let createdAt: String
}
private struct BackupFile: Codable { let path: String; let bytes: Int; let sha256: String }
private struct BackupManifest: Codable {
    let format: Int
    let createdAt: String
    let revision: Int
    let repositoryID: UUID?
    let companyName: String?
    let organizationNumber: String?
    let files: [BackupFile]
}

public struct RepositoryBackupMetadata: Equatable, Sendable {
    public let repositoryID: UUID?
    public let revision: Int
    public let createdAt: String
    public let ledgerSHA256: String
    public let companyName: String
    public let organizationNumber: String
    public init(repositoryID: UUID?, revision: Int, createdAt: String, ledgerSHA256: String,
                companyName: String = "", organizationNumber: String = "") {
        self.repositoryID = repositoryID
        self.revision = revision
        self.createdAt = createdAt
        self.ledgerSHA256 = ledgerSHA256
        self.companyName = companyName
        self.organizationNumber = organizationNumber
    }
}

public struct RepositoryFolderSnapshot: Equatable, Sendable {
    public let url: URL
    public let metadata: RepositoryBackupMetadata
}

/// Shares complete, integrity-checked repository revisions through any local folder provider
/// such as iCloud Drive or Google Drive. The provider moves files between Macs; this class
/// refuses stale or divergent revisions instead of merging or overwriting them.
public enum RepositoryFolderSync {
    private static let folderName = "Mini Regnskap Sync"
    private static let retainedRevisionCount = 8

    public static func snapshots(in folder: URL) throws -> [RepositoryFolderSnapshot] {
        try snapshots(in: folder, coordinated: true)
    }

    static func snapshotsForTesting(in folder: URL) throws -> [RepositoryFolderSnapshot] { try snapshots(in: folder, coordinated: false) }

    private static func snapshots(in folder: URL, coordinated: Bool) throws -> [RepositoryFolderSnapshot] {
        try coordinateIfNeeded(folder, writing: false, enabled: coordinated) { try scan($0) }
    }

    /// Returns the newest verified snapshot for each company in a shared folder.
    public static func latestSnapshots(in folder: URL) throws -> [RepositoryFolderSnapshot] {
        try latestSnapshots(in: folder, coordinated: true)
    }

    static func latestSnapshotsForTesting(in folder: URL) throws -> [RepositoryFolderSnapshot] {
        try latestSnapshots(in: folder, coordinated: false)
    }

    private static func latestSnapshots(in folder: URL, coordinated: Bool) throws -> [RepositoryFolderSnapshot] {
        let all = try snapshots(in: folder, coordinated: coordinated)
        let groups = Dictionary(grouping: all, by: { $0.metadata.repositoryID })
        return try groups.values.compactMap { try latestSnapshot($0) }
            .sorted { $0.metadata.companyName.localizedCaseInsensitiveCompare($1.metadata.companyName) == .orderedAscending }
    }

    public static func synchronize(repository: LocalRepository, in folder: URL) throws -> RepositoryFolderSnapshot {
        try synchronize(repository: repository, in: folder, coordinated: true)
    }

    static func synchronizeForTesting(repository: LocalRepository, in folder: URL) throws -> RepositoryFolderSnapshot {
        try synchronize(repository: repository, in: folder, coordinated: false)
    }

    private static func synchronize(repository: LocalRepository, in folder: URL, coordinated: Bool) throws -> RepositoryFolderSnapshot {
        try coordinateIfNeeded(folder, writing: true, enabled: coordinated) { coordinatedURL in
            let local = try repository.currentBackupMetadata()
            guard let repositoryID = local.repositoryID else { throw LedgerError("Regnskapets synkroniserings-ID mangler.") }
            let existing = try scan(coordinatedURL).filter { $0.metadata.repositoryID == repositoryID }
            if let latest = try latestSnapshot(existing) {
                if latest.metadata.revision > local.revision {
                    throw LedgerError("En nyere regnskapsversjon finnes i den valgte mappen. Lukk appen og åpne den igjen for å hente den inn før videre arbeid.")
                }
                if latest.metadata.revision == local.revision {
                    guard latest.metadata.ledgerSHA256 == local.ledgerSHA256 else {
                        throw LedgerError("To Macer har lagret ulike regnskap med samme versjonsnummer. Dataene er beholdt; ikke fortsett før konflikten er løst.")
                    }
                    return latest
                }
            }

            let companyFolder = coordinatedURL.appendingPathComponent(folderName, isDirectory: true)
                .appendingPathComponent(repositoryID.uuidString.lowercased(), isDirectory: true)
            let revisionsFolder = companyFolder.appendingPathComponent("Versjoner", isDirectory: true)
            try FileManager.default.createDirectory(at: revisionsFolder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let destination = revisionsFolder.appendingPathComponent(
                String(format: "rev-%020d-%@", local.revision, UUID().uuidString.lowercased()), isDirectory: true)
            try repository.backup(to: destination)
            let published = RepositoryFolderSnapshot(url: destination, metadata: try LocalRepository.backupMetadata(at: destination))
            guard published.metadata.repositoryID == repositoryID, published.metadata.revision == local.revision,
                  published.metadata.ledgerSHA256 == local.ledgerSHA256 else {
                throw LedgerError("Sikkerhetskopien ble endret før den kunne kontrolleres. Den lokale originalen beholdes.")
            }
            let all = try scan(coordinatedURL).filter { $0.metadata.repositoryID == repositoryID }
                .sorted { $0.metadata.revision > $1.metadata.revision }
            for old in all.dropFirst(retainedRevisionCount) { try? FileManager.default.removeItem(at: old.url) }
            return published
        }
    }

    /// A newer or divergent cloud copy must be handled before the local ledger is changed.
    public static func ensureCurrentBeforeCommit(repository: LocalRepository, in folder: URL) throws {
        try ensureCurrentBeforeCommit(repository: repository, in: folder, coordinated: true)
    }

    static func ensureCurrentBeforeCommitForTesting(repository: LocalRepository, in folder: URL) throws {
        try ensureCurrentBeforeCommit(repository: repository, in: folder, coordinated: false)
    }

    private static func ensureCurrentBeforeCommit(repository: LocalRepository, in folder: URL, coordinated: Bool) throws {
        let local = try repository.currentBackupMetadata()
        guard let id = local.repositoryID else { throw LedgerError("Regnskapets synkroniserings-ID mangler.") }
        let versions = try snapshots(in: folder, coordinated: coordinated).filter { $0.metadata.repositoryID == id }
        guard let newest = try latestSnapshot(versions) else { return }
        if newest.metadata.revision > local.revision {
            throw LedgerError("En nyere regnskapsversjon finnes i den valgte mappen. Vent på synkronisering, lukk appen og åpne den igjen før du fortsetter.")
        }
        if newest.metadata.revision == local.revision, newest.metadata.ledgerSHA256 != local.ledgerSHA256 {
            throw LedgerError("To Macer har lagret ulike regnskap med samme versjonsnummer. Dataene er beholdt; koble til den nyeste versjonen før du fortsetter.")
        }
    }

    /// On launch or when connecting a new Mac, restores the newest complete version when the local book is blank or stale.
    /// Any old local folder is moved beside it as a recovery copy before a restore is attempted.
    @discardableResult
    public static func restoreNewestIfNeeded(in folder: URL, localDirectory: URL,
                                             repositoryID requestedRepositoryID: UUID? = nil) throws -> RepositoryFolderSnapshot? {
        try restoreNewestIfNeeded(in: folder, localDirectory: localDirectory, repositoryID: requestedRepositoryID, coordinated: true)
    }

    static func restoreNewestIfNeededForTesting(in folder: URL, localDirectory: URL,
                                                repositoryID: UUID? = nil) throws -> RepositoryFolderSnapshot? {
        try restoreNewestIfNeeded(in: folder, localDirectory: localDirectory, repositoryID: repositoryID, coordinated: false)
    }

    private static func restoreNewestIfNeeded(in folder: URL, localDirectory: URL,
                                              repositoryID requestedRepositoryID: UUID?, coordinated: Bool) throws -> RepositoryFolderSnapshot? {
        let snapshots = try snapshots(in: folder, coordinated: coordinated)
        guard !snapshots.isEmpty else { return nil }
        let local = try LocalRepository.localMetadata(at: localDirectory)
        let pristine = LocalRepository.localDataIsPristine(at: localDirectory)
        let ids = Set(snapshots.compactMap { $0.metadata.repositoryID })
        var candidates: [RepositoryFolderSnapshot]
        if let requestedRepositoryID {
            candidates = snapshots.filter { $0.metadata.repositoryID == requestedRepositoryID }
            guard !candidates.isEmpty else { throw LedgerError("Den valgte virksomheten finnes ikke i den delte mappen.") }
        } else if let local, let id = local.repositoryID {
            candidates = snapshots.filter { $0.metadata.repositoryID == id }
            if candidates.isEmpty {
                guard pristine, ids.count == 1 else {
                    throw LedgerError("Den valgte synkroniseringsmappen inneholder et annet regnskap. Lokale data er beholdt.")
                }
                candidates = snapshots
            }
        } else {
            guard ids.count == 1 else { throw LedgerError("Mappen inneholder flere regnskap. Velg en egen synkroniseringsmappe for dette firmaet.") }
            candidates = snapshots
        }
        guard let newest = try latestSnapshot(candidates) else { return nil }
        if let local, local.repositoryID == newest.metadata.repositoryID {
            if newest.metadata.revision < local.revision { return nil }
            if newest.metadata.revision == local.revision {
                guard newest.metadata.ledgerSHA256 == local.ledgerSHA256 else {
                    throw LedgerError("Den lokale og synkroniserte versjonen har samme nummer, men ulike data. Begge kopier er beholdt.")
                }
                return nil
            }
        } else if !pristine {
            throw LedgerError("En annen virksomhet har allerede lokale data her. Ingenting er overskrevet.")
        }

        var recoveryURL: URL?
        if FileManager.default.fileExists(atPath: localDirectory.path) {
            let parent = localDirectory.deletingLastPathComponent()
            let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short)
                .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            let recovery = parent.appendingPathComponent("Mini Regnskap - lokal gjenopprettingskopi \(stamp) \(UUID().uuidString.prefix(6))", isDirectory: true)
            try FileManager.default.moveItem(at: localDirectory, to: recovery)
            recoveryURL = recovery
        }
        do {
            try coordinateIfNeeded(newest.url, writing: false, enabled: coordinated) { coordinatedURL in
                try LocalRepository.restoreBackup(at: coordinatedURL, to: localDirectory)
            }
        } catch {
            if let recoveryURL, !FileManager.default.fileExists(atPath: localDirectory.path) {
                try? FileManager.default.moveItem(at: recoveryURL, to: localDirectory)
            }
            throw error
        }
        return newest
    }

    private static func latestSnapshot(_ snapshots: [RepositoryFolderSnapshot]) throws -> RepositoryFolderSnapshot? {
        guard let maxRevision = snapshots.map(\.metadata.revision).max() else { return nil }
        let latest = snapshots.filter { $0.metadata.revision == maxRevision }
        guard let first = latest.first,
              latest.allSatisfy({ $0.metadata.ledgerSHA256 == first.metadata.ledgerSHA256 }) else {
            throw LedgerError("Mappen har ulike regnskapsdata for samme versjon. Ingen versjon er overskrevet.")
        }
        return latest.sorted { $0.metadata.createdAt > $1.metadata.createdAt }.first
    }

    private static func scan(_ folder: URL) throws -> [RepositoryFolderSnapshot] {
        let root = folder.appendingPathComponent(folderName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        var result: [RepositoryFolderSnapshot] = []
        for companyName in try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() {
            guard let expectedID = UUID(uuidString: companyName) else { continue }
            let companyFolder = root.appendingPathComponent(companyName, isDirectory: true)
            let revisions = companyFolder.appendingPathComponent("Versjoner", isDirectory: true)
            guard FileManager.default.fileExists(atPath: revisions.path) else { continue }
            for name in try FileManager.default.contentsOfDirectory(atPath: revisions.path).sorted() where name.hasPrefix("rev-") {
                let url = revisions.appendingPathComponent(name, isDirectory: true)
                let metadata = try LocalRepository.backupMetadata(at: url)
                guard metadata.repositoryID == expectedID else { throw LedgerError("En versjon ligger under feil regnskaps-ID. Ingen data ble brukt.") }
                result.append(RepositoryFolderSnapshot(url: url, metadata: metadata))
            }
        }
        return result
    }

    private static func coordinate<T>(_ url: URL, writing: Bool, _ action: (URL) throws -> T) throws -> T {
        var result: Result<T, Error>?
        var coordinationError: NSError?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        let coordinatedAction: (URL) -> Void = { item in result = Result { try action(item) } }
        if writing {
            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError, byAccessor: coordinatedAction)
        } else {
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError, byAccessor: coordinatedAction)
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw LedgerError("Den valgte mappen kunne ikke låses for sikker synkronisering.") }
        return try result.get()
    }

    private static func coordinateIfNeeded<T>(_ url: URL, writing: Bool, enabled: Bool, _ action: (URL) throws -> T) throws -> T {
        enabled ? try coordinate(url, writing: writing, action) : try action(url)
    }
}
private struct WriteUncertainty: LocalizedError {
    var errorDescription: String? { "Filen kan være lagret, men disken bekreftet ikke hele lagringen. Kontroller filene og åpne appen på nytt før du fortsetter." }
}
