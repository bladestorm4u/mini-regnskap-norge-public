import AppKit
import MiniRegnskapCore
import SwiftUI

private struct EditablePurchaseLine: Identifiable {
    var id: UUID
    var description: String
    var account: String
    var gross: String
    var foreignGross: String
    var taxCode: VATCode

    init(_ line: PurchaseLine = PurchaseLine()) {
        id = line.id; description = line.description; account = line.expenseAccount
        gross = line.grossOre == 0 ? "" : String(format: "%lld,%02lld", line.grossOre / 100, line.grossOre % 100)
        foreignGross = line.foreignGrossMinor.map { String(format: "%lld,%02lld", $0 / 100, $0 % 100) } ?? ""
        taxCode = line.taxCode
    }

    func value() throws -> PurchaseLine {
        var line = PurchaseLine()
        line.id = id; line.description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        line.expenseAccount = account; line.grossOre = try Money.parse(gross); line.taxCode = taxCode
        return line
    }
}

private struct PurchaseSupplierOption: Identifiable {
    let name: String
    let organizationNumber: String
    var id: String { "\(organizationNumber.lowercased())|\(name.lowercased())" }
}

private struct SupplierSearchField: View {
    @EnvironmentObject private var store: AppStore
    @Binding var name: String
    @Binding var organizationNumber: String
    let suppliers: [PurchaseSupplierOption]
    @State private var search = ""
    @State private var isPresented = false
    @State private var isCreatingNew = false

    private var matches: [PurchaseSupplierOption] {
        guard !search.isEmpty else { return suppliers }
        return suppliers.filter { "\($0.name) \($0.organizationNumber)".localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Leverandør").font(AppTypography.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if isCreatingNew {
                    TextField("Leverandør", text: $name).textFieldStyle(.roundedBorder)
                    Button("Lagre") {
                        var supplier = Supplier()
                        supplier.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        supplier.organizationNumber = organizationNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                        if store.perform({ try LedgerEngine.saveSupplier(supplier, state: &$0) }) {
                            name = supplier.name
                            organizationNumber = supplier.organizationNumber
                            isCreatingNew = false
                        }
                    }.buttonStyle(.borderedProminent).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Avbryt") { isCreatingNew = false }
                } else {
                    Button { isPresented.toggle() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            Text(name.isEmpty ? "Velg kontakt" : name).foregroundStyle(name.isEmpty ? .secondary : .primary).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down").foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.horizontal, 10).padding(.vertical, 8)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                    .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            TextField("Søk etter navn eller organisasjonsnummer", text: $search)
                                .textFieldStyle(.roundedBorder).padding(10)
                            HStack(spacing: 4) {
                                Text("Leverandører")
                                Text("(\(matches.count))").foregroundStyle(.secondary)
                            }.font(AppTypography.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                            if matches.isEmpty {
                                Text(search.isEmpty ? "Ingen leverandører ennå." : "Ingen treff.")
                                    .font(AppTypography.body).foregroundStyle(.secondary).padding(12)
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 0) {
                                        ForEach(matches) { supplier in
                                            Button {
                                                name = supplier.name
                                                organizationNumber = supplier.organizationNumber
                                                isPresented = false
                                                search = ""
                                            } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(supplier.name).font(AppTypography.body).frame(maxWidth: .infinity, alignment: .leading)
                                                    if !supplier.organizationNumber.isEmpty {
                                                        Text(supplier.organizationNumber).font(AppTypography.caption).foregroundStyle(.secondary)
                                                    }
                                                }.padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle())
                                            }.buttonStyle(.plain)
                                            Divider().padding(.leading, 12)
                                        }
                                    }
                                }.frame(maxHeight: 245)
                            }
                            Divider()
                            Button {
                                isPresented = false
                                isCreatingNew = true
                                name = search
                                organizationNumber = ""
                                search = ""
                            } label: { Label("Ny leverandør", systemImage: "plus") }
                                .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        }.frame(width: 390)
                    }
                }
            }
        }
    }
}

