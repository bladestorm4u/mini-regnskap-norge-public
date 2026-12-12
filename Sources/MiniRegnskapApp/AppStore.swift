import AppKit
import Foundation
import MiniRegnskapCore
import SwiftUI
import UniformTypeIdentifiers

struct CompanyProfile: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var organizationNumber: String
    var dataDirectoryPath: String

    var displayName: String { name.isEmpty ? "Nytt firma" : name }
}

@MainActor
final class AppStore: ObservableObject {
    private static let legacyDataDirectoryName = "MiniRegnskap Open Source" // Separate storage for this distribution.
    @Published private(set) var state = LedgerState()
    @Published var errorMessage: String?
    @Published private(set) var recoveryError: String?
    @Published private(set) var saftPreview: SAFTImportPreview?
    @Published private(set) var saftPreviewFileName: String?
    @Published private(set) var saftPreviewSource: String?
    @Published private(set) var syncFolderName: String?
    @Published private(set) var syncStatus = "Ikke tilkoblet"
    @Published private(set) var companyProfiles: [CompanyProfile] = []
    @Published private(set) var archivedCompanyProfiles: [CompanyProfile] = []
    @Published private(set) var activeCompanyProfileID: UUID?
    @Published var selectedYear = Calendar.current.component(.year, from: Date())
    @Published private var invoiceDraftWindowSeeds: [UUID: InvoiceDraft] = [:]
    @Published private var purchaseDraftWindowSeeds: [UUID: PurchaseDraft] = [:]
    private var repository: LocalRepository?
    private var activeDataDirectory: URL?
    private var profileRootOverride: URL?
    private static let legacySyncBookmarkKey = "miniRegnskapOSSSharedFolderBookmark"
    private static let profilesKey = "miniRegnskapOSSCompanyProfiles"
    private static let archivedProfilesKey = "miniRegnskapOSSArchivedCompanyProfiles"
    private static let activeProfileKey = "miniRegnskapOSSActiveCompanyProfile"

    private var selectedLanguage: String { UserDefaults.standard.string(forKey: "miniRegnskapLanguage") ?? "nb" }

    private func appString(_ key: String) -> String {
        guard let path = Bundle.main.path(forResource: selectedLanguage, ofType: "lproj"),
              let languageBundle = Bundle(path: path) else { return key }
        return languageBundle.localizedString(forKey: key, value: key, table: "Localizable")
    }

    func localizedUIString(_ key: String) -> String { appString(key) }

    var dataDirectory: URL? { repository?.directory }
    var isAvailable: Bool { repository != nil && recoveryError == nil }

    init(dataDirectoryOverride: URL? = nil) {
        syncStatus = appString("Ikke tilkoblet")
        do {
            let configuredDirectory = dataDirectoryOverride?.path ?? ProcessInfo.processInfo.environment["MINIREGNSKAP_DATA_DIR"]
                ?? (Bundle.main.object(forInfoDictionaryKey: "MINIREGNSKAP_DATA_DIR") as? String)
            let usesOverride = configuredDirectory.map { !$0.isEmpty } ?? false
            if let configuredDirectory, usesOverride {
                profileRootOverride = URL(fileURLWithPath: configuredDirectory, isDirectory: true)
                    .deletingLastPathComponent().appendingPathComponent("MiniRegnskap Open Source Profiles QA", isDirectory: true)
            }
            var directory: URL
            if let override = configuredDirectory, !override.isEmpty { directory = URL(fileURLWithPath: override, isDirectory: true) }
            else { directory = try Self.applicationSupportDirectory().appendingPathComponent(Self.legacyDataDirectoryName, isDirectory: true) }
            activeDataDirectory = directory.standardizedFileURL
            var startupSyncError: Error?
            if !usesOverride {
                companyProfiles = Self.loadProfiles()
                if let data=UserDefaults.standard.data(forKey:Self.archivedProfilesKey),let archived=try? JSONDecoder().decode([CompanyProfile].self,from:data){archivedCompanyProfiles=archived.filter{item in !companyProfiles.contains{$0.id==item.id}}}
                if !companyProfiles.isEmpty {
                    if let legacyBookmark = UserDefaults.standard.data(forKey: Self.legacySyncBookmarkKey),
                       let legacyProfile = companyProfiles.first(where: { URL(fileURLWithPath: $0.dataDirectoryPath).lastPathComponent == Self.legacyDataDirectoryName }),
                       Self.bookmark(for: legacyProfile.id) == nil {
                        UserDefaults.standard.set(legacyBookmark, forKey: Self.syncBookmarkKey(for: legacyProfile.id))
                    }
                    UserDefaults.standard.removeObject(forKey: Self.legacySyncBookmarkKey)
                    let storedID = UserDefaults.standard.string(forKey: Self.activeProfileKey).flatMap(UUID.init(uuidString:))
                    let selected = companyProfiles.first(where: { $0.id == storedID }) ?? companyProfiles[0]
                    activeCompanyProfileID = selected.id
                    directory = URL(fileURLWithPath: selected.dataDirectoryPath, isDirectory: true)
                    activeDataDirectory = directory.standardizedFileURL
                }
            }
            if !usesOverride, let id = activeCompanyProfileID, Self.bookmark(for: id) != nil {
                do {
                    try withConfiguredSyncFolder { folder in
                        syncFolderName = folder.lastPathComponent
                        _ = try RepositoryFolderSync.restoreNewestIfNeeded(in: folder, localDirectory: directory, repositoryID: id)
                    }
                } catch { startupSyncError = error }
            } else if !usesOverride, companyProfiles.isEmpty,
                      UserDefaults.standard.data(forKey: Self.legacySyncBookmarkKey) != nil {
                do {
                    try Self.withLegacySyncFolder { folder in
                        syncFolderName = folder.lastPathComponent
                        _ = try RepositoryFolderSync.restoreNewestIfNeeded(in: folder, localDirectory: directory)
                    }
                } catch { startupSyncError = error }
            }
            if !usesOverride, let profileID = activeCompanyProfileID {
                guard let local = try LocalRepository.localMetadata(at: directory), local.repositoryID == profileID else {
                    throw LedgerError(appString("Den valgte firmaprofilens lokale data mangler eller har en annen ID. Appen har ikke opprettet et tomt regnskap."))
                }
            }
            try openRepository(at: directory)
            if usesOverride {
                // A self-contained QA build may point directly at an existing
                // imported company. Show that company in the switcher on every
                // launch without touching the user's normal app profiles.
                let repositoryID = try repository?.repositoryIdentifier() ?? UUID()
                activeCompanyProfileID = repositoryID
                companyProfiles = [CompanyProfile(id: repositoryID, name: state.company.name,
                                                   organizationNumber: state.company.organizationNumber,
                                                   dataDirectoryPath: directory.path)]
            } else {
                let repositoryID = try repository?.repositoryIdentifier() ?? UUID()
                if companyProfiles.isEmpty {
                    companyProfiles = [CompanyProfile(id: repositoryID, name: state.company.name,
                                                       organizationNumber: state.company.organizationNumber,
                                                       dataDirectoryPath: directory.path)]
                    if let legacyBookmark = UserDefaults.standard.data(forKey: Self.legacySyncBookmarkKey) {
                        UserDefaults.standard.set(legacyBookmark, forKey: Self.syncBookmarkKey(for: repositoryID))
                    }
                }
                if activeCompanyProfileID == nil { activeCompanyProfileID = repositoryID }
                updateActiveProfileFromLedger()
            }
            if let startupSyncError {
                syncStatus = String(format: appString("Synkronisering trenger kontroll: %@"), startupSyncError.localizedDescription)
            } else if !usesOverride, activeCompanyProfileID.flatMap(Self.bookmark(for:)) != nil {
                try syncCurrentRepository()
            }
        } catch {
            recoveryError = error.localizedDescription
        }
    }

