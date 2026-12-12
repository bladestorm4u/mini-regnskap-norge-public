import Foundation
import AppKit
import MiniRegnskapCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct InvoiceListView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @State private var selectedID: UUID?
    @State private var search = ""
    @State private var filter = 0

    private var drafts: [InvoiceDraft] {
        guard filter != 2 else { return [] }
        return store.state.drafts.filter { draft in
            search.isEmpty || customerName(draft).localizedCaseInsensitiveContains(search) || draft.reference.localizedCaseInsensitiveContains(search)
        }
    }
    private var documents: [SalesDocument] {
        guard filter != 1 else { return [] }
        return store.state.documents.filter { document in
            (search.isEmpty || "\(document.number) \(document.buyer.name) \(document.reference)".localizedCaseInsensitiveContains(search))
        }.sorted { $0.number > $1.number }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                SectionTitle(title: "Fakturaer", subtitle: "Utkast kan endres. Utstedte fakturaer og kreditnotaer er låst.")
                Button { openDraft(InvoiceDraft()) } label: { Label("Ny faktura", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
            }
            DocumentInboxView(kind: .sale, process: startQueuedSale)
            HStack {
                TextField("Søk etter kunde, nummer eller referanse", text: $search).textFieldStyle(.roundedBorder)
                Picker("Vis", selection: $filter) {
                    Text("Alle").tag(0); Text(LocalizedStringKey("Utkast · flertall")).tag(1); Text("Utstedt").tag(2)
                }.frame(width: 160)
            }
            HSplitView {
                List(selection: $selectedID) {
                    if !drafts.isEmpty {
                        Section(LocalizedStringKey("Utkast · flertall")) {
                            ForEach(drafts) { draft in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(customerName(draft)).font(AppTypography.rowTitle)
                                    HStack { Text("Utkast · uten nummer"); Spacer(); AppDateText(value: draft.dueDate) }
                                        .font(AppTypography.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, 5).tag(draft.id)
                            }
                        }
                    }
                    if !documents.isEmpty {
                        Section("Utstedt") {
                            ForEach(documents) { document in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text("\(document.kind == .invoice ? "Faktura" : "Kreditnota") \(document.number)").font(AppTypography.rowTitle)
                                        Spacer()
                                        if document.kind == .creditNote { Image(systemName: "arrow.uturn.backward").foregroundStyle(.secondary) }
                                    }
                                    Text(document.buyer.name).lineLimit(1)
                                    HStack {
                                        AppDateText(value: document.issuedOn)
                                        Spacer()
                                        Text(Money.format(document.totalOre)).monospacedDigit()
                                    }.font(AppTypography.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, 5).tag(document.id)
                            }
                        }
                    }
                }.listStyle(.inset).frame(minWidth: 270, idealWidth: 320, maxWidth: 380)
                Group {
                    if let document = store.state.documents.first(where: { $0.id == selectedID }) {
                        IssuedDocumentDetail(document: document)
                    } else if let draft = store.state.drafts.first(where: { $0.id == selectedID }) {
                        VStack(alignment: .leading, spacing: 18) {
                            Label(LocalizedStringKey("Utkast · entall"), systemImage: "pencil.and.outline").font(.title2.bold())
                            Text(customerName(draft)).font(AppTypography.rowTitle)
                            HStack(spacing: 5) {
                                Text("\(draft.lines.count) linje(r) · forfall")
                                AppDateText(value: draft.dueDate)
                            }.foregroundStyle(.secondary)
                            Text("Fakturanummer tildeles først ved utstedelse. Kunde- og firmaopplysninger kopieres og låses da sammen med innholdet.").foregroundStyle(.secondary)
                            Button("Åpne utkast") { openDraft(draft) }.buttonStyle(.borderedProminent)
                            Spacer()
                        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    } else {
                        EmptyPanel(title: documents.isEmpty && drafts.isEmpty ? "Ingen fakturaer ennå" : "Velg en faktura", message: "Opprett et utkast eller velg et dokument i listen.", symbol: "doc.text")
                    }
                }.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
        }.padding(28)
    }

    private func startQueuedSale(_ item: InboxDocument) {
        var draft: InvoiceDraft?
        if store.perform({ draft = try DocumentInboxEngine.startSale(item.id, in: &$0) }), let draft {
            openDraft(draft)
        }
    }

    private func openDraft(_ draft: InvoiceDraft) {
        store.prepareInvoiceDraftWindow(draft)
        openWindow(id: "invoice-draft", value: draft.id)
    }

    private func customerName(_ draft: InvoiceDraft) -> String {
        store.state.customers.first { $0.id == draft.customerID }?.name ?? "Kunde er ikke valgt"
    }
}

