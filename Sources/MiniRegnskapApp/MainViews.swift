import AppKit
import Charts
import MiniRegnskapCore
import SwiftUI
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Oversikt"
    case purchaseOverview = "Kjøpsoversikt"
    case purchaseVouchers = "Bilag"
    case purchaseReport = "Kjøpsrapport"
    case purchaseEHF = "EHF-oversikt"
    case plannedRebilling = "Planlagt viderefakturering"
    case openPayables = "Utestående fra kjøp (åpen post)"
    case salesOverview = "Salgsoversikt"
    case invoices = "Faktura-/salgsoversikt"
    case salesReport = "Salgsrapport"
    case openReceivables = "Utestående fra salg (åpen post)"
    case externalSales = "Registrer annet salg"
    case contacts = "Kunder og leverandører"
    case customers = "Kunder"
    case suppliers = "Leverandører"
    case vat = "MVA-oppgjør"
    case reports = "Rapporter"
    case settings = "Innstillinger"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .purchaseOverview: return "chart.bar"
        case .purchaseVouchers: return "doc.text"
        case .purchaseReport: return "chart.pie"
        case .purchaseEHF: return "tray.and.arrow.down"
        case .plannedRebilling: return "arrowshape.turn.up.right"
        case .openPayables: return "clock"
        case .salesOverview: return "chart.line.uptrend.xyaxis"
        case .invoices: return "doc.text"
        case .salesReport: return "chart.bar.xaxis"
        case .openReceivables: return "clock"
        case .externalSales: return "square.and.arrow.down"
        case .contacts: return "person.2"
        case .customers: return "person.crop.circle"
        case .suppliers: return "building.2"
        case .vat: return "checklist"
        case .reports: return "square.and.arrow.up"
        case .settings: return "gearshape"
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: AppSection? = .overview
    @State private var navigationHistory: [AppSection] = [.overview]
    @State private var navigationHistoryIndex = 0
    @State private var purchasesExpanded = false
    @State private var salesExpanded = false
    @State private var contactsExpanded = false
    @State private var newInvoice = false
    @AppStorage("miniRegnskapLanguage") private var language = "nb"
    @AppStorage("miniRegnskapAppearance") private var appearance = "system"
    var body: some View {
        Group {
            if let error = store.recoveryError {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 44)).foregroundStyle(.orange)
                    Text("Dataene kunne ikke åpnes").font(.largeTitle.bold())
                    Text(error).textSelection(.enabled)
                    Text("Appen har ikke erstattet datafilen. Lukk appen før du kontrollerer data, filtilgang eller gjenoppretter en sikkerhetskopi. Se veiledningen som følger med prosjektet.")
                        .foregroundStyle(.secondary)
                    Button("Avslutt appen") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
                }.padding(44).frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                NavigationSplitView {
                    VStack(alignment: .leading, spacing: 0) {
                        companyProfileSwitcher
                        List(selection: $selection) {
                            sidebarItem(.overview)
                            HStack(spacing: 4) {
                                Button {
                                    selection = .purchaseOverview
                                } label: {
                                    HStack(spacing: 8) {
                                        Label("Kjøp", systemImage: "cart").frame(maxWidth: .infinity, alignment: .leading)
                                        pendingBadge(for: .purchase)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Button { purchasesExpanded.toggle() } label: {
                                    Image(systemName: purchasesExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                                }.buttonStyle(.plain).accessibilityLabel(purchasesExpanded ? "Lukk Kjøp-meny" : "Vis Kjøp-meny")
                            }
                            .tag(AppSection.purchaseOverview)
                            .foregroundStyle(selection == .purchaseOverview ? Color.white : Color.primary)
                            .listRowBackground(selection == .purchaseOverview ? AppPalette.accent : Color.clear)
                            if purchasesExpanded {
                                Button { openPurchaseEditor() } label: { Label("Nytt kjøp", systemImage: "plus") }.buttonStyle(.plain).padding(.leading, 26)
                                Text("Rapport/oversikt")
                                    .font(AppTypography.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 38)
                                    .padding(.top, 4)
                                sidebarItem(.purchaseOverview).padding(.leading, 26)
                                sidebarItem(.purchaseEHF).padding(.leading, 26)
                                sidebarItem(.plannedRebilling).padding(.leading, 26)
                                sidebarItem(.openPayables).padding(.leading, 26)
                            }
                            HStack(spacing: 4) {
                                Button {
                                    selection = .salesOverview
                                } label: {
                                    HStack(spacing: 8) {
                                        Label("Salg", systemImage: "chart.line.uptrend.xyaxis").frame(maxWidth: .infinity, alignment: .leading)
                                        pendingBadge(for: .sale)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Button { salesExpanded.toggle() } label: {
                                    Image(systemName: salesExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                                }.buttonStyle(.plain).accessibilityLabel(salesExpanded ? "Lukk Salg-meny" : "Vis Salg-meny")
                            }
                            .tag(AppSection.salesOverview)
                            .foregroundStyle(selection == .salesOverview ? Color.white : Color.primary)
                            .listRowBackground(selection == .salesOverview ? AppPalette.accent : Color.clear)
                            if salesExpanded {
                                Button { newInvoice = true } label: { Label("Ny faktura", systemImage: "plus") }.buttonStyle(.plain).padding(.leading, 26)
                                Text("Rapport/oversikt")
                                    .font(AppTypography.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 38)
                                    .padding(.top, 4)
                                sidebarItem(.invoices).padding(.leading, 26)
                                sidebarItem(.salesOverview).padding(.leading, 26)
                                sidebarItem(.salesReport).padding(.leading, 26)
                                sidebarItem(.openReceivables).padding(.leading, 26)
                                sidebarItem(.externalSales).padding(.leading, 26)
                            }
                            HStack(spacing: 4) {
                                Button {
                                    selection = .contacts
                                } label: {
                                    Label(LocalizedStringKey(AppSection.contacts.rawValue), systemImage: AppSection.contacts.symbol)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Button { contactsExpanded.toggle() } label: {
                                    Image(systemName: contactsExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                                }.buttonStyle(.plain).accessibilityLabel(contactsExpanded ? "Lukk kontaktmeny" : "Vis kontaktmeny")
                            }
                            .tag(AppSection.contacts)
                            .foregroundStyle(selection == .contacts ? Color.white : Color.primary)
                            .listRowBackground(selection == .contacts ? AppPalette.accent : Color.clear)
                            if contactsExpanded {
                                sidebarItem(.customers).padding(.leading, 26)
                                sidebarItem(.suppliers).padding(.leading, 26)
                            }
                            sidebarItem(.vat)
                            sidebarItem(.reports)
                            sidebarItem(.settings)
                        }.listStyle(.sidebar)
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text(store.state.company.name.isEmpty ? "Sett opp firmaet ditt" : store.state.company.name).font(AppTypography.body.weight(.semibold)).lineLimit(2)
                            Label(
                                store.state.vatSettings.registered
                                    ? (store.state.vatSettings.enabled ? "MVA-funksjoner på" : "MVA-registrert")
                                    : "Ikke MVA-registrert",
                                systemImage: "checkmark.shield"
                            ).font(AppTypography.caption).foregroundStyle(.secondary)
                        }.padding(18)
                        Picker("Språk", selection: $language) {
                            Text("Norsk").tag("nb")
                            Text("English").tag("en")
                            Text("Tiếng Việt").tag("vi")
                        }.pickerStyle(.menu).padding(.horizontal, 18).padding(.bottom, 14)
                        Picker("Utseende", selection: $appearance) {
                            Text("Følg systemet").tag("system")
                            Text("Lys modus").tag("light")
                            Text("Mørk modus").tag("dark")
                        }.pickerStyle(.menu).padding(.horizontal, 18).padding(.bottom, 14)
                    }.navigationSplitViewColumnWidth(min: 220, ideal: 245)
                } detail: {
                    VStack(spacing: 0) {
                        HStack {
                            Button {
                                guard navigationHistoryIndex > 0 else { return }
                                navigationHistoryIndex -= 1
                                selection = navigationHistory[navigationHistoryIndex]
                            } label: {
                                Label("Tilbake", systemImage: "chevron.left")
                            }
                            .buttonStyle(.borderless)
                            .disabled(navigationHistoryIndex == 0)
                            .accessibilityHint("Går tilbake til forrige skjerm.")
                            Spacer()
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        Divider()
                        Group {
                            switch selection ?? .overview {
                            case .overview: OverviewView(selection: $selection)
                            case .purchaseOverview: PurchaseOverviewView(selection: $selection)
                            case .purchaseVouchers: LedgerView()
                            case .purchaseReport: PurchaseReportView()
                            case .purchaseEHF: PurchaseEHFOverviewView()
                            case .plannedRebilling: PlannedRebillingView(selection: $selection)
                            case .openPayables: OpenPayablesView()
                            case .salesOverview: SalesOverviewView(selection: $selection)
                            case .invoices: InvoiceListView()
                            case .salesReport: SalesReportView()
                            case .openReceivables: OpenReceivablesView()
                            case .externalSales: ExternalSalesView()
                            case .contacts: CustomerListView(filter: .all)
                            case .customers: CustomerListView(filter: .customers)
                            case .suppliers: CustomerListView(filter: .suppliers)
                            case .vat: VATView()
                            case .reports: ReportsView()
                            case .settings: SettingsView()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                // Rebuild both split-view columns when returning to system appearance.
                // SwiftUI can otherwise leave the native sidebar in the previous theme.
                .id("\(appearance)-\(colorScheme == .dark ? "dark" : "light")")
            }
        }
        .font(AppTypography.body)
        .frame(minWidth: 1040, minHeight: 710)
        .tint(AppPalette.accent)
        .onChange(of: selection) { _, newSelection in
            guard let newSelection else { return }
            if navigationHistoryIndex < navigationHistory.count - 1 {
                navigationHistory = Array(navigationHistory.prefix(navigationHistoryIndex + 1))
            }
            if navigationHistory.last != newSelection {
                navigationHistory.append(newSelection)
                navigationHistoryIndex = navigationHistory.count - 1
            }
        }
        .environment(\.locale, Locale(identifier: language))
        .onAppear { AppAppearance.applyNativeAppearance(appearance) }
        .onChange(of: appearance) { _, value in AppAppearance.applyNativeAppearance(value) }
        .alert("Handlingen ble ikke fullført", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: { Text(LocalizedStringKey(store.errorMessage ?? "")) }
        .sheet(isPresented: $newInvoice) { DraftEditor(draft: InvoiceDraft()) }
    }

    private var companyProfileSwitcher: some View {
        Menu {
            ForEach(store.companyProfiles) { profile in
                Button {
                    store.switchCompanyProfile(profile.id)
                } label: {
                    if profile.id == store.activeCompanyProfileID {
                        Label(LocalizedStringKey(profile.displayName), systemImage: "checkmark.circle.fill")
                    } else {
                        Label(LocalizedStringKey(profile.displayName), systemImage: "building.2")
                    }
                }
            }
            Divider()
            Button("Legg til firma …", systemImage: "plus") { store.addCompanyProfile() }
            Button("Koble til firma fra synk-mappe …", systemImage: "externaldrive") {
                store.connectCompanyProfileFromSyncFolder()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "building.2.crop.circle.fill")
                    .font(.system(size: 24)).foregroundStyle(AppPalette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(store.companyProfiles.first(where: { $0.id == store.activeCompanyProfileID })?.displayName ?? "Mini Regnskap"))
                        .font(AppTypography.rowTitle).lineLimit(1)
                    Text(store.state.company.organizationNumber.isEmpty ? "Velg firmaprofil" : "Org.nr. \(store.state.company.organizationNumber)")
                        .font(AppTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AppSurface.border))
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .accessibilityLabel("Velg firmaprofil")
    }

    private func openPurchaseEditor(_ draft: PurchaseDraft = PurchaseDraft()) {
        store.preparePurchaseDraftWindow(draft)
        openWindow(id: "purchase-editor", value: draft.id)
    }

    @ViewBuilder private func pendingBadge(for kind: InboxKind) -> some View {
        let count = DocumentInboxEngine.pendingCount(kind, in: store.state)
        if count > 0 {
            Text(count.formatted())
                .font(AppTypography.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(DashboardPalette.amber, in: Capsule())
        }
    }

    private func sidebarItem(_ section: AppSection) -> some View {
        Label(LocalizedStringKey(section.rawValue), systemImage: section.symbol)
            .tag(section)
            .foregroundStyle(selection == section ? Color.white : Color.primary)
            .listRowBackground(selection == section ? AppPalette.accent : Color.clear)
    }
}

private enum OverviewSheetRoute: Identifiable {
    case newEntry
    case newInvoice
    case invoice(SalesDocument)
    case journal(JournalEntry)
    case purchasePayment(PurchaseRecord)

    var id: String {
        switch self {
        case .newEntry: "new-entry"
        case .newInvoice: "new-invoice"
        case let .invoice(document): "invoice-\(document.id)"
        case let .journal(entry): "journal-\(entry.id)"
        case let .purchasePayment(purchase): "purchase-\(purchase.id)"
        }
    }
}

struct OverviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.locale) private var locale
    @Binding var selection: AppSection?
    @State private var activeSheet: OverviewSheetRoute?
    @State private var showAllDeadlines = false
    @State private var showHandledDeadlines = false

    private var income: Int64 { store.accountTotal(category: .income, year: store.selectedYear) }
    private var expenses: Int64 { store.accountTotal(category: .expense, year: store.selectedYear) }
    private var openInvoices: [(SalesDocument, Int64)] {
        store.state.documents
            .filter { $0.kind == .invoice }
            .compactMap { document in
                let outstanding = LedgerEngine.outstanding(invoiceID: document.id, state: store.state)
                return outstanding > 0 ? (document, outstanding) : nil
            }
            .sorted { $0.0.dueOn < $1.0.dueOn }
    }
    private var openPurchases: [(PurchaseRecord, Int64)] {
        store.state.purchases
            .compactMap { purchase in
                let outstanding = PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state)
                return outstanding > 0 ? (purchase, outstanding) : nil
            }
            .sorted { $0.0.dueDate < $1.0.dueDate }
    }
    private var openReceivable: Int64 { openInvoices.reduce(0) { $0 + $1.1 } }
    private var bookedCashAndBank: Int64 {
        let codes = Set(store.paymentAccounts().map(\.code))
        return store.state.journal.flatMap(\.postings)
            .filter { codes.contains($0.account) }
            .reduce(Int64(0)) { $0 + $1.amountOre }
    }
    private var monthlyData: [MonthlyLedgerSummary] {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        var rows = (1...12).map { month -> MonthlyLedgerSummary in
            let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: store.selectedYear, month: month, day: 1)) ?? Date()
            return MonthlyLedgerSummary(month: month, label: formatter.string(from: date), income: 0, expenses: 0)
        }
        for entry in store.entries(in: store.selectedYear) {
            guard let month = Int(entry.date.dropFirst(5).prefix(2)), (1...12).contains(month) else { continue }
            for posting in entry.postings {
                guard let account = store.state.accounts.first(where: { $0.code == posting.account }) else { continue }
                if account.category == .income { rows[month - 1].income -= Double(posting.amountOre) / 100 }
                if account.category == .expense { rows[month - 1].expenses -= Double(posting.amountOre) / 100 }
            }
        }
        return rows
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                companyHeader
                HStack {
                    Spacer()
                    Button { activeSheet = .newEntry } label: { Label("Nytt bilag", systemImage: "doc.badge.plus") }
                    Button { activeSheet = .newInvoice } label: { Label("Ny faktura", systemImage: "plus") }.buttonStyle(.borderedProminent)
                }
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 16) {
                        HStack(spacing: 12) {
                            DashboardMetricCard(title: "Inntekter", amount: income, symbol: "arrow.down.left", color: DashboardPalette.blue)
                            DashboardMetricCard(title: "Kostnader", amount: expenses, symbol: "arrow.up.right", color: DashboardPalette.amber)
                            DashboardMetricCard(title: "Resultat før skatt", amount: income - expenses, symbol: "chart.line.uptrend.xyaxis", color: DashboardPalette.violet)
                        }
                        monthlyChart
                        recentEntries
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 16) {
                        invoicePaymentPanel.frame(maxWidth: .infinity)
                        deadlinePanel.frame(maxWidth: .infinity)
                        focusPanel.frame(maxWidth: .infinity)
                    }.frame(width: 340)
                }
            }.padding(AppSpacing.page)
        }
        .sheet(item: $activeSheet) { route in
            switch route {
            case .newEntry: ManualEntryEditor()
            case .newInvoice: DraftEditor(draft: InvoiceDraft())
            case let .invoice(document): IssuedDocumentDetail(document: document)
            case let .journal(entry): JournalEntryDetail(entry: entry)
            case let .purchasePayment(purchase): PurchasePaymentEditor(purchase: purchase)
            }
        }
    }

    private var companyHeader: some View {
        HStack(spacing: 16) {
            companyMark
            VStack(alignment: .leading, spacing: 7) {
                Text(store.state.company.name.isEmpty ? "Mini Regnskap" : store.state.company.name)
                    .font(.system(size: 25, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if store.state.company.name.isEmpty {
                        Text("Sett opp firmaet ditt").font(AppTypography.caption.weight(.medium)).foregroundStyle(.secondary)
                    } else {
                        Text(store.state.company.selectedBusinessForm == .enk ? "ENK" : "AS")
                            .font(AppTypography.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 4)
                            .background(DashboardPalette.blue.opacity(0.12), in: Capsule())
                    }
                    if !store.state.company.organizationNumber.isEmpty {
                        Text("Org.nr. \(store.state.company.organizationNumber)").font(AppTypography.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 8)
            YearPicker()
        }
        .padding(18)
        .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AppSurface.border))
    }

    @ViewBuilder private var companyMark: some View {
        if let path = store.state.company.logoPath, let url = store.attachmentURL(path), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: 58, height: 58)
                .padding(8).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 15))
        } else {
            Image(systemName: "building.2.crop.circle.fill").font(.system(size: 42))
                .symbolRenderingMode(.palette).foregroundStyle(DashboardPalette.blue, DashboardPalette.blue.opacity(0.15))
                .frame(width: 66, height: 66)
        }
    }

    private var monthlyChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Resultat").font(.title3.weight(.semibold))
                    Text("Inntekter og kostnader per måned · \(String(store.selectedYear))").font(AppTypography.caption).foregroundStyle(.secondary)
                }
                Spacer()
                chartLegend
            }
            Chart(monthlyData) { month in
                BarMark(x: .value("Måned", month.month), y: .value("Beløp", month.income))
                    .foregroundStyle(by: .value("Type", "Inntekter"))
                    .position(by: .value("Type", "Inntekter"))
                    .cornerRadius(3)
                BarMark(x: .value("Måned", month.month), y: .value("Beløp", month.expenses))
                    .foregroundStyle(by: .value("Type", "Kostnader"))
                    .position(by: .value("Type", "Kostnader"))
                    .cornerRadius(3)
            }
            .chartXScale(domain: 0...13)
            .chartForegroundStyleScale([
                "Inntekter": DashboardPalette.blue.gradient,
                "Kostnader": DashboardPalette.amber.gradient
            ])
            .chartXAxis {
                AxisMarks(values: Array(1...12)) { axis in
                    AxisGridLine().foregroundStyle(.clear)
                    AxisTick()
                    AxisValueLabel {
                        if let month = axis.as(Int.self), let row = monthlyData.first(where: { $0.month == month }) {
                            Text(row.label)
                        }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 220)
            HStack(spacing: 18) {
                Label("NOK · bokført", systemImage: "checkmark.circle").font(AppTypography.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Resultat \(Money.format(income - expenses))").font(AppTypography.body.weight(.semibold)).monospacedDigit()
            }
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
    }

    private var chartLegend: some View {
        HStack(spacing: 12) {
            Label("Inntekter", systemImage: "circle.fill").font(AppTypography.caption).foregroundStyle(DashboardPalette.blue)
            Label("Kostnader", systemImage: "circle.fill").font(AppTypography.caption).foregroundStyle(DashboardPalette.amber)
        }
    }

    private var recentEntries: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Siste føringer").font(AppTypography.rowTitle)
                Spacer()
                Text(String(store.selectedYear)).font(AppTypography.caption).foregroundStyle(.secondary)
            }
            let entries = Array(store.entries(in: store.selectedYear).prefix(4))
            if entries.isEmpty {
                Label("Ingen bokførte bilag i dette året.", systemImage: "tray")
                    .font(AppTypography.body).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
            } else {
                ForEach(entries) { entry in
                    JournalShortcutRow(entry: entry) { activeSheet = .journal(entry) }
                    if entry.id != entries.last?.id { Divider() }
                }
            }
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
    }

    private var deadlinePanel: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = DateOnly.string(from: context.date)
            let deadlines = DeadlinePlanner.upcoming(in: store.state, asOf: today,
                horizonDays: 365, includeHandled: showHandledDeadlines)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Kommende frister", systemImage: "calendar.badge.clock")
                            .font(AppTypography.sectionTitle)
                        Text("Neste 12 måneder")
                            .font(AppTypography.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    AppDateText(value: today).font(AppTypography.caption).foregroundStyle(.secondary)
                }
                if deadlines.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ingen åpne frister de neste 12 månedene")
                            .font(AppTypography.rowTitle)
                        Text("Kontroller at MVA- og lønnsplikter som gjelder, er slått på under Innstillinger.")
                            .font(AppTypography.caption).foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(Array(deadlines.prefix(showAllDeadlines ? deadlines.count : 5))) { deadline in
                        deadlineRow(deadline, today: today)
                        if deadline.id != deadlines.prefix(showAllDeadlines ? deadlines.count : 5).last?.id { Divider() }
                    }
                    if deadlines.count > 5 {
                        Button(showAllDeadlines ? "Vis færre" : "Vis alle frister") {
                            showAllDeadlines.toggle()
                        }.buttonStyle(.link)
                    }
                }
                HStack {
                    Button(showHandledDeadlines ? "Skjul håndterte" : "Vis håndterte") {
                        showHandledDeadlines.toggle()
                    }.buttonStyle(.link)
                    Spacer()
                    Button("Tilpass") { selection = .settings }.buttonStyle(.link)
                }
                Text("Avhuking lagres lokalt og skjuler påminnelsen. Den sender ingen melding eller betaling. Kontroller alltid fristen hos myndighetene.")
                    .font(AppTypography.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AppSurface.border))
        }
    }

    private func deadlineRow(_ deadline: BusinessDeadline, today: String) -> some View {
        let handled = DeadlinePlanner.isHandled(deadline, in: store.state)
        let days = DateOnly.days(from: today, to: deadline.dueOn) ?? 0
        return HStack(alignment: .top, spacing: 10) {
            Button {
                store.perform { state in
                    try DeadlinePlanner.record(deadline, handled: !handled, on: today, in: &state)
                }
            } label: {
                Image(systemName: handled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(handled ? DashboardPalette.teal : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(deadline.kind == .vat && handled &&
                store.state.vatSettlements.contains(where: { "vat-\($0.period.id)" == deadline.id && $0.status == .submittedExternal }))
            .accessibilityLabel(handled ? "Vis påminnelsen igjen" : "Marker som håndtert manuelt")
            VStack(alignment: .leading, spacing: 5) {
                Text(LocalizedStringKey(deadline.title)).font(AppTypography.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(deadline.period).font(AppTypography.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    AppDateText(value: deadline.dueOn)
                    Text("·")
                    if handled { Text("Håndtert") }
                    else if days < 0 { Text("Forfalt") }
                    else if days == 0 { Text("I dag") }
                    else { Text("Om \(days) dager") }
                }
                .font(AppTypography.caption)
                .foregroundStyle(!handled && days <= 7 ? DashboardPalette.red : .secondary)
                Link("Sjekk fristen", destination: URL(string: deadline.sourceURL)!)
                    .font(AppTypography.caption)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var focusPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Til oppfølging", systemImage: "checklist")
                .font(AppTypography.sectionTitle)
                .padding(.bottom, 12)

            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Label("Bank og kontanter", systemImage: "building.columns")
                    .font(AppTypography.rowTitle)
                Text(Money.format(bookedCashAndBank)).font(.system(size: 21, weight: .semibold)).monospacedDigit()
                Text("Fra bokførte føringer · ikke bankavstemt")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 12)

            Divider()
            Button { selection = .vat } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: store.state.vatSettings.registered ? "checkmark.seal" : "info.circle")
                        .foregroundStyle(store.state.vatSettings.registered ? DashboardPalette.teal : DashboardPalette.amber)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MVA-status").font(AppTypography.rowTitle)
                        Text(LocalizedStringKey(store.state.vatSettings.registered
                             ? (store.state.vatSettings.enabled ? "MVA-funksjoner på" : "Registrert · dato/oppsett må kontrolleres")
                             : "Ikke registrert"))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, 12)

            Divider()
            Button { selection = .invoices } label: {
                HStack(spacing: 10) {
                    Image(systemName: "pencil.and.outline").foregroundStyle(DashboardPalette.violet)
                    Text("Fakturautkast").font(AppTypography.rowTitle)
                    Spacer()
                    Text(String(store.state.drafts.count)).font(.system(size: 18, weight: .semibold)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
        }
        .font(AppTypography.caption)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AppSurface.border))
    }

    private var invoicePaymentPanel: some View {
        InvoicePaymentReminderPanel(
            receivables: openInvoices.map { document, amount in
                PaymentReminderItem(id: document.id.uuidString, name: document.buyer.name,
                                    reference: String(document.number), dueOn: document.dueOn, amount: amount,
                                    onSelect: { activeSheet = .invoice(document) })
            },
            payables: openPurchases.map { purchase, amount in
                PaymentReminderItem(id: purchase.id.uuidString, name: purchase.supplierName,
                                    reference: purchase.invoiceNumber,
                                    dueOn: purchase.dueDate, amount: amount,
                                    onSelect: { activeSheet = .purchasePayment(purchase) })
            },
            onShowReceivables: { selection = .openReceivables },
            onShowPayables: { selection = .openPayables }
        )
    }
}

private struct PaymentReminderItem: Identifiable {
    let id: String
    let name: String
    let reference: String
    let dueOn: String
    let amount: Int64
    let onSelect: () -> Void
}

private struct InvoicePaymentReminderPanel: View {
    let receivables: [PaymentReminderItem]?
    let payables: [PaymentReminderItem]?
    let onShowReceivables: () -> Void
    let onShowPayables: () -> Void

    private var today: String { DateOnly.today }
    private var horizon: String { DateOnly.addDays(30, to: today) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Fakturaer til oppfølging", systemImage: "calendar.badge.clock")
                    .font(.system(size: 19, weight: .semibold))
                Text("Forfalt eller forfaller innen 30 dager.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
            if let receivables {
                group("Kunder må betale deg", items: receivables,
                      empty: "Ingen åpne kundefakturaer forfaller innen 30 dager.", action: onShowReceivables)
            }
            if let payables {
                if receivables != nil { Divider() }
                group("Du må betale leverandører", items: payables,
                      empty: "Ingen åpne leverandørfakturaer forfaller innen 30 dager.", action: onShowPayables)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AppSurface.border))
    }

    @ViewBuilder private func group(_ title: String, items: [PaymentReminderItem], empty: String,
                                    action: @escaping () -> Void) -> some View {
        let visible = items.filter { $0.dueOn <= horizon }
        let overdue = visible.filter { $0.dueOn < today }
        let dueSoon = visible.filter { $0.dueOn >= today }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 15, weight: .medium))
                Spacer()
                Text(String(visible.count)).font(.system(size: 14)).monospacedDigit()
                    .foregroundStyle(visible.contains(where: { $0.dueOn < today }) ? DashboardPalette.red : .secondary)
            }
            if visible.isEmpty {
                Text(empty).font(.system(size: 14)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if !overdue.isEmpty {
                    Text("Forfalt").font(.system(size: 13, weight: .medium)).foregroundStyle(DashboardPalette.red)
                    ForEach(overdue.prefix(2)) { item in reminderRow(item, overdue: true) }
                }
                if !dueSoon.isEmpty {
                    Text("Forfaller innen 30 dager").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    ForEach(dueSoon.prefix(2)) { item in reminderRow(item, overdue: false) }
                }
                Button("Se alle") { action() }.buttonStyle(.link)
            }
        }
    }

    private func reminderRow(_ item: PaymentReminderItem, overdue: Bool) -> some View {
        Button(action: item.onSelect) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: overdue ? "exclamationmark.circle.fill" : "clock")
                    .foregroundStyle(overdue ? DashboardPalette.red : DashboardPalette.amber)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.name.isEmpty ? "Faktura" : item.name)
                            .font(.system(size: 15, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.format(item.amount))
                            .font(.system(size: 14, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if !item.reference.isEmpty {
                        Text("Faktura \(item.reference)")
                            .font(.system(size: 13))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 4) {
                        Text("Forfall")
                        AppDateText(value: item.dueOn)
                    }
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Åpne faktura og registrer betaling")
    }
}

private struct MonthlyLedgerSummary: Identifiable {
    let month: Int
    let label: String
    var income: Double
    var expenses: Double
    var id: Int { month }
}

private struct DashboardMetricCard: View {
    let title: String
    let valueText: String
    let symbol: String
    let color: Color

    init(title: String, amount: Int64, symbol: String, color: Color) {
        self.title = title; self.valueText = Money.format(amount); self.symbol = symbol; self.color = color
    }

    init(title: String, count: Int, symbol: String, color: Color) {
        self.title = title; self.valueText = count.formatted(.number); self.symbol = symbol; self.color = color
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(AppTypography.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                Text(valueText).font(.system(size: 22, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
            }
            Spacer(minLength: 0)
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(color)
                .frame(width: 34, height: 34).background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottom) { Rectangle().fill(color.opacity(0.65)).frame(height: 2).padding(.horizontal, 16) }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(AppSurface.border))
    }
}

private enum DashboardPalette {
    static let blue = AppPalette.accent
    static let amber = Color(red: 0.73, green: 0.55, blue: 0.28)
    static let violet = Color(red: 0.49, green: 0.44, blue: 0.66)
    static let teal = Color(red: 0.29, green: 0.54, blue: 0.49)
    static let red = Color(red: 0.69, green: 0.33, blue: 0.31)
}

struct YearPicker: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        HStack(spacing: 6) {
            Text("År").foregroundStyle(.secondary)
            TextField("År", value: $store.selectedYear, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder).frame(width: 72)
        }.frame(width: 105)
    }
}