    private static func applicationSupportDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    private static func loadProfiles() -> [CompanyProfile] {
        guard let data = UserDefaults.standard.data(forKey: profilesKey),
              let profiles = try? JSONDecoder().decode([CompanyProfile].self, from: data) else { return [] }
        return profiles
    }

    private static func syncBookmarkKey(for id: UUID) -> String { "\(legacySyncBookmarkKey).\(id.uuidString.lowercased())" }
    private static func bookmark(for id: UUID) -> Data? {
        UserDefaults.standard.data(forKey: syncBookmarkKey(for: id))
    }

    private static func withLegacySyncFolder<T>(_ action: (URL) throws -> T) throws -> T {
        guard let data = UserDefaults.standard.data(forKey: legacySyncBookmarkKey) else { throw LedgerError("Ingen delt mappe er valgt.") }
        var stale = false
        let folder = try URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
        let accessed = folder.startAccessingSecurityScopedResource()
        defer { if accessed { folder.stopAccessingSecurityScopedResource() } }
        return try action(folder)
    }

    private func persistProfiles() {
        if profileRootOverride != nil { return }
        guard let data = try? JSONEncoder().encode(companyProfiles) else { return }
        UserDefaults.standard.set(data, forKey: Self.profilesKey)
        if let activeCompanyProfileID { UserDefaults.standard.set(activeCompanyProfileID.uuidString, forKey: Self.activeProfileKey) }
    }

    private func updateActiveProfileFromLedger() {
        guard let activeCompanyProfileID,
              let index = companyProfiles.firstIndex(where: { $0.id == activeCompanyProfileID }) else { return }
        companyProfiles[index].name = state.company.name
        companyProfiles[index].organizationNumber = state.company.organizationNumber
        persistProfiles()
    }

    func switchCompanyProfile(_ id: UUID) {
        guard id != activeCompanyProfileID,
              let target = companyProfiles.first(where: { $0.id == id }) else { return }
        guard invoiceDraftWindowSeeds.isEmpty, purchaseDraftWindowSeeds.isEmpty else {
            showError(appString("Lukk åpne faktura- og kjøpsvinduer før du bytter firma."))
            return
        }
        let previousID = activeCompanyProfileID
        let previousDirectory = activeDataDirectory
        repository?.releaseLock()
        repository = nil
        activeCompanyProfileID = id
        do {
            let directory = URL(fileURLWithPath: target.dataDirectoryPath, isDirectory: true)
            var restoreError: Error?
            if Self.bookmark(for: id) != nil {
                do {
                    try withConfiguredSyncFolder { folder in
                        _ = try RepositoryFolderSync.restoreNewestIfNeeded(in: folder, localDirectory: directory, repositoryID: id)
                    }
                } catch { restoreError = error }
            }
            try openRepository(at: directory)
            updateActiveProfileFromLedger()
            syncFolderName = try withConfiguredSyncFolder { $0.lastPathComponent }
            if let restoreError { syncStatus = String(format: appString("Synkronisering trenger kontroll: %@"), restoreError.localizedDescription) }
            else if syncFolderName != nil { _ = syncNow() }
            else { syncStatus = appString("Velg en delt mappe for automatisk synkronisering.") }
            selectedYear = Calendar.current.component(.year, from: Date())
            persistProfiles()
        } catch {
            activeCompanyProfileID = previousID
            if let previousDirectory { try? openRepository(at: previousDirectory) }
            showError(error)
        }
    }

    func archiveCompanyProfile(_ id:UUID) {
        do {
            let result=try CompanyProfileArchive.removing(id,from:companyProfiles)
            if activeCompanyProfileID==id {
                guard let next=result.remaining.first else{return}
                switchCompanyProfile(next.id)
                guard activeCompanyProfileID==next.id else{return}
            }
            // Store recovery information before removing the visible entry.
            var archived=archivedCompanyProfiles.filter{$0.id != id};archived.append(result.removed)
            UserDefaults.standard.set(try JSONEncoder().encode(archived),forKey:Self.archivedProfilesKey)
            archivedCompanyProfiles=archived;companyProfiles=result.remaining;persistProfiles()
        }catch{showError(error)}
    }
    func restoreCompanyProfile(_ id:UUID) {
        do {
            guard let profile=archivedCompanyProfiles.first(where:{$0.id==id}),
                  let metadata=try LocalRepository.localMetadata(at:URL(fileURLWithPath:profile.dataDirectoryPath,isDirectory:true)),metadata.repositoryID==id else{throw LedgerError("Firmadataene finnes ikke på den opprinnelige plasseringen.")}
            companyProfiles=try CompanyProfileArchive.restoring(profile,to:companyProfiles);persistProfiles()
            archivedCompanyProfiles.removeAll{$0.id==id}
            UserDefaults.standard.set(try JSONEncoder().encode(archivedCompanyProfiles),forKey:Self.archivedProfilesKey)
        }catch{showError(error)}
    }

