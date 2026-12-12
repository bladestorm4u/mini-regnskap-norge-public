import Foundation
import AppKit
import MiniRegnskapCore
import SwiftUI
import UniformTypeIdentifiers

let fileDropTypeIdentifiers = [
    UTType.fileURL.identifier,
    UTType.url.identifier,
    UTType.pdf.identifier,
    UTType.image.identifier,
    UTType.content.identifier,
    UTType.item.identifier
]

func loadDroppedFiles(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var urls: [URL] = []
    var stagingDirectories: [URL] = []
    let fileManager = FileManager.default

    func stage(_ sourceURL: URL, suggestedName: String?) -> URL? {
        guard sourceURL.isFileURL else { return nil }
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }
        let suggestedURL = URL(fileURLWithPath: suggestedName ?? "")
        let suggested = suggestedURL.lastPathComponent
        let sourceName = sourceURL.lastPathComponent
        let name = sourceURL.pathExtension.isEmpty && !suggestedURL.pathExtension.isEmpty ? suggested : sourceName
        guard !name.isEmpty, name != "." else { return nil }
        let directory = fileManager.temporaryDirectory.appendingPathComponent("MiniRegnskap-drop-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let destination = directory.appendingPathComponent(name, isDirectory: false)
            try fileManager.copyItem(at: sourceURL, to: destination)
            lock.lock(); stagingDirectories.append(directory); lock.unlock()
            return destination
        } catch {
            try? fileManager.removeItem(at: directory)
            return nil
        }
    }

    func stage(_ data: Data, typeIdentifier: String, suggestedName: String?) -> URL? {
        let suggestedURL = URL(fileURLWithPath: suggestedName ?? "")
        let suggested = suggestedURL.lastPathComponent
        let preferredExtension = UTType(typeIdentifier)?.preferredFilenameExtension
        let name: String
        if !suggested.isEmpty, suggested != "." {
            if URL(fileURLWithPath: suggested).pathExtension.isEmpty, let preferredExtension {
                name = "\(suggested).\(preferredExtension)"
            } else {
                name = suggested
            }
        } else {
            name = "Bilag-\(UUID().uuidString).\(preferredExtension ?? "bin")"
        }
        let directory = fileManager.temporaryDirectory.appendingPathComponent("MiniRegnskap-drop-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let destination = directory.appendingPathComponent(name, isDirectory: false)
            try data.write(to: destination, options: .atomic)
            lock.lock(); stagingDirectories.append(directory); lock.unlock()
            return destination
        } catch {
            try? fileManager.removeItem(at: directory)
            return nil
        }
    }

    func append(_ url: URL?) {
        guard let url else { return }
        lock.lock()
        if !urls.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) { urls.append(url) }
        lock.unlock()
    }

    func loadContentRepresentation(from provider: NSItemProvider, finish: @escaping (URL?) -> Void) {
        let contentType = [UTType.pdf.identifier, UTType.image.identifier].first(where: provider.hasItemConformingToTypeIdentifier)
        guard let contentType else { finish(nil); return }
        provider.loadFileRepresentation(forTypeIdentifier: contentType) { fileURL, _ in
            if let fileURL, let staged = stage(fileURL, suggestedName: provider.suggestedName) {
                finish(staged)
            } else {
                provider.loadDataRepresentation(forTypeIdentifier: contentType) { data, _ in
                    finish(data.flatMap { stage($0, typeIdentifier: contentType, suggestedName: provider.suggestedName) })
                }
            }
        }
    }

    func loadURLItem(from provider: NSItemProvider, type: String, finish: @escaping (URL?) -> Void) {
        provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
            let url: URL?
            if let value = item as? URL { url = value }
            else if let value = item as? NSURL { url = value as URL }
            else if let value = item as? Data {
                url = URL(dataRepresentation: value, relativeTo: nil)
                    ?? String(data: value, encoding: .utf8).flatMap(droppedFileURL)
            }
            else if let value = item as? String { url = droppedFileURL(value) }
            else { url = nil }
            let staged = url.flatMap { stage($0, suggestedName: provider.suggestedName) }
            if let staged { finish(staged) }
            else { loadContentRepresentation(from: provider, finish: finish) }
        }
    }

    for provider in providers {
        let type = [UTType.fileURL.identifier, UTType.url.identifier].first(where: provider.hasItemConformingToTypeIdentifier)
        let hasContent = [UTType.pdf.identifier, UTType.image.identifier].contains(where: provider.hasItemConformingToTypeIdentifier)
        guard type != nil || hasContent else { continue }
        group.enter()
        let finish: (URL?) -> Void = { url in
            append(url)
            group.leave()
        }
        if let type {
            // Finder usually supplies a file URL. Other apps may offer a PDF/image file or
            // its bytes instead, so fall back to those representations if URL loading fails.
            loadURLItem(from: provider, type: type, finish: finish)
        } else {
            loadContentRepresentation(from: provider, finish: finish)
        }
    }
    group.notify(queue: .main) {
        completion(urls)
        lock.lock(); let directories = stagingDirectories; lock.unlock()
        directories.forEach { try? fileManager.removeItem(at: $0) }
    }
}

private func droppedFileURL(_ value: String) -> URL? {
    if let url = URL(string: value), url.isFileURL { return url }
    guard value.hasPrefix("/") else { return nil }
    return URL(fileURLWithPath: value)
}