struct LedgerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @State private var newEntry = false
    @State private var reverseEntry: JournalEntry?
    @State private var search = ""
    var entries: [JournalEntry] {
        store.entries(in: store.selectedYear).filter { entry in
            let isPurchaseVoucher = [.manual, .reversal, .purchase].contains(entry.source) && !entry.postings.contains { posting in
                store.state.accounts.first(where: { $0.code == posting.account })?.category == .income
            }
            return isPurchaseVoucher && (search.isEmpty || "\(entry.number) \(entry.memo) \(entry.reference)".localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                SectionTitle(title: "Bilag", subtitle: "Kjøpsbilag og andre føringer. Bokførte føringer er låst.")
                YearPicker()
                Button { newEntry = true } label: { Label("Nytt bilag", systemImage: "plus") }.buttonStyle(.borderedProminent)
            }
            DocumentInboxView(kind: .purchase, process: startQueuedPurchase)
            TextField("Søk etter nummer, beskrivelse eller referanse", text: $search).textFieldStyle(.roundedBorder)
            if entries.isEmpty {
                EmptyPanel(title: "Ingen bilag", message: "Velg et annet år eller registrer et nytt bilag.", symbol: "books.vertical")
            } else {
                List(entries) { entry in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(entry.postings.enumerated()), id: \.offset) { _, posting in
                                HStack {
                                    Text(store.accountName(posting.account))
                                    Spacer()
                                    Text(posting.amountOre >= 0 ? "Debet" : "Kredit").foregroundStyle(.secondary)
                                    Text(Money.format(posting.amountOre.magnitude > UInt64(Int64.max) ? 0 : Int64(posting.amountOre.magnitude))).monospacedDigit().frame(width: 130, alignment: .trailing)
                                }
                            }
                            if !entry.reference.isEmpty { Text("Referanse: \(entry.reference)").foregroundStyle(.secondary) }
                            ForEach(entry.attachmentPaths, id: \.self) { path in
                                Button { store.openAttachment(path) } label: { Label(store.attachmentDisplayName(path), systemImage: "paperclip") }
                            }
                            if entry.source == .manual && !store.state.journal.contains(where: { $0.reversesID == entry.id }) {
                                Button("Tilbakefør bilaget …") { reverseEntry = entry }.padding(.top, 5)
                            }
                            if let reversed = store.state.journal.first(where: { $0.reversesID == entry.id }) {
                                Text("Tilbakeført med bilag #\(reversed.number)").foregroundStyle(.secondary)
                            }
                        }.font(AppTypography.body).padding(.vertical, 10).padding(.leading, 6)
                    } label: {
                        HStack(spacing: 15) {
                            Text("#\(entry.number)").monospacedDigit().frame(width: 65, alignment: .leading)
                            AppDateText(value: entry.date).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                            Text(entry.memo).lineLimit(2)
                            Spacer()
                            Text(sourceName(entry.source)).font(AppTypography.caption).foregroundStyle(.secondary)
                            if !entry.attachmentPaths.isEmpty { Image(systemName: "paperclip").foregroundStyle(.secondary) }
                        }.padding(.vertical, 6)
                    }
                }.listStyle(.inset)
            }
        }.padding(28)
            .sheet(isPresented: $newEntry) { ManualEntryEditor() }
            .sheet(item: $reverseEntry) { entry in ReverseEntryEditor(entry: entry) }
    }

    private func startQueuedPurchase(_ item: InboxDocument) {
        var draft: PurchaseDraft?
        if store.perform({ draft = try DocumentInboxEngine.startPurchase(item.id, in: &$0) }), let draft {
            store.preparePurchaseDraftWindow(draft)
            openWindow(id: "purchase-editor", value: draft.id)
        }
    }
}