struct PurchaseEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var seed: PurchaseDraft
    @State private var lines: [EditablePurchaseLine]
    @State private var attachments: [String]
    @State private var selectedAttachment: String?
    @State private var error: String?
    @State private var confirmingPost = false
    @State private var confirmingDuplicate = false
    @State private var duplicateRecord: PurchaseRecord?
    @State private var allowDuplicate = false
    @State private var confirmingDelete = false
    @State private var confirmingPurchaseCancellation = false
    @State private var didSuggestInitialVAT = false
    @State private var isDropTargeted = false
    @State private var currencyCode: String
    @State private var originalAmount: String
    @State private var conversionDate: String
    @State private var conversionSource: String
    @State private var conversionRate: String
    @State private var legacyForeignEntry: Bool
    @State private var remoteService: Bool
    @State private var actualDebit: String
    @State private var bankFee: String

    init(draft: PurchaseDraft = PurchaseDraft()) {
        _seed = State(initialValue: draft)
        _lines = State(initialValue: draft.lines.map(EditablePurchaseLine.init))
        _attachments = State(initialValue: draft.attachmentPaths)
        _selectedAttachment = State(initialValue: draft.attachmentPaths.first)
        _currencyCode = State(initialValue: draft.foreignDetails?.currencyCode ?? "NOK")
        _originalAmount = State(initialValue: draft.foreignDetails.map { Self.decimal($0.originalAmountMinor) } ?? "")
        _conversionDate = State(initialValue: draft.foreignDetails?.conversionDate ?? draft.invoiceDate)
        _conversionSource = State(initialValue: draft.foreignDetails?.conversionSource ?? "")
        _conversionRate = State(initialValue: draft.foreignDetails?.exchangeRateTenThousandths.map(Money.formatExchangeRate) ?? "")
        _legacyForeignEntry = State(initialValue: draft.foreignDetails.map { foreign in
            foreign.exchangeRateTenThousandths == nil && draft.lines.allSatisfy { $0.foreignGrossMinor == nil }
        } ?? false)
        _remoteService = State(initialValue: draft.foreignDetails?.remoteService ?? false)
        _actualDebit = State(initialValue: draft.foreignPayment.map { Self.decimal($0.actualDebitOre) } ?? "")
        _bankFee = State(initialValue: draft.foreignPayment.map { Self.decimal($0.bankFeeOre) } ?? "0")
    }

    private static func decimal(_ minor: Int64) -> String {
        String(format: "%lld,%02lld", minor / 100, minor % 100)
    }

    private var purchaseAccounts: [Account] { store.accounts(category: .expense) }
    private var supplierOptions: [PurchaseSupplierOption] {
        let saved = store.state.suppliers.map { PurchaseSupplierOption(name: $0.name, organizationNumber: $0.organizationNumber) }
        let previous = store.state.purchases.map { PurchaseSupplierOption(name: $0.supplierName, organizationNumber: $0.supplierOrganizationNumber) }
        let drafts = store.state.purchaseDrafts.map { PurchaseSupplierOption(name: $0.supplierName, organizationNumber: $0.supplierOrganizationNumber) }
        var seen = Set<String>()
        return (saved + previous + drafts).filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0.id).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    private var total: Int64? {
        let amounts = lines.compactMap { try? Money.parse($0.gross) }
        guard amounts.count == lines.count else { return nil }
        var sum: Int64 = 0
        for amount in amounts {
            let (next, overflow) = sum.addingReportingOverflow(amount)
            if overflow { return nil }
            sum = next
        }
        return sum
    }
    private var foreignTotal: Int64? {
        let amounts = lines.compactMap { try? Money.parse($0.foreignGross) }
        guard amounts.count == lines.count else { return nil }
        return try? Money.sum(amounts)
    }
    private var isForeignCurrency: Bool { currencyCode != "NOK" }
    private var usesForeignLineAmounts: Bool { isForeignCurrency && !legacyForeignEntry }
    private var invoiceCurrencyTotal: Int64? {
        if legacyForeignEntry { return try? Money.parse(originalAmount) }
        return foreignTotal
    }
    private var paymentRate: Int64? {
        guard let amount = invoiceCurrencyTotal, amount > 0,
              let debit = try? Money.parse(actualDebit),
              let fee = try? Money.parse(bankFee.isEmpty ? "0" : bankFee),
              debit > fee else { return nil }
        return try? Money.exchangeRateTenThousandths(nokOre: debit - fee, foreignMinor: amount)
    }
    private static func currencyAmount(_ minor: Int64, code: String) -> String {
        Money.format(minor).replacingOccurrences(of: " kr", with: " \(code)")
    }

    var body: some View {
        VStack(spacing: 0) {
            editorHeader(seed.correctsPurchaseID == nil ? "Nytt kjøp" : "Korriger kjøp",
                subtitle: seed.correctsPurchaseID == nil
                    ? "Registrer leverandørfaktura eller kontantkjøp med dokumentasjon. Utkastet kan lagres før bokføring."
                    : "Originalbilaget beholdes. Når du lagrer, tilbakeføres det gamle bilaget og en rettet versjon bokføres.")
            HSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        FileDropZone(onChoose: chooseFiles, onDrop: { _ in }, acceptsDrop: false, externallyTargeted: isDropTargeted)
                        GroupBox("Detaljer") {
                            VStack(alignment: .leading, spacing: 12) {
                                Toggle("Kontantkjøp", isOn: $seed.isCashPurchase)
                                    .onChange(of: seed.isCashPurchase) { _, cash in
                                        if cash { seed.paid = true; seed.paymentDate = seed.invoiceDate; seed.dueDate = seed.invoiceDate }
                                    }
                                HStack {
                                    SupplierSearchField(name: $seed.supplierName, organizationNumber: $seed.supplierOrganizationNumber, suppliers: supplierOptions)
                                    labeledField("Organisasjonsnummer (valgfritt)", text: $seed.supplierOrganizationNumber)
                                    labeledField("Fakturanummer (valgfritt)", text: $seed.invoiceNumber)
                                }
                                HStack(spacing: 20) {
                                    DateEntry(title: "Fakturadato", value: $seed.invoiceDate)
                                        .onChange(of: seed.invoiceDate) { oldDate, newDate in
                                            if seed.isCashPurchase { seed.dueDate = newDate; seed.paymentDate = newDate }
                                            if VATSelectionPolicy.isAvailable(on: oldDate, settings: store.state.vatSettings) != VATSelectionPolicy.isAvailable(on: newDate, settings: store.state.vatSettings) {
                                                for index in lines.indices { lines[index].taxCode = suggestedTaxCode(for: lines[index].account) }
                                            }
                                        }
                                    if !seed.isCashPurchase { DateEntry(title: "Forfallsdato", value: $seed.dueDate) }
                                    Spacer()
                                }
                            }.padding(12)
                        }
                        GroupBox("Beløp") {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack {
                                    Picker("Fakturavaluta", selection: $currencyCode) {
                                        ForEach(["NOK", "USD", "EUR", "GBP", "SEK", "DKK"], id: \.self) { Text($0).tag($0) }
                                    }.frame(width: 190)
                                        .onChange(of: currencyCode) { oldValue, newValue in
                                            if oldValue == "NOK", newValue != "NOK" { legacyForeignEntry = false }
                                        }
                                    if usesForeignLineAmounts {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Fakturabeløp").font(AppTypography.caption).foregroundStyle(.secondary)
                                            Text(invoiceCurrencyTotal.map { Self.currencyAmount($0, code: currencyCode) } ?? "—")
                                                .font(AppTypography.rowTitle).monospacedDigit()
                                        }.frame(width: 210, alignment: .leading)
                                    } else if isForeignCurrency {
                                        labeledField("Fakturabeløp (\(currencyCode))", text: $originalAmount).frame(width: 180)
                                    }
                                    Spacer()
                                }
                                if usesForeignLineAmounts {
                                    HStack(spacing: 12) {
                                        DateEntry(title: "Dato for NOK-kurs", value: $conversionDate)
                                        labeledField("Kurs NOK per valutaenhet", text: $conversionRate).frame(width: 190)
                                        labeledField("Kilde for NOK-kurs", text: $conversionSource)
                                    }
                                    Toggle("Digital tjeneste kjøpt fra utlandet", isOn: $remoteService)
                                    Text("Oppgi dokumentert kurs på fakturadatoen. Beløpene i \(currencyCode) omregnes automatisk til NOK for bokføringen. Kursen ved betaling beregnes separat fra bankens NOK-beløp.")
                                        .font(AppTypography.caption).foregroundStyle(.secondary)
                                } else if isForeignCurrency {
                                    HStack(spacing: 16) {
                                        DateEntry(title: "Dato for NOK-kurs", value: $conversionDate)
                                        labeledField("Kilde for NOK-kurs", text: $conversionSource)
                                    }
                                    Toggle("Digital tjeneste kjøpt fra utlandet", isOn: $remoteService)
                                    Text("Dette eldre utkastet lagrer kostnadsbeløpene i NOK. Endre valutabeløp og konto på de enkelte linjene.")
                                        .font(AppTypography.caption).foregroundStyle(.secondary)
                                }
                                ForEach($lines) { $line in
                                    VStack(alignment: .leading, spacing: 9) {
                                        HStack {
                                            labeledField("Tekst", text: $line.description)
                                            Button(role: .destructive) { lines.removeAll { $0.id == line.id } } label: { Image(systemName: "trash") }
                                                .disabled(lines.count == 1)
                                        }
                                        HStack(alignment: .top) {
                                            AccountSearchField(title: "Kostnadskonto", selection: $line.account,
                                                accounts: purchaseAccounts, favorites: store.state.favoritePurchaseAccounts,
                                                onFavorite: { store.toggleFavoriteAccount($0, sales: false) })
                                                .onChange(of: line.account) { _, account in
                                                    line.taxCode = suggestedTaxCode(for: account)
                                                }
                                            if usesForeignLineAmounts {
                                                HStack(alignment: .bottom, spacing: 6) {
                                                    labeledField("Beløp i fakturavaluta", text: $line.foreignGross).frame(width: 160)
                                                    Text(currencyCode).font(AppTypography.body).padding(.bottom, 8)
                                                }
                                            } else {
                                                labeledField("Bruttobeløp (NOK)", text: $line.gross).frame(width: 160)
                                            }
                                            if !usesForeignLineAmounts && store.state.vatSettings.enabled {
                                                Picker("MVA", selection: $line.taxCode) {
                                                    ForEach([VATCode.none, .input25, .input15, .input12], id: \.self) { code in Text(LocalizedStringKey(code.selectionLabel)).tag(code) }
                                                }.frame(width: 140)
                                            }
                                            if !usesForeignLineAmounts {
                                                VStack(alignment: .trailing) {
                                                Text("Nettobeløp").font(AppTypography.caption).foregroundStyle(.secondary)
                                                Text(netAmount(line)).monospacedDigit()
                                                }
                                            }
                                        }
                                    }.padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                                }
                                HStack {
                                    Button {
                                        var line = EditablePurchaseLine()
                                        line.taxCode = suggestedTaxCode(for: line.account)
                                        lines.append(line)
                                    } label: { Label("Del beløpet over flere kontoer", systemImage: "plus") }
                                    Spacer()
                                    if usesForeignLineAmounts {
                                        Text("Fakturabeløp: \(invoiceCurrencyTotal.map { Self.currencyAmount($0, code: currencyCode) } ?? "—")")
                                            .font(AppTypography.rowTitle).monospacedDigit()
                                    } else {
                                        Text("Totalt: \(total.map(Money.format) ?? "—")").font(AppTypography.rowTitle).monospacedDigit()
                                    }
                                }
                            }.padding(12)
                        }
                        GroupBox("Betaling") {
                            VStack(alignment: .leading, spacing: 12) {
                                if isForeignCurrency && !legacyForeignEntry {
                                    HStack(spacing: 12) {
                                        Toggle("Fakturaen er betalt i sin helhet", isOn: $seed.paid).disabled(seed.isCashPurchase)
                                        if let amount = invoiceCurrencyTotal {
                                            Text(Self.currencyAmount(amount, code: currencyCode)).foregroundStyle(.secondary).monospacedDigit()
                                        }
                                    }
                                } else {
                                    Toggle("Kryss av dersom kjøpet er betalt", isOn: $seed.paid).disabled(seed.isCashPurchase)
                                }
                                if seed.paid {
                                    DateEntry(title: "Betalingsdato", value: $seed.paymentDate)
                                    AccountSearchField(title: "Betalt fra", selection: $seed.paymentAccount,
                                        accounts: store.paymentAccounts(), bankAccount: store.state.company.bankAccount,
                                        companyName: store.state.company.name)
                                    if currencyCode != "NOK" {
                                        HStack {
                                            labeledField("Faktisk trukket (NOK)", text: $actualDebit)
                                            labeledField("Synlig gebyr (NOK, valgfritt)", text: $bankFee)
                                        }
                                        Text("Forskjellen mellom bokført NOK-beløp og faktisk betaling vises som valutagevinst eller valutatap. Oppgi bare gebyr som vises separat på kontoutskriften.")
                                            .font(AppTypography.caption).foregroundStyle(.secondary)
                                        if !legacyForeignEntry {
                                            HStack(spacing: 6) {
                                                Text("Betalingskurs").foregroundStyle(.secondary)
                                                Text(paymentRate.map { "1 \(currencyCode) = \(Money.formatExchangeRate($0)) NOK" } ?? "—")
                                                    .monospacedDigit()
                                            }.font(AppTypography.caption)
                                        }
                                    }
                                }
                            }.padding(12)
                        }
                        GroupBox("Dokumentasjon") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(attachments, id: \.self) { path in
                                    HStack {
                                        Button { selectedAttachment = path } label: { Label(store.attachmentDisplayName(path), systemImage: "paperclip") }
                                            .buttonStyle(.plain)
                                        Spacer()
                                        Button("Fjern") { attachments.removeAll { $0 == path }; if selectedAttachment == path { selectedAttachment = attachments.first } }
                                    }
                                }
                                Text("Legg ved faktura eller kvittering før bokføring. Dra filen inn hvor som helst i dette vinduet.")
                                    .font(AppTypography.caption).foregroundStyle(.secondary)
                            }.padding(12)
                        }
                        editorError(error)
                    }.padding(24)
                }.frame(minWidth: 690, idealWidth: 800, maxWidth: .infinity)
                if let selectedAttachment {
                    VStack(spacing: 8) {
                        HStack {
                            Label("Vedlegg", systemImage: "paperclip").font(AppTypography.rowTitle)
                            Text("\(attachments.count)").font(AppTypography.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Spacer()
                            Menu {
                                ForEach(attachments, id: \.self) { path in
                                    Button {
                                        self.selectedAttachment = path
                                    } label: {
                                        if path == selectedAttachment {
                                            Label(store.attachmentDisplayName(path), systemImage: "checkmark")
                                        } else {
                                            Text(store.attachmentDisplayName(path))
                                        }
                                    }
                                }
                            } label: {
                                Label("Velg fil", systemImage: "doc.text")
                            }
                            .menuStyle(.borderlessButton)
                            Button { chooseFiles() } label: { Label("Legg til filer", systemImage: "plus") }
                                .buttonStyle(.borderless)
                        }
                        AttachmentPreview(path: selectedAttachment, url: store.attachmentURL(selectedAttachment))
                    }
                    .id(selectedAttachment)
                    .frame(minWidth: 300, idealWidth: 490, maxWidth: .infinity, maxHeight: .infinity)
                    .padding(12)
                }
            }
            Divider()
            HStack {
                if let purchaseID = seed.correctsPurchaseID,
                   let purchase = store.state.purchases.first(where: { $0.id == purchaseID }),
                   PurchaseEngine.canCancel(purchase, in: store.state) {
                    Button("Slett kjøpet", role: .destructive) { confirmingPurchaseCancellation = true }
                }
                if store.state.purchaseDrafts.contains(where: { $0.id == seed.id }) {
                    Button("Slett utkast", role: .destructive) { confirmingDelete = true }
                }
                Spacer()
                Button("Avbryt") { closeEditor() }.keyboardShortcut(.cancelAction)
                Button("Lagre utkast") { saveDraft() }
                Button(seed.correctsPurchaseID == nil ? "Registrer kjøp …" : "Bokfør rettet kjøp …") { checkThenConfirm() }.buttonStyle(.borderedProminent)
            }.padding(18)
        }
        .frame(minWidth: selectedAttachment == nil ? 980 : 1020,
               idealWidth: selectedAttachment == nil ? 1080 : 1370, minHeight: 680, idealHeight: 840)
        .onDrop(of: fileDropTypeIdentifiers, isTargeted: $isDropTargeted) { providers in
            guard !providers.isEmpty else { return false }
            loadDroppedFiles(providers) { urls in
                addFiles(store.importAttachments(from: urls))
                if let message = store.errorMessage { error = message; store.errorMessage = nil }
            }
            return true
        }
        .onDisappear { store.closePurchaseDraftWindow(seed.id) }
        .onAppear {
            guard !didSuggestInitialVAT else { return }
            didSuggestInitialVAT = true
            guard seed.correctsPurchaseID == nil, !isForeignCurrency,
                  !store.state.purchaseDrafts.contains(where: { $0.id == seed.id }) else { return }
            for index in lines.indices where lines[index].gross.isEmpty && lines[index].taxCode == .none {
                lines[index].taxCode = suggestedTaxCode(for: lines[index].account)
            }
        }
        .confirmationDialog(seed.correctsPurchaseID == nil ? "Bokfør og lås kjøpet?" : "Bokfør rettingen?", isPresented: $confirmingPost, titleVisibility: .visible) {
            Button(seed.correctsPurchaseID == nil ? "Registrer kjøp" : "Bokfør rettet kjøp") { post() }
            Button("Avbryt", role: .cancel) { allowDuplicate = false; duplicateRecord = nil }
        } message: {
            if seed.correctsPurchaseID == nil {
                Text("Kjøpet får bilagsnummer. Kontroller leverandør, konto, MVA, betaling og vedlegg før bokføring.")
            } else {
                Text("Det opprinnelige bilaget beholdes i historikken. Det tilbakeføres, og de korrigerte opplysningene bokføres med nytt bilagsnummer.")
            }
        }
        .confirmationDialog("Mulig dobbeltfaktura", isPresented: $confirmingDuplicate, titleVisibility: .visible) {
            Button("Kontroller fakturaen på nytt", role: .cancel) { allowDuplicate = false }
            Button("Fortsett likevel", role: .destructive) {
                allowDuplicate = true
                checkThenConfirm()
            }
        } message: {
            if let duplicateRecord {
                Text("En registrert faktura fra \(duplicateRecord.supplierName) har samme nummer \(duplicateRecord.invoiceNumber) og dato \(duplicateRecord.invoiceDate). Se etter om den allerede er ført før du fortsetter.")
            }
        }
        .confirmationDialog("Slett kjøpsutkastet?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Slett utkast", role: .destructive) {
                if store.perform({ state in state.purchaseDrafts.removeAll { $0.id == seed.id } }) { closeEditor() }
            }
        }
        .confirmationDialog("Slett kjøpet?", isPresented: $confirmingPurchaseCancellation, titleVisibility: .visible) {
            Button("Slett kjøpet", role: .destructive) {
                guard let purchaseID = seed.correctsPurchaseID else { return }
                if store.perform({ _ = try PurchaseEngine.cancel(purchaseID: purchaseID,
                    reason: "Feilregistrert kjøp slettet", in: &$0) }) {
                    closeEditor()
                } else {
                    error = store.errorMessage
                    store.errorMessage = nil
                }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Kjøpet tas ut av saldoen med et nytt motbilag. Originalbilaget beholdes i historikken. Dette kan ikke gjøres i en låst MVA-periode.")
        }
    }

    private func suggestedTaxCode(for code: String) -> VATCode {
        isForeignCurrency ? .none : VATSelectionPolicy.defaultCode(for: store.state.accounts.first { $0.code == code },
            on: seed.invoiceDate, settings: store.state.vatSettings)
    }

    private func netAmount(_ line: EditablePurchaseLine) -> String {
        guard let gross = try? Money.parse(line.gross), let net = try? Money.net(fromGross: gross, percent: line.taxCode.ratePercent) else { return "—" }
        return Money.format(net)
    }
    private func chooseFiles() { addFiles(store.importAttachments()); if let message = store.errorMessage { error = message; store.errorMessage = nil } }
    private func addFiles(_ paths: [String]) {
        attachments.append(contentsOf: paths)
        if let first = paths.first { selectedAttachment = first }
        if paths.isEmpty && store.errorMessage == nil { error = "Fant ingen støttede PDF- eller bildefiler." }
    }
    private func draftValue() throws -> PurchaseDraft {
        var draft = seed
        draft.attachmentPaths = attachments
        if currencyCode == "NOK" {
            draft.lines = try lines.map { item in
                var line = try item.value()
                line.foreignGrossMinor = nil
                return line
            }
            draft.foreignDetails = nil
            draft.foreignPayment = nil
        } else if legacyForeignEntry {
            draft.lines = try lines.map { try $0.value() }
            guard !originalAmount.isEmpty else { throw LedgerError("Oppgi fakturabeløpet i \(currencyCode).") }
            let amount = try Money.parse(originalAmount)
            draft.foreignDetails = ForeignPurchaseDetails(currencyCode: currencyCode,
                originalAmountMinor: amount, conversionDate: conversionDate,
                conversionSource: conversionSource.trimmingCharacters(in: .whitespacesAndNewlines),
                remoteService: remoteService)
            if draft.paid && !actualDebit.isEmpty {
                draft.foreignPayment = ForeignPaymentDetails(paidForeignMinor: amount,
                    actualDebitOre: try Money.parse(actualDebit),
                    bankFeeOre: try Money.parse(bankFee.isEmpty ? "0" : bankFee))
            } else { draft.foreignPayment = nil }
        } else {
            let rate = try Money.parseExchangeRate(conversionRate)
            let convertedLines = try lines.map { item -> PurchaseLine in
                var line = try item.value()
                let foreignAmount = try Money.parse(item.foreignGross)
                guard foreignAmount > 0 else { throw LedgerError("Oppgi et beløp i fakturavaluta på hver kostnadslinje.") }
                line.foreignGrossMinor = foreignAmount
                line.grossOre = try Money.convertForeignMinorToNOKOre(foreignAmount, rateTenThousandths: rate)
                line.taxCode = .none
                return line
            }
            let amount = try Money.sum(convertedLines.compactMap(\.foreignGrossMinor))
            guard amount > 0 else { throw LedgerError("Oppgi fakturabeløpet i \(currencyCode).") }
            draft.lines = convertedLines
            draft.foreignDetails = ForeignPurchaseDetails(currencyCode: currencyCode,
                originalAmountMinor: amount, conversionDate: conversionDate,
                conversionSource: conversionSource.trimmingCharacters(in: .whitespacesAndNewlines),
                remoteService: remoteService, exchangeRateTenThousandths: rate)
            if draft.paid && !actualDebit.isEmpty {
                draft.foreignPayment = ForeignPaymentDetails(paidForeignMinor: amount,
                    actualDebitOre: try Money.parse(actualDebit),
                    bankFeeOre: try Money.parse(bankFee.isEmpty ? "0" : bankFee))
            } else { draft.foreignPayment = nil }
        }
        return draft
    }
    private func saveDraft() {
        do {
            let draft = try draftValue()
            if store.perform({ try PurchaseEngine.saveDraft(draft, in: &$0) }) { closeEditor() }
            else { error = store.errorMessage; store.errorMessage = nil }
        } catch { self.error = error.localizedDescription }
    }
    private func checkThenConfirm() {
        do {
            let draft = try draftValue()
            if draft.correctsPurchaseID == nil, !allowDuplicate,
               let duplicate = PurchaseEngine.possibleDuplicate(of: draft, in: store.state) {
                duplicateRecord = duplicate
                confirmingDuplicate = true
                return
            }
            var copy = store.state
            _ = try PurchaseEngine.post(draft, allowDuplicate: allowDuplicate, in: &copy)
            confirmingPost = true
        }
        catch { self.error = error.localizedDescription }
    }
    private func post() {
        do {
            let draft = try draftValue()
            if store.perform({ _ = try PurchaseEngine.post(draft, allowDuplicate: allowDuplicate, in: &$0) }) { closeEditor() }
            else { error = store.errorMessage; store.errorMessage = nil; allowDuplicate = false }
        } catch { self.error = error.localizedDescription }
    }

    private func closeEditor() {
        let windowID = seed.id
        // Let a native confirmation dialog finish dismissing before closing its window.
        Task { @MainActor in
            await Task.yield()
            dismissWindow(id: "purchase-editor", value: windowID)
        }
    }
}