struct FileDropZone: View {
    @State private var isTargeted = false
    let onChoose: () -> Void
    let onDrop: ([URL]) -> Void
    var acceptsDrop = true
    var externallyTargeted = false

    private var content: some View {
        HStack(spacing: 16) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 25, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .frame(width: 46, height: 46)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text("Slipp PDF eller bilde her").font(AppTypography.body.weight(.medium))
                Text("eller velg fra Macen").font(AppTypography.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Velg filer …", action: onChoose)
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 112)
        .background(isTargeted || externallyTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isTargeted || externallyTargeted ? Color.accentColor : Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: isTargeted || externallyTargeted ? 2 : 1, dash: [6, 4]))
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder var body: some View {
        if acceptsDrop {
            content.onDrop(of: fileDropTypeIdentifiers, isTargeted: $isTargeted) { providers in
                guard !providers.isEmpty else { return false }
                loadDroppedFiles(providers, completion: onDrop)
                return true
            }
        } else {
            content
        }
    }
}

struct CustomerListView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editing: ContactEditing?
    @State private var customerSearch = ""
    @State private var supplierSearch = ""
    @State private var filter = ContactFilter.all
    init(filter: ContactFilter = .all) { _filter = State(initialValue: filter) }
    private var customers: [Customer] {
        store.state.customers.filter { customerSearch.isEmpty || "\($0.name) \($0.organizationNumber) \($0.email) \($0.phone)".localizedCaseInsensitiveContains(customerSearch) }.sorted { $0.name < $1.name }
    }
    private var suppliers: [Supplier] {
        store.state.suppliers.filter { supplierSearch.isEmpty || "\($0.name) \($0.organizationNumber) \($0.email) \($0.phone)".localizedCaseInsensitiveContains(supplierSearch) }.sorted { $0.name < $1.name }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(filter == .all ? "Alle kontakter" : (filter == .customers ? "Kunder" : "Leverandører"))
                        .font(.system(size: 27, weight: .bold))
                    Picker("Kontakter", selection: $filter) {
                        Text("Alle kontakter").tag(ContactFilter.all)
                        Text("Kunder").tag(ContactFilter.customers)
                        Text("Leverandører").tag(ContactFilter.suppliers)
                    }.pickerStyle(.segmented).frame(maxWidth: 520)
                }
                if filter != .suppliers { VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        SectionTitle(title: "Kunder", subtitle: "Endringer gjelder nye utstedelser. Utstedte dokumenter beholder sine kundeopplysninger.")
                        Spacer()
                        Button { editing = .customer(Customer()) } label: { Label("Ny kunde", systemImage: "plus") }.buttonStyle(.borderedProminent)
                    }
                    TextField("Søk etter navn, organisasjonsnummer, e-post eller telefon", text: $customerSearch).textFieldStyle(.roundedBorder)
                    if customers.isEmpty {
                        EmptyPanel(title: "Ingen kunder", message: "Legg til en kunde for å lage en faktura.", symbol: "person.2")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(customers) { customer in
                                HStack(spacing: 16) {
                                    Image(systemName: "person.crop.circle").font(.title).foregroundStyle(.teal)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(customer.name).font(AppTypography.rowTitle)
                                        Text([customer.organizationNumber, customer.email, customer.phone].filter { !$0.isEmpty }.joined(separator: " · ")).font(AppTypography.body).foregroundStyle(.secondary)
                                        Text([customer.address, "\(customer.postalCode) \(customer.city)"].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: ", ")).font(AppTypography.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Rediger") { editing = .customer(customer) }
                                }.padding(.vertical, 12)
                                if customer.id != customers.last?.id { Divider() }
                            }
                        }.padding(.horizontal, 14).background(.background, in: RoundedRectangle(cornerRadius: 12))
                    }
                } }

                if filter != .customers { VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        SectionTitle(title: "Leverandører", subtitle: "Lagre leverandørene dine én gang, så kan du velge dem når du registrerer et kjøp.")
                        Spacer()
                        Button { editing = .supplier(Supplier()) } label: { Label("Ny leverandør", systemImage: "plus") }.buttonStyle(.borderedProminent)
                    }
                    TextField("Søk etter navn, organisasjonsnummer, e-post eller telefon", text: $supplierSearch).textFieldStyle(.roundedBorder)
                    if suppliers.isEmpty {
                        EmptyPanel(title: "Ingen leverandører", message: "Legg til en leverandør for å finne den igjen når du registrerer kjøp.", symbol: "shippingbox")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(suppliers) { supplier in
                                HStack(spacing: 16) {
                                    Image(systemName: "shippingbox.circle").font(.title).foregroundStyle(.orange)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(supplier.name).font(AppTypography.rowTitle)
                                        Text([supplier.organizationNumber, supplier.email, supplier.phone].filter { !$0.isEmpty }.joined(separator: " · ")).font(AppTypography.body).foregroundStyle(.secondary)
                                        Text([supplier.address, "\(supplier.postalCode) \(supplier.city)"].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: ", ")).font(AppTypography.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Rediger") { editing = .supplier(supplier) }
                                }.padding(.vertical, 12)
                                if supplier.id != suppliers.last?.id { Divider() }
                            }
                        }.padding(.horizontal, 14).background(.background, in: RoundedRectangle(cornerRadius: 12))
                    }
                } }
            }
        }.padding(28).sheet(item: $editing) { item in
            switch item {
            case .customer(let customer): CustomerEditor(customer: customer)
            case .supplier(let supplier): SupplierEditor(supplier: supplier)
            }
        }
    }
}