private struct BankPurchasePaymentRequest {
    let statementID: UUID
    let lineID: UUID
    let purchaseID: UUID
    let amountOre: Int64
    let bankAccount: String
    let date: String
    let supplierName: String
    let invoiceNumber: String
}

struct ReportsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var bankAccount = "1920"
    @State private var bankPaymentRequest: BankPurchasePaymentRequest?
    @State private var confirmsBankPayment = false
    @State private var bankPaymentError: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    SectionTitle(title: "Rapporter og sikkerhetskopi", subtitle: "CSV-rapporter, SAF-T-forhåndskontroll og sikker overlevering.")
                    YearPicker()
                }
                reportRow("Bilagsjournal", description: "Alle posteringer og bilagsreferanser for valgt år.", symbol: "books.vertical") {
                    store.exportCSV(CSVExporter.journal(state: store.state, year: store.selectedYear), name: "Bilagsjournal-\(store.selectedYear).csv")
                } printAction: { store.printReport(title: "Bilagsjournal · \(store.selectedYear)", csv: CSVExporter.journal(state: store.state, year: store.selectedYear)) }
                reportRow("Resultat og kontooversikt", description: "Inntekter, kostnader og kontobevegelser i valgt år.", symbol: "chart.bar") {
                    store.exportCSV(CSVExporter.summary(state: store.state, year: store.selectedYear), name: "Kontooversikt-\(store.selectedYear).csv")
                } printAction: { store.printReport(title: "Resultat og kontooversikt · \(store.selectedYear)", csv: CSVExporter.summary(state: store.state, year: store.selectedYear)) }
                reportRow("Kundefordringer", description: "Fakturaer, kreditnotaer og betalinger til og med 31. desember.", symbol: "person.text.rectangle") {
                    store.exportCSV(CSVExporter.customers(state: store.state, year: store.selectedYear), name: "Kundefordringer-\(store.selectedYear).csv")
                } printAction: { store.printReport(title: "Kundefordringer · \(store.selectedYear)", csv: CSVExporter.customers(state: store.state, year: store.selectedYear)) }
                Divider().padding(.vertical, 6)
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle(title: "Bankavstemming", subtitle: "Sammenlign bankens CSV med regnskapet. Velg faktura før en betaling bokføres.")
                    HStack {
                        Picker("Bankkonto", selection: $bankAccount) {
                            ForEach(store.paymentAccounts()) { account in
                                let name = accountDisplayName(account, companyName: store.state.company.name,
                                                              bankAccount: store.state.company.bankAccount)
                                Text("\(account.code) · \(name)").tag(account.code)
                            }
                        }.frame(maxWidth: 360)
                        Button("Importer kontoutskrift …") { store.importBankStatement(account: bankAccount) }
                    }
                    ForEach(store.state.bankStatements) { statement in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("\(store.accountName(statement.account)) · \(statement.fileName)").font(AppTypography.rowTitle)
                                Spacer()
                                Text(BankReconciliation.isReconciled(statement, state: store.state) ? "Ferdig avstemt" : "\(statement.activeMatches.count) av \(statement.lines.count) avstemt")
                                    .foregroundStyle(BankReconciliation.isReconciled(statement, state: store.state) ? .green : .secondary)
                            }
                            ForEach(statement.lines) { line in
                                let matched = statement.activeMatches.contains(where: { $0.statementLineID == line.id })
                                HStack(alignment: .top) {
                                    Image(systemName: matched ? "checkmark.circle.fill" : "circle").foregroundStyle(matched ? .green : .secondary)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 5) {
                                            AppDateText(value: line.date)
                                            Text("· \(line.description.isEmpty ? "Bankbevegelse" : line.description)")
                                        }
                                        Text(Money.format(line.amountOre)).font(AppTypography.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if !matched {
                                        let suggestions = BankReconciliation.suggestions(for: line, account: statement.account, state: store.state)
                                            .filter { candidate in !statement.activeMatches.contains(where: { $0.journalID == candidate.journalID }) }
                                        if let candidate = suggestions.first {
                                            Button("Koble til bilag #\(candidate.voucherNumber)") {
                                                store.matchBankLine(statementID: statement.id, lineID: line.id, journalID: candidate.journalID)
                                            }
                                        } else if line.amountOre < 0 {
                                            let purchases = BankReconciliation.purchasePaymentCandidates(for: line, state: store.state)
                                            if !purchases.isEmpty {
                                                Menu("Registrer betaling av kjøp …") {
                                                    ForEach(purchases) { purchase in
                                                        let invoice = purchase.invoiceNumber.isEmpty ? "" : " · #\(purchase.invoiceNumber)"
                                                        let remaining = PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state)
                                                        Button("\(purchase.supplierName)\(invoice) · Gjenstår \(Money.format(remaining))") {
                                                            bankPaymentRequest = BankPurchasePaymentRequest(
                                                                statementID: statement.id, lineID: line.id, purchaseID: purchase.id,
                                                                amountOre: -line.amountOre, bankAccount: statement.account, date: line.date,
                                                                supplierName: purchase.supplierName, invoiceNumber: purchase.invoiceNumber)
                                                            confirmsBankPayment = true
                                                        }
                                                    }
                                                }
                                            } else if store.state.purchases.contains(where: { $0.foreignDetails != nil && PurchaseEngine.outstanding(purchaseID: $0.id, in: store.state) > 0 }) {
                                                Text("Registrer valutabeløp og gebyr på kjøpet først, og koble deretter betalingen her.")
                                                    .font(AppTypography.caption).foregroundStyle(.secondary)
                                            } else {
                                                Text("Ingen åpne kjøp passer beløpet.").font(AppTypography.caption).foregroundStyle(.secondary)
                                            }
                                        } else { Text("Ingen likt beløp og dato funnet").font(AppTypography.caption).foregroundStyle(.secondary) }
                                    }
                                }.padding(.vertical, 5)
                            }
                            if BankReconciliation.isReconciled(statement, state: store.state) {
                                Label("Alle banklinjer og bokførte bevegelser på kontoen er koblet.", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                            } else {
                                Text("Avstemmingen er ikke ferdig før alle banklinjer og bokførte bevegelser i perioden er koblet.").font(AppTypography.caption).foregroundStyle(.secondary)
                            }
                        }.padding(16).background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                Divider().padding(.vertical, 6)
                reportRow("SAF-T fra annet regnskap", description: "Forhåndskontroller en SAF-T 1.30- eller 1.40-fil før migrering.", symbol: "arrow.down.doc", actionTitle: "Forhåndsvis SAF-T …") {
                    store.previewSAFTFile()
                }
                if let preview = store.saftPreview {
                    GroupBox("Forhåndskontroll · \(store.saftPreviewFileName ?? "SAF-T.xml")") {
                        VStack(alignment: .leading, spacing: 10) {
                            LabeledContent("SAF-T-versjon", value: preview.version)
                            LabeledContent("Foretak", value: preview.companyName.isEmpty ? "Ikke oppgitt" : preview.companyName)
                            LabeledContent("Organisasjonsnummer", value: preview.organizationNumber.isEmpty ? "Ikke oppgitt" : preview.organizationNumber)
                            LabeledContent("Rapportperiode i filen") {
                                if let start = preview.startDate, let end = preview.endDate {
                                    AppDateRangeText(start: start, end: end)
                                } else { Text("?") }
                            }
                            LabeledContent("Datoer med transaksjoner", value: "\(preview.transactionStartDate ?? "?") – \(preview.transactionEndDate ?? "?")")
                            LabeledContent("Transaksjoner", value: "\(preview.sourceTransactionCount)")
                            LabeledContent("Konti i filen", value: "\(preview.accounts.count)")
                            LabeledContent("Ubalanserte transaksjoner", value: "\(preview.unbalancedTransactionCount)")
                            LabeledContent("Ugyldige transaksjoner", value: "\(preview.invalidTransactionCount)")
                            LabeledContent("Linjer uten konto", value: "\(preview.missingAccountLineCount)")
                            let knownCodes = Set(store.state.accounts.map(\.code))
                            let unmapped = preview.accountCodesUsed.subtracting(knownCodes).sorted()
                            if !unmapped.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Kontoer som må kobles før import:").fontWeight(.semibold).foregroundStyle(.orange)
                                    ForEach(unmapped, id: \.self) { code in
                                        let sourceAccount = preview.accounts.first { $0.code == code }
                                        let sourceName = sourceAccount?.name.isEmpty == false ? (sourceAccount?.name ?? "") : "Uten kontonavn i filen"
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(code) · \(sourceName)").textSelection(.enabled)
                                            if let mainCode = code.split(separator: ":").first.map(String.init), mainCode != code,
                                               knownCodes.contains(mainCode) {
                                                Text("Dette er en underkonto fra kildesystemet. Den må kobles til riktig konto før regnskapstall kan importeres.")
                                                    .font(AppTypography.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                            Label("Dette er bare en forhåndskontroll. Ingen tall eller bilag er lagt inn i regnskapet ennå.", systemImage: "info.circle")
                                .foregroundStyle(.secondary).padding(.top, 4)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }
                }
                Divider().padding(.vertical, 6)
                reportRow("Sikkerhetskopi og overleveringspakke", description: "Regnskapsfil, vedlegg, faktura-PDF-er og CSV-rapporter i en kontrollert mappe.", symbol: "externaldrive", actionTitle: "Eksporter pakke …") { store.backup() }
                Button("Kontroller en sikkerhetskopi …") { store.verifyBackup() }
                Text("Pakken inneholder Mini Regnskap-data og rapporter, men er ikke SAF-T og kan ikke importeres direkte i et annet regnskapssystem. Oppbevar en kopi på en annen disk og kontroller at den kan leses.")
                    .font(AppTypography.body).foregroundStyle(.secondary)
                Button("Åpne lokal datamappe") { store.revealDataFolder() }
            }.padding(28)
        }
        .confirmationDialog("Registrer betaling fra kontoutskriften?", isPresented: $confirmsBankPayment, titleVisibility: .visible) {
            Button("Registrer betaling og avstem") {
                guard let request = bankPaymentRequest else { return }
                let succeeded = store.recordPurchasePaymentFromBankStatement(
                    statementID: request.statementID, lineID: request.lineID, purchaseID: request.purchaseID)
                if succeeded { bankPaymentRequest = nil }
                else {
                    bankPaymentError = store.errorMessage ?? "Betalingen kunne ikke registreres. Kontroller fakturaen og prøv igjen."
                    store.errorMessage = nil
                }
            }
            Button("Avbryt", role: .cancel) { bankPaymentRequest = nil }
        } message: {
            if let request = bankPaymentRequest {
                Text("Betal \(Money.format(request.amountOre)) til \(request.supplierName) fra \(store.accountName(request.bankAccount)) den \(request.date)?")
            }
        }
        .alert("Betalingen ble ikke registrert", isPresented: Binding(
            get: { bankPaymentError != nil }, set: { if !$0 { bankPaymentError = nil } }
        )) {
            Button("OK", role: .cancel) { bankPaymentError = nil }
        } message: {
            Text(bankPaymentError ?? "")
        }
    }
    private func reportRow(_ title: String, description: String, symbol: String, actionTitle: String? = nil, action: @escaping () -> Void, printAction: (() -> Void)? = nil) -> some View {
        HStack(spacing: 18) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary).frame(width: 38)
            VStack(alignment: .leading, spacing: 5) { Text(title).font(AppTypography.rowTitle); Text(description).foregroundStyle(.secondary) }
            Spacer()
            if let printAction { Button("Skriv ut", action: printAction) }
            Button(actionTitle ?? (title == "Full sikkerhetskopi" ? "Ta sikkerhetskopi …" : "Eksporter CSV …"), action: action)
        }.padding(20).background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct SettingsView: View {
    @State private var tab: Int
    init(initialTab: Int = 0) {
        _tab = State(initialValue: initialTab)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "gearshape.2").font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AppPalette.accent).frame(width: 44, height: 44)
                    .background(AppPalette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Innstillinger").font(.system(size: 24, weight: .bold))
                    Text("Firmaopplysninger og regnskapskontoer for dette firmaet.")
                        .font(.system(size: 14)).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.bottom, 20)
            HStack(spacing: 4) {
                tabButton("Firma", symbol: "building.2", value: 0)
                tabButton("Regnskapskontoer", symbol: "list.number", value: 1)
                tabButton("Synkronisering", symbol: "arrow.triangle.2.circlepath", value: 2)
            }.padding(4).background(AppSurface.card, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(AppSurface.border))
                .padding(.bottom, 22)
            if tab == 0 { CompanySettingsView() }
            else if tab == 1 { AccountsView() }
            else { FolderSyncSettingsView() }
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(AppSurface.quiet)
    }

    private func tabButton(_ label: String, symbol: String, value: Int) -> some View {
        Button { tab = value } label: {
            Label(label, systemImage: symbol)
                .font(.system(size: 14, weight: tab == value ? .semibold : .medium))
                .foregroundStyle(tab == value ? AppPalette.accent : Color.secondary)
                .frame(maxWidth: .infinity).padding(.horizontal, 14).padding(.vertical, 10)
                .background(tab == value ? AppPalette.accent.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
    }
}

private struct FolderSyncSettingsView: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(title: "Synkroniser regnskap mellom Macer", subtitle: "Velg synkroniseringsmappe for dette firmaet. Nye endringer lagres automatisk som versjoner.")
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.icloud").font(.system(size: 30)).foregroundStyle(AppPalette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.syncFolderName ?? "Ingen delt mappe valgt").font(AppTypography.rowTitle)
                    Text(store.syncStatus).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Spacer()
            }.padding(18).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button("Velg mappe for synkronisering …") { store.chooseSyncFolder() }.buttonStyle(.borderedProminent)
                Button("Synkroniser nå") { _ = store.syncNow() }.disabled(store.syncFolderName == nil)
            }
            Text("Velg en mappe i iCloud Drive, Google Drive eller en annen synkronisert mappe. På den andre Macen velger du «Koble til firma fra synk-mappe» og peker til samme mappe. Bruk én Mac om gangen og vent til iCloud Drive eller Google Drive viser at opplastingen er ferdig før du bytter maskin.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.top, 12).frame(maxWidth: 900, alignment: .leading)
    }
}