private struct EditableInvoiceLine: Identifiable {
    var id: UUID
    var description: String
    var quantity: String
    var unit: String
    var price: String
    var discount: String
    var account: String
    var taxCode: VATCode
    init(_ line: InvoiceLine = InvoiceLine()) {
        id = line.id; description = line.description; quantity = AppStore.quantityText(line.quantity)
        unit = line.unit; price = AppStore.moneyInput(line.unitPriceOre); account = line.revenueAccount; taxCode = line.taxCode
        discount = AppStore.moneyInput(Int64(line.discountBasisPoints))
    }
    func value() throws -> InvoiceLine {
        var line = InvoiceLine()
        line.id = id; line.description = description; line.quantity = try AppStore.quantity(quantity)
        line.unit = unit; line.unitPriceOre = try Money.parse(price); line.revenueAccount = account; line.taxCode = taxCode
        let basisPoints = try Money.parse(discount)
        guard (0...10000).contains(basisPoints) else { throw LedgerError("Rabatten må være mellom 0 og 100 prosent.") }
        line.discountBasisPoints = Int(basisPoints)
        return line
    }
}

struct DraftEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    private let draftID: UUID
    private let pdfTemplate: Int
    private let pdfLanguage: String
    @State private var customerID: UUID?
    @State private var pendingNewCustomerID: UUID?
    @State private var invoiceDate: String
    @State private var deliveryPlace: String
    @State private var dueDate: String
    @State private var reference: String
    @State private var note: String
    @State private var lines: [EditableInvoiceLine]
    @State private var attachments: [String]
    @State private var selectedAttachment: String?
    @State private var error: String?
    @State private var confirmIssue = false
    @State private var confirmDelete = false
    @State private var activeSheet: DraftEditorSheet?
    @State private var isFileDropTargeted = false

    init(draft: InvoiceDraft) {
        draftID = draft.id
        pdfTemplate=draft.pdfTemplate;pdfLanguage=draft.pdfLanguage
        _customerID = State(initialValue: draft.customerID)
        _invoiceDate = State(initialValue: draft.invoiceDate)
        _deliveryPlace = State(initialValue: draft.deliveryPlace)
        _dueDate = State(initialValue: draft.dueDate)
        _reference = State(initialValue: draft.reference)
        _note = State(initialValue: draft.note)
        _lines = State(initialValue: draft.lines.map(EditableInvoiceLine.init))
        _attachments = State(initialValue: draft.attachmentPaths)
        _selectedAttachment = State(initialValue: draft.attachmentPaths.first)
    }

    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Fakturautkast", subtitle: "Beløp i NOK. Enhetsprisen er eksklusiv eventuell MVA.")
            HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    GroupBox("Kunde og levering") {
                        VStack(spacing: 12) {
                            HStack(spacing: 10) {
                                Picker("Kunde", selection: $customerID) {
                                    Text("Velg kunde").tag(UUID?.none)
                                    ForEach(store.state.customers.sorted { $0.name < $1.name }) { customer in Text(customer.name).tag(Optional(customer.id)) }
                                }
                                .frame(maxWidth: 430)
                                Button {
                                    let customer = Customer()
                                    pendingNewCustomerID = customer.id
                                    activeSheet = .customer(customer)
                                } label: {
                                    Label("Ny kunde", systemImage: "plus")
                                }
                            }
                            if store.state.customers.isEmpty {
                                Text("Opprett en kunde her eller under Kunder før du utsteder fakturaen.")
                                    .font(AppTypography.body).foregroundStyle(.secondary)
                            }
                            HStack { DateEntry(title: "Fakturadato", value: $invoiceDate); DateEntry(title: "Forfallsdato", value: $dueDate) }
                            TextField("Leveringssted / arbeidssted (ved behov)", text: $deliveryPlace)
                            Text("Oppgi faktisk leveringsadresse eller arbeidssted når det er relevant, særlig hvis det avviker fra kundens fakturaadresse. Kan utelates når leveringsstedet ikke har betydning for handelen.")
                                .font(AppTypography.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            TextField("Deres referanse / bestillingsreferanse", text: $reference)
                        }.textFieldStyle(.roundedBorder).padding(12)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Fakturalinjer").font(AppTypography.rowTitle)
                        ForEach($lines) { $line in
                            GroupBox {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(alignment: .top) {
                                        TextField("Beskrivelse av varen eller tjenesten", text: $line.description, axis: .vertical).lineLimit(1...4)
                                        Button(role: .destructive) { lines.removeAll { $0.id == line.id } } label: { Image(systemName: "trash") }
                                            .disabled(lines.count == 1).help("Fjern linjen")
                                    }
                                    HStack {
                                        labeledField("Antall", text: $line.quantity).frame(width: 95)
                                        labeledField("Enhet", text: $line.unit).frame(width: 85)
                                        labeledField("Enhetspris eks. MVA", text: $line.price).frame(width: 160)
                                        labeledField("Rabatt (%)", text: $line.discount).frame(width: 100)
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 5) {
                                            Text("Linjesum inkl. MVA").font(AppTypography.caption).foregroundStyle(.secondary)
                                            Text((try? line.value()).map { Money.format($0.grossTotalOre) } ?? "—").font(AppTypography.rowTitle).monospacedDigit()
                                        }
                                    }
                                    HStack(alignment: .top) {
                                        AccountSearchField(title: "Inntektskonto", selection: $line.account,
                                            accounts: store.salesAccounts(), favorites: store.state.favoriteSalesAccounts,
                                            onFavorite: { store.toggleFavoriteAccount($0, sales: true) })
                                            .onChange(of: line.account) { _, account in
                                                line.taxCode = VATSelectionPolicy.defaultCode(for: store.state.accounts.first { $0.code == account },
                                                    on: invoiceDate, settings: store.state.vatSettings)
                                            }
                                        if store.state.vatSettings.enabled {
                                            Picker("MVA", selection: $line.taxCode) {
                                                ForEach([VATCode.none, .output25, .output15, .output12], id: \.self) { code in Text(LocalizedStringKey(code.selectionLabel)).tag(code) }
                                            }.frame(width: 140)
                                        }
                                    }
                                    if store.state.vatSettings.enabled && line.taxCode == .none {
                                        Label("Denne inntektslinjen er ikke MVA-klassifisert. MVA-oppgjøret kan kreve korrigering før intern kontroll.", systemImage: "exclamationmark.triangle")
                                            .font(AppTypography.caption).foregroundStyle(.orange)
                                    }
                                }.padding(10)
                            }
                        }
                        HStack {
                            Button { lines.append(EditableInvoiceLine()) } label: { Label("Legg til linje", systemImage: "plus") }
                            Spacer()
                            if let total = previewTotal { Text("Sum inkl. MVA: \(Money.format(total))").font(.title3.bold()).monospacedDigit() }
                        }
                    }
                    GroupBox("Merknad og utstedelse") {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Merknad på PDF (valgfritt)", text: $note, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
                            Label("Ved utstedelse blir fakturaen bokført og låst. Rettelser gjøres med kreditnota.", systemImage: "lock")
                                .font(AppTypography.body).foregroundStyle(.secondary)
                        }.padding(12)
                    }
                    GroupBox("Vedlegg") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(attachments, id: \.self) { path in
                                HStack {
                                    Button { selectedAttachment = path } label: {
                                 Label(store.attachmentDisplayName(path), systemImage: "paperclip").lineLimit(1)
                                    }.buttonStyle(.plain).foregroundStyle(selectedAttachment == path ? Color.accentColor : Color.primary)
                                    Spacer()
                                    Button("Fjern") {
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
                            Text("Filene kopieres til Macens lokale bilagsmappe og lagres sammen med fakturautkastet. Dobbeltklikk eller bruk forhåndsvisningen for å lese dem.")
                                .font(AppTypography.caption).foregroundStyle(.secondary)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    editorError(error)
                }.padding(24)
            }
            .frame(minWidth: 600, idealWidth: 720, maxWidth: .infinity, maxHeight: .infinity)
            if let selectedAttachment {
                AttachmentPreview(path: selectedAttachment, url: store.attachmentURL(selectedAttachment))
                    .id(selectedAttachment)
                    .frame(minWidth: 300, idealWidth: 430, maxWidth: 760, maxHeight: .infinity)
                    .padding(12)
            }
            }
            Divider()
            HStack {
                if store.state.drafts.contains(where: { $0.id == draftID }) {
                    Button("Slett utkast", role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button("Avbryt") { dismiss() }.keyboardShortcut(.cancelAction)
                Button { preparePreview() } label: { Label("Forhåndsvis faktura", systemImage: "eye") }
                Button("Lagre utkast") { save(issue: false) }
                Button("Utsted faktura …") {
                    do {
                        var preview = store.state
                        let draft = try draftValue()
                        try LedgerEngine.saveDraft(draft, state: &preview)
                        _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: invoiceDate, state: &preview)
                        confirmIssue = true
                    } catch { self.error = error.localizedDescription }
                }.buttonStyle(.borderedProminent)
            }.padding(18)
        }
        .frame(minWidth: selectedAttachment == nil ? 860 : 1040,
               idealWidth: selectedAttachment == nil ? 980 : 1320,
               minHeight: 650, idealHeight: 820)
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
            .onDisappear { store.closeInvoiceDraftWindow(draftID) }
            .sheet(item: $activeSheet, onDismiss: selectCreatedCustomer) { sheet in
                switch sheet {
                case .customer(let customer):
                    CustomerEditor(customer: customer)
                case .preview(let data, let number):
                    InvoicePreviewSheet(data: data, number: number)
                }
            }
            .confirmationDialog("Utsted og lås fakturaen?", isPresented: $confirmIssue, titleVisibility: .visible) {
                Button("Utsted faktura") { save(issue: true) }
                Button("Avbryt", role: .cancel) {}
            } message: {
                Text("Fakturaen får neste ledige nummer, bokføres og kan ikke redigeres. Kontroller kunde, datoer, levering og alle linjer først.")
            }
            .confirmationDialog("Slett dette utkastet?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Slett utkast", role: .destructive) {
                    if store.perform({ try LedgerEngine.deleteDraft(id: draftID, state: &$0) }) { closeAfterConfirmation() } else { captureError() }
                }
            } message: { Text("Et utkast har ikke fakturanummer. Utstedte dokumenter berøres ikke.") }
    }

    private var previewTotal: Int64? {
        var total: Int64 = 0
        for item in lines {
            guard let line = try? item.value() else { return nil }
            let (value, overflow) = total.addingReportingOverflow(line.grossTotalOre)
            if overflow { return nil }; total = value
        }
        return total
    }
    private func selectCreatedCustomer() {
        if let id = pendingNewCustomerID, store.state.customers.contains(where: { $0.id == id }) {
            customerID = id
        }
        pendingNewCustomerID = nil
    }
    private func draftValue() throws -> InvoiceDraft {
        var draft = InvoiceDraft()
        draft.pdfTemplate=pdfTemplate;draft.pdfLanguage=pdfLanguage
        draft.id = draftID; draft.customerID = customerID; draft.invoiceDate = invoiceDate
        draft.deliveryDate = invoiceDate; draft.deliveryPlace = deliveryPlace
        draft.dueDate = dueDate; draft.reference = reference; draft.note = note; draft.lines = try lines.map { try $0.value() }; draft.attachmentPaths = attachments
        return draft
    }
    private func save(issue: Bool) {
        do {
            let draft = try draftValue()
            let succeeded = store.perform { state in
                try LedgerEngine.saveDraft(draft, state: &state)
                if issue { _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: invoiceDate, state: &state) }
            }
            if succeeded { closeAfterConfirmation() } else { captureError() }
        } catch { self.error = error.localizedDescription }
    }
    private func preparePreview() {
        do {
            var previewState = store.state
            let draft = try draftValue()
            try LedgerEngine.saveDraft(draft, state: &previewState)
            let document = try LedgerEngine.issueInvoice(draftID: draft.id, on: invoiceDate, state: &previewState)
            let logoURL = document.seller.logoPath.flatMap { store.attachmentURL($0) }
            let data = try InvoicePDF.data(for: document, logoURL: logoURL)
            activeSheet = .preview(data: data, number: document.number)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    private func captureError() { error = store.errorMessage; store.errorMessage = nil }
    private func closeAfterConfirmation() {
        // Dismiss only after the native confirmation dialog has completed its action.
        Task { @MainActor in
            await Task.yield()
            dismiss()
        }
    }
}

private enum DraftEditorSheet: Identifiable {
    case customer(Customer)
    case preview(data: Data, number: Int)

    var id: String {
        switch self {
        case .customer(let customer): return "customer-\(customer.id.uuidString)"
        case .preview(_, let number): return "preview-\(number)"
        }
    }
}

struct IssuedDocumentDetail: View {
    @EnvironmentObject private var store: AppStore
    let document: SalesDocument
    @State private var payment = false
    @State private var credit = false
    @State private var correction = false
    @State private var paymentToReverse: Payment?
    @State private var confirmPaymentReversal = false
    private var outstanding: Int64 { LedgerEngine.outstanding(invoiceID: document.id, state: store.state) }
    private var payments: [Payment] { store.state.payments.filter { $0.invoiceID == document.id }.sorted { $0.date > $1.date } }
    private var credits: [SalesDocument] { store.state.documents.filter { $0.originalInvoiceID == document.id }.sorted { $0.number < $1.number } }
    private var canCredit: Bool {
        document.kind == .invoice && document.lines.contains { $0.quantity > LedgerEngine.creditedQuantity(lineID: $0.id, invoiceID: document.id, state: store.state) }
    }
    private var canCorrect: Bool {
        canCredit && credits.isEmpty && payments.allSatisfy { LedgerEngine.isPaymentReversed($0, in: store.state) } &&
            (try? VATEngine.requireOpen(date: document.issuedOn, state: store.state)) != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(document.kind == .invoice ? "Faktura" : "Kreditnota") \(document.number)").font(.title.bold())
                        Label("Utstedt og låst", systemImage: "lock.fill").font(AppTypography.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.exportPDF(document) } label: { Label("Lagre PDF …", systemImage: "square.and.arrow.up") }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(document.buyer.name).font(AppTypography.rowTitle)
                    HStack(spacing: 5) {
                        Text("Fakturadato:")
                        AppDateText(value: document.issuedOn)
                        Text("· forfall")
                        AppDateText(value: document.dueOn)
                    }
                    if !document.deliveryPlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Text("Leveringssted: \(document.deliveryPlace)") }
                    if !document.reference.isEmpty { Text("Referanse: \(document.reference)") }
                    if let original = document.originalInvoiceNumber { Text("Gjelder faktura \(original)") }
                    if !document.reason.isEmpty { Text("Årsak: \(document.reason)") }
                }.font(AppTypography.body).foregroundStyle(.secondary).textSelection(.enabled)
                Divider()
                ForEach(document.lines) { line in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(line.description).font(AppTypography.rowTitle).textSelection(.enabled)
                        HStack {
                            Text("\(AppStore.quantityText(line.quantity)) \(line.unit) × \(Money.format(line.unitPriceOre)) eks. MVA")
                            Spacer()
                            Text(Money.format(line.grossTotalOre)).monospacedDigit()
                        }.font(AppTypography.body)
                        if line.taxCode != .none { Text(line.taxCode.label).font(AppTypography.caption).foregroundStyle(.secondary) }
                        if line.discountBasisPoints > 0 {
                            HStack { Text("Rabatt (%)"); Text(AppStore.moneyInput(Int64(line.discountBasisPoints))) }.font(AppTypography.caption).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                }
                VStack(spacing: 8) {
                    detailAmount("Sum eks. MVA", document.netTotalOre)
                    detailAmount("MVA", document.vatTotalOre)
                    detailAmount(document.kind == .invoice ? "Fakturabeløp" : "Kreditert beløp", document.totalOre, strong: true)
                    if document.kind == .invoice {
                        Divider()
                        detailAmount(outstanding < 0 ? "Kunden har til gode (negativ saldo)" : "Gjenstår å betale", outstanding, strong: true)
                    }
                }
                if !document.note.isEmpty { Text(document.note).font(AppTypography.body).textSelection(.enabled) }
                if !document.attachmentPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vedlegg").font(AppTypography.rowTitle)
                        ForEach(document.attachmentPaths, id: \.self) { path in
                            Button { store.openAttachment(path) } label: { Label(store.attachmentDisplayName(path), systemImage: "paperclip") }
                                .lineLimit(1)
                        }
                    }
                }
                if document.kind == .invoice {
                    HStack {
                        Button("Registrer betaling …") { payment = true }.buttonStyle(.borderedProminent).disabled(outstanding == 0)
                        Button("Korriger faktura …") { correction = true }.disabled(!canCorrect)
                        Button("Opprett kreditnota …") { credit = true }.disabled(!canCredit)
                    }
                    if !canCorrect && canCredit {
                        Text("Angre aktive betalinger før fakturaen korrigeres. Delvis krediterte eller låste fakturaer korrigeres med kreditnota.")
                            .font(AppTypography.caption).foregroundStyle(.secondary)
                    }
                    if !credits.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Kreditnotaer").font(AppTypography.rowTitle)
                            ForEach(credits) { item in
                                HStack {
                                    HStack(spacing: 5) {
                                        Text("Nr. \(item.number) ·")
                                        AppDateText(value: item.issuedOn)
                                    }
                                    Spacer()
                                    Text(Money.format(item.totalOre)).monospacedDigit()
                                    Button("PDF") { store.exportPDF(item) }
                                }.font(AppTypography.body)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Betalinger og tilbakebetalinger").font(AppTypography.rowTitle)
                        if payments.isEmpty { Text("Ingen betalinger registrert.").foregroundStyle(.secondary).font(AppTypography.body) }
                        ForEach(payments) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        AppDateText(value: item.date)
                                        Text("· \(store.accountName(item.account))")
                                    }
                                    if !item.reference.isEmpty { Text(item.reference).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                Text(Money.format(item.amountOre)).monospacedDigit()
                                if LedgerEngine.isPaymentReversed(item, in: store.state) {
                                    Label("Angret", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                                } else {
                                    Button("Angre betaling", role: .destructive) {
                                        paymentToReverse = item
                                        confirmPaymentReversal = true
                                    }
                                    .disabled((try? VATEngine.requireOpen(date: item.date, state: store.state)) == nil)
                                    .help("Angre registreringen og før fakturasaldoen tilbake til før betalingen.")
                                }
                            }.font(AppTypography.body)
                        }
                    }
                }
            }.padding(24)
        }
        .sheet(isPresented: $payment) { PaymentEditor(invoice: document) }
        .sheet(isPresented: $credit) { CreditEditor(invoice: document) }
        .sheet(isPresented: $correction) { CreditEditor(invoice: document, createsReplacementDraft: true) }
        .confirmationDialog("Angre registrert kundebetaling?", isPresented: $confirmPaymentReversal, titleVisibility: .visible) {
            Button("Angre betaling", role: .destructive) {
                guard let item = paymentToReverse else { return }
                _ = store.perform { _ = try LedgerEngine.reversePayment(paymentID: item.id, reason: "Feilregistrert kundebetaling", state: &$0) }
                paymentToReverse = nil
            }
            Button("Avbryt", role: .cancel) { paymentToReverse = nil }
        } message: {
            Text("Betalingskonto og kundefordring tilbakeføres på den opprinnelige betalingsdatoen. Betalingen beholdes i historikken. Deretter kan du registrere riktig dato og konto. En låst MVA-periode kan ikke endres.")
        }
    }
    private func detailAmount(_ title: String, _ amount: Int64, strong: Bool = false) -> some View {
        HStack { Text(title); Spacer(); Text(Money.format(amount)).monospacedDigit() }
            .font(strong ? .headline : .callout)
    }
}