enum ContactFilter: Hashable { case all, customers, suppliers }

private enum ContactEditing: Identifiable {
    case customer(Customer)
    case supplier(Supplier)
    var id: UUID {
        switch self {
        case .customer(let value): return value.id
        case .supplier(let value): return value.id
        }
    }
}

struct CustomerEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var customer: Customer
    @State private var error: String?
    init(customer: Customer) { _customer = State(initialValue: customer) }
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Kundeopplysninger", subtitle: "Navn og postadresse brukes på fakturaen. Organisasjonsnummer er valgfritt for privatkunder.")
            Form {
                Section("Identitet") {
                    TextField("Navn", text: $customer.name)
                    TextField("Organisasjonsnummer (9 siffer, valgfritt)", text: $customer.organizationNumber)
                }
                Section("Kontakt og adresse") {
                    TextField("Adresse", text: $customer.address)
                    TextField("Postnummer", text: $customer.postalCode)
                    TextField("Poststed", text: $customer.city)
                    TextField("E-post (valgfritt)", text: $customer.email)
                    TextField("Telefon (valgfritt)", text: $customer.phone)
                }
                editorError(error)
            }.formStyle(.grouped)
            editorFooter(cancel: { dismiss() }, saveTitle: "Lagre kunde", save: {
                if store.perform({ try LedgerEngine.saveCustomer(customer, state: &$0) }) { dismiss() }
                else { error = store.errorMessage; store.errorMessage = nil }
            })
        }.frame(width: 590, height: 570)
    }
}

private struct SupplierEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var supplier: Supplier
    @State private var error: String?
    init(supplier: Supplier) { _supplier = State(initialValue: supplier) }
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Leverandøropplysninger", subtitle: "Opplysningene kan velges når du registrerer et kjøp.")
            Form {
                Section("Identitet") {
                    TextField("Navn", text: $supplier.name)
                    TextField("Organisasjonsnummer eller leverandør-ID (valgfritt)", text: $supplier.organizationNumber)
                }
                Section("Kontakt og adresse") {
                    TextField("Adresse (valgfritt)", text: $supplier.address)
                    TextField("Postnummer", text: $supplier.postalCode)
                    TextField("Poststed", text: $supplier.city)
                    TextField("E-post (valgfritt)", text: $supplier.email)
                    TextField("Telefon (valgfritt)", text: $supplier.phone)
                }
                editorError(error)
            }.formStyle(.grouped)
            editorFooter(cancel: { dismiss() }, saveTitle: "Lagre leverandør", save: {
                if store.perform({ try LedgerEngine.saveSupplier(supplier, state: &$0) }) { dismiss() }
                else { error = store.errorMessage; store.errorMessage = nil }
            })
        }.frame(width: 590, height: 570)
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let symbol: String
    let content: Content

    init(title: String, symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(title, systemImage: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
            Divider()
            content.font(.system(size: 14))
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppSurface.border))
    }
}

private func settingsField(_ title: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 7) {
        Text(LocalizedStringKey(title)).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
        TextField("", text: text).accessibilityLabel(LocalizedStringKey(title))
            .textFieldStyle(.roundedBorder).controlSize(.large)
    }
}