func sourceName(_ source: JournalSource) -> String {
    switch source {
    case .manual: return "Manuelt bilag"
    case .invoice: return "Faktura"
    case .creditNote: return "Kreditnota"
    case .payment: return "Betaling"
    case .paymentReversal: return "Angret kundebetaling"
    case .reversal: return "Tilbakeføring"
    case .vatSettlement: return "MVA-oppgjør"
    case .vatMovement: return "MVA-betaling / renter"
    case .externalSale: return "Salg fra eksternt system"
    case .purchase: return "Leverandørkjøp"
    case .purchasePayment: return "Betaling av kjøp"
    case .purchaseReversal: return "Tilbakeføring kjøp"
    case .purchasePaymentReversal: return "Angret kjøpsbetaling"
    case .supplementaryClaim: return "Tilleggskrav"
    case .supplementaryClaimReversal: return "Tilbakeføring av tilleggskrav"
    case .nonCashSettlement: return "Oppgjør uten bankbetaling"
    case .nonCashSettlementReversal: return "Tilbakeføring av oppgjør"
    case .debtForgiveness: return "Ettergivelse av fordring"
    case .debtForgivenessReversal: return "Tilbakeføring av ettergivelse"
    case .fxRevaluation: return "Valutarevaluering"
    case .badDebtWriteOff: return "Tapsføring av fordring"
    case .badDebtRecovery: return "Innbetaling etter tapsføring"
    }
}