struct PurchasePaymentEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let purchase: PurchaseRecord
    @State private var date = DateOnly.today
    @State private var amount = ""
    @State private var account = "1920"
    @State private var reference = ""
    @State private var foreignAmount = ""
    @State private var actualDebit = ""
    @State private var bankFee = "0"
    @State private var error: String?
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            editorHeader("Registrer betaling", subtitle: purchase.supplierName)
            VStack(alignment: .leading, spacing: 12) {
                Text("Utestående: \(Money.format(PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state)))")
                if let foreign = purchase.foreignDetails {
                    Text("Faktura: \(String(format: "%lld,%02lld", foreign.originalAmountMinor / 100, foreign.originalAmountMinor % 100)) \(foreign.currencyCode) · Bokført i NOK: \(Money.format(purchase.totalOre))")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                }
                DateEntry(title: "Betalingsdato", value: $date)
                labeledField("Beløp av fakturaen som betales (NOK)", text: $amount)
                if let foreign = purchase.foreignDetails {
                    labeledField("Beløp betalt i \(foreign.currencyCode)", text: $foreignAmount)
                    labeledField("Faktisk trukket fra konto (NOK)", text: $actualDebit)
                    labeledField("Synlig gebyr (NOK, valgfritt)", text: $bankFee)
                    Text("Valutaforskjellen beregnes av faktisk NOK-belastning minus gebyr og beløpet som lukkes på fakturaen.")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                }
                AccountSearchField(title: "Betalt fra", selection: $account, accounts: store.paymentAccounts(),
                    bankAccount: store.state.company.bankAccount, companyName: store.state.company.name)
                labeledField("Betalingsreferanse (valgfritt)", text: $reference)
                editorError(error)
            }.padding(20)
            Spacer()
            editorFooter(cancel: { dismiss() }, saveTitle: "Registrer betaling …", save: {
                do { var copy = store.state; _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: date, amountOre: Money.parse(amount), account: account, reference: reference, foreign: try foreignValue(), in: &copy); confirm = true }
                catch { self.error = error.localizedDescription }
            })
        }.frame(minWidth: 540, minHeight: 500)
        .onAppear {
            guard amount.isEmpty else { return }
            let due = PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state)
            amount = String(format: "%lld,%02lld", due / 100, due % 100)
            if let foreign = purchase.foreignDetails {
                let paid = (try? Money.sum(store.state.purchasePayments.filter { $0.purchaseID == purchase.id && !PurchaseEngine.isReversed($0, in: store.state) }
                    .compactMap { $0.foreignDetails?.paidForeignMinor })) ?? 0
                let remaining = max(0, foreign.originalAmountMinor - paid)
                foreignAmount = String(format: "%lld,%02lld", remaining / 100, remaining % 100)
            }
        }
        .confirmationDialog("Bokfør betalingen?", isPresented: $confirm) {
            Button("Bokfør betaling") {
                do {
                    let ore = try Money.parse(amount)
                    let foreign = try foreignValue()
                    if store.perform({ _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: date, amountOre: ore, account: account, reference: reference, foreign: foreign, in: &$0) }) { dismiss() }
                    else { error = store.errorMessage; store.errorMessage = nil }
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func foreignValue() throws -> ForeignPaymentDetails? {
        guard purchase.foreignDetails != nil else { return nil }
        return ForeignPaymentDetails(paidForeignMinor: try Money.parse(foreignAmount),
            actualDebitOre: try Money.parse(actualDebit),
            bankFeeOre: try Money.parse(bankFee.isEmpty ? "0" : bankFee))
    }
}