struct CompanySettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var company = Company()
    @State private var enabled = false
    @State private var registered = false
    @State private var registrationDate = ""
    @State private var annualReportingAllowed = false
    @State private var reminderStartOn = DateOnly.today
    @State private var filesAMelding = false
    @State private var paysEmployerContribution = false
    @State private var enkFilesAnnualAccounts = false
    @State private var loaded = false
    @State private var loadedProfileID: UUID?
    @State private var error: String?
    @State private var saved = false
    @State private var logoDropTarget = false
    private var hasUnsavedChanges: Bool {
        company != store.state.company || enabled != store.state.vatSettings.enabled || registered != store.state.vatSettings.registered || registrationDate != store.state.vatSettings.registrationDate || annualReportingAllowed != store.state.vatSettings.annualReportingAllowed || reminderStartOn != store.state.reminderSettings.startOn || filesAMelding != store.state.reminderSettings.filesAMelding || paysEmployerContribution != store.state.reminderSettings.paysEmployerContribution || enkFilesAnnualAccounts != store.state.reminderSettings.enkFilesAnnualAccounts
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsCard(title: "Firma på faktura", symbol: "building.2") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Selskapsform", selection: Binding(
                            get: { company.selectedBusinessForm },
                            set: { company.businessForm = $0 }
                        )) {
                            Text("ENK · Enkeltpersonforetak").tag(BusinessForm.enk)
                            Text("AS · Aksjeselskap").tag(BusinessForm.asCompany)
                        }.pickerStyle(.segmented)
                        Text("Kontoplanen i appen viser kontoer som passer til valgt selskapsform. NS 4102 har også kontoer som brukes av begge.")
                            .font(AppTypography.caption).foregroundStyle(.secondary)
                        HStack(spacing: 14) {
                            if let path = company.logoPath, let url = store.attachmentURL(path), let image = NSImage(contentsOf: url) {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: 96, height: 64)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                            } else {
                                Image(systemName: "photo").font(.title).foregroundStyle(.secondary)
                                    .frame(width: 96, height: 64).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Logo") .font(AppTypography.rowTitle)
                                Text("Dra en bildefil hit, eller velg en fil. Logoen lagres lokalt og vises på nye fakturaer.")
                                    .font(AppTypography.caption).foregroundStyle(.secondary)
                                HStack {
                                    Button("Velg logo …") { chooseLogo() }
                                    if company.logoPath != nil { Button("Fjern logo") { company.logoPath = nil } }
                                }
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(logoDropTarget ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5])).foregroundStyle(.secondary.opacity(0.5)))
                        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $logoDropTarget) { providers in
                            loadDroppedFiles(providers) { urls in
                                let imported = store.importAttachments(from: urls, imagesOnly: true)
                                if let first = imported.first { company.logoPath = first }
                            }
                            return true
                        }
                        settingsField("Foretaksnavn", text: $company.name)
                        HStack {
                            settingsField("Organisasjonsnummer (9 siffer)", text: $company.organizationNumber)
                            settingsField("Bankkonto (11 siffer)", text: $company.bankAccount)
                        }
                        settingsField("Adresse", text: $company.address)
                        HStack { settingsField("Postnummer", text: $company.postalCode); settingsField("Poststed", text: $company.city) }
                        settingsField("E-post", text: $company.email)
                        Toggle("Registrert i Foretaksregisteret", isOn: $company.registeredInForetaksregisteret)
                        Text("Firmaopplysningene kopieres til fakturaen ved utstedelse. Allerede utstedte dokumenter beholder sine opprinnelige opplysninger.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                    }
                }
                SettingsCard(title: "MVA-oppsett", symbol: "percent") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Virksomheten er registrert i Merverdiavgiftsregisteret", isOn: $registered)
                        Text("Ikke huk av hvis virksomheten ikke er registrert. Huk av bare når registreringen er bekreftet hos Skatteetaten.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                        if registered {
                            DateEntry(title: "Registrering gjelder fra", value: $registrationDate)
                            Text("Når registreringen er bekreftet og datoen er gyldig, aktiveres MVA-funksjonene når du lagrer innstillingene.")
                                .font(AppTypography.body).foregroundStyle(.secondary)
                        }
                        Text("Da kan du bruke støttede norske MVA-koder og klargjøre tall for manuell innlevering. Kontroller at oppsett og satser passer virksomheten.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                        if enabled && registered {
                            Toggle("Årstermin er innvilget for virksomheten", isOn: $annualReportingAllowed)
                            Text("Velg årstermin bare dersom virksomheten har tillatelse. MVA-ready omfatter et begrenset sett koder; spesialtilfeller må vurderes utenfor appen.")
                                .font(AppTypography.body).foregroundStyle(.secondary)
                        }
                        Label("Intern godkjenning i appen er ikke innlevering til Skatteetaten.", systemImage: "info.circle")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                    }
                }
                SettingsCard(title: "Frister og påminnelser", symbol: "calendar") {
                    VStack(alignment: .leading, spacing: 12) {
                        DateEntry(title: "Vis frister fra", value: $reminderStartOn)
                        Text("Sett datoen da du begynner å bruke Mini Regnskap. Tidligere perioder skjules bare i appen; pliktene forsvinner ikke.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                        Toggle("Virksomheten skal levere a-melding", isOn: $filesAMelding)
                        if filesAMelding {
                            Toggle("Virksomheten betaler arbeidsgiveravgift", isOn: $paysEmployerContribution)
                        }
                        if company.selectedBusinessForm == .enk {
                            Toggle("ENK-et skal levere årsregnskap", isOn: $enkFilesAnnualAccounts)
                        }
                        Text("AS får påminnelse om aksjonærregisteroppgave og årsregnskap. Alle foretak får skattemelding. MVA-frister vises når registrering og dato er bekreftet. Lønnstrekk fra 2026 har frist etter faktisk utbetalingsdato og beregnes ikke uten lønnsdata.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                    }
                }
                editorError(error)
                HStack {
                    Button("Lagre innstillinger") { save() }.buttonStyle(.borderedProminent)
                    if hasUnsavedChanges { Label("Ulagrede endringer", systemImage: "pencil.circle").foregroundStyle(.orange).font(AppTypography.body) }
                    else if saved { Label("Lagret lokalt", systemImage: "checkmark.circle.fill").foregroundStyle(.teal).font(AppTypography.body) }
                    Spacer()
                }
            }.padding(.vertical, 5)
        }.onChange(of: enabled) { _, value in if !value { annualReportingAllowed = false } }
        .onChange(of: registered) { _, value in
            enabled = value && DateOnly.isValid(registrationDate)
            if !value { annualReportingAllowed = false }
        }
        .onChange(of: registrationDate) { _, value in
            enabled = registered && DateOnly.isValid(value)
        }
        .onChange(of: filesAMelding) { _, value in if !value { paysEmployerContribution = false } }
        .onAppear { loadFromStore() }
        .onChange(of: store.activeCompanyProfileID) { _, _ in loadFromStore() }
    }

    private func loadFromStore() {
            guard !loaded || loadedProfileID != store.activeCompanyProfileID else { return }
            company = store.state.company; enabled = store.state.vatSettings.enabled; registered = store.state.vatSettings.registered
            registrationDate = store.state.vatSettings.registrationDate; annualReportingAllowed = store.state.vatSettings.annualReportingAllowed
            reminderStartOn = store.state.reminderSettings.startOn
            filesAMelding = store.state.reminderSettings.filesAMelding
            paysEmployerContribution = store.state.reminderSettings.paysEmployerContribution
            enkFilesAnnualAccounts = store.state.reminderSettings.enkFilesAnnualAccounts
            loaded = true
            loadedProfileID = store.activeCompanyProfileID
    }
    private func save() {
        saved = false; error = nil
        if store.perform({ state in
            try LedgerEngine.saveCompany(company, state: &state)
            state.vatSettings.enabled = registered && DateOnly.isValid(registrationDate)
            state.vatSettings.registered = registered
            state.vatSettings.registrationDate = registrationDate
            state.vatSettings.annualReportingAllowed = annualReportingAllowed
            state.reminderSettings.startOn = reminderStartOn
            state.reminderSettings.filesAMelding = filesAMelding
            state.reminderSettings.paysEmployerContribution = filesAMelding && paysEmployerContribution
            state.reminderSettings.enkFilesAnnualAccounts = enkFilesAnnualAccounts
        }) { saved = true } else { error = store.errorMessage; store.errorMessage = nil }
    }

    private func chooseLogo() {
        let panel = NSOpenPanel()
        panel.title = "Velg firmalogo"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        let imported = store.importAttachments(from: panel.urls, imagesOnly: true)
        if let first = imported.first { company.logoPath = first }
    }
}