    func addCompanyProfile() {
        guard invoiceDraftWindowSeeds.isEmpty, purchaseDraftWindowSeeds.isEmpty else {
            showError(appString("Lukk åpne faktura- og kjøpsvinduer før du bytter firma."))
            return
        }
        let previousID = activeCompanyProfileID
        let previousDirectory = activeDataDirectory
        do {
            let root = try profileRootOverride ?? Self.applicationSupportDirectory()
                .appendingPathComponent("MiniRegnskap Open Source Profiles", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let directory = root.appendingPathComponent(UUID().uuidString.lowercased(), isDirectory: true)
            repository?.releaseLock()
            repository = nil
            try openRepository(at: directory)
            let repositoryID = try repository?.repositoryIdentifier() ?? UUID()
            activeCompanyProfileID = repositoryID
            companyProfiles.append(CompanyProfile(id: repositoryID, name: "", organizationNumber: "", dataDirectoryPath: directory.path))
            syncFolderName = nil
            syncStatus = appString("Velg en delt mappe for automatisk synkronisering.")
            selectedYear = Calendar.current.component(.year, from: Date())
            persistProfiles()
        } catch {
            activeCompanyProfileID = previousID
            showError(error)
            if let previousDirectory { try? openRepository(at: previousDirectory) }
        }
    }

    func createCompanyProfileFromSAFT(businessForm: BusinessForm, migrationDate: String,
                                      vatRegistered: Bool, vatRegistrationDate: String,
                                      paymentAccountCodes: Set<String>) -> Bool {
        guard invoiceDraftWindowSeeds.isEmpty, purchaseDraftWindowSeeds.isEmpty else {
            showError(LedgerError("Lukk åpne faktura- og kjøpsvinduer før du bytter firma."))
            return false
        }
        guard let preview = saftPreview, let source = saftPreviewSource else {
            showError(LedgerError("Velg regnskapssystem og kontroller SAF-T-filen først."))
            return false
        }
        guard source == "fiken", preview.softwareID.lowercased().contains("fiken") else {
            showError(LedgerError("Overføring til nytt firma er foreløpig kontrollert med Fiken-eksport. Tripletex og andre systemer kan forhåndsvises, men trenger en verifisert kildefil før import."))
            return false
        }
        do {
            let root = try profileRootOverride ?? Self.applicationSupportDirectory()
                .appendingPathComponent("MiniRegnskap Open Source Profiles", isDirectory: true)
            let profile = try CompanyMigrationCreator.create(
                preview: preview, businessForm: businessForm, migrationDate: migrationDate,
                vatRegistered: vatRegistered, vatRegistrationDate: vatRegistrationDate,
                paymentAccountCodes: paymentAccountCodes, profilesRoot: root)
            companyProfiles.append(profile)
            persistProfiles()
            switchCompanyProfile(profile.id)
            guard activeCompanyProfileID == profile.id else { return false }
            clearSAFTPreview()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    func connectCompanyProfileFromSyncFolder() {
        let panel = NSOpenPanel()
        panel.title = appString("Åpne firmaprofil fra synk-mappe")
        panel.message = appString("Velg iCloud Drive- eller Google Drive-mappen som inneholder regnskapet. Kontroller at opplastingen er ferdig.")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let accessed = folder.startAccessingSecurityScopedResource()
        defer { if accessed { folder.stopAccessingSecurityScopedResource() } }
        let previousID = activeCompanyProfileID
        let previousDirectory = activeDataDirectory
        do {
            let available = try RepositoryFolderSync.latestSnapshots(in: folder)
            guard !available.isEmpty else { throw LedgerError(appString("Den valgte mappen inneholder ingen Mini Regnskap-profiler.")) }
            let selected = try Self.chooseSnapshot(available, appString: appString)
            guard let id = selected.metadata.repositoryID else { throw LedgerError(appString("Firmaprofilen mangler ID.")) }
            let bookmark = try folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: Self.syncBookmarkKey(for: id))
            if companyProfiles.contains(where: { $0.id == id }) {
                switchCompanyProfile(id)
                return
            }
            guard invoiceDraftWindowSeeds.isEmpty, purchaseDraftWindowSeeds.isEmpty else {
                throw LedgerError(appString("Lukk åpne faktura- og kjøpsvinduer før du bytter firma."))
            }
            let support = try Self.applicationSupportDirectory()
            let root = support.appendingPathComponent("MiniRegnskap Open Source Profiles", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let directory = root.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
            repository?.releaseLock()
            repository = nil
            activeCompanyProfileID = id
            _ = try RepositoryFolderSync.restoreNewestIfNeeded(in: folder, localDirectory: directory, repositoryID: id)
            try openRepository(at: directory)
            companyProfiles.append(CompanyProfile(id: id, name: state.company.name,
                                                  organizationNumber: state.company.organizationNumber,
                                                  dataDirectoryPath: directory.path))
            syncFolderName = folder.lastPathComponent
            syncStatus = String(format: appString("Regnskapet ble hentet fra den delte mappen. Versjon %d."), selected.metadata.revision)
            selectedYear = Calendar.current.component(.year, from: Date())
            persistProfiles()
        } catch {
            activeCompanyProfileID = previousID
            showError(error)
            if let previousDirectory { try? openRepository(at: previousDirectory) }
        }
    }

    private static func chooseSnapshot(_ snapshots: [RepositoryFolderSnapshot], appString: (String) -> String) throws -> RepositoryFolderSnapshot {
        guard snapshots.count > 1 else { return snapshots[0] }
        let names = snapshots.map { snapshot in
            let company = snapshot.metadata.companyName.isEmpty ? appString("Ukjent firma") : snapshot.metadata.companyName
            let org = snapshot.metadata.organizationNumber.isEmpty ? "" : " · \(snapshot.metadata.organizationNumber)"
            return "\(company)\(org)"
        }
        let alert = NSAlert()
        alert.messageText = appString("Velg firmaprofil")
        alert.informativeText = appString("Flere firmaer finnes i mappen. Velg hvilket regnskap du vil koble til.")
        alert.addButton(withTitle: appString("Fortsett"))
        alert.addButton(withTitle: appString("Avbryt"))
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 380, height: 28), pullsDown: false)
        picker.addItems(withTitles: names)
        alert.accessoryView = picker
        guard alert.runModal() == .alertFirstButtonReturn else { throw LedgerError(appString("Tilkobling avbrutt.")) }
        return snapshots[max(0, picker.indexOfSelectedItem)]
    }

    private func openRepository(at directory: URL) throws {
        let repository = try LocalRepository(directory: directory)
        var loaded = try repository.load()
        LedgerEngine.installMissingDefaultAccounts(in: &loaded)
        try LedgerEngine.validate(loaded)
        if loaded.requiresReminderMigration {
            loaded.requiresReminderMigration = false
            loaded = try repository.commit(loaded)
        }
        self.repository = repository
        self.activeDataDirectory = repository.directory
        self.state = loaded
        archiveMissingPDFs()
    }

    /// Disk commit succeeds before any visible state changes. A failed save keeps the old state.
    @discardableResult
    func perform(_ mutation: (inout LedgerState) throws -> Void) -> Bool {
        guard let repository, recoveryError == nil else {
            errorMessage = "Datafilen er ikke tilgjengelig. Lukk appen og kontroller sikkerhetskopien."
            return false
        }
        do {
            if let folder = try withConfiguredSyncFolder({ $0 }) {
                try RepositoryFolderSync.ensureCurrentBeforeCommit(repository: repository, in: folder)
            }
            var candidate = state
            try mutation(&candidate)
            state = try repository.commit(candidate)
            archiveMissingPDFs()
            updateActiveProfileFromLedger()
            if activeCompanyProfileID.flatMap(Self.bookmark(for:)) != nil {
                do {
                    let snapshot = try syncCurrentRepository()
                    if let snapshot {
                        syncStatus = String(format: appString("Lokal kopi lagret i synk-mappen, versjon %d. Vent til iCloud Drive eller Google Drive er ferdig opplastet før du bytter Mac."), snapshot.metadata.revision)
                    }
                } catch {
                    syncStatus = String(format: appString("Ikke synkronisert ennå: %@"), error.localizedDescription)
                    errorMessage = "Endringen er lagret på denne Macen, men ikke i den delte mappen. Kontroller at iCloud Drive eller Google Drive er tilkoblet, og prøv «Synkroniser nå» før du bytter maskin."
                }
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func showError(_ error: Error) { errorMessage = error.localizedDescription }
    func showError(_ message: String) { errorMessage = message }

    func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.title = appString("Velg mappe for synkronisering")
        panel.message = appString("Velg en mappe i iCloud Drive, Google Drive eller en annen synkronisert mappe. Bruk samme mappe på den andre Macen.")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let accessed = folder.startAccessingSecurityScopedResource()
        defer { if accessed { folder.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            guard let profileID = activeCompanyProfileID else { throw LedgerError("Velg en firmaprofil før du setter opp synkronisering.") }
            UserDefaults.standard.set(bookmark, forKey: Self.syncBookmarkKey(for: profileID))
            syncFolderName = folder.lastPathComponent
            guard let directory = activeDataDirectory else { throw LedgerError("Den lokale datamappen kunne ikke finnes.") }
            repository?.releaseLock()
            repository = nil
            let restored = try RepositoryFolderSync.restoreNewestIfNeeded(in: folder, localDirectory: directory, repositoryID: profileID)
            try openRepository(at: directory)
            let latest = try syncCurrentRepository()
            if let restored {
                syncStatus = String(format: appString("Regnskapet ble hentet fra den delte mappen. Versjon %d."), restored.metadata.revision)
            } else if let latest {
                syncStatus = String(format: appString("Lokal kopi lagret i synk-mappen, versjon %d. Vent til iCloud Drive eller Google Drive er ferdig opplastet før du bytter Mac."), latest.metadata.revision)
            }
        } catch {
            syncStatus = String(format: appString("Synkronisering trenger kontroll: %@"), error.localizedDescription)
            if let directory = activeDataDirectory,
               FileManager.default.fileExists(atPath: directory.appendingPathComponent("ledger.json").path) {
                do { try openRepository(at: directory) }
                catch { recoveryError = error.localizedDescription }
            } else {
                recoveryError = "Gjenopprettingen ble ikke fullført. Den tidligere lokale datamappen ble beholdt som en gjenopprettingskopi. \(error.localizedDescription)"
            }
            showError(error)
        }
    }

    @discardableResult
    func syncNow() -> RepositoryFolderSnapshot? {
        do {
            guard let repository, let id = activeCompanyProfileID,
                  let directory = activeDataDirectory else { throw LedgerError("Regnskapet er ikke åpnet.") }
            var newer: RepositoryFolderSnapshot?
            try withConfiguredSyncFolder { folder in
                let local = try repository.currentBackupMetadata()
                newer = try RepositoryFolderSync.latestSnapshots(in: folder).first {
                    $0.metadata.repositoryID == id && $0.metadata.revision > local.revision
                }
                if newer != nil {
                    repository.releaseLock()
                    self.repository = nil
                    newer = try RepositoryFolderSync.restoreNewestIfNeeded(in: folder, localDirectory: directory, repositoryID: id)
                }
            }
            if let newer {
                try openRepository(at: directory)
                syncStatus = String(format: appString("Regnskapet ble hentet fra den delte mappen. Versjon %d."), newer.metadata.revision)
                return newer
            }
            return try syncCurrentRepository()
        }
        catch {
            if repository == nil, let directory = activeDataDirectory { try? openRepository(at: directory) }
            syncStatus = String(format: appString("Ikke synkronisert ennå: %@"), error.localizedDescription)
            showError(error)
            return nil
        }
    }

    @discardableResult
    private func syncCurrentRepository() throws -> RepositoryFolderSnapshot? {
        guard let repository else { throw LedgerError("Regnskapet er ikke åpnet.") }
        guard let profileID = activeCompanyProfileID, Self.bookmark(for: profileID) != nil else {
            syncStatus = appString("Velg en delt mappe for automatisk synkronisering.")
            return nil
        }
        guard let snapshot = try withConfiguredSyncFolder({ try RepositoryFolderSync.synchronize(repository: repository, in: $0) }) else {
            throw LedgerError("Den delte mappen kunne ikke åpnes.")
        }
        syncStatus = String(format: appString("Lokal kopi lagret i synk-mappen, versjon %d. Vent til iCloud Drive eller Google Drive er ferdig opplastet før du bytter Mac."), snapshot.metadata.revision)
        return snapshot
    }

    private func withConfiguredSyncFolder<T>(_ action: (URL) throws -> T) throws -> T? {
        guard let id = activeCompanyProfileID, let data = Self.bookmark(for: id) else { return nil }
        var stale = false
        let folder = try URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
        let accessed = folder.startAccessingSecurityScopedResource()
        defer { if accessed { folder.stopAccessingSecurityScopedResource() } }
        let result = try action(folder)
        if stale, let updated = try? folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(updated, forKey: Self.syncBookmarkKey(for: id))
        }
        return result
    }

    func prepareInvoiceDraftWindow(_ draft: InvoiceDraft) {
        invoiceDraftWindowSeeds[draft.id] = draft
    }

    func invoiceDraftForWindow(_ id: UUID) -> InvoiceDraft? {
        state.drafts.first { $0.id == id } ?? invoiceDraftWindowSeeds[id]
    }

    func closeInvoiceDraftWindow(_ id: UUID) {
        invoiceDraftWindowSeeds.removeValue(forKey: id)
    }

    func preparePurchaseDraftWindow(_ draft: PurchaseDraft) {
        purchaseDraftWindowSeeds[draft.id] = draft
    }

    func purchaseDraftForWindow(_ id: UUID) -> PurchaseDraft? {
        state.purchaseDrafts.first { $0.id == id } ?? purchaseDraftWindowSeeds[id]
    }

    func closePurchaseDraftWindow(_ id: UUID) {
        purchaseDraftWindowSeeds.removeValue(forKey: id)
    }

    func importAttachments() -> [String] {
        guard let repository else { return [] }
        let panel = NSOpenPanel()
        panel.title = "Velg bilag"
        panel.message = "Filene kopieres til appens lokale bilagsmappe."
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.pdf, .image]
        guard panel.runModal() == .OK else { return [] }
        var paths: [String] = []
        var originalNames: [String: String] = [:]
        for url in panel.urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let path = try repository.importAttachment(from: url)
                paths.append(path)
                originalNames[path] = url.lastPathComponent
            }
            catch { showError(error); break }
        }
        guard rememberAttachmentNames(originalNames) else { return [] }
        return paths
    }