struct AttachmentPreview: View {
    @EnvironmentObject private var store: AppStore
    let path: String
    let url: URL?
    @State private var zoom = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Forhåndsvisning", systemImage: "doc.viewfinder").font(AppTypography.rowTitle)
                Spacer()
                Button { zoom = max(0.5, zoom - 0.25) } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(.plain).help("Zoom ut").disabled(zoom <= 0.5)
                Text("\(Int((zoom * 100).rounded())) %").font(AppTypography.caption.monospacedDigit()).frame(minWidth: 42)
                Button { zoom = min(3.0, zoom + 0.25) } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(.plain).help("Zoom inn").disabled(zoom >= 3.0)
                Button("Tilpass til vinduet") { zoom = 1.0 }.buttonStyle(.plain).help("Tilpass til vinduet")
                if let url {
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(.plain).help("Åpne filen i et eget vindu")
                }
            }
            Text(store.attachmentDisplayName(path))
                .font(AppTypography.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            if let url, url.pathExtension.lowercased() == "pdf" {
                PDFPreview(url: url, zoom: $zoom)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else if let url, let image = NSImage(contentsOf: url) {
                GeometryReader { geometry in
                    ScrollView([.vertical, .horizontal]) {
                        Image(nsImage: image).resizable().scaledToFit()
                            .frame(width: max(geometry.size.width, geometry.size.width * zoom),
                                   height: max(geometry.size.height, geometry.size.height * zoom))
                    }
                }.background(.white).clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.questionmark").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Dokumentet kan ikke vises her.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct PDFPreview: NSViewRepresentable {
    let url: URL?
    let data: Data?
    @Binding var zoom: Double

    init(url: URL, zoom: Binding<Double> = .constant(1.0)) { self.url = url; data = nil; _zoom = zoom }
    init(data: Data, zoom: Binding<Double> = .constant(1.0)) { url = nil; self.data = data; _zoom = zoom }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var baseScale: CGFloat?
        var lastZoom = 1.0
    }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        if let url { view.document = PDFDocument(url: url) }
        else if let data { view.document = PDFDocument(data: data) }
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        let changedDocument: Bool
        if let url, view.document?.documentURL != url {
            view.document = PDFDocument(url: url); changedDocument = true
        } else if url == nil, view.document == nil, let data {
            view.document = PDFDocument(data: data); changedDocument = true
        } else { changedDocument = false }
        if changedDocument {
            context.coordinator.baseScale = nil
            context.coordinator.lastZoom = 1.0
            view.autoScales = true
        }
        guard abs(zoom - context.coordinator.lastZoom) > 0.001 || changedDocument else { return }
        if zoom == 1.0 {
            view.autoScales = true
            context.coordinator.baseScale = nil
        } else {
            let fitScale = context.coordinator.baseScale ?? view.scaleFactor
            context.coordinator.baseScale = fitScale
            view.autoScales = false
            view.scaleFactor = fitScale * CGFloat(zoom)
        }
        context.coordinator.lastZoom = zoom
    }
}