struct AccountsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var newAccount = false
    @State private var selectedAccount: Account?
    @State private var showOnlyUsed = true

    private var usedCodes: Set<String> {
        Set(store.state.journal.flatMap { $0.postings.map(\.account) })
            .union(store.state.openingBalances.filter { $0.amountOre != 0 }.map(\.account))
            .union(store.state.company.effectiveBankAccounts.map(\.accountCode))
    }

    private func visibleAccounts(in category: AccountCategory) -> [Account] {
        let accounts = store.accounts(category: category)
        return showOnlyUsed && !usedCodes.isEmpty
            ? accounts.filter { usedCodes.contains($0.code) }
            : accounts
    }

    private var visibleAccountCount: Int {
        AccountCategory.allCases.reduce(0) { $0 + visibleAccounts(in: $1).count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Regnskapskontoer").font(.title3.bold())
                Spacer()
                Button { newAccount = true } label: { Label("Ny konto", systemImage: "plus") }
            }
            Text("Betalingskontoen viser hvor pengene går. Regnskapskontoen viser hva føringen gjelder. Bruk Privatuttak og Privatinnskudd for bevegelser mellom deg og virksomheten.")
                .font(AppTypography.body).foregroundStyle(.secondary)
            HStack {
                Text("\(visibleAccountCount) kontoer")
                    .font(AppTypography.caption).foregroundStyle(.secondary)
                Spacer()
                Picker("Vis", selection: $showOnlyUsed) {
                    Text("I bruk").tag(true)
                    Text("Alle registrerte").tag(false)
                }.pickerStyle(.segmented).frame(width: 280)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if visibleAccountCount == 0 {
                        Text("Ingen regnskapskontoer er registrert for dette firmaet.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                            .padding(20)
                    }
                    ForEach(AccountCategory.allCases, id: \.self) { category in
                        let accounts = visibleAccounts(in: category)
                        if !accounts.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Text(categoryName(category)).font(.headline)
                                    Spacer()
                                    Text("\(accounts.count)").font(AppTypography.caption).foregroundStyle(.secondary)
                                }.padding(.bottom, 8)
                                ForEach(accounts) { account in
                                    Button { selectedAccount = account } label: {
                                        HStack(spacing: 14) {
                                            Text(account.code).monospacedDigit().fontWeight(.medium)
                                                .frame(width: 90, alignment: .leading)
                                            Text(accountDisplayName(account, companyName: store.state.company.name,
                                                                    bankAccount: store.state.company.bankAccount))
                                            Spacer()
                                            if account.payment { Label("Betalingskonto", systemImage: "building.columns").font(AppTypography.caption).foregroundStyle(.teal) }
                                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                        }.padding(.vertical, 9).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }.frame(minHeight: 420)
            Text("Kontonummer beholdes når de er opprettet. Velg en eksisterende inntekts- eller kostnadskonto, eller legg til en ny konto ved behov.")
                .font(AppTypography.caption).foregroundStyle(.secondary)
        }.sheet(isPresented: $newAccount) { NewAccountEditor() }
            .sheet(item: $selectedAccount) { AccountActivityView(account: $0) }
    }
}

private struct AccountActivityView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State private var selectedYear = Int(DateOnly.today.prefix(4)) ?? 2026
    @State private var selectedEntry: JournalEntry?

    private var years: [Int] {
        Set(store.state.journal.compactMap { Int($0.date.prefix(4)) } +
            store.state.openingBalances.compactMap { Int($0.date.prefix(4)) } + [selectedYear])
            .sorted(by: >)
    }

    private var openingOre: Int64 {
        let start = "\(selectedYear)-01-01"
        let end = "\(selectedYear)-12-31"
        let isBalanceSheet = account.code.hasPrefix("1") || account.code.hasPrefix("2") ||
            account.category == .asset || account.category == .liability || account.category == .equity
        guard isBalanceSheet else { return 0 }
        // Use the same migration cutoff as ReportingEngine's Hovedbok so the
        // account drilldown and exported annual report show identical balances.
        let opening = store.state.openingBalances.filter {
            $0.account == account.code && $0.date <= end
        }.reduce(Int64(0)) { $0 + $1.amountOre }
        let earlier = store.state.journal.filter { $0.date < start }
            .flatMap(\.postings).filter { $0.account == account.code }
            .reduce(Int64(0)) { $0 + $1.amountOre }
        return opening + earlier
    }

    private var entries: [(entry: JournalEntry, movement: Int64, balance: Int64)] {
        let year = String(selectedYear)
        var running = openingOre
        return store.state.journal.filter { $0.date.hasPrefix(year) && $0.postings.contains { $0.account == account.code } }
            .sorted { $0.date == $1.date ? $0.number < $1.number : $0.date < $1.date }
            .map { entry in
                let movement = entry.postings.filter { $0.account == account.code }.reduce(Int64(0)) { $0 + $1.amountOre }
                running += movement
                return (entry: entry, movement: movement, balance: running)
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(account.code) · \(account.name)").font(.title2.bold())
                    Text("Posteringer på denne regnskapskontoen").font(AppTypography.body).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Lukk") { dismiss() }
            }
            HStack {
                Picker("Regnskapsår", selection: $selectedYear) {
                    ForEach(years, id: \.self) { year in Text(String(year)).tag(year) }
                }.frame(width: 210)
                Spacer()
                Text("\(entries.count) bilag").font(AppTypography.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("Inngående saldo").fontWeight(.medium)
                Spacer()
                Text(Money.format(openingOre)).monospacedDigit()
            }.padding(14).background(AppSurface.card, in: RoundedRectangle(cornerRadius: 10))
            ScrollView {
                let rows = entries
                LazyVStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { index in
                        let item = rows[index]
                        Button { selectedEntry = item.entry } label: {
                            HStack(spacing: 12) {
                                AppDateText(value: item.entry.date).frame(width: 95, alignment: .leading)
                                Text("#\(item.entry.number)").monospacedDigit().frame(width: 65, alignment: .leading)
                                Text(item.entry.memo).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                Text(Money.format(item.movement)).monospacedDigit().frame(width: 125, alignment: .trailing)
                                Text(Money.format(item.balance)).monospacedDigit().foregroundStyle(.secondary).frame(width: 125, alignment: .trailing)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 11).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    if entries.isEmpty {
                        Text("Ingen posteringer på denne kontoen i \(selectedYear).")
                            .font(AppTypography.body).foregroundStyle(.secondary).padding(24)
                    }
                }
            }
            HStack {
                Text("Utgående saldo").fontWeight(.semibold)
                Spacer()
                Text(Money.format(entries.last?.balance ?? openingOre)).monospacedDigit().fontWeight(.semibold)
            }.padding(14).background(AppSurface.card, in: RoundedRectangle(cornerRadius: 10))
        }.padding(24).frame(minWidth: 830, idealWidth: 970, minHeight: 560, idealHeight: 700)
            .sheet(item: $selectedEntry) { JournalEntryDetail(entry: $0) }
    }
}

private struct NewAccountEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var name = ""
    @State private var category = AccountCategory.expense
    @State private var payment = false
    @State private var error: String?
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Ny regnskapskonto", subtitle: "Opprett bare kontoer du har behov for. Kontonummer må være unikt.")
            Form {
                TextField("Kontonummer (f.eks. 1921 eller 1920:10007)", text: $code)
                TextField("Kontonavn", text: $name)
                Picker("Kontogruppe", selection: $category) { ForEach(AccountCategory.allCases, id: \.self) { Text(categoryName($0)).tag($0) } }
                Toggle("Bruk som betalingskonto", isOn: $payment).disabled(category != .asset)
                editorError(error)
            }.formStyle(.grouped)
            editorFooter(cancel: { dismiss() }, saveTitle: "Opprett konto", save: {
                let account = Account(code: code, name: name, category: category, payment: payment && category == .asset)
                if store.perform({ try LedgerEngine.addAccount(account, state: &$0) }) { dismiss() }
                else { error = store.errorMessage; store.errorMessage = nil }
            })
        }.frame(width: 540, height: 390)
    }
}