struct PurchaseOverviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: AppSection?
    @State private var paymentToReverse: PurchasePayment?
    @State private var reminderPayment: PurchaseRecord?
    @State private var confirmPaymentReversal = false
    private var entries: [JournalEntry] {
        store.entries(in: store.selectedYear).filter { entry in
            [.manual, .reversal, .purchase, .purchaseReversal].contains(entry.source) && !entry.postings.contains { posting in
                store.state.accounts.first(where: { $0.code == posting.account })?.category == .income
            }
        }.sorted { $0.date > $1.date }
    }
    private var openPurchaseReminders: [PaymentReminderItem] {
        store.state.purchases.compactMap { purchase in
            let amount = PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state)
            guard amount > 0 else { return nil }
            return PaymentReminderItem(id: purchase.id.uuidString, name: purchase.supplierName,
                                       reference: purchase.invoiceNumber,
                                       dueOn: purchase.dueDate, amount: amount,
                                       onSelect: { reminderPayment = purchase })
        }.sorted { $0.dueOn < $1.dueOn }
    }
    private var paymentsInYear: [PurchasePayment] {
        store.state.purchasePayments.filter { $0.date.hasPrefix("\(store.selectedYear)-") }
            .sorted { $0.date > $1.date }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    SectionTitle(title: "Kjøpsoversikt", subtitle: "Kostnader og bilag registrert for valgt år.")
                    Spacer()
                    YearPicker()
                    Button("Bilag") { selection = .purchaseVouchers }
                    Button("Kjøpsrapport") { selection = .purchaseReport }
                    Button { openPurchaseEditor() } label: { Label("Nytt kjøp", systemImage: "plus") }.buttonStyle(.borderedProminent)
                }
                DocumentInboxView(kind: .purchase, process: startQueuedPurchase)
                HStack(spacing: 14) {
                    DashboardMetricCard(title: "Kostnader", amount: store.accountTotal(category: .expense, year: store.selectedYear), symbol: "arrow.up.right", color: DashboardPalette.amber)
                    DashboardMetricCard(title: "Bilag", count: entries.count, symbol: "doc.text", color: DashboardPalette.blue)
                }
                InvoicePaymentReminderPanel(receivables: nil, payables: openPurchaseReminders,
                                             onShowReceivables: {}, onShowPayables: { selection = .openPayables })
                if !paymentsInYear.isEmpty {
                    GroupBox("Betalinger i valgt år") {
                        VStack(spacing: 0) {
                            ForEach(paymentsInYear.prefix(12)) { payment in
                                let purchase = store.state.purchases.first { $0.id == payment.purchaseID }
                                let reversed = PurchaseEngine.isReversed(payment, in: store.state)
                                HStack(spacing: 12) {
                                    Image(systemName: reversed ? "arrow.uturn.backward.circle" : "banknote")
                                        .foregroundStyle(reversed ? Color.secondary : DashboardPalette.teal)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(purchase?.supplierName ?? "Ukjent leverandør").font(AppTypography.rowTitle)
                                        HStack(spacing: 5) {
                                            AppDateText(value: payment.date)
                                            Text("Faktura \(purchase?.invoiceNumber ?? "") · \(store.accountName(payment.account))")
                                        }.font(AppTypography.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text(Money.format(payment.amountOre)).monospacedDigit()
                                        if let foreign = payment.foreignDetails {
                                            Text("Betalt \(String(format: "%lld,%02lld", foreign.paidForeignMinor / 100, foreign.paidForeignMinor % 100)) \(purchase?.foreignDetails?.currencyCode ?? "") · trukket \(Money.format(foreign.actualDebitOre))")
                                                .font(AppTypography.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    if reversed {
                                        Label("Angret", systemImage: "checkmark.circle.fill")
                                            .font(AppTypography.caption).foregroundStyle(.secondary)
                                    } else {
                                        Button("Angre betaling", role: .destructive) {
                                            paymentToReverse = payment
                                            confirmPaymentReversal = true
                                        }.buttonStyle(.bordered)
                                    }
                                }.padding(.vertical, 10)
                                if payment.id != paymentsInYear.prefix(12).last?.id { Divider() }
                            }
                        }.padding(.horizontal, 12)
                    }
                }
                if !store.state.purchaseDrafts.isEmpty {
                    GroupBox("Kjøpsutkast") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(store.state.purchaseDrafts) { draft in
                                Button { openPurchaseEditor(draft) } label: {
                                    HStack {
                                        Text(draft.supplierName.isEmpty ? "Uten leverandør" : draft.supplierName)
                                        Spacer()
                                        AppDateText(value: draft.invoiceDate).foregroundStyle(.secondary)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }.padding(12)
                    }
                }
                GroupBox("Nylige kjøpsbilag") {
                    if entries.isEmpty {
                        EmptyPanel(title: "Ingen kjøpsbilag", message: "Registrer et kjøp eller dra inn en leverandørfaktura under Bilag.", symbol: "tray")
                            .frame(height: 180)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(entries.prefix(8)) { entry in
                                HStack(spacing: 12) {
                                    Image(systemName: entry.attachmentPaths.isEmpty ? "doc.text" : "doc.text.image").foregroundStyle(DashboardPalette.blue)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.memo).lineLimit(1)
                                        HStack(spacing: 4) {
                                            Text("#\(entry.number) ·")
                                            AppDateText(value: entry.date)
                                            Text("· \(sourceName(entry.source))")
                                        }.font(AppTypography.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Money.format(entry.postings.filter { posting in store.state.accounts.first(where: { $0.code == posting.account })?.category == .expense }.reduce(0) { $0 + $1.amountOre }))
                                        .monospacedDigit()
                                    if let purchase = store.state.purchases.first(where: { $0.journalID == entry.id }),
                                       PurchaseEngine.canCorrect(purchase, in: store.state) {
                                        Button("Korriger kjøp") { openPurchaseCorrection(purchase) }
                                            .buttonStyle(.bordered)
                                            .help("Rett registreringen uten å slette bilagshistorikken")
                                    }
                                }.padding(.vertical, 10)
                                if entry.id != entries.prefix(8).last?.id { Divider() }
                            }
                        }.padding(.horizontal, 12)
                    }
                }
                Text("Kjøp registreres med dokumentasjon og leverandørgjeld. EHF-innboks er ikke koblet til ennå.")
                    .font(AppTypography.body).foregroundStyle(.secondary)
            }.padding(28)
        }
        .confirmationDialog("Angre registrert betaling?", isPresented: $confirmPaymentReversal, titleVisibility: .visible) {
            Button("Angre betaling", role: .destructive) {
                guard let payment = paymentToReverse else { return }
                _ = store.perform { _ = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Feilregistrert betaling", in: &$0) }
                paymentToReverse = nil
            }
            Button("Avbryt", role: .cancel) { paymentToReverse = nil }
        } message: {
            Text("Appen lager et nytt bilag som fører betalingskonto og leverandørgjeld tilbake til saldoen før betalingen. Den gamle betalingen beholdes i historikken. Deretter kan du registrere betalingen med riktig dato. Angring kan ikke bokføres i en låst MVA-periode.")
        }
        .sheet(item: $reminderPayment) { PurchasePaymentEditor(purchase: $0) }
    }

    private func openPurchaseEditor(_ draft: PurchaseDraft = PurchaseDraft()) {
        store.preparePurchaseDraftWindow(draft)
        openWindow(id: "purchase-editor", value: draft.id)
    }

    private func openPurchaseCorrection(_ purchase: PurchaseRecord) {
        var draft = PurchaseDraft()
        draft.correctsPurchaseID = purchase.id
        draft.supplierName = purchase.supplierName
        draft.supplierOrganizationNumber = purchase.supplierOrganizationNumber
        draft.invoiceNumber = purchase.invoiceNumber
        draft.invoiceDate = purchase.invoiceDate
        draft.dueDate = purchase.dueDate
        draft.lines = purchase.lines
        draft.attachmentPaths = purchase.attachmentPaths
        draft.foreignDetails = purchase.foreignDetails
        openPurchaseEditor(draft)
    }

    private func startQueuedPurchase(_ item: InboxDocument) {
        var draft: PurchaseDraft?
        if store.perform({ draft = try DocumentInboxEngine.startPurchase(item.id, in: &$0) }), let draft {
            openPurchaseEditor(draft)
        }
    }
}