private struct InvoicePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let data: Data
    let number: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Forhåndsvisning av faktura").font(.title3.weight(.semibold))
                    Text("Fakturanummer \(String(number)) · utkast, ikke utstedt")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                    Text("Nummeret er foreløpig. Det reserveres først ved utstedelse.")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Label("Utkast · ikke utstedt", systemImage: "eye")
                    .font(AppTypography.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.10), in: Capsule())
                Button("Lukk") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            PDFPreview(data: data)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
        }
        .frame(width: 780, height: 900)
    }
}

private struct PaymentEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let invoice: SalesDocument
    @State private var date = DateOnly.today
    @State private var amount = ""
    @State private var account = "1920"
    @State private var reference = ""
    @State private var error: String?
    @State private var confirm = false
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Registrer betaling", subtitle: "Faktura \(invoice.number) · \(invoice.buyer.name)")
            Form {
                Section {
                    Text("Gjenstår: \(Money.format(LedgerEngine.outstanding(invoiceID: invoice.id, state: store.state)))").font(AppTypography.rowTitle)
                    DateEntry(title: "Betalingsdato", value: $date)
                    TextField("Beløp i NOK", text: $amount)
                    Text("Positivt beløp er innbetaling fra kunden. Negativt beløp er faktisk tilbakebetaling etter kreditnota, når kunden har et tilgodebeløp.").font(AppTypography.body).foregroundStyle(.secondary)
                    Label("Feilregistrerte betalinger kan angres fra fakturaen så lenge betalingsperioden ikke er låst.", systemImage: "info.circle")
                        .font(AppTypography.body).foregroundStyle(.secondary)
                    AccountSearchField(title: "Betalingskonto", selection: $account,
                        accounts: store.paymentAccounts(), bankAccount: store.state.company.bankAccount,
                        companyName: store.state.company.name)
                    Text("Velg 1920 når pengene faktisk står på firmaets bankkonto. PayPal/Vipps er egne oppgjørskontoer når pengene fortsatt ligger hos leverandøren; senere utbetaling og gebyr må føres og avstemmes separat.")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                    TextField("Bankreferanse (valgfritt)", text: $reference)
                }
                editorError(error)
            }.formStyle(.grouped)
            editorFooter(cancel: { dismiss() }, saveTitle: "Bokfør betaling …", save: {
                do {
                    var preview = store.state
                    _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: date, amountOre: Money.parse(amount), account: account, reference: reference, state: &preview)
                    confirm = true
                } catch { self.error = error.localizedDescription }
            })
        }.frame(width: 580, height: 540)
            .onAppear { amount = AppStore.moneyInput(LedgerEngine.outstanding(invoiceID: invoice.id, state: store.state)) }
            .confirmationDialog("Bokfør betalingen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Bokfør betaling") {
                    do {
                        let value = try Money.parse(amount)
                        if store.perform({ _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: date, amountOre: value, account: account, reference: reference, state: &$0) }) { dismiss() }
                        else { error = store.errorMessage; store.errorMessage = nil }
                    } catch { self.error = error.localizedDescription }
                }
            } message: { Text("Registrer bare betalinger som faktisk har skjedd. Føringen blir låst og kan korrigeres med tilbakeføring.") }
    }
}