func categoryName(_ category: AccountCategory) -> String {
    switch category {
    case .asset: return "Eiendeler"
    case .liability: return "Gjeld"
    case .equity: return "Egenkapital og privat"
    case .income: return "Inntekter"
    case .expense: return "Kostnader"
    }
}

struct ManualEntryEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var kind = ManualKind.expense
    @State private var date = DateOnly.today
    @State private var memo = ""
    @State private var reference = ""
    @State private var amount = ""
    @State private var account = "4000"
    @State private var paymentAccount = "1920"
    @State private var taxCode = VATCode.none
    @State private var didSuggestInitialVAT = false
    @State private var attachments: [String]
    @State private var selectedAttachment: String?
    @State private var error: String?
    @State private var confirm = false
    @State private var isFileDropTargeted = false

    init(attachmentPaths: [String] = []) {
        _attachments = State(initialValue: attachmentPaths)
        _selectedAttachment = State(initialValue: attachmentPaths.first)
    }

    private var choices: [Account] {
        switch kind {
        case .income: return store.accounts(category: .income)
        case .expense: return store.accounts(category: .expense)
        case .transfer: return store.paymentAccounts().filter { $0.code != paymentAccount }
        case .privateWithdrawal: return store.state.accounts.filter { $0.code == "2060" }
        case .privateDeposit: return store.state.accounts.filter { $0.code == "2055" }
        }
    }
    private var taxCodes: [VATCode] {
        kind == .income ? [.none, .output25, .output15, .output12] : [.none, .input25, .input15, .input12]
    }
    private var favoriteAccounts: [String] {
        kind == .income ? store.state.favoriteSalesAccounts : kind == .expense ? store.state.favoritePurchaseAccounts : []
    }
    private var favoriteAction: ((String) -> Void)? {
        switch kind {
        case .income: return { store.toggleFavoriteAccount($0, sales: true) }
        case .expense: return { store.toggleFavoriteAccount($0, sales: false) }
        default: return nil
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Nytt bilag", subtitle: "Registrer en faktisk inn- eller utbetaling. Fakturabetaling registreres på fakturaen.")
            HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    GroupBox("Hva gjelder føringen?") {
                        VStack(spacing: 13) {
                            Picker("Type", selection: $kind) {
                                Text("Kostnad / utbetaling").tag(ManualKind.expense)
                                Text("Inntekt / innbetaling").tag(ManualKind.income)
                                if store.state.company.selectedBusinessForm == .enk {
                                    Text("Privatuttak").tag(ManualKind.privateWithdrawal)
                                    Text("Privatinnskudd").tag(ManualKind.privateDeposit)
                                }
                                Text("Overføring mellom betalingskontoer").tag(ManualKind.transfer)
                            }
                            DateEntry(title: "Bilagsdato", value: $date)
                            TextField("Beskrivelse", text: $memo, axis: .vertical).lineLimit(1...4)
                            TextField("Referanse / leverandørens bilagsnummer (valgfritt)", text: $reference)
                            TextField("Beløp i NOK, inkludert eventuell MVA", text: $amount)
                        }.textFieldStyle(.roundedBorder).padding(12)
                    }
                    GroupBox("Konto og MVA") {
                        VStack(alignment: .leading, spacing: 13) {
                            AccountSearchField(title: kind == .transfer ? "Fra betalingskonto" : "Betalingskonto",
                                selection: $paymentAccount, accounts: store.paymentAccounts(),
                                bankAccount: store.state.company.bankAccount, companyName: store.state.company.name)
                            AccountSearchField(title: kind == .transfer ? "Til betalingskonto" : "Regnskapskonto",
                                selection: $account, accounts: choices, favorites: favoriteAccounts,
                                bankAccount: store.state.company.bankAccount, companyName: store.state.company.name,
                                onFavorite: favoriteAction)
                            if kind == .privateWithdrawal || kind == .privateDeposit {
                                Text("Privatuttak og privatinnskudd påvirker egenkapitalen, og er ikke inntekt eller kostnad.")
                                    .font(AppTypography.body).foregroundStyle(.secondary)
                            }
                            if store.state.vatSettings.enabled && (kind == .income || kind == .expense) {
                                Picker("MVA", selection: $taxCode) { ForEach(taxCodes, id: \.self) { Text(LocalizedStringKey($0.selectionLabel)).tag($0) } }
                                    .frame(maxWidth: 220, alignment: .leading)
                                Text("Beløpet over er bruttobeløpet. Appen beregner avgiftsgrunnlag og MVA etter valgt kode. Velg inngående MVA bare når du har dokumentert fradragsrett.")
                                    .font(AppTypography.body).foregroundStyle(.secondary)
                                if kind == .income && taxCode == .none {
                                    Label("Inntekten er ikke MVA-klassifisert. Dette kan blokkere intern kontroll av MVA-oppgjøret. Velg en støttet kode, eller avklar særtilfellet utenfor appen.", systemImage: "exclamationmark.triangle")
                                        .font(AppTypography.body).foregroundStyle(.orange)
                                }
                            }
                        }.padding(12)
                    }
                    GroupBox("Bilagsfiler") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(attachments, id: \.self) { path in
                                HStack {
                                    Button { selectedAttachment = path } label: { Label(store.attachmentDisplayName(path), systemImage: "paperclip") }
                                        .buttonStyle(.plain).foregroundStyle(selectedAttachment == path ? Color.accentColor : Color.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Button("Fjern fra dette bilaget") {
                                        attachments.removeAll { $0 == path }
                                        if selectedAttachment == path { selectedAttachment = attachments.first }
                                    }.font(AppTypography.caption)
                                }
                            }
                            FileDropZone(onChoose: {
                                let added = store.importAttachments()
                                attachments.append(contentsOf: added)
                                if let first = added.first { selectedAttachment = first }
                                if let message = store.errorMessage { error = message; store.errorMessage = nil }
                            }, onDrop: { _ in }, acceptsDrop: false, externallyTargeted: isFileDropTargeted)
                            Text("Dra PDF-er eller bilder hit. Filene kopieres til Macens lokale bilagsmappe; å fjerne et vedlegg kobler det fra dette bilagsutkastet.")
                                .font(AppTypography.caption).foregroundStyle(.secondary)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    editorError(error)
                }.padding(24)
            }
            .frame(minWidth: 580, maxWidth: .infinity, maxHeight: .infinity)
            if let selectedAttachment {
                AttachmentPreview(path: selectedAttachment, url: store.attachmentURL(selectedAttachment))
                    .frame(width: 390).frame(maxHeight: .infinity)
                    .padding(12)
            }
            }
            editorFooter(cancel: { dismiss() }, saveTitle: "Bokfør bilag …", save: {
                do {
                    var preview = store.state
                    _ = try LedgerEngine.postManual(input(), state: &preview)
                    confirm = true
                } catch { self.error = error.localizedDescription }
            })
        }.frame(width: selectedAttachment == nil ? 850 : 1240, height: 740)
            .onDrop(of: fileDropTypeIdentifiers, isTargeted: $isFileDropTargeted) { providers in
                guard !providers.isEmpty else { return false }
                loadDroppedFiles(providers) { urls in
                    let added = store.importAttachments(from: urls)
                    attachments.append(contentsOf: added)
                    if let first = added.first { selectedAttachment = first }
                    if added.isEmpty { error = store.errorMessage ?? "Fant ingen støttede PDF- eller bildefiler i slippet." }
                    else if let message = store.errorMessage { error = message }
                    store.errorMessage = nil
                }
                return true
            }
            .onAppear {
                guard !didSuggestInitialVAT else { return }
                didSuggestInitialVAT = true
                taxCode = suggestedTaxCode
            }
            .onChange(of: kind) { _, _ in resetAccount(); taxCode = suggestedTaxCode }
            .onChange(of: account) { _, _ in taxCode = suggestedTaxCode }
            .onChange(of: date) { oldDate, newDate in
                if VATSelectionPolicy.isAvailable(on: oldDate, settings: store.state.vatSettings) != VATSelectionPolicy.isAvailable(on: newDate, settings: store.state.vatSettings) {
                    taxCode = suggestedTaxCode
                }
            }
            .onChange(of: paymentAccount) { _, _ in if kind == .transfer { resetAccount() } }
            .confirmationDialog("Bokfør og lås bilaget?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Bokfør bilag") {
                    do {
                        let value = try input()
                        if store.perform({ _ = try LedgerEngine.postManual(value, state: &$0) }) { dismiss() }
                        else { error = store.errorMessage; store.errorMessage = nil }
                    } catch { self.error = error.localizedDescription }
                }
            } message: { Text("Bilaget får neste ledige bilagsnummer og kan ikke redigeres. Feil korrigeres med en separat tilbakeføring.") }
    }
    private var suggestedTaxCode: VATCode {
        guard kind == .income || kind == .expense else { return .none }
        return VATSelectionPolicy.defaultCode(for: store.state.accounts.first { $0.code == account }, on: date, settings: store.state.vatSettings)
    }
    private func resetAccount() {
        if !choices.contains(where: { $0.code == account }) {
            if kind == .income && !store.state.vatSettings.enabled && choices.contains(where: { $0.code == "3200" }) { account = "3200" }
            else { account = choices.first?.code ?? "" }
        }
    }
    private func input() throws -> ManualInput {
        var value = ManualInput()
        value.kind = kind; value.date = date; value.memo = memo; value.reference = reference
        value.amountOre = try Money.parse(amount); value.account = account; value.paymentAccount = paymentAccount
        value.attachmentPaths = attachments; value.taxCode = store.state.vatSettings.enabled && (kind == .income || kind == .expense) ? taxCode : .none
        guard value.amountOre > 0 else { throw FormError.message("Beløpet må være større enn null. Velg riktig type for inn- eller utbetaling.") }
        return value
    }
}