struct PurchaseReportView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.locale) private var locale
    private var rows: [(code: String, name: String, amount: Int64)] {
        let entries = store.entries(in: store.selectedYear)
        return store.accounts(category: .expense).compactMap { account in
            let amount = entries.flatMap(\.postings).filter { $0.account == account.code }.reduce(Int64(0)) { $0 + $1.amountOre }
            return amount == 0 ? nil : (account.code, account.name, amount)
        }.sorted { $0.amount > $1.amount }
    }
    private var csv: String {
        (["År;Kontonummer;Konto;Kostnad i NOK"] + rows.map { "\(store.selectedYear);\($0.code);\($0.name.replacingOccurrences(of: ";", with: ","));\(Money.format($0.amount))" }).joined(separator: "\n")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                SectionTitle(title: "Kjøpsrapport", subtitle: "Kostnader fordelt på konto fra bokførte bilag.")
                Spacer(); YearPicker()
                Button { store.exportCSV(csv, name: "Kjopsrapport-\(store.selectedYear).csv") } label: { Label("Eksporter CSV …", systemImage: "square.and.arrow.down") }
            }
            if rows.isEmpty { EmptyPanel(title: "Ingen kostnader", message: "Det finnes ingen bokførte kostnader i valgt år.", symbol: "chart.pie") }
            else {
                List(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(row.code).monospacedDigit().frame(width: 55, alignment: .leading)
                        Text(row.name)
                        Spacer()
                        Text(Money.format(row.amount)).monospacedDigit()
                    }.padding(.vertical, 4)
                }.listStyle(.inset)
            }
        }.padding(28)
    }
}

struct PurchaseEHFOverviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SectionTitle(title: "EHF-oversikt", subtitle: "Oversikt over elektroniske leverandørfakturaer.")
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("EHF-innboks er ikke koblet til", systemImage: "tray.and.arrow.down")
                            .font(AppTypography.rowTitle)
                        Text("Mini Regnskap henter eller tolker foreløpig ikke EHF-fakturaer. Ingen leverandørdokumenter er importert automatisk.")
                            .foregroundStyle(.secondary)
                        Button { openPurchaseEditor() } label: { Label("Registrer kjøp manuelt", systemImage: "plus") }
                            .buttonStyle(.borderedProminent)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                GroupBox("Dette mangler før EHF kan tas i bruk") {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Mottak gjennom registrert Peppol-aksesspunkt", systemImage: "circle")
                        Label("Kontroll av XML, leverandør, beløp og MVA før bokføring", systemImage: "circle")
                        Label("Sikker kobling mellom EHF-faktura, bilag og betalingsstatus", systemImage: "circle")
                    }.foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
            }.padding(28)
        }
    }

    private func openPurchaseEditor(_ draft: PurchaseDraft = PurchaseDraft()) {
        store.preparePurchaseDraftWindow(draft)
        openWindow(id: "purchase-editor", value: draft.id)
    }
}

private struct PlannedRebillingView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var selection: AppSection?
    @State private var selectedEntryID: UUID?
    @State private var selectedCustomerID: UUID?

    private var purchaseEntries: [JournalEntry] {
        store.entries(in: store.selectedYear).filter { entry in
            let expenseTotal = entry.postings.filter { posting in
                store.state.accounts.first(where: { $0.code == posting.account })?.category == .expense
            }.reduce(Int64(0)) { $0 + $1.amountOre }
            return expenseTotal > 0 && !entry.postings.contains { posting in
                store.state.accounts.first(where: { $0.code == posting.account })?.category == .income
            }
        }
    }

    private var selectedEntry: JournalEntry? {
        purchaseEntries.first { $0.id == selectedEntryID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    SectionTitle(title: "Planlagt viderefakturering", subtitle: "Lag et fakturautkast fra et kjøpsbilag. Kontroller alltid beløp og MVA før utsending.")
                    Spacer(); YearPicker()
                }
                GroupBox("Velg kjøpsbilag og kunde") {
                    VStack(alignment: .leading, spacing: 14) {
                        if purchaseEntries.isEmpty {
                            EmptyPanel(title: "Ingen kjøpsbilag å velge", message: "Bokfør et kjøp med en kostnadskonto først.", symbol: "tray")
                                .frame(height: 150)
                        } else {
                            Picker("Kjøpsbilag", selection: $selectedEntryID) {
                                Text("Velg bilag").tag(Optional<UUID>.none)
                                ForEach(purchaseEntries) { entry in
                                    HStack(spacing: 4) {
                                        Text("#\(entry.number) ·")
                                        AppDateText(value: entry.date)
                                        Text("· \(entry.memo)")
                                    }.tag(Optional(entry.id))
                                }
                            }
                            Picker("Kunde", selection: $selectedCustomerID) {
                                Text("Velg kunde").tag(Optional<UUID>.none)
                                ForEach(store.state.customers) { customer in Text(customer.name).tag(Optional(customer.id)) }
                            }
                            if let entry = selectedEntry {
                                HStack {
                                    Text("Kostnadsbeløp fra bilaget")
                                    Spacer()
                                    Text(Money.format(expenseTotal(in: entry))).monospacedDigit().fontWeight(.semibold)
                                }.padding(.vertical, 4)
                            }
                            Button(action: createDraft) {
                                Label("Opprett fakturautkast", systemImage: "doc.badge.plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(selectedEntry == nil || selectedCustomerID == nil)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                Label("Utkastet bruker kjøpets netto kostnad som et startpunkt. Du må selv kontrollere eventuell viderefaktureringsavtale, påslag, salgskonto og riktig MVA-kode. Ingenting bokføres før du går gjennom og utsteder fakturaen.", systemImage: "info.circle")
                    .font(AppTypography.body).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(28)
        }
        .onAppear {
            if selectedEntryID == nil { selectedEntryID = purchaseEntries.first?.id }
            if selectedCustomerID == nil { selectedCustomerID = store.state.customers.first?.id }
        }
    }

    private func expenseTotal(in entry: JournalEntry) -> Int64 {
        entry.postings.filter { posting in
            store.state.accounts.first(where: { $0.code == posting.account })?.category == .expense
        }.reduce(Int64(0)) { $0 + $1.amountOre }
    }

    private func createDraft() {
        guard let sourceID = selectedEntryID, let customerID = selectedCustomerID else { return }
        let saved = store.perform { state in
            guard let source = state.journal.first(where: { $0.id == sourceID }),
                  state.customers.contains(where: { $0.id == customerID }) else {
                throw LedgerError("Kjøpsbilaget eller kunden finnes ikke lenger.")
            }
            let expenseRows = source.postings.compactMap { posting -> InvoiceLine? in
                guard let account = state.accounts.first(where: { $0.code == posting.account }),
                      account.category == .expense, posting.amountOre > 0 else { return nil }
                var line = InvoiceLine()
                line.description = "Viderefakturering: \(source.memo) · \(posting.account)"
                line.quantity = 1
                line.unitPriceOre = posting.amountOre
                line.revenueAccount = state.accounts.first(where: { $0.code == "3200" && $0.category == .income })?.code
                    ?? state.accounts.first(where: { $0.category == .income && $0.code.hasPrefix("3") })?.code
                    ?? "3200"
                // Deliberately leave VAT at Ingen MVA; the user must select the applicable treatment.
                line.taxCode = .none
                return line
            }
            guard !expenseRows.isEmpty else { throw LedgerError("Bilaget har ingen positiv kostnad som kan brukes som utkast.") }
            var draft = InvoiceDraft()
            draft.customerID = customerID
            draft.reference = "Viderefakturering fra bilag #\(source.number)"
            draft.note = "Utkast fra kjøpsbilag #\(source.number). Kontroller kostnader, påslag og MVA før fakturaen utstedes."
            draft.lines = expenseRows
            try LedgerEngine.saveDraft(draft, state: &state)
        }
        if saved { selection = .invoices }
    }
}

struct OpenPayablesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var paying: PurchaseRecord?

    private var openPurchases: [PurchaseRecord] {
        store.state.purchases.filter { PurchaseEngine.outstanding(purchaseID: $0.id, in: store.state) > 0 }
            .sorted { $0.dueDate < $1.dueDate }
    }

    private var balance: Int64 {
        let payableCodes = Set(store.state.accounts.filter { $0.category == .liability && $0.code == "2400" }.map(\.code))
        let credits = store.state.journal.flatMap(\.postings)
            .filter { payableCodes.contains($0.account) }
            .reduce(Int64(0)) { $0 + $1.amountOre }
        return max(0, -credits)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    SectionTitle(title: "Utestående fra kjøp (åpen post)", subtitle: "Åpne leverandørfakturaer og saldo på leverandørgjeld.")
                    Spacer()
                }
                HStack(spacing: 14) {
                    DashboardMetricCard(title: "Bokført leverandørgjeld", amount: balance, symbol: "clock", color: DashboardPalette.amber)
                }
                GroupBox("Åpne leverandørfakturaer") {
                    if openPurchases.isEmpty {
                        Text("Ingen åpne kjøp registrert i kjøpsmodulen.").foregroundStyle(.secondary).padding(12)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(openPurchases) { purchase in
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(purchase.supplierName).font(AppTypography.rowTitle)
                                        HStack(spacing: 5) {
                                            Text("\(purchase.invoiceNumber) · Forfall")
                                            AppDateText(value: purchase.dueDate)
                                        }.font(AppTypography.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Money.format(PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state))).monospacedDigit()
                                    Button("Registrer betaling") { paying = purchase }
                                }.padding(12)
                                Divider()
                            }
                        }
                    }
                }
                GroupBox {
                    Label("Saldoen på konto 2400 kan også omfatte gamle manuelle bilag. Listen over viser bare kjøp registrert i kjøpsmodulen; bankavstemming skjer separat.", systemImage: "info.circle")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
            }
            .padding(28)
        }
        .sheet(item: $paying) { PurchasePaymentEditor(purchase: $0) }
    }
}