    func importAttachments(from urls: [URL], imagesOnly: Bool = false) -> [String] {
        guard let repository else { return [] }
        var paths: [String] = []
        var originalNames: [String: String] = [:]
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let allowedImages = ["png", "jpg", "jpeg", "heic", "tiff", "gif", "bmp", "webp"]
            guard imagesOnly ? allowedImages.contains(ext) : (allowedImages + ["pdf"]).contains(ext) else {
                showError(imagesOnly ? "Velg en bildefil som logo." : "Bare PDF-filer og støttede bilder kan legges ved.")
                continue
            }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let path = try repository.importAttachment(from: url)
                paths.append(path)
                originalNames[path] = url.lastPathComponent
            }
            catch { showError(error); break }
        }
        guard rememberAttachmentNames(originalNames) else { return [] }
        return paths
    }

    /// Stages files into the Bilag folder WITHOUT registering their
    /// original names and WITHOUT committing any ledger state (Round 3,
    /// R3-01). Each staged file receives a fresh UUID path from the
    /// repository, so it cannot collide with — or be referenced by —
    /// any previously persisted state. The caller records the original
    /// names inside the same commit that references the files, and calls
    /// `discardStagedAttachments` when that commit does not persist.
    /// If staging fails partway, the files staged earlier in this call
    /// are discarded again before the error is rethrown, so a failed
    /// multi-file import leaves nothing behind.
    func stageAttachments(from urls: [URL]) throws -> [String] {
        guard let repository else { throw LedgerError("Regnskapet er ikke åpnet.") }
        var paths: [String] = []
        do {
            for url in urls {
                let ext = url.pathExtension.lowercased()
                let allowedImages = ["png", "jpg", "jpeg", "heic", "tiff", "gif", "bmp", "webp"]
                guard (allowedImages + ["pdf"]).contains(ext) else {
                    throw LedgerError("Bare PDF-filer og støttede bilder kan legges ved.")
                }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                paths.append(try repository.importAttachment(from: url))
            }
        } catch {
            discardStagedAttachments(paths)
            throw error
        }
        return paths
    }

    /// Removes files previously staged by `stageAttachments` that the
    /// current ledger state does not reference. Referenced files are
    /// always kept (see LocalRepository.removeUnreferencedAttachments).
    func discardStagedAttachments(_ paths: [String]) {
        guard let repository, !paths.isEmpty else { return }
        repository.removeUnreferencedAttachments(paths, referencedIn: state)
    }

    func attachmentDisplayName(_ path: String) -> String {
        state.attachmentOriginalNames[path] ?? URL(fileURLWithPath: path).lastPathComponent
    }

    private func rememberAttachmentNames(_ names: [String: String]) -> Bool {
        guard !names.isEmpty else { return true }
        return perform { state in
            for (path, name) in names {
                if let existing = state.attachmentOriginalNames[path], existing != name {
                    throw LedgerError("Bilagsfilens opprinnelige navn kan ikke endres.")
                }
                state.attachmentOriginalNames[path] = name
            }
        }
    }

    func openAttachment(_ path: String) {
        guard let repository else { return }
        do {
            let url = try repository.attachmentURL(for: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                showError("Bilagsfilen finnes ikke på denne Macen."); return
            }
            if !NSWorkspace.shared.open(url) { showError("Bilaget kunne ikke åpnes.") }
        } catch { showError(error) }
    }

    func attachmentURL(_ path: String) -> URL? {
        guard let repository else { return nil }
        return try? repository.attachmentURL(for: path)
    }

    func revealDataFolder() {
        if let directory = dataDirectory { NSWorkspace.shared.open(directory) }
    }

    func archivePresentationPDF(documentID: UUID, data: Data) throws {
        guard let document=state.documents.first(where:{$0.id==documentID}),let repository else {throw LedgerError("Fakturaen finnes ikke.")}
        try data.write(to:repository.documentPDFURL(number:document.number),options:.atomic)
    }

    func documentPDFURL(number: Int) -> URL? {
        try? repository?.documentPDFURL(number: number)
    }

    func presentationPDF(documentID: UUID) throws -> (SalesDocument, Data) {
        guard let document=state.documents.first(where:{$0.id==documentID}),let repository else {throw LedgerError("Fakturaen finnes ikke.")}
        return (document,try Data(contentsOf:repository.documentPDFURL(number:document.number)))
    }

    func exportPDF(_ document: SalesDocument) {
        do {
            let logoURL = document.seller.logoPath.flatMap { attachmentURL($0) }
            let archived = try repository?.documentPDFURL(number:document.number)
            let bytes: Data
            if let archived,let saved=try? Data(contentsOf:archived){bytes=saved}
            else{bytes=try InvoicePDF.data(for:document,logoURL:logoURL)}
            let prefix = document.kind == .invoice ? "Faktura" : "Kreditnota"
            let panel = NSSavePanel()
            panel.title = "Lagre PDF"
            panel.nameFieldStringValue = "\(prefix)-\(document.displayNumber).pdf"
            panel.allowedContentTypes = [.pdf]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try bytes.write(to: url, options: .atomic)
        } catch { showError(error) }
    }

    /// A disk failure never rolls back an issued number. PDFs can be regenerated from the locked snapshot.
    private func archiveMissingPDFs() {
        guard let repository else { return }
        for document in state.documents {
            do {
                let url = try repository.documentPDFURL(number: document.number)
                if !FileManager.default.fileExists(atPath: url.path) {
                    let logoURL = document.seller.logoPath.flatMap { try? repository.attachmentURL(for: $0) }
                    _ = try repository.archiveDocumentPDF(InvoicePDF.data(for: document, logoURL: logoURL), number: document.number)
                }
            } catch {
                errorMessage = "Fakturaen er lagret og låst. Lokal PDF kunne ikke lagres: \(error.localizedDescription). Eksporter PDF på nytt eller start appen igjen når diskfeilen er rettet."
                break
            }
        }
    }

    func exportCSV(_ text: String, name: String) {
        let panel = NSSavePanel()
        panel.title = "Eksporter CSV"
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Data(text.utf8).write(to: url, options: .atomic) }
        catch { showError(error) }
    }

    func printReport(title: String, csv: String) {
        let plain = csv.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\";\"", with: "     |     ")
            .replacingOccurrences(of: "\"", with: "")
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 760, height: 540))
        view.string = "\(title)\n\n\(plain)"
        view.isEditable = false
        view.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .regular)
        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        printInfo.orientation = .landscape
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.topMargin = 36; printInfo.bottomMargin = 36
        printInfo.leftMargin = 30; printInfo.rightMargin = 30
        NSPrintOperation(view: view, printInfo: printInfo).run()
    }

    func backup() {
        guard let repository else { return }
        let panel = NSSavePanel()
        panel.title = appString("Eksporter sikkerhetskopi og overleveringspakke")
        panel.message = appString("En ny mappe med regnskapsdata, vedlegg, faktura-PDF-er, rapporter og SHA-256-manifest opprettes. Velg gjerne en ekstern disk.")
        panel.nameFieldStringValue = "MiniRegnskap-Overlevering-\(DateOnly.today)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let accessed = url.deletingLastPathComponent().startAccessingSecurityScopedResource()
        defer { if accessed { url.deletingLastPathComponent().stopAccessingSecurityScopedResource() } }
        do {
            try repository.backup(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { showError(error) }
    }

    func exportArchive(_ kind: ExportArchiveKind) throws -> String? {
        guard let repository else { throw LedgerError("Regnskapet er ikke åpnet.") }
        let panel = NSSavePanel()
        panel.title = appString("Eksporter regnskapsfiler")
        panel.message = appString("Lagre en ZIP-fil med valgt innhold på denne Macen.")
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "MiniRegnskap-\(kind.rawValue)-\(DateOnly.today).zip"
        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        let parent = destination.deletingLastPathComponent()
        let accessed = parent.startAccessingSecurityScopedResource()
        defer { if accessed { parent.stopAccessingSecurityScopedResource() } }
        try ExportArchive.write(kind: kind, repository: repository, to: destination)
        return destination.lastPathComponent
    }

    func importCompanySourceArchive() throws -> CompanySourceArchiveRecord? {
        guard let directory = dataDirectory else { throw LedgerError("Regnskapet er ikke åpnet.") }
        let panel = NSOpenPanel()
        panel.title = "Legg til original eksport fra Fiken"
        panel.message = "ZIP-filen lagres uendret som kildearkiv. Den bokføres ikke på nytt."
        panel.allowedContentTypes = [.zip]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return try CompanySourceArchive.importZIP(url, sourceSystem: "Fiken", into: directory)
    }

    func companySourceArchives() throws -> [CompanySourceArchiveRecord] {
        guard let directory = dataDirectory else { return [] }
        return try CompanySourceArchive.records(in: directory)
    }

    func openCompanySourceArchiveFile(id: UUID, entry: String) throws {
        guard let directory = dataDirectory else { throw LedgerError("Regnskapet er ikke åpnet.") }
        let file = try entry.isEmpty
            ? CompanySourceArchive.archiveURL(for: id, in: directory)
            : CompanySourceArchive.extractedFile(id: id, entry: entry, in: directory)
        guard NSWorkspace.shared.open(file) else { throw LedgerError("Filen kunne ikke åpnes.") }
    }

    func verifyBackup() {
        let panel = NSOpenPanel()
        panel.title = appString("Kontroller sikkerhetskopi")
        panel.message = appString("Velg en eksportert overleveringsmappe som skal kontrolleres.")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try LocalRepository.verifyBackup(at: url)
            let alert = NSAlert()
            alert.messageText = "Sikkerhetskopien er kontrollert"
            alert.informativeText = "Datafil, refererte bilag og SHA-256-kontrollsummer stemmer. Kontrollen bekrefter filenes integritet, ikke at regnskapsføringen er korrekt eller at kopien er den nyeste."
            alert.runModal()
        } catch { showError(error) }
    }

    func clearSAFTPreview() {
        saftPreview = nil
        saftPreviewFileName = nil
        saftPreviewSource = nil
    }

    func previewSAFTFile(sourceSystem: String = "other") {
        clearSAFTPreview()
        guard ["fiken", "tripletex", "other"].contains(sourceSystem) else {
            showError(LedgerError("Velg et gyldig regnskapssystem."))
            return
        }
        let panel = NSOpenPanel()
        panel.title = appString("Velg SAF-T Regnskap-fil")
        panel.message = appString("Filen leses lokalt for en forhåndskontroll. Den blir ikke lagret eller importert i regnskapet.")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.xml, .zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = attributes[.size] as? NSNumber, size.int64Value >= 0, size.int64Value <= 100 * 1024 * 1024 else {
                throw LedgerError("SAF-T-filen er større enn 100 MB.")
            }
            let xml = try SAFTInputFile.xml(from: Data(contentsOf: url), fileName: url.lastPathComponent)
            let preview = try SAFTImportPreview.read(xml)
            let software = preview.softwareID.lowercased()
            if sourceSystem != "other", (software.contains("fiken") || software.contains("tripletex")),
               !software.contains(sourceSystem) {
                throw LedgerError("SAF-T-filen kommer fra \(preview.softwareID), ikke valgt system.")
            }
            saftPreview = preview
            saftPreviewFileName = url.lastPathComponent
            saftPreviewSource = sourceSystem
        } catch { showError(error) }
    }

    func importBankStatement(account: String) {
        let panel = NSOpenPanel()
        panel.title = "Importer kontoutskrift"
        panel.message = "Velg CSV fra banken. Filen leses lokalt; ingen nye bilag opprettes automatisk."
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false; panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let accessed = url.startAccessingSecurityScopedResource(); defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let lines = try BankReconciliation.readCSV(data)
            guard state.accounts.contains(where: { $0.code == account && $0.payment }) else { throw LedgerError("Velg en gyldig bankkonto først.") }
            _ = perform { try $0.addBankStatement(BankStatement(account: account, fileName: url.lastPathComponent, lines: lines)) }
        } catch { showError(error) }
    }

    func matchBankLine(statementID: UUID, lineID: UUID, journalID: UUID) {
        _ = perform { try $0.matchBankLine(statementID: statementID, lineID: lineID, journalID: journalID) }
    }

    func recordPurchasePaymentFromBankStatement(statementID: UUID, lineID: UUID, purchaseID: UUID) -> Bool {
        perform { _ = try $0.recordPurchasePaymentFromBankStatement(
            statementID: statementID, lineID: lineID, purchaseID: purchaseID)
        }
    }

    func entries(in year: Int) -> [JournalEntry] {
        state.journal.filter { $0.date.hasPrefix("\(year)-") }.sorted { $0.number > $1.number }
    }

    func accountTotal(category: AccountCategory, year: Int) -> Int64 {
        let codes = Set(state.accounts.filter { $0.category == category }.map(\.code))
        let total = entries(in: year).flatMap(\.postings).filter { codes.contains($0.account) }.reduce(Int64(0)) { $0 + $1.amountOre }
        return category == .income ? -total : total
    }

    func accountName(_ code: String) -> String {
        state.accounts.first { $0.code == code }.map {
            "\($0.code) · \(accountDisplayName($0, companyName: state.company.name, bankAccount: state.company.bankAccount))"
        } ?? code
    }

    private func isVisible(_ account: Account) -> Bool {
        account.businessForm == nil || account.businessForm == state.company.selectedBusinessForm
    }
    func paymentAccounts() -> [Account] {
        state.accounts.filter { $0.payment && $0.code.hasPrefix("19") && isVisible($0) }.sorted { a, b in
            let rank: (String) -> Int = { code in
                switch code {
                case "1920": return 0
                case "1900": return 1
                case "1930": return 2
                case "1905": return 3
                case "1925": return 4
                case "1926": return 5
                case "1950": return 6
                case "1980": return 7
                default: return 8
                }
            }
            let ra = rank(a.code), rb = rank(b.code)
            return ra != rb ? ra < rb : a.code < b.code
        }
    }
    func accounts(category: AccountCategory) -> [Account] { state.accounts.filter { $0.category == category && isVisible($0) }.sorted { $0.code < $1.code } }
    /// Invoice lines may only use operating sales accounts (class 3), never finance income
    /// or cost accounts. Credit notes inherit the original invoice line's account in the core.
    func salesAccounts() -> [Account] {
        accounts(category: .income).filter { $0.code.hasPrefix("3") }
    }

    func toggleFavoriteAccount(_ code: String, sales: Bool) {
        perform { state in
            let eligible = state.accounts.contains {
                $0.code == code && $0.category == (sales ? .income : .expense) && (!sales || $0.code.hasPrefix("3"))
            }
            guard eligible else { throw LedgerError("Velg en gyldig kjøps- eller salgskonto.") }
            if sales {
                if state.favoriteSalesAccounts.contains(code) { state.favoriteSalesAccounts.removeAll { $0 == code } }
                else { state.favoriteSalesAccounts.append(code) }
            } else {
                if state.favoritePurchaseAccounts.contains(code) { state.favoritePurchaseAccounts.removeAll { $0 == code } }
                else { state.favoritePurchaseAccounts.append(code) }
            }
        }
    }

    nonisolated static func quantity(_ string: String) throws -> Decimal {
        let clean = string.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !clean.isEmpty, clean.allSatisfy({ $0.isNumber || $0 == "." }), clean.filter({ $0 == "." }).count <= 1,
              let result = Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")), result > 0 else {
            throw FormError.message("Antall må være et positivt tall, for eksempel 1 eller 1,5.")
        }
        return result
    }

    nonisolated static func quantityText(_ quantity: Decimal) -> String {
        NSDecimalNumber(decimal: quantity).stringValue.replacingOccurrences(of: ".", with: ",")
    }

    nonisolated static func moneyInput(_ ore: Int64) -> String {
        let amount = Decimal(ore) / 100
        return NSDecimalNumber(decimal: amount).stringValue.replacingOccurrences(of: ".", with: ",")
    }
}