struct ReverseEntryEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let entry: JournalEntry
    @State private var date = DateOnly.today
    @State private var reason = ""
    @State private var error: String?
    @State private var confirm = false
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Tilbakefør bilag #\(entry.number)", subtitle: "Den opprinnelige føringen beholdes. En ny føring med motsatte beløp opprettes.")
            Form {
                Section("Opprinnelig føring") {
                    Text(entry.memo).font(AppTypography.rowTitle)
                    HStack(spacing: 5) {
                        AppDateText(value: entry.date)
                        Text("· \(sourceName(entry.source))")
                    }.foregroundStyle(.secondary)
                    ForEach(Array(entry.postings.enumerated()), id: \.offset) { _, posting in
                        HStack { Text(store.accountName(posting.account)); Spacer(); Text(Money.format(posting.amountOre)).monospacedDigit() }
                    }
                }
                Section("Tilbakeføring") {
                    DateEntry(title: "Dato", value: $date)
                    TextField("Begrunnelse", text: $reason, axis: .vertical).lineLimit(2...4)
                    if entry.source == .payment {
                        Text("Bruk dette for en feilregistrert betaling. En faktisk banktilbakebetaling til kunden registreres som en ny betaling med negativt beløp.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                    }
                }
                editorError(error)
            }.formStyle(.grouped)
            editorFooter(cancel: { dismiss() }, saveTitle: "Bokfør tilbakeføring …", save: {
                do {
                    var preview = store.state
                    _ = try LedgerEngine.reverseEntry(id: entry.id, on: date, reason: reason, state: &preview)
                    confirm = true
                } catch { self.error = error.localizedDescription }
            })
        }.frame(width: 640, height: 600)
            .confirmationDialog("Bokfør tilbakeføringen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Bokfør tilbakeføring", role: .destructive) {
                    if store.perform({ _ = try LedgerEngine.reverseEntry(id: entry.id, on: date, reason: reason, state: &$0) }) { dismiss() }
                    else { error = store.errorMessage; store.errorMessage = nil }
                }
            } message: { Text("Appen oppretter et nytt låst bilag som viser til bilag #\(entry.number). Kontroller dato og begrunnelse.") }
    }
}