private struct CreditQuantity: Identifiable {
    var id: UUID
    var description: String
    var remaining: Decimal
    var quantity = "0"
    var unit: String
}

private struct CreditEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    let invoice: SalesDocument
    var createsReplacementDraft = false
    @State private var date = DateOnly.today
    @State private var reason = ""
    @State private var quantities: [CreditQuantity] = []
    @State private var error: String?
    @State private var confirm = false
    var body: some View {
        VStack(spacing: 0) {
            editorHeader(createsReplacementDraft ? "Korriger faktura \(invoice.number)" : "Kreditnota fra faktura \(invoice.number)",
                         subtitle: createsReplacementDraft ? "Fakturaen krediteres i sin helhet. Et nytt utkast åpnes, slik at du kan rette opplysningene før ny utstedelse." : "Beskrivelse, pris og MVA-kode beholdes fra den opprinnelige fakturaen.")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        DateEntry(title: "Kreditnotadato", value: $date)
                        if !createsReplacementDraft {
                            Spacer(); Button("Krediter alt som gjenstår") { for index in quantities.indices { quantities[index].quantity = AppStore.quantityText(quantities[index].remaining) } }
                        }
                    }
                    TextField("Årsak til kreditering", text: $reason, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                    ForEach($quantities) { $item in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.description).font(AppTypography.rowTitle)
                                HStack {
                                    Text("Kan krediteres: \(AppStore.quantityText(item.remaining)) \(item.unit)").foregroundStyle(.secondary)
                                    Spacer()
                                    if !createsReplacementDraft { labeledField("Antall som krediteres", text: $item.quantity).frame(width: 170) }
                                }
                            }.padding(10)
                        }
                    }
                    if !createsReplacementDraft {
                        Text("Bruk 0 for linjer som skal beholdes. Du kan kreditere deler av antallet. En kreditnota reduserer kravet; en eventuell banktilbakebetaling registreres som en egen betaling med negativt beløp.")
                            .font(AppTypography.body).foregroundStyle(.secondary)
                    }
                    editorError(error)
                }.padding(24)
            }
            editorFooter(cancel: { dismiss() }, saveTitle: createsReplacementDraft ? "Krediter og opprett utkast …" : "Utsted kreditnota …", save: {
                do {
                    var preview = store.state
                    if createsReplacementDraft {
                        _ = try LedgerEngine.prepareInvoiceCorrection(invoiceID: invoice.id, on: date, reason: reason, state: &preview)
                    } else {
                        _ = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: selectedQuantities(), on: date, reason: reason, state: &preview)
                    }
                    confirm = true
                } catch { self.error = error.localizedDescription }
            })
        }.frame(width: 700, height: 620)
            .onAppear {
                quantities = invoice.lines.map { line in
                    CreditQuantity(id: line.id, description: line.description, remaining: line.quantity - LedgerEngine.creditedQuantity(lineID: line.id, invoiceID: invoice.id, state: store.state), unit: line.unit)
                }
            }
            .confirmationDialog("Utsted og lås kreditnotaen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Utsted kreditnota") {
                    do {
                        if createsReplacementDraft {
                            var draft: InvoiceDraft?
                            if store.perform({ draft = try LedgerEngine.prepareInvoiceCorrection(invoiceID: invoice.id, on: date, reason: reason, state: &$0) }), let draft {
                                dismiss()
                                store.prepareInvoiceDraftWindow(draft)
                                openWindow(id: "invoice-draft", value: draft.id)
                            } else { error = store.errorMessage; store.errorMessage = nil }
                        } else {
                            let selected = try selectedQuantities()
                            if store.perform({ _ = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: selected, on: date, reason: reason, state: &$0) }) { dismiss() }
                            else { error = store.errorMessage; store.errorMessage = nil }
                        }
                    } catch { self.error = error.localizedDescription }
                }
            } message: { Text("Kreditnotaen får eget løpenummer og bokføres. Den opprinnelige fakturaen beholdes uendret.") }
    }
    private func selectedQuantities() throws -> [UUID: Decimal] {
        var selected: [UUID: Decimal] = [:]
        for item in quantities {
            let cleaned = item.quantity.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            if let zero = Decimal(string: cleaned), zero == 0 { continue }
            let value = try AppStore.quantity(item.quantity)
            guard value <= item.remaining else { throw FormError.message("Antallet overstiger det som kan krediteres på «\(item.description)».") }
            selected[item.id] = value
        }
        guard !selected.isEmpty else { throw FormError.message("Velg et positivt antall på minst én linje.") }
        return selected
    }
}

func editorHeader(_ title: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.title2.bold())
        Text(subtitle).font(AppTypography.body).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(24).background(.quaternary.opacity(0.25))
}

func editorFooter(cancel: @escaping () -> Void, saveTitle: String, save: @escaping () -> Void) -> some View {
    VStack(spacing: 0) {
        Divider()
        HStack { Spacer(); Button("Avbryt", action: cancel).keyboardShortcut(.cancelAction); Button(saveTitle, action: save).buttonStyle(.borderedProminent) }.padding(18)
    }
}

@ViewBuilder func editorError(_ message: String?) -> some View {
    if let message { Label(message, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red).font(AppTypography.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
}

func labeledField(_ title: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 5) {
        Text(LocalizedStringKey(title)).font(AppTypography.caption).foregroundStyle(.secondary)
        TextField("", text: text).accessibilityLabel(LocalizedStringKey(title)).textFieldStyle(.roundedBorder)
    }
}