struct SalesOverviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: AppSection?
    @State private var reminderInvoice: SalesDocument?
    @State private var selectedEntry: JournalEntry?
    private var entries: [JournalEntry] {
        store.entries(in: store.selectedYear).filter { entry in
            [.manual, .invoice, .creditNote, .reversal, .externalSale].contains(entry.source) && entry.postings.contains { posting in
                store.state.accounts.first(where: { $0.code == posting.account })?.category == .income
            }
        }.sorted { $0.date > $1.date }
    }
    private var openInvoices: [(SalesDocument, Int64)] {
        store.state.documents.filter { $0.kind == .invoice }.compactMap { document in
            let outstanding = LedgerEngine.outstanding(invoiceID: document.id, state: store.state)
            return outstanding > 0 ? (document, outstanding) : nil
        }.sorted { $0.0.dueOn < $1.0.dueOn }
    }
    private var receivableReminders: [PaymentReminderItem] {
        openInvoices.map { document, amount in
            PaymentReminderItem(id: document.id.uuidString, name: document.buyer.name,
                                reference: String(document.number), dueOn: document.dueOn, amount: amount,
                                onSelect: { reminderInvoice = document })
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    SectionTitle(title: "Salgsoversikt", subtitle: "Fakturaer og salg registrert fra andre systemer.")
                    Spacer(); YearPicker()
                }
                HStack(spacing: 14) {
                    DashboardMetricCard(title: "Salgsinntekter", amount: store.accountTotal(category: .income, year: store.selectedYear), symbol: "arrow.down.left", color: DashboardPalette.blue)
                    DashboardMetricCard(title: "Åpne fakturaer", count: openInvoices.count, symbol: "doc.text", color: DashboardPalette.violet)
                    DashboardMetricCard(title: "Utestående", amount: openInvoices.reduce(0) { $0 + $1.1 }, symbol: "clock", color: DashboardPalette.amber)
                }
                InvoicePaymentReminderPanel(receivables: receivableReminders, payables: nil,
                                             onShowReceivables: { selection = .openReceivables }, onShowPayables: {})
                DocumentInboxView(kind: .sale, process: startQueuedSale)
                HStack(spacing: 12) {
                    Label("Ny faktura fra sidemenyen", systemImage: "plus.circle.fill").font(AppTypography.body.weight(.medium))
                    Text("·")
                    Label("Andre systemer registreres med rapport og bilag", systemImage: "arrow.down.doc").font(AppTypography.body.weight(.medium))
                }.foregroundStyle(.secondary)
                GroupBox("Siste salg") {
                    if entries.isEmpty {
                        EmptyPanel(title: "Ingen salg registrert", message: "Opprett en faktura eller registrer en rapport fra et eksternt system.", symbol: "chart.line.uptrend.xyaxis")
                            .frame(height: 180)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(entries.prefix(10)) { entry in
                                JournalShortcutRow(entry: entry, amount: salesAmount(entry)) { selectedEntry = entry }
                                if entry.id != entries.prefix(10).last?.id { Divider() }
                            }
                        }.padding(.horizontal, 12)
                    }
                }
            }.padding(28)
        }
        .sheet(item: $reminderInvoice) { IssuedDocumentDetail(document: $0) }
        .sheet(item: $selectedEntry) { JournalEntryDetail(entry: $0) }
    }

    private func startQueuedSale(_ item: InboxDocument) {
        var draft: InvoiceDraft?
        if store.perform({ draft = try DocumentInboxEngine.startSale(item.id, in: &$0) }), let draft {
            store.prepareInvoiceDraftWindow(draft)
            openWindow(id: "invoice-draft", value: draft.id)
        }
    }
}

struct SalesReportView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.locale) private var locale
    private var rows: [(month: Int, amount: Int64)] {
        let monthTotals = (1...12).map { month in
            let total = store.entries(in: store.selectedYear).filter { Int($0.date.dropFirst(5).prefix(2)) == month }
                .reduce(Int64(0)) { $0 + salesAmount($1) }
            return (month, total)
        }
        return monthTotals
    }
    private var csv: String {
        (["År;Måned;Salgsinntekt i NOK"] + rows.map { "\(store.selectedYear);\($0.month);\(Money.format($0.amount))" }).joined(separator: "\n")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                SectionTitle(title: "Salgsrapport", subtitle: "Bokført salgsinntekt fordelt per måned. Inntektene vises netto for MVA.")
                Spacer(); YearPicker()
                Button { store.exportCSV(csv, name: "Salgsrapport-\(store.selectedYear).csv") } label: { Label("Eksporter CSV …", systemImage: "square.and.arrow.down") }
            }
            HStack(spacing: 14) {
                DashboardMetricCard(title: "Salgsinntekter", amount: store.accountTotal(category: .income, year: store.selectedYear), symbol: "chart.line.uptrend.xyaxis", color: DashboardPalette.blue)
                DashboardMetricCard(title: "Salg fra andre systemer", count: store.entries(in: store.selectedYear).filter { $0.source == .externalSale }.count, symbol: "arrow.down.doc", color: DashboardPalette.teal)
            }
            List(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack { Text(monthName(index + 1, locale: locale)); Spacer(); Text(Money.format(row.amount)).monospacedDigit() }.padding(.vertical, 4)
            }.listStyle(.inset)
        }.padding(28)
    }
}

struct OpenReceivablesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selected: SalesDocument?
    private var rows: [(SalesDocument, Int64)] {
        store.state.documents.filter { $0.kind == .invoice }.compactMap { document in
            let amount = LedgerEngine.outstanding(invoiceID: document.id, state: store.state)
            return amount > 0 ? (document, amount) : nil
        }.sorted { $0.0.dueOn < $1.0.dueOn }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionTitle(title: "Utestående fra salg (åpen post)", subtitle: "Fakturaer som ikke er fullt betalt. Registrer betaling på fakturaen.")
                if rows.isEmpty { EmptyPanel(title: "Ingen åpne poster", message: "Alle utstedte fakturaer er betalt, eller det finnes ingen fakturaer ennå.", symbol: "checkmark.circle") }
                else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(rows, id: \.0.id) { document, amount in
                            Button { selected = document } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Faktura \(document.number) · \(document.buyer.name)").font(AppTypography.body.weight(.medium))
                                        HStack(spacing: 5) {
                                            Text("Forfaller")
                                            AppDateText(value: document.dueOn)
                                        }.font(AppTypography.caption).foregroundStyle(document.dueOn < DateOnly.today ? DashboardPalette.red : Color.secondary)
                                    }
                                    Spacer()
                                    Text(Money.format(amount)).monospacedDigit()
                                }.padding(.vertical, 8)
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    }
                    .padding(12)
                    .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(28)
        }
        .sheet(item: $selected) { IssuedDocumentDetail(document: $0) }
    }
}

private func salesAmount(_ entry: JournalEntry) -> Int64 {
    -entry.postings.filter { posting in
        // Account class 3 is the operating-sales range; finance income is excluded.
        posting.account.hasPrefix("3")
    }.reduce(Int64(0)) { $0 + $1.amountOre }
}

private func monthName(_ month: Int, locale: Locale) -> String {
    let formatter = DateFormatter(); formatter.locale = locale; formatter.dateFormat = "MMMM"
    let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: month, day: 1)) ?? Date()
    return formatter.string(from: date).capitalized
}

private extension Int { var asInt64: Int64 { Int64(self) } }