enum FormError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(message) = self { return message }; return nil }
}

struct DateEntry: View {
    let title: String
    @Binding var value: String
    @Environment(\.locale) private var locale
    @State private var showsCalendar = false
    @State private var displayedMonth = Date()

    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.locale = locale
        result.timeZone = TimeZone(identifier: "Europe/Oslo") ?? .current
        result.firstWeekday = locale.identifier.lowercased().hasPrefix("en") ? 1 : 2
        return result
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { Self.formatter.date(from: value) ?? Self.formatter.date(from: DateOnly.today) ?? Date() },
            set: { value = Self.formatter.string(from: $0) }
        )
    }

    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Europe/Oslo")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }

    private var displayDate: String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: dateBinding.wrappedValue)
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: displayedMonth)
    }

    private var weekdayTitles: [String] {
        let symbols = calendar.shortWeekdaySymbols
        let start = max(0, min(symbols.count - 1, calendar.firstWeekday - 1))
        return Array(symbols.dropFirst(start)) + Array(symbols.prefix(start))
    }

    private var monthStart: Date {
        calendar.dateInterval(of: .month, for: displayedMonth)?.start ?? displayedMonth
    }

    private var monthDayCount: Int {
        calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 31
    }

    private var monthCellCount: Int {
        let weekday = calendar.component(.weekday, from: monthStart)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        return ((leading + monthDayCount + 6) / 7) * 7
    }

    private var today: Date {
        Self.formatter.date(from: DateOnly.today) ?? Date()
    }

    private func moveMonth(by amount: Int) {
        if let next = calendar.date(byAdding: .month, value: amount, to: displayedMonth) {
            displayedMonth = next
        }
    }

    @ViewBuilder
    private func dayCell(at index: Int) -> some View {
        let weekday = calendar.component(.weekday, from: monthStart)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        if index < leading || index - leading >= monthDayCount {
            Color.clear
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
        } else if let date = calendar.date(byAdding: .day, value: index - leading, to: monthStart) {
            let isSelected = calendar.isDate(date, inSameDayAs: dateBinding.wrappedValue)
            let isToday = calendar.isDate(date, inSameDayAs: today)
            Button {
                dateBinding.wrappedValue = date
            } label: {
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .frame(width: 44, height: 44)
                    .background(isSelected ? AppPalette.accent : Color.clear, in: Circle())
                    .overlay {
                        if isToday && !isSelected {
                            Circle().strokeBorder(AppPalette.accent, lineWidth: 2)
                        }
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(displayDateForAccessibility(date))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private func displayDateForAccessibility(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .full
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(AppTypography.caption).foregroundStyle(.secondary)
            Button {
                if !showsCalendar {
                    displayedMonth = calendar.dateInterval(of: .month, for: dateBinding.wrappedValue)?.start ?? dateBinding.wrappedValue
                }
                showsCalendar.toggle()
            } label: {
                HStack(spacing: 10) {
                    Text(displayDate).monospacedDigit()
                    Spacer(minLength: 6)
                    Image(systemName: "calendar").foregroundStyle(AppPalette.accent)
                }
                .font(AppTypography.body)
                .padding(.horizontal, 11)
                .frame(minWidth: 155, minHeight: 40, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .popover(isPresented: $showsCalendar, arrowEdge: .bottom) {
                VStack(spacing: 18) {
                    HStack(spacing: 14) {
                        Button { moveMonth(by: -1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Forrige måned")

                        Text(monthTitle)
                            .font(.system(size: 22, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .textCase(nil)

                        Button { moveMonth(by: 1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Neste måned")
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 6), count: 7), spacing: 6) {
                        ForEach(Array(weekdayTitles.enumerated()), id: \.offset) { _, weekday in
                            Text(weekday)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 28)
                                .accessibilityHidden(true)
                        }

                        ForEach(0..<monthCellCount, id: \.self) { index in
                            dayCell(at: index)
                        }
                    }

                    Button("I dag") {
                        dateBinding.wrappedValue = today
                        displayedMonth = calendar.dateInterval(of: .month, for: today)?.start ?? today
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(AppPalette.accent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(20)
                .frame(width: 410)
            }
        }
        .onAppear { if !DateOnly.isValid(value) { value = DateOnly.today } }
        .onChange(of: value) { _, _ in showsCalendar = false }
    }
}

struct EmptyPanel: View {
    let title: String
    let message: String
    var symbol = "tray"
    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SectionTitle: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(AppTypography.pageTitle)
            Text(subtitle).font(AppTypography.body).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
