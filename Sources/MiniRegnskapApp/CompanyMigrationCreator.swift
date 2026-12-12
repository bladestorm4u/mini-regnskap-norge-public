import Foundation
import MiniRegnskapCore

/// Creates a new company profile only after the entire SAF-T import passes in memory.
/// The existing profile and ledger are never used as the import target.
enum CompanyMigrationCreator {
    static func preparedState(
        preview: SAFTImportPreview,
        businessForm: BusinessForm,
        migrationDate: String,
        vatRegistered: Bool,
        vatRegistrationDate: String,
        paymentAccountCodes: Set<String>
    ) throws -> LedgerState {
        // FIX3-E (OD-FIX2-01): Chuyển sổ phải có số liệu kế toán. File chỉ có danh mục bị từ chối trước khi tạo profile.
        guard !preview.isStamdataOnly else {
            throw LedgerError("SAF-T-filen inneholder bare stamdata (kontoplan, kunder eller leverandører) uten regnskapstall. Migrering krever inngående balanse eller transaksjoner.")
        }
        var state = LedgerState()
        var company = state.company
        company.name = preview.companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        company.organizationNumber = preview.organizationNumber.filter { $0.isASCII && $0.isNumber }
        company.businessForm = businessForm
        guard !company.name.isEmpty, !company.organizationNumber.isEmpty else {
            throw LedgerError("SAF-T-filen må oppgi firmanavn og organisasjonsnummer.")
        }
        try LedgerEngine.saveCompany(company, state: &state)
        if vatRegistered {
            guard DateOnly.isValid(vatRegistrationDate), vatRegistrationDate <= migrationDate else {
                throw LedgerError("Oppgi gyldig MVA-registreringsdato senest på overgangsdatoen.")
            }
            state.vatSettings.enabled = true
            state.vatSettings.registered = true
            state.vatSettings.registrationDate = vatRegistrationDate
        } else if preview.extractedJournalEntries.contains(where: { !$0.vat.isEmpty }) {
            throw LedgerError("SAF-T-filen inneholder MVA-føringer. Bekreft MVA-registrering og dato før overføring.")
        }
        _ = try MigrationEngine.commit(preview, migrationDate: migrationDate,
                                       paymentAccountCodes: paymentAccountCodes, state: &state)
        try LedgerEngine.validate(state)
        return state
    }

    static func create(
        preview: SAFTImportPreview,
        businessForm: BusinessForm,
        migrationDate: String,
        vatRegistered: Bool,
        vatRegistrationDate: String,
        paymentAccountCodes: Set<String>,
        profilesRoot: URL
    ) throws -> CompanyProfile {
        let prepared = try preparedState(preview: preview, businessForm: businessForm,
                                         migrationDate: migrationDate, vatRegistered: vatRegistered,
                                         vatRegistrationDate: vatRegistrationDate,
                                         paymentAccountCodes: paymentAccountCodes)
        let manager = FileManager.default
        try manager.createDirectory(at: profilesRoot, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        let directory = profilesRoot.appendingPathComponent(UUID().uuidString.lowercased(), isDirectory: true)
        do {
            let repository = try LocalRepository(directory: directory)
            defer { repository.releaseLock() }
            _ = try repository.load()
            _ = try repository.commit(prepared)
            let saved = try repository.load()
            guard saved.company.organizationNumber == prepared.company.organizationNumber,
                  saved.journal.count == prepared.journal.count,
                  saved.openingBalances == prepared.openingBalances else {
                throw LedgerError("Det nye firmaet kunne ikke kontrolleres etter lagring.")
            }
            return CompanyProfile(id: try repository.repositoryIdentifier(), name: saved.company.name,
                                  organizationNumber: saved.company.organizationNumber, dataDirectoryPath: directory.path)
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }
}