struct ExternalSalesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var addSale = false
    @State private var reverseEntry: JournalEntry?
    private var entries: [JournalEntry] {
        store.entries(in: store.selectedYear).filter { $0.source == .externalSale }.sorted { $0.date > $1.date }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                SectionTitle(title: "Registrer annet salg", subtitle: "Samle salg fra Shopify, Z-rapport, kassasystem eller en annen plattform.")
                Spacer(); YearPicker()
                Button { addSale = true } label: { Label("Registrer salg …", systemImage: "plus") }.buttonStyle(.borderedProminent)
            }
            Text("Legg inn summer per salgskonto og MVA-kode fra plattformrapporten, og legg ved rapportfilen. Dette er manuell registrering; direkte kontotilkobling eller automatisk CSV-import er ikke aktivert.")
                .font(AppTypography.body).foregroundStyle(.secondary)
            if entries.isEmpty { EmptyPanel(title: "Ingen eksterne salg", message: "Registrerte salgsoppgjør fra andre systemer vises her.", symbol: "tray") }
            else {
                List(entries) { entry in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(Array(entry.postings.enumerated()), id: \.offset) { _, posting in
                                HStack { Text(store.accountName(posting.account)); Spacer(); Text(Money.format(posting.amountOre)).monospacedDigit() }
                            }
                            if !entry.reference.isEmpty { Text("Referanse: \(entry.reference)").foregroundStyle(.secondary) }
                            ForEach(entry.attachmentPaths, id: \.self) { path in
                                Button { store.openAttachment(path) } label: { Label(store.attachmentDisplayName(path), systemImage: "paperclip") }
                            }
                            if !store.state.journal.contains(where: { $0.reversesID == entry.id }) {
                                Button("Tilbakefør salgsoppgjøret …") { reverseEntry = entry }.padding(.top, 4)
                            }
                        }.font(AppTypography.body).padding(.vertical, 8)
                    } label: {
                        HStack {
                            Text("#\(entry.number)").monospacedDigit().frame(width: 65, alignment: .leading)
                            AppDateText(value: entry.date).foregroundStyle(.secondary)
                            Text(entry.memo).lineLimit(2)
                            Spacer()
                            Text(Money.format(salesAmount(entry))).monospacedDigit()
                            if !entry.attachmentPaths.isEmpty { Image(systemName: "paperclip").foregroundStyle(.secondary) }
                        }.padding(.vertical, 5)
                    }
                }.listStyle(.inset)
            }
        }.padding(28)
            .sheet(isPresented: $addSale) { ExternalSaleEditor() }
            .sheet(item: $reverseEntry) { ReverseEntryEditor(entry: $0) }
    }
}

private struct ExternalSaleLineDraft: Identifiable {
    let id = UUID()
    var description = ""
    var grossAmount = ""
    var revenueAccount = "3200"
    var taxCode: VATCode = .none
    var isRefund = false

    func value() throws -> ExternalSaleLine {
        let gross = try Money.parse(grossAmount)
        guard gross > 0 else { throw FormError.message("Oppgi et positivt bruttobeløp på hver salgs- eller returlinje.") }
        return ExternalSaleLine(description: description, grossOre: gross, revenueAccount: revenueAccount, taxCode: taxCode, isRefund: isRefund)
    }
}

struct ExternalSaleEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var platform = ""
    @State private var periodStart = DateOnly.today
    @State private var periodEnd = DateOnly.today
    @State private var reference = ""
    @State private var settlementAccount = "1570"
    @State private var feeAmount = "0"
    @State private var feeAccount = "7770"
    @State private var lines = [ExternalSaleLineDraft()]
    @State private var attachments: [String] = []
    @State private var selectedAttachment: String?
    @State private var error: String?
    @State private var confirm = false
    private var supportedTaxCodes: [VATCode] { store.state.vatSettings.enabled ? [.none, .output25, .output15, .output12] : [.none] }
    private var settlementAccounts: [Account] {
        let accounts = store.paymentAccounts() + store.state.accounts.filter { $0.code == "1570" && $0.category == .asset }
        var seen = Set<String>()
        return accounts.filter { seen.insert($0.code).inserted }.sorted { $0.code < $1.code }
    }
    private var expectedSettlement: Int64? {
        var gross: Int64 = 0
        for line in lines {
            guard let value = try? Money.parse(line.grossAmount), value > 0 else { return nil }
            let amount = line.isRefund ? -value : value
            let (next, overflow) = gross.addingReportingOverflow(amount)
            guard !overflow else { return nil }; gross = next
        }
        guard let fee = try? Money.parse(feeAmount), fee >= 0 else { return nil }
        let (net, overflow) = gross.subtractingReportingOverflow(fee)
        return overflow ? nil : net
    }
    var body: some View {
        VStack(spacing: 0) {
            editorHeader("Registrer annet salg", subtitle: "Summer fra Shopify, Z-rapport, kassasystem eller annen plattform.")
            HSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        FileDropZone(onChoose: chooseReportAttachments, onDrop: importReportAttachments)
                        Text("Du kan legge ved flere rapportfiler samtidig.")
                            .font(AppTypography.caption).foregroundStyle(.secondary)
                        GroupBox("Kilde og rapportperiode") {
                            VStack(spacing: 12) {
                                TextField("System eller plattform, for eksempel Shopify eller Z-rapport", text: $platform)
                                HStack { DateEntry(title: "Fra dato", value: $periodStart); DateEntry(title: "Til dato", value: $periodEnd) }
                                TextField("Rapportnummer / referanse (valgfritt)", text: $reference)
                            }.textFieldStyle(.roundedBorder).padding(12)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Salg fordelt på konto og MVA").font(AppTypography.rowTitle)
                                Spacer()
                                Button { lines.append(ExternalSaleLineDraft()) } label: { Label("Legg til linje", systemImage: "plus") }
                            }
                            ForEach($lines) { $line in
                                GroupBox {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            TextField("Beskrivelse, f.eks. 25 % salg eller retur", text: $line.description)
                                            Picker("Type", selection: $line.isRefund) { Text("Salg").tag(false); Text("Retur / refusjon").tag(true) }.frame(width: 165)
                                            Button(role: .destructive) { lines.removeAll { $0.id == line.id } } label: { Image(systemName: "trash") }
                                                .disabled(lines.count == 1)
                                        }
                                        HStack {
                                            TextField("Bruttobeløp i NOK", text: $line.grossAmount).frame(width: 180)
                                            AccountSearchField(title: "Salgskonto", selection: $line.revenueAccount,
                                                accounts: store.salesAccounts(), favorites: store.state.favoriteSalesAccounts,
                                                onFavorite: { store.toggleFavoriteAccount($0, sales: true) })
                                                .onChange(of: line.revenueAccount) { _, code in
                                                    line.taxCode = VATSelectionPolicy.defaultCode(for: store.state.accounts.first { $0.code == code },
                                                        on: periodEnd, settings: store.state.vatSettings)
                                                }
                                            Picker("MVA", selection: $line.taxCode) {
                                                ForEach(supportedTaxCodes, id: \.self) { Text(LocalizedStringKey($0.selectionLabel)).tag($0) }
                                            }.frame(width: 140)
                                        }
                                    }.textFieldStyle(.roundedBorder).padding(8)
                                }
                            }
                        }
                        GroupBox("Gebyr og oppgjør") {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    TextField("Plattformgebyr i NOK", text: $feeAmount).frame(width: 180)
                                    AccountSearchField(title: "Gebyrkonto", selection: $feeAccount,
                                        accounts: store.accounts(category: .expense), favorites: store.state.favoritePurchaseAccounts,
                                        onFavorite: { store.toggleFavoriteAccount($0, sales: false) })
                                }
                                AccountSearchField(title: "Oppgjørskonto", selection: $settlementAccount,
                                    accounts: settlementAccounts, bankAccount: store.state.company.bankAccount,
                                    companyName: store.state.company.name)
                                if let expectedSettlement { Text("Beregnet oppgjør etter gebyr og refusjoner: \(Money.format(expectedSettlement))").font(AppTypography.body.weight(.medium)) }
                                Text("Bruk konto 1570 hvis plattformen holder tilbake beløpet før utbetaling. Registrer faktisk utbetaling ved bankavstemming. Gebyret bokføres separat som kostnad.")
                                    .font(AppTypography.caption).foregroundStyle(.secondary)
                            }.textFieldStyle(.roundedBorder).padding(12)
                        }
                        GroupBox("Rapportbilag") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(attachments, id: \.self) { path in
                                    HStack {
                                        Button { selectedAttachment = path } label: { Label(store.attachmentDisplayName(path), systemImage: "paperclip") }.buttonStyle(.plain)
                                        Spacer()
                                        Button("Fjern") { attachments.removeAll { $0 == path }; if selectedAttachment == path { selectedAttachment = attachments.first } }
                                    }
                                }
                                Text("Legg ved PDF eller bilde av rapporten. CSV-import og direkte API-tilkoblinger er ikke aktivert ennå; tallene føres inn manuelt fra rapporten.")
                                    .font(AppTypography.caption).foregroundStyle(.secondary)
                            }.padding(12)
                        }
                        if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    }.padding(22)
                }.frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
                if let selectedAttachment {
                    AttachmentPreview(path: selectedAttachment, url: store.attachmentURL(selectedAttachment)).frame(width: 370).padding(12)
                }
            }
            editorFooter(cancel: { dismiss() }, saveTitle: "Bokfør salgsoppgjør …", save: {
                do { _ = try input(); confirm = true } catch { self.error = error.localizedDescription }
            })
        }.frame(width: selectedAttachment == nil ? 900 : 1280, height: 760)
            .confirmationDialog("Bokfør salgsoppgjøret?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Bokfør salgsoppgjør") {
                    do {
                        let value = try input()
                        if store.perform({ _ = try LedgerEngine.postExternalSale(value, state: &$0) }) { dismiss() }
                        else { error = store.errorMessage; store.errorMessage = nil }
                    } catch { self.error = error.localizedDescription }
                }
            } message: { Text("Opprett ett balansert bilag med rapportperiode, salg, MVA, gebyr, oppgjørskonto og vedlagt dokumentasjon.") }
    }
    private func chooseReportAttachments() {
        appendReportAttachments(store.importAttachments())
    }
    private func importReportAttachments(_ urls: [URL]) {
        appendReportAttachments(store.importAttachments(from: urls))
    }
    private func appendReportAttachments(_ paths: [String]) {
        attachments.append(contentsOf: paths.filter { !attachments.contains($0) })
        if selectedAttachment == nil { selectedAttachment = paths.first }
        if paths.isEmpty { error = store.errorMessage ?? "Fant ingen støttede PDF- eller bildefiler i slippet." }
        else if let message = store.errorMessage { error = message }
        store.errorMessage = nil
    }
    private func input() throws -> ExternalSaleInput {
        guard periodStart <= periodEnd else { throw FormError.message("Fra-datoen må være før eller lik til-datoen.") }
        var value = ExternalSaleInput()
        value.platform = platform; value.periodStart = periodStart; value.periodEnd = periodEnd; value.reference = reference
        value.settlementAccount = settlementAccount; value.feeAmountOre = try Money.parse(feeAmount); value.feeAccount = feeAccount
        value.attachmentPaths = attachments; value.lines = try lines.map { try $0.value() }
        return value
    }
}
