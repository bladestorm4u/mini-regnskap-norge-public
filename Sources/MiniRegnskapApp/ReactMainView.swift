import AppKit
import CryptoKit
import SwiftUI
import WebKit
import MiniRegnskapCore

private struct NativeSheetTarget: Identifiable {
    let id = UUID()
    let section: String
    let journalID: UUID?
}

struct ReactMainView: View {
    @EnvironmentObject private var store: AppStore
    @AppStorage("miniRegnskapLanguage") private var language = "nb"
    @Environment(\.openWindow) private var openWindow
    @State private var activeNativeSheet: NativeSheetTarget?
    var body: some View {
        Group {
            if let error = store.recoveryError {
                ContentUnavailableView("Regnskapet kunne ikke åpnes", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
            } else {
                ReactWebView(store: store) { section, id in
                    Task { @MainActor in
                        if let id, section == "invoiceDraft" { openWindow(id:"invoice-draft",value:id);return }
                        if let id, section == "purchaseDraft" { openWindow(id:"purchase-editor",value:id);return }
                        if activeNativeSheet != nil {
                            activeNativeSheet = nil
                            try? await Task.sleep(nanoseconds: 80_000_000)
                        }
                        activeNativeSheet = NativeSheetTarget(section: section, journalID: id)
                    }
                }
            }
        }
        .sheet(item: $activeNativeSheet) { sheet in
            let nativeSection = sheet.section
            let journalID = sheet.journalID
            VStack(spacing: 0) {
                HStack { Spacer(); Button("Lukk") { activeNativeSheet = nil }.keyboardShortcut(.cancelAction) }.padding(12)
                Divider()
                Group {
                    if ["settings", "sync", "accounting"].contains(nativeSection) || (journalID == nil && !["profiles", "manual", "purchase"].contains(nativeSection) && !nativeSection.hasPrefix("vat")) {
                        SettingsView(initialTab: nativeSection == "sync" ? 2 : nativeSection == "accounting" ? 1 : 0)
                    }
                    else if nativeSection == "profiles" { ReactProfilePicker() }
                    else if nativeSection == "manual" { ManualEntryEditor() }
                    else if nativeSection == "purchase" { PurchaseEditor() }
                    else if nativeSection.hasPrefix("vat") {
                        VATView(initialTerm: Int(nativeSection.split(separator:":").last ?? "1") ?? 1)
                    }
                    else if let journalID, let entry = store.state.journal.first(where: { $0.id == journalID || $0.sourceID == journalID }) { JournalEntryDetail(entry: entry) }
                    else if let journalID, let doc = store.state.documents.first(where: { $0.id == journalID || $0.journalID == journalID }) { IssuedDocumentDetail(document: doc) }
                    else if let journalID, let purchase = store.state.purchases.first(where: { $0.id == journalID || $0.journalID == journalID }) {
                        if let entry = store.state.journal.first(where: { $0.id == purchase.journalID || $0.sourceID == purchase.id }) {
                            JournalEntryDetail(entry: entry)
                        } else {
                            JournalEntryDetail(entry: JournalEntry(
                                id: purchase.journalID,
                                number: 0,
                                date: purchase.invoiceDate,
                                memo: purchase.supplierName,
                                reference: purchase.invoiceNumber,
                                postings: purchase.lines.map { Posting(account: $0.expenseAccount, amountOre: $0.grossOre) },
                                attachmentPaths: purchase.attachmentPaths,
                                source: .purchase,
                                sourceID: purchase.id
                            ))
                        }
                    }
                    else if let journalID, let payment = store.state.payments.first(where: { $0.id == journalID || $0.journalID == journalID }) {
                        if let entry = store.state.journal.first(where: { $0.id == payment.journalID || $0.sourceID == payment.id }) {
                            JournalEntryDetail(entry: entry)
                        } else if let doc = store.state.documents.first(where: { $0.id == payment.invoiceID }) {
                            IssuedDocumentDetail(document: doc)
                        }
                    }
                    else if let journalID, let pPayment = store.state.purchasePayments.first(where: { $0.id == journalID || $0.journalID == journalID }) {
                        if let entry = store.state.journal.first(where: { $0.id == pPayment.journalID || $0.sourceID == pPayment.id }) {
                            JournalEntryDetail(entry: entry)
                        } else if let purchase = store.state.purchases.first(where: { $0.id == pPayment.purchaseID }) {
                            if let entry = store.state.journal.first(where: { $0.id == purchase.journalID || $0.sourceID == purchase.id }) {
                                JournalEntryDetail(entry: entry)
                            }
                        }
                    }
                    else {
                        VStack(spacing: 12) {
                            Text("Ingen detaljer funnet").font(.headline)
                            Text("Bilaget eller dokumentet ble ikke funnet i systemet.").foregroundStyle(.secondary)
                        }.padding(40)
                    }
                }
            }.environmentObject(store).environment(\.locale, Locale(identifier: language))
                .font(.system(size: 14)).frame(minWidth: 1000, minHeight: 700)
        }
        .alert("Mini Regnskap", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}

private struct ReactProfilePicker: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var removing:CompanyProfile?
    @State private var adding=false
    @State private var showArchived=false
    @State private var migrationSource = ""
    @State private var migrationDate = ""
    @State private var businessForm = ""
    @State private var vatRegistered = false
    @State private var vatRegistrationDate = ""
    @State private var paymentAccountCodes: Set<String> = []
    @State private var confirmedMigration = false

    private static let dateFormatter: DateFormatter = {
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.calendar=Calendar(identifier:.gregorian)
        formatter.timeZone=TimeZone(secondsFromGMT:0)
        formatter.dateFormat="yyyy-MM-dd"
        formatter.isLenient=false
        return formatter
    }()
    private var migrationDateBinding: Binding<Date> {
        Binding(get:{Self.dateFormatter.date(from:migrationDate) ?? Date()},
                set:{migrationDate=Self.dateFormatter.string(from:$0)})
    }

    private var suggestedPaymentAccounts: [SAFTAccountSummary] {
        guard let preview = store.saftPreview else { return [] }
        return preview.accounts.filter { MigrationEngine.isImportedPaymentAccount($0.code) }
    }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            Text(adding ? "Legg til firma":"Velg firma").font(.title2.weight(.semibold))
            if adding {
                Button {store.addCompanyProfile();dismiss()} label:{
                    Label("Opprett nytt firma",systemImage:"plus.circle").frame(maxWidth:.infinity,alignment:.leading).padding(18)
                }.buttonStyle(.bordered)
                VStack(alignment:.leading,spacing:12) {
                    Label("Flytt fra annet regnskapssystem",systemImage:"arrow.down.document").font(.headline)
                    Picker("Kildesystem",selection:$migrationSource) {
                        Text("Velg system").tag("")
                        Text("Fiken").tag("fiken")
                        Text("Tripletex").tag("tripletex")
                        Text("Annet system").tag("other")
                    }.onChange(of:migrationSource) {
                        store.clearSAFTPreview(); confirmedMigration=false; paymentAccountCodes=[]
                    }
                    Button("Velg SAF-T XML eller ZIP") {
                        store.previewSAFTFile(sourceSystem:migrationSource)
                        if let preview=store.saftPreview {
                            migrationDate=MigrationEngine.suggestedMigrationDate(for:preview)
                            paymentAccountCodes=Set(suggestedPaymentAccounts.map(\.code))
                            confirmedMigration=false
                        }
                    }.disabled(migrationSource.isEmpty)
                    Text("Filen kontrolleres før et nytt, separat firma opprettes. Ingen eksisterende firmadata endres.")
                        .font(.callout).foregroundStyle(.secondary)
                    if let preview=store.saftPreview,store.saftPreviewSource==migrationSource {
                        Divider()
                        Text("\(preview.companyName) · \(preview.organizationNumber)").font(.headline)
                        Text(store.saftPreviewFileName ?? "").font(.caption).foregroundStyle(.secondary)
                        Text("\(preview.accounts.count) kontoer · \(preview.sourceTransactionCount) bilag · \(preview.extractedCustomers.count) kunder · \(preview.extractedSuppliers.count) leverandører")
                            .font(.callout)
                        let debit=preview.extractedOpeningBalances.filter{$0.amountOre>0}.reduce(Int64(0)){$0+$1.amountOre}
                        let credit=preview.extractedOpeningBalances.filter{$0.amountOre<0}.reduce(Int64(0)){$0-$1.amountOre}
                        Text("Inngående balanse: debet \(Money.format(debit)) · kredit \(Money.format(credit))")
                            .foregroundStyle(debit==credit ? .green : .red)
                        if !preview.unsupportedTaxCodes.isEmpty {
                            Text("MVA-koder som ikke støttes: \(preview.unsupportedTaxCodes.joined(separator:", "))")
                                .foregroundStyle(.red)
                        }
                        if migrationSource != "fiken" || !preview.softwareID.lowercased().contains("fiken") {
                            Text("Denne kilden kan foreløpig bare forhåndsvises. Import til nytt firma aktiveres etter kontroll med en ekte eksportfil.")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        Picker("Selskapsform",selection:$businessForm) {
                            Text("Velg selskapsform").tag("")
                            Text("Enkeltpersonforetak").tag("enk")
                            Text("Aksjeselskap").tag("as")
                        }
                        DatePicker("Startdato i Mini Regnskap",selection:migrationDateBinding,displayedComponents:.date)
                            .datePickerStyle(.graphical).frame(maxWidth:340)
                        Text("Før alle bilag i kildesystemet til og med dagen før startdatoen. Datoen må være etter siste bilag i SAF-T-filen.")
                            .font(.caption).foregroundStyle(.secondary)
                        if let last=preview.transactionEndDate, migrationDate <= last {
                            Text("Siste bilag i filen er \(last). Velg en senere startdato.")
                                .font(.caption).foregroundStyle(.red)
                        }
                        Toggle("MVA-registrert",isOn:$vatRegistered)
                        if vatRegistered {
                            HStack {
                                Text("Registrert fra")
                                TextField("ÅÅÅÅ-MM-DD",text:$vatRegistrationDate).frame(width:145)
                            }
                        }
                        if !suggestedPaymentAccounts.isEmpty {
                            Text("Bank- og betalingskontoer").font(.subheadline.weight(.semibold))
                            ScrollView { VStack(alignment:.leading,spacing:6) {
                                ForEach(suggestedPaymentAccounts) { account in
                                    Toggle("\(account.code) · \(account.name)",isOn:Binding(
                                        get:{paymentAccountCodes.contains(account.code)},
                                        set:{selected in if selected {paymentAccountCodes.insert(account.code)} else {paymentAccountCodes.remove(account.code)} }
                                    ))
                                }
                            }}.frame(maxHeight:170)
                        }
                        Toggle("Jeg har kontrollert firma, dato, MVA og saldo",isOn:$confirmedMigration)
                        Button("Opprett firma og importer") {
                            guard let form=BusinessForm(rawValue:businessForm) else { return }
                            if store.createCompanyProfileFromSAFT(businessForm:form,migrationDate:migrationDate,
                                                                  vatRegistered:vatRegistered,vatRegistrationDate:vatRegistrationDate,
                                                                  paymentAccountCodes:paymentAccountCodes) { dismiss() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(migrationSource != "fiken" || !preview.softwareID.lowercased().contains("fiken") ||
                                  !confirmedMigration || businessForm.isEmpty || !DateOnly.isValid(migrationDate) ||
                                  preview.transactionEndDate.map { migrationDate <= $0 } == true || debit != credit ||
                                  preview.invalidTransactionCount != 0 || preview.unbalancedTransactionCount != 0 ||
                                  !preview.unsupportedTaxCodes.isEmpty ||
                                  (vatRegistered && !DateOnly.isValid(vatRegistrationDate)))
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color.gray.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                Button("Tilbake"){adding=false}
            } else {
                ForEach(store.companyProfiles) { profile in
                    HStack(spacing:12){
                        Button { store.switchCompanyProfile(profile.id); dismiss() } label: {
                            HStack { Image(systemName: "building.2"); VStack(alignment: .leading) { Text(store.localizedUIString(profile.displayName)); Text(profile.organizationNumber).font(.caption).foregroundStyle(.secondary) }; Spacer(); if profile.id == store.activeCompanyProfileID { Image(systemName: "checkmark") } }.padding(14)
                        }.buttonStyle(.bordered)
                        Button(role:.destructive){removing=profile} label:{Image(systemName:"trash").padding(8)}
                            .buttonStyle(.borderless).help("Fjern firma").disabled(store.companyProfiles.count<=1)
                    }
                }
                HStack { Button("Legg til firma") {adding=true}; Button("Koble til firma fra synk-mappe") { store.connectCompanyProfileFromSyncFolder(); dismiss() } }
                if !store.archivedCompanyProfiles.isEmpty {
                    Divider()
                    DisclosureGroup("Fjernede firmaer",isExpanded:$showArchived){
                        ForEach(store.archivedCompanyProfiles){profile in
                            HStack{Text(store.localizedUIString(profile.displayName));Spacer();Button("Gjenopprett"){store.restoreCompanyProfile(profile.id)}}.padding(.vertical,8)
                        }
                    }
                }
            }
        }.padding(28).frame(maxWidth:680) }
        .confirmationDialog("Fjerne firmaet fra listen?",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),titleVisibility:.visible,presenting:removing){ profile in
            Button("Fjern firma",role:.destructive){store.archiveCompanyProfile(profile.id);removing=nil}
            Button("Avbryt",role:.cancel){removing=nil}
        }message:{ profile in
            Text("\(store.localizedUIString(profile.displayName))\n\n\(store.localizedUIString("Regnskap og vedlegg beholdes på Macen. Du kan gjenopprette firmaet under Fjernede firmaer."))")
        }
    }
}

struct ReactWebView: NSViewRepresentable {
    @ObservedObject var store: AppStore
    let openNative: (String, UUID?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(store: store, openNative: openNative) }
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "miniRegnskap")
        configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "openExternal")
        let view = WKWebView(frame: .zero, configuration: configuration)
        if #available(macOS 13.3, *) { view.isInspectable = true }
        view.navigationDelegate = context.coordinator; view.uiDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = view
        context.coordinator.start()
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.sendSnapshot() }
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "miniRegnskap", contentWorld: .page)
        view.configuration.userContentController.removeScriptMessageHandler(forName: "openExternal", contentWorld: .page)
    }
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        // FIX3-A (F25): Explicit contract for read-only bridge actions that must
        // NOT trigger a full UI snapshot. Heuristics based on action name prefix
        // are forbidden. previewBadDebtWriteOff is deliberately NOT in this set
        // because it commits a WriteOffPreviewReceipt and bumps ledger revision.
        public static let readOnlyBridgeActions: Set<String> = [
            "getAllocationCandidates",
            "evaluateAllocationCapacity"
        ]

        let store: AppStore
        let openNative: (String, UUID?) -> Void
        weak var webView: WKWebView?
        var server: ReactAssetServer?
        var ready = false
        let emailComposer = InvoiceEmailComposer()
        init(store: AppStore, openNative: @escaping (String, UUID?) -> Void) { self.store = store; self.openNative = openNative }
        func start() {
            guard let root = Bundle.main.resourceURL?.appendingPathComponent("WebUI"), FileManager.default.fileExists(atPath: root.appendingPathComponent("index.html").path) else { store.showError("React-grensesnittet mangler i app-pakken. Bygg WebApp før du bygger appen."); return }
            let server = ReactAssetServer(root: root); self.server = server
            server.start { [weak self] result in
                switch result { case .success(let url): self?.webView?.load(URLRequest(url: url)); case .failure(let error): self?.store.showError(error) }
            }
        }
        func sendSnapshot() {
            guard ready, let snapshot = try? snapshot() else { return }
            Task { try? await webView?.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('mini-regnskap-state',{detail:snapshot}));", arguments:["snapshot":snapshot],in:nil,contentWorld:.page) }
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.host == "127.0.0.1", message.frameInfo.request.url?.port == server?.origin?.port else { replyHandler(nil, "Ugyldig avsender."); return }
            if message.name == "openExternal" {
                let payload = message.body as? [String: Any] ?? [:]
                do {
                    let value = try handle("openExternal", payload)
                    replyHandler(value, nil)
                } catch {
                    replyHandler(["error": store.localizedUIString(error.localizedDescription)], nil)
                }
                return
            }
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { replyHandler(nil, "Ugyldig avsender."); return }
            if action == "composeInvoiceEmail" {
                let payload=body["payload"] as? [String:Any] ?? [:]
                Task { @MainActor in
                    do {
                        let draft=try emailDraft(payload)
                        try await emailComposer.open(draft,client:text(payload,"client"))
                        replyHandler(true,nil)
                    } catch { replyHandler(["error":store.localizedUIString(error.localizedDescription)],nil) }
                }
                return
            }
            do {
                let value = try handle(action, body["payload"] as? [String: Any] ?? [:])
                replyHandler(value, nil)
                if !Self.readOnlyBridgeActions.contains(action) {
                    sendSnapshot()
                }
            }
            catch { let reason = store.localizedUIString(error.localizedDescription); store.errorMessage = nil; replyHandler(["error": reason], nil) }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { ready = true; sendSnapshot() }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.shouldPerformDownload { decisionHandler(.download); return }
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if url.host == "127.0.0.1", url.port == server?.origin?.port { decisionHandler(.allow) }
            else if url.scheme == "blob" { decisionHandler(.allow) }
            else { decisionHandler(.cancel); if action.navigationType == .linkActivated, ["https", "http"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) } }
        }
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let panel = NSSavePanel(); panel.nameFieldStringValue = suggestedFilename; completionHandler(panel.runModal() == .OK ? panel.url : nil)
        }
        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            let panel = NSOpenPanel(); panel.allowsMultipleSelection = parameters.allowsMultipleSelection; panel.canChooseDirectories = false
            completionHandler(panel.runModal() == .OK ? panel.urls : nil)
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
            }
            return nil
        }
    }
}

extension ReactWebView.Coordinator {
    func text(_ data: [String: Any], _ key: String, _ fallback: String = "") -> String { data[key] as? String ?? fallback }
    func identifier(_ value: String) -> UUID? { UUID(uuidString: value.replacingOccurrences(of: "draft-", with: "")) }
    func amount(_ value: Any?) throws -> Int64 {
        let string = (value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
        return try Money.parse(string)
    }
    func interestTerms(_ payload: [String: Any]) throws -> InterestTerms {
        guard let method = InterestMethod(rawValue: text(payload, "interestMethod", "automatic")) else { throw LedgerError("Ugyldig rentemetode.") }
        let debtor = InterestDebtorType(rawValue: text(payload, "debtorType"))
        let points = method == .agreed ? try Int(exactly: amount(payload["agreedRate"])) : nil
        return InterestTerms(method: method, calculatedThrough: text(payload, "interestThrough", text(payload, "date", DateOnly.today)),
            debtorType: debtor, agreedBasisPoints: points, agreedEffectiveFrom: method == .agreed ? text(payload, "agreedEffectiveFrom") : nil,
            businessConfirmed: payload["businessConfirmed"] as? Bool)
    }
    func commit(_ mutation: (inout LedgerState) throws -> Void) throws {
        guard store.perform(mutation) else { throw LedgerError(store.errorMessage ?? "Endringen kunne ikke lagres.") }
    }
    func tax(_ rate: Any?, output: Bool) throws -> VATCode {
        let value = (rate as? NSNumber)?.intValue ?? Int(rate as? String ?? "") ?? 0
        if value == 0 { return .none }
        guard let code = VATCode.allCases.first(where: { $0.ratePercent == value && (output ? $0.isOutput : $0.isInput) }) else { throw LedgerError("Ugyldig MVA-sats.") }
        return code
    }

    // FIX3-H (H.1): Map payload to ExternalSaleInput
    func externalSaleInput(_ payload: [String: Any], files: [String]) throws -> ExternalSaleInput {
        var input = ExternalSaleInput()
        input.platform = text(payload, "platform")
        input.periodStart = text(payload, "periodStart", DateOnly.today)
        input.periodEnd = text(payload, "periodEnd", DateOnly.today)
        input.reference = text(payload, "reference")
        input.settlementAccount = text(payload, "settlementAccount", "1570")
        if let feeOre = payload["feeAmountOre"] as? NSNumber {
            input.feeAmountOre = feeOre.int64Value
        } else if let fee = payload["feeAmount"] {
            input.feeAmountOre = try amount(fee)
        }
        input.feeAccount = text(payload, "feeAccount", "7770")
        input.attachmentPaths = files

        guard let rawLines = payload["lines"] as? [[String: Any]], !rawLines.isEmpty else {
            throw LedgerError("Oppgi minst én salgs- eller returlinje.")
        }
        input.lines = try rawLines.map { raw in
            let desc = text(raw, "description")
            let grossOre: Int64
            if let ore = raw["grossAmountOre"] as? NSNumber {
                grossOre = ore.int64Value
            } else if let ore = raw["grossOre"] as? NSNumber {
                grossOre = ore.int64Value
            } else {
                grossOre = try amount(raw["grossAmount"])
            }
            let revAcc = text(raw, "revenueAccount", "3200")
            let taxCodeStr = text(raw, "taxCode", "none")
            let taxCode: VATCode
            if let direct = VATCode(rawValue: taxCodeStr) {
                taxCode = direct
            } else {
                switch taxCodeStr.lowercased() {
                case "output25", "25", "mva25": taxCode = .output25
                case "output15", "15", "mva15": taxCode = .output15
                case "output12", "12", "mva12": taxCode = .output12
                default:
                    if let rate = raw["taxRate"], let rateCode = try? tax(rate, output: true) {
                        taxCode = rateCode
                    } else {
                        taxCode = .none
                    }
                }
            }
            let isRefund = raw["isRefund"] as? Bool ?? false
            return ExternalSaleLine(description: desc, grossOre: grossOre, revenueAccount: revAcc, taxCode: taxCode, isRefund: isRefund)
        }
        return input
    }
    /// Legacy immediate import (files + original-name registration in
    /// one step). Retained ONLY for the explicit `cacheEditorFiles`
    /// editor action, whose contract is to cache files for a later
    /// editing session. Accounting actions must use stageFiles /
    /// commitStaged so a rejected commit leaves no orphaned files
    /// (Round 3, R3-01).
    /// Strict bridge contract for the optional `files` payload
    /// (Round 5, R5-06 / R4-A.2). An ABSENT `files` key — or an explicit
    /// JSON null — means "no files supplied" and yields an empty list.
    /// A PRESENT value must be an array of file objects: a string,
    /// number, object or an array with malformed elements is rejected
    /// here, before any staging or ledger mutation. The previous
    /// `as? [[String: Any]] ?? []` pattern silently reinterpreted a
    /// present-but-invalid value (Work's probe: `files: "invalid-payload"`)
    /// as absent evidence, letting UNLINK commit without the evidence
    /// the caller believed it had supplied.
    func payloadFileList(_ payload: [String: Any]) throws -> [[String: Any]] {
        guard let raw = payload["files"] else { return [] }
        if raw is NSNull { return [] }
        guard let files = raw as? [[String: Any]] else {
            throw LedgerError("Vedlegg (files) har ugyldig format: forventet en liste med filobjekter.")
        }
        return files
    }
    func importFiles(_ payload: [String: Any]) throws -> [String] {
        var result: [String] = []
        for file in try payloadFileList(payload) {
            if let path = file["nativePath"] as? String { guard let url=store.attachmentURL(path), FileManager.default.fileExists(atPath:url.path) else { throw LedgerError("Vedlegget finnes ikke.") }; result.append(path); continue }
            guard let encoded = file["contentBase64"] as? String, let bytes = Data(base64Encoded: encoded), bytes.count <= 25 * 1024 * 1024 else { throw LedgerError("Vedlegget er ugyldig eller større enn 25 MB.") }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskap-import-\(UUID())", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let name = URL(fileURLWithPath: text(file, "name", "vedlegg.pdf")).lastPathComponent
            let url = folder.appendingPathComponent(name)
            try bytes.write(to: url, options: .atomic)
            let paths = store.importAttachments(from: [url]); guard paths.count == 1 else { throw LedgerError(store.errorMessage ?? "Vedlegget kunne ikke lagres.") }; result += paths
        }
        return result
    }
    /// FIX2-B (K2-F16): SHA-256 hex digest of evidence content — the same
    /// digest scheme the attachment machinery records (first observed).
    func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    /// Digest of an imported evidence file's current bytes; nil when the
    /// file no longer exists (missing evidence).
    func evidenceFileDigest(_ path: String) -> String? {
        guard let url = store.attachmentURL(path), FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let bytes = try? Data(contentsOf: url) else { return nil }
        return sha256Hex(bytes)
    }
    /// Digests of the evidence content a payload carries: imported native
    /// paths hash their current bytes, base64 uploads hash the decoded
    /// bytes — so a preview receipt and a later commit compare real
    /// content, never an evidence count.
    func payloadEvidenceDigests(paths: [String], files: [[String: Any]]) throws -> [String] {
        var digests: [String] = []
        for path in paths {
            guard let digest = evidenceFileDigest(path) else {
                throw LedgerError("Vedlegget \(path) finnes ikke.")
            }
            digests.append(digest)
        }
        for file in files {
            if file["nativePath"] is String { continue } // already digested via paths
            guard let encoded = file["contentBase64"] as? String, let bytes = Data(base64Encoded: encoded) else { continue }
            digests.append(sha256Hex(bytes))
        }
        return digests
    }
    /// Strict parsing of the optional `guided` context on postFreeEntry
    /// (M-01). An absent `guided` field means a legitimate manual posting
    /// (nil). A *present* field must be a complete, valid guided context:
    /// wrong type, unknown or missing kind, unsupported template ID,
    /// kind/template mismatch or missing required data all throw here —
    /// before any attachment is imported or any state is mutated. A
    /// malformed guided request must never fall back to the manual path.
    func guidedContext(from payload: [String: Any]) throws -> LedgerEngine.GuidedFreeEntryContext? {
        guard let raw = payload["guided"] else { return nil }
        guard let g = raw as? [String: Any] else {
            throw LedgerError("Ugyldig guided-kontekst: forventet et objekt.")
        }
        let kindText = text(g, "kind")
        guard let kind = LedgerEngine.GuidedFreeEntryContext.Kind(rawValue: kindText) else {
            throw LedgerError("Ugyldig guided-kontekst: ukjent type «\(kindText)».")
        }
        let templateID = text(g, "templateID")
        guard !templateID.isEmpty else {
            throw LedgerError("Ugyldig guided-kontekst: mal-ID mangler.")
        }
        guard LedgerEngine.guidedTemplateSpec(kind: kind, templateID: templateID) != nil else {
            throw LedgerError("Ugyldig guided-kontekst: malen «\(templateID)» er ikke godkjent for denne typen guidet bokføring.")
        }
        let orgRaw = text(g, "orgNumber")
        let orgNumber: String? = orgRaw.isEmpty ? nil : orgRaw
        switch kind {
        case .bank:
            let bankAccount = text(g, "bankAccount")
            guard !bankAccount.isEmpty else {
                throw LedgerError("Ugyldig guided-kontekst: bankAccount mangler.")
            }
            return LedgerEngine.GuidedFreeEntryContext(kind: kind, templateID: templateID, bankAccount: bankAccount, orgNumber: orgNumber)
        case .inventory:
            let assetAccount = text(g, "assetAccount"), changeAccount = text(g, "changeAccount")
            guard !assetAccount.isEmpty, !changeAccount.isEmpty else {
                throw LedgerError("Ugyldig guided-kontekst: assetAccount og changeAccount er påkrevd.")
            }
            guard let number = g["countedOre"] as? NSNumber else {
                throw LedgerError("Ugyldig guided-kontekst: countedOre mangler eller har feil type.")
            }
            guard number.doubleValue == Double(number.int64Value) else {
                throw LedgerError("Ugyldig guided-kontekst: countedOre må være et helt antall øre.")
            }
            return LedgerEngine.GuidedFreeEntryContext(kind: kind, templateID: templateID, assetAccount: assetAccount, changeAccount: changeAccount, countedOre: number.int64Value, orgNumber: orgNumber)
        case .depreciation:
            let assetAccount = text(g, "assetAccount"), changeAccount = text(g, "changeAccount")
            guard !assetAccount.isEmpty, !changeAccount.isEmpty else {
                throw LedgerError("Ugyldig guided-kontekst: assetAccount og changeAccount er påkrevd.")
            }
            return LedgerEngine.GuidedFreeEntryContext(kind: kind, templateID: templateID, assetAccount: assetAccount, changeAccount: changeAccount, orgNumber: orgNumber)
        }
    }
    /// Files staged for one bridge request (Round 3, R3-01). `paths` are
    /// the attachment paths the request's commit will reference, in
    /// payload order. `imported` is the subset this request physically
    /// copied into the Bilag folder — fresh UUID paths that no persisted
    /// state can reference yet — exactly the files to roll back when the
    /// commit does not persist. `names` maps imported paths to the
    /// client-supplied original file names; the names are recorded
    /// inside the same commit that references the files, so a rejected
    /// request changes neither the ledger nor the Bilag folder.
    struct StagedFiles {
        var paths: [String] = []
        var imported: [String] = []
        var names: [String: String] = [:]
    }

    /// Staged counterpart of importFiles: identical payload contract and
    /// validation, but importing writes only files — no original-name
    /// registration, no ledger commit. Throws on the first invalid file;
    /// staging is all-or-nothing, so a partial multi-file import leaves
    /// nothing behind.
    func stageFiles(_ payload: [String: Any]) throws -> StagedFiles {
        var staged = StagedFiles()
        var tempURLs: [URL] = []
        var tempNames: [String] = []
        var tempFolders: [URL] = []
        var slots: [Int] = []
        defer { for folder in tempFolders { try? FileManager.default.removeItem(at: folder) } }
        for file in try payloadFileList(payload) {
            if let path = file["nativePath"] as? String { guard let url=store.attachmentURL(path), FileManager.default.fileExists(atPath:url.path) else { throw LedgerError("Vedlegget finnes ikke.") }; staged.paths.append(path); continue }
            guard let encoded = file["contentBase64"] as? String, let bytes = Data(base64Encoded: encoded), bytes.count <= 25 * 1024 * 1024 else { throw LedgerError("Vedlegget er ugyldig eller større enn 25 MB.") }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskap-import-\(UUID())", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            tempFolders.append(folder)
            let name = URL(fileURLWithPath: text(file, "name", "vedlegg.pdf")).lastPathComponent
            let url = folder.appendingPathComponent(name)
            try bytes.write(to: url, options: .atomic)
            tempURLs.append(url); tempNames.append(name)
            slots.append(staged.paths.count); staged.paths.append("")
        }
        if !tempURLs.isEmpty {
            let imported = try store.stageAttachments(from: tempURLs)
            guard imported.count == tempURLs.count else { throw LedgerError(store.errorMessage ?? "Vedlegget kunne ikke lagres.") }
            for (index, path) in imported.enumerated() {
                staged.paths[slots[index]] = path
                staged.imported.append(path)
                staged.names[path] = tempNames[index]
            }
        }
        return staged
    }

    /// Staging for routes where evidence files are optional (R4-A.1/A.2).
    /// When the caller explicitly supplies files, a staging failure must
    /// reject the whole request: silently discarding evidence the caller
    /// submitted and committing anyway was the Round 3 UNLINK defect
    /// (Work's `IndependentR3AllocationTests`). Since Round 5 (R5-06)
    /// the strictness lives in `payloadFileList`: an absent key stages
    /// nothing, while any present-but-invalid `files` value throws
    /// inside `stageFiles` before any mutation — so this entry point is
    /// simply the strict staging call, kept so optional-evidence routes
    /// state their contract at the call site.
    func stageFilesStrictWhenSupplied(_ payload: [String: Any]) throws -> StagedFiles {
        try stageFiles(payload)
    }

    /// Staged counterpart of the previous invoiceFiles helper: the same
    /// QR-image validation, but the QR file is staged like every other
    /// file and rolled back with them when the request does not commit.
    func stageInvoiceFiles(_ payload: [String: Any]) throws -> (staged: StagedFiles, qr: String?) {
        var staged = try stageFiles(payload)
        // Same strict contract as `files` (R5-06): absent or null means
        // no QR image; a present value of the wrong type is rejected
        // instead of being silently ignored.
        guard let rawQR = payload["paymentQRCode"], !(rawQR is NSNull) else { return (staged, nil) }
        guard let qr = rawQR as? [String: Any] else {
            store.discardStagedAttachments(staged.imported)
            throw LedgerError("QR-bildet (paymentQRCode) har ugyldig format: forventet et filobjekt.")
        }
        let qrStaged: StagedFiles
        do { qrStaged = try stageFiles(["files": [qr]]) } catch {
            store.discardStagedAttachments(staged.imported)
            throw error
        }
        guard let path = qrStaged.paths.first, let url = store.attachmentURL(path),
              ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()),
              let bytes = try? Data(contentsOf: url), bytes.count <= 2 * 1024 * 1024,
              let image = NSBitmapImageRep(data: bytes), image.pixelsWide <= 4096, image.pixelsHigh <= 4096,
              image.pixelsWide > 0, image.pixelsHigh > 0 else {
            store.discardStagedAttachments(staged.imported + qrStaged.imported)
            throw LedgerError("Velg et QR-bilde i PNG eller JPEG, maks. 2 MB og 4096 × 4096 piksler.")
        }
        staged.imported += qrStaged.imported
        staged.names.merge(qrStaged.names) { $1 }
        if !staged.paths.contains(path) { staged.paths.append(path) }
        return (staged, path)
    }

    /// Records the original names of staged files inside the caller's
    /// commit mutation, under the same immutability rule the repository
    /// enforces for attachmentOriginalNames: an existing name for a path
    /// can never be changed. Pre-existing (nativePath) files are not in
    /// `names` and are left untouched.
    func applyStagedNames(_ staged: StagedFiles, in state: inout LedgerState) throws {
        for (path, name) in staged.names {
            if let existing = state.attachmentOriginalNames[path], existing != name {
                throw LedgerError("Bilagsfilens opprinnelige navn kan ikke endres.")
            }
            state.attachmentOriginalNames[path] = name
        }
    }

    /// Commits a mutation that references staged files. When the commit
    /// does not persist, the files this request imported are rolled back
    /// (files the persisted state references are never deleted), so a
    /// rejected request leaves neither a journal, nor a ledger change,
    /// nor orphaned evidence (Round 3, R3-01).
    func commitStaged(_ staged: StagedFiles, _ mutation: (inout LedgerState) throws -> Void) throws {
        do {
            try commit { state in
                try applyStagedNames(staged, in: &state)
                try mutation(&state)
            }
        } catch {
            store.discardStagedAttachments(staged.imported)
            throw error
        }
    }
    func qrDataURL(_ path: String?) -> String? {
        guard let path, let url = store.attachmentURL(path), let bytes = try? Data(contentsOf: url) else { return nil }
        return "data:image/\(url.pathExtension.lowercased() == "png" ? "png" : "jpeg");base64,\(bytes.base64EncodedString())"
    }
    func invoiceDraft(_ payload: [String: Any], files: [String], qr: String? = nil, state: inout LedgerState) throws -> InvoiceDraft {
        let customerData = payload["customer"] as? [String: Any] ?? payload
        let name = text(customerData, "name").trimmingCharacters(in: .whitespacesAndNewlines)
        var customer = state.customers.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) ?? Customer()
        customer.name = name
        for (key, value) in [("address", text(customerData, "address", text(payload, "customerAddress"))), ("organizationNumber", text(customerData, "orgNumber", text(payload, "customerOrgNumber"))), ("email", text(customerData, "email", text(payload, "customerEmail")))] where !value.isEmpty {
            if key == "address" { customer.address = value }; if key == "organizationNumber" { customer.organizationNumber = value }; if key == "email" { customer.email = value }
        }
        if let postal = customerData["postalCode"] as? String, !postal.isEmpty { customer.postalCode = postal }
        if let city = customerData["city"] as? String, !city.isEmpty { customer.city = city }
        try LedgerEngine.saveCustomer(customer, state: &state)
        var draft = InvoiceDraft()
        draft.id = identifier(text(payload, "id")) ?? identifier(text(payload, "idempotencyKey")) ?? UUID()
        draft.customerID = customer.id
        draft.invoiceDate = text(payload, "date", DateOnly.today); draft.deliveryDate = draft.invoiceDate
        draft.dueDate = text(payload, "dueDate", DateOnly.addDays(14, to: draft.invoiceDate))
        draft.pdfTemplate = (payload["template"] as? NSNumber)?.intValue ?? (payload["pdfTemplate"] as? NSNumber)?.intValue ?? 1
        draft.pdfLanguage = text(payload,"language",text(payload,"pdfLanguage","no"))
        guard (1...3).contains(draft.pdfTemplate),["no","en"].contains(draft.pdfLanguage) else{throw LedgerError("Ugyldig fakturamal eller språk.")}
        draft.reference = text(payload, "reference"); draft.note = text(payload, "note"); draft.attachmentPaths = files; draft.paymentQRCodePath = qr
        draft.lines = try (payload["lines"] as? [[String: Any]] ?? []).map { data in
            var line = InvoiceLine(); line.description = text(data, "description"); line.quantity = try AppStore.quantity((data["quantity"] as? String) ?? (data["quantity"] as? NSNumber)?.stringValue ?? "1")
            let discount = try amount(data["discountPercent"] ?? 0)
            guard (0...10000).contains(discount) else { throw LedgerError("Rabatten må være mellom 0 og 100 prosent, med høyst to desimaler.") }
            line.discountBasisPoints = Int(discount)
            line.unitPriceOre = try amount(data["unitPrice"]); line.revenueAccount = text(data, "account", "3200"); line.taxCode = try tax(data["vatRate"], output: true)
            return line
        }
        return draft
    }
    func purchaseDraft(_ payload: [String: Any], files: [String]) throws -> PurchaseDraft {
        var draft = PurchaseDraft(); draft.id = identifier(text(payload, "id")) ?? UUID()
        draft.supplierName = text(payload, "name"); draft.invoiceNumber = text(payload, "reference")
        draft.supplierOrganizationNumber = text(payload, "supplierOrganizationNumber")
        draft.invoiceDate = text(payload, "date", DateOnly.today); draft.dueDate = text(payload, "dueDate", DateOnly.addDays(14, to: draft.invoiceDate))
        draft.paid = payload["paid"] as? Bool ?? false; draft.paymentDate = text(payload, "paymentDate", draft.invoiceDate); draft.paymentAccount = text(payload, "paymentAccount", "1920")
        draft.isCashPurchase = payload["isCashPurchase"] as? Bool ?? false
        draft.attachmentPaths = files
        if let rawLines = payload["lines"] as? [[String: Any]], !rawLines.isEmpty {
            draft.lines = try rawLines.map { data in
                var line = PurchaseLine()
                line.description = text(data, "description")
                line.grossOre = try amount(data["amount"] ?? data["grossOre"] ?? data["grossAmount"])
                line.expenseAccount = text(data, "account", text(data, "expenseAccount", "4000"))
                line.taxCode = try tax(data["vatRate"] ?? data["vat"] ?? data["taxCode"], output: false)
                return line
            }
        } else {
            var line = PurchaseLine(); line.description = text(payload, "description"); line.grossOre = try amount(payload["amount"]); line.expenseAccount = text(payload, "account", "4000"); line.taxCode = try tax(payload["vat"], output: false)
            draft.lines = [line]
        }
        return draft
    }
    func vatPeriod(_ payload: [String:Any]) throws -> VATPeriod {
        guard let year=(payload["year"] as? NSNumber)?.intValue,let term=(payload["term"] as? NSNumber)?.intValue,
              (2000...2199).contains(year),(0...6).contains(term) else {throw LedgerError("Ugyldig MVA-periode.")}
        return VATPeriod(year:year,term:term)
    }
    func handle(_ action: String, _ payload: [String: Any]) throws -> Any {
        switch action {
        case "snapshot": return try snapshot()
        case "profileSwitch", "profileArchive", "profileRestore":
            guard let id=UUID(uuidString:text(payload,"id")),
                  store.companyProfiles.contains(where:{$0.id==id}) || store.archivedCompanyProfiles.contains(where:{$0.id==id}) else {throw LedgerError("Firmaet finnes ikke.")}
            store.errorMessage=nil
            switch action {
            case "profileSwitch": store.switchCompanyProfile(id)
            case "profileArchive": store.archiveCompanyProfile(id)
            default: store.restoreCompanyProfile(id)
            }
            if let error=store.errorMessage {store.errorMessage=nil;throw LedgerError(error)}
            return true
        case "profileCreate", "profilePreviewTransfer", "profileConnectSync":
            store.errorMessage=nil
            switch action {
            case "profileCreate": store.addCompanyProfile()
            case "profilePreviewTransfer": store.previewSAFTFile(sourceSystem:text(payload,"sourceSystem","other"))
            default: store.connectCompanyProfileFromSyncFolder()
            }
            if let error=store.errorMessage {store.errorMessage=nil;throw LedgerError(error)}
            return true
        case "profileImportFromSAFT":
            guard let form=BusinessForm(rawValue:text(payload,"businessForm")) else { throw LedgerError("Velg selskapsform før import.") }
            store.errorMessage=nil
            let saved=store.createCompanyProfileFromSAFT(
                businessForm:form,migrationDate:text(payload,"migrationDate"),
                vatRegistered:payload["vatRegistered"] as? Bool ?? false,
                vatRegistrationDate:text(payload,"vatRegistrationDate"),
                paymentAccountCodes:Set(payload["paymentAccountCodes"] as? [String] ?? []))
            if let error=store.errorMessage {store.errorMessage=nil;throw LedgerError(error)}
            guard saved else {throw LedgerError("Firmaet kunne ikke opprettes fra SAF-T-filen.")}
            return true
        case "sidebarWidth":
            guard let width = payload["width"] as? Double, width.isFinite, (240...420).contains(width) else { throw LedgerError("Ugyldig bredde på sidefeltet.") }
            UserDefaults.standard.set(width, forKey: "miniRegnskapSidebarWidth"); return true
        case "appearance":
            let value=text(payload,"appearance");guard ["system","light","dark"].contains(value) else {throw LedgerError("Ugyldig utseende.")}
            UserDefaults.standard.set(value,forKey:"miniRegnskapAppearance");AppAppearance.applyNativeAppearance(value);return true
        case "theme":
            let value=text(payload,"theme");guard ["standard","papir"].contains(value) else {throw LedgerError("Ugyldig tema.")}
            UserDefaults.standard.set(value,forKey:"miniRegnskapTheme");return true
        case "language":
            let value = text(payload, "language"); guard ["no", "en", "vi"].contains(value) else { throw LedgerError("Ugyldig språk.") }
            UserDefaults.standard.set(value == "no" ? "nb" : value, forKey: "miniRegnskapLanguage"); return true
        case "openNative":
            if text(payload,"section") == "print" { webView?.printOperation(with:.shared).run(); return true }
            if text(payload,"section") == "vat", payload["term"] != nil {
                let period=try vatPeriod(payload);store.selectedYear=period.year;openNative("vat:\(period.term)",nil)
            } else {openNative(text(payload, "section"), nil)}
            return true
        case "prepareInvoiceDelivery", "savePDF":
            guard let data=Data(base64Encoded:text(payload,"data")),data.count<=25*1024*1024,data.starts(with:Data("%PDF".utf8)) else { throw LedgerError("Ugyldig PDF.") }
            if let id=identifier(text(payload,"documentID")){try store.archivePresentationPDF(documentID:id,data:data)}
            if action == "prepareInvoiceDelivery" {
                guard identifier(text(payload,"documentID")) != nil else {throw LedgerError("Fakturaen finnes ikke.")}
                return true
            }
            let panel=NSSavePanel();panel.nameFieldStringValue=URL(fileURLWithPath:text(payload,"filename","Faktura.pdf")).lastPathComponent
            panel.allowedContentTypes=[.pdf]
            if panel.runModal() == .OK,let url=panel.url {try data.write(to:url,options:.atomic);return true};return false
        case "openExternal":
            let rawUrl = text(payload, "url")
            let nativePath = text(payload, "nativePath")
            let contentBase64 = text(payload, "contentBase64")
            let filename = text(payload, "filename", text(payload, "name", "dokument.pdf"))
            let safeName = filename.replacingOccurrences(of: "/", with: "_")
            let ext = safeName.hasSuffix(".pdf") ? "" : (safeName.contains(".") ? "" : ".pdf")

            if !contentBase64.isEmpty, let data = Data(base64Encoded: contentBase64) {
                let tempDir = FileManager.default.temporaryDirectory
                let tempFile = tempDir.appendingPathComponent("MiniRegnskap_\(UUID().uuidString.prefix(8))_\(safeName)\(ext)")
                try data.write(to: tempFile, options: .atomic)
                NSWorkspace.shared.open(tempFile)
                return true
            }

            if !nativePath.isEmpty {
                if let fileUrl = store.attachmentURL(nativePath), FileManager.default.fileExists(atPath: fileUrl.path) {
                    NSWorkspace.shared.open(fileUrl)
                    return true
                }
                let localUrl = URL(fileURLWithPath: nativePath)
                if FileManager.default.fileExists(atPath: localUrl.path) {
                    NSWorkspace.shared.open(localUrl)
                    return true
                }
            }
            if !rawUrl.isEmpty {
                let urlObj = URL(string: rawUrl)
                let lastComp = urlObj?.lastPathComponent ?? rawUrl
                if let fileUrl = store.attachmentURL(lastComp), FileManager.default.fileExists(atPath: fileUrl.path) {
                    NSWorkspace.shared.open(fileUrl)
                    return true
                }
                if let urlObj, urlObj.scheme == "file", FileManager.default.fileExists(atPath: urlObj.path) {
                    NSWorkspace.shared.open(urlObj)
                    return true
                }
                if let urlObj, let scheme = urlObj.scheme, ["http", "https"].contains(scheme) {
                    if let data = try? Data(contentsOf: urlObj) {
                        let tempDir = FileManager.default.temporaryDirectory
                        let tempFile = tempDir.appendingPathComponent("MiniRegnskap_\(UUID().uuidString.prefix(8))_\(safeName)\(ext)")
                        try data.write(to: tempFile, options: .atomic)
                        NSWorkspace.shared.open(tempFile)
                        return true
                    }
                    NSWorkspace.shared.open(urlObj)
                    return true
                }
            }
            throw LedgerError("Kunne ikke åpne filen eksternt.")
        case "getAccountBalance":
            let code = text(payload, "account")
            let date = text(payload, "date", DateOnly.today)
            let year = Int(date.prefix(4)) ?? store.selectedYear
            let saldo = ReportingEngine.generateSaldobalanse(state: store.state, year: year, cutoffDate: date, includeEmptyAccounts: true)
            let row = saldo.rows.first(where: { $0.accountCode == code })
            let balanceOre = row?.utgaendeBalanseOre ?? 0
            return [
                "account": code,
                "date": date,
                "balance": Double(balanceOre) / 100.0,
                "balanceOre": balanceOre
            ]
        case "openTransaction":
            let keys = ["id", "journalID", "journalId", "documentID", "documentId", "purchaseID", "purchaseId", "invoiceID", "invoiceId", "sourceID", "sourceId"]
            let candidateIDs: [UUID] = keys.compactMap { identifier(text(payload, $0)) }
            let ref = text(payload, "reference", text(payload, "invoiceNumber"))
            let number = (payload["number"] as? NSNumber)?.intValue

            var matchingEntry: JournalEntry? = nil
            for cid in candidateIDs {
                if let found = store.state.journal.first(where: { $0.id == cid || $0.sourceID == cid }) {
                    matchingEntry = found; break
                }
            }
            if matchingEntry == nil, let number {
                matchingEntry = store.state.journal.first { $0.number == number }
            }
            if matchingEntry == nil, !ref.isEmpty {
                let cleanRef = ref.trimmingCharacters(in: CharacterSet(charactersIn: "#")).trimmingCharacters(in: .whitespaces)
                if let num = Int(cleanRef) {
                    matchingEntry = store.state.journal.first { $0.number == num }
                }
                if matchingEntry == nil {
                    matchingEntry = store.state.journal.first { $0.reference == ref || $0.reference == cleanRef }
                }
            }

            var matchingDoc: SalesDocument? = nil
            for cid in candidateIDs {
                if let found = store.state.documents.first(where: { $0.id == cid || $0.journalID == cid }) {
                    matchingDoc = found; break
                }
            }
            if matchingDoc == nil, !ref.isEmpty {
                matchingDoc = store.state.documents.first { $0.displayNumber == ref }
            }

            var matchingPurchase: PurchaseRecord? = nil
            for cid in candidateIDs {
                if let found = store.state.purchases.first(where: { $0.id == cid || $0.journalID == cid }) {
                    matchingPurchase = found; break
                }
            }
            if matchingPurchase == nil, !ref.isEmpty {
                matchingPurchase = store.state.purchases.first { $0.invoiceNumber == ref }
            }

            if matchingEntry == nil {
                for cid in candidateIDs {
                    if let payment = store.state.payments.first(where: { $0.id == cid || $0.journalID == cid }) {
                        if let entry = store.state.journal.first(where: { $0.id == payment.journalID }) {
                            matchingEntry = entry; break
                        }
                    }
                    if let pPayment = store.state.purchasePayments.first(where: { $0.id == cid || $0.journalID == cid }) {
                        if let entry = store.state.journal.first(where: { $0.id == pPayment.journalID }) {
                            matchingEntry = entry; break
                        }
                    }
                }
            }

            if let entry = matchingEntry {
                openNative("journal", entry.id)
            } else if let doc = matchingDoc {
                if let entry = store.state.journal.first(where: { $0.id == doc.journalID }) {
                    openNative("journal", entry.id)
                } else if let entry = store.state.journal.first(where: { $0.sourceID == doc.id }) {
                    openNative("journal", entry.id)
                } else {
                    openNative("document", doc.id)
                }
            } else if let purchase = matchingPurchase {
                if let entry = store.state.journal.first(where: { $0.id == purchase.journalID }) {
                    openNative("journal", entry.id)
                } else if let entry = store.state.journal.first(where: { $0.sourceID == purchase.id }) {
                    openNative("journal", entry.id)
                } else {
                    openNative("purchase", purchase.id)
                }
            } else if let draft = store.state.drafts.first(where: { candidateIDs.contains($0.id) }) {
                store.prepareInvoiceDraftWindow(draft)
                openNative("invoiceDraft", draft.id)
            } else if let draft = store.state.purchaseDrafts.first(where: { candidateIDs.contains($0.id) }) {
                store.preparePurchaseDraftWindow(draft)
                openNative("purchaseDraft", draft.id)
            } else {
                throw LedgerError("Bilaget finnes ikke lenger. Oppdater listen.")
            }
            return true
        case "enqueueFiles":
            guard let kind=InboxKind(rawValue:text(payload,"kind")) else{throw LedgerError("Ugyldig dokumenttype.")}
            let staged=try stageFiles(payload)
            try commitStaged(staged) {try DocumentInboxEngine.enqueue(staged.paths,kind:kind,in:&$0)};return true
        case "startInbox":
            guard let id=identifier(text(payload,"id")),let item=store.state.inboxDocuments.first(where:{$0.id==id}) else{throw LedgerError("Dokumentet finnes ikke i køen.")}
            var draftID:UUID?
            try commit {state in
                if item.kind == .sale{draftID=try DocumentInboxEngine.startSale(id,in:&state).id}
                else{draftID=try DocumentInboxEngine.startPurchase(id,in:&state).id}
            }
            let data=try snapshot()
            return (data["transactions"] as? [[String:Any]])?.first{$0["id"] as? String == draftID?.uuidString} ?? [:]
        case "removeInbox":
            guard let id=identifier(text(payload,"id")) else{throw LedgerError("Ugyldig dokument.")}
            try commit{$0.inboxDocuments.removeAll{$0.id==id}};return true
        case "vatPayment":
            let period=try vatPeriod(payload)
            guard let settlement=store.state.vatSettlements.first(where:{$0.period==period}),let payable=settlement.frozenReport?.payableOre else {throw LedgerError("Godkjenn og registrer innsending av MVA-meldingen først.")}
            let ore=try amount(payload["amount"])
            try commit {_ = try VATEngine.registerMovement(period:period,kind:payable<0 ? .refund:.payment,on:text(payload,"date"),amountOre:ore,paymentAccount:text(payload,"account"),reference:text(payload,"reference"),state:&$0)}
            return true
        case "vatComplete":
            let period=try vatPeriod(payload)
            try commit {try VATEngine.markComplete(period:period,on:DateOnly.today,state:&$0)}
            return true
        case "deadline":
            guard let deadline = DeadlinePlanner.upcoming(in: store.state, asOf: DateOnly.today, horizonDays: 365, includeHandled: true).first(where: { $0.id == text(payload, "id") }) else { throw LedgerError("Fristen finnes ikke.") }
            if deadline.kind == .vatPayment {
                guard let saved=store.state.vatSettlements.first(where:{"vat-betaling-\($0.period.id)" == deadline.id}) else{throw LedgerError("Registrer MVA-oppgjør og betaling først.")}
                try commit {state in
                    if payload["completed"] as? Bool == true{try VATEngine.markComplete(period:saved.period,on:DateOnly.today,state:&state)}
                    else{try VATEngine.reopenFollowUp(period:saved.period,on:DateOnly.today,reason:"Oppfølging åpnet fra fristlisten",state:&state)}
                };return true
            }
            try commit { try DeadlinePlanner.record(deadline, handled: payload["completed"] as? Bool ?? false, on: DateOnly.today, in: &$0) }; return true
        case "saveCompany":
            var company = store.state.company
            company.name = text(payload, "name", company.name); company.organizationNumber = text(payload, "orgNumber", company.organizationNumber)
            company.postalCode = text(payload,"postalCode",company.postalCode); company.city = text(payload,"city",company.city)
            company.address = text(payload, "address", company.address); company.email = text(payload, "email", company.email); company.bankAccount = text(payload, "bankAccount", company.bankAccount)
            company.industry = text(payload, "industry", company.industry ?? "")
            if let formStr = payload["businessForm"] as? String, let form = BusinessForm(rawValue: formStr) {
                company.businessForm = form
            } else if let formStr = payload["companyType"] as? String {
                company.businessForm = formStr.uppercased() == "AS" ? .asCompany : .enk
            }
            var autoMapIDs = Set<UUID>()
            if let rawAccounts = payload["bankAccounts"] as? [[String: Any]] {
                company.bankAccounts = rawAccounts.compactMap { dict in
                    let id = (dict["id"] as? String).flatMap { UUID(uuidString: $0) } ?? UUID()
                    if dict["autoMapAccount"] as? Bool == true { autoMapIDs.insert(id) }
                    let type = dict["type"] as? String ?? "bank"
                    let provider = dict["provider"] as? String ?? ""
                    let name = dict["name"] as? String ?? ""
                    let accountNumber = dict["accountNumber"] as? String ?? ""
                    let accountCode = dict["accountCode"] as? String ?? "1920"
                    let iban = dict["iban"] as? String
                    let bic = dict["bic"] as? String
                    let isDefault = dict["isDefault"] as? Bool ?? false
                    // Round 9 (P2-B2): the hide-from-reconciliation
                    // flag is carried into the persisted record; in
                    // Round 8B it lived only in WebApp memory and
                    // silently reset on every restart.
                    let hideFromReconciliation = dict["hideFromReconciliation"] as? Bool ?? false
                    return CompanyBankAccount(id: id, type: type, provider: provider, name: name, accountNumber: accountNumber, accountCode: accountCode, iban: iban, bic: bic, isDefault: isDefault, hideFromReconciliation: hideFromReconciliation)
                }
                if let def = company.bankAccounts.first(where: { $0.isDefault }) ?? company.bankAccounts.first {
                    company.bankAccount = def.accountNumber
                }
            }
            try commit { state in
                var updated = company
                var reserved = Set(updated.bankAccounts.filter { !autoMapIDs.contains($0.id) }.map(\.accountCode))
                for index in updated.bankAccounts.indices where autoMapIDs.contains(updated.bankAccounts[index].id) {
                    let bank = updated.bankAccounts[index]
                    guard !state.company.effectiveBankAccounts.contains(where: { $0.id == bank.id }), bank.supportsBankStatementReconciliation else {
                        throw LedgerError("Automatisk kontovalg gjelder bare nye bankkontoer.")
                    }
                    let code = try LedgerEngine.nextAvailableBankAccountCode(in: state, reserved: reserved)
                    updated.bankAccounts[index].accountCode = code
                    reserved.insert(code)
                }
                try LedgerEngine.saveCompany(updated, state: &state)
                try LedgerEngine.ensureCompanyPaymentAccounts(updated.effectiveBankAccounts, state: &state)
            }
            return try snapshot()["companyDetails"] ?? true
        case "saveContact":
            let isSupplier = text(payload, "type") == "Nhà cung cấp"
            let targetId = (payload["id"] as? String).flatMap { UUID(uuidString: $0) }
            let originalName = text(payload, "originalName")
            let name = text(payload, "name")
            guard !name.isEmpty else { throw LedgerError("Navn kan ikke være tomt.") }

            if isSupplier {
                var supplier = store.state.suppliers.first(where: {
                    if let targetId = targetId, $0.id == targetId { return true }
                    if !originalName.isEmpty, $0.name.lowercased() == originalName.lowercased() { return true }
                    return $0.name.lowercased() == name.lowercased()
                }) ?? Supplier()

                if let targetId = targetId { supplier.id = targetId }
                supplier.name = name
                supplier.email = text(payload, "email")
                supplier.organizationNumber = text(payload, "orgNumber")
                supplier.address = text(payload, "address")
                supplier.postalCode = text(payload, "postalCode")
                supplier.city = text(payload, "city")
                supplier.phone = text(payload, "phone")
                try commit { try LedgerEngine.saveSupplier(supplier, state: &$0) }
            } else {
                var customer = store.state.customers.first(where: {
                    if let targetId = targetId, $0.id == targetId { return true }
                    if !originalName.isEmpty, $0.name.lowercased() == originalName.lowercased() { return true }
                    return $0.name.lowercased() == name.lowercased()
                }) ?? Customer()

                if let targetId = targetId { customer.id = targetId }
                customer.name = name
                customer.email = text(payload, "email")
                customer.organizationNumber = text(payload, "orgNumber")
                customer.address = text(payload, "address")
                customer.postalCode = text(payload, "postalCode")
                customer.city = text(payload, "city")
                customer.phone = text(payload, "phone")
                try commit { try LedgerEngine.saveCustomer(customer, state: &$0) }
            }
            return true
        case "deleteDraft":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Ugyldig utkast.") }
            try commit { state in if text(payload, "type") == "income" { try LedgerEngine.deleteDraft(id: id, state: &state);state.editingSessions.removeAll{$0.id==id} } else { state.purchaseDrafts.removeAll { $0.id == id };state.editingSessions.removeAll{$0.id==id} } }; return true
        case "previewBankStatement", "importBankStatement":
            guard let encoded=payload["contentBase64"] as? String,let bytes=Data(base64Encoded:encoded),bytes.count<=25*1024*1024 else{throw LedgerError("Velg en CSV-fil på høyst 25 MB.")}
            let rows=try BankReconciliation.readCSV(bytes)
            let name=(text(payload,"fileName","kontoutskrift.csv") as NSString).lastPathComponent
            if action == "importBankStatement" {
                let opening=try amount(payload["openingBalance"]),closing=try amount(payload["closingBalance"])
                // Round 9 (P1-B1): when the caller names the bank,
                // the statement is stamped with its stable identity.
                // The named bank must exist among the company's
                // configured banks and must post to the GL account
                // the import targets — a mismatched pair is rejected
                // rather than silently stamped or silently dropped.
                // Imports without a named bank stay GL-only legacy
                // statements: unattributed until a reviewer records
                // an assignment (assignBankStatement), and never
                // rewritten.
                var bankAccountID: UUID? = nil
                if let rawID = payload["bankAccountID"] as? String, !rawID.isEmpty {
                    guard let parsed = UUID(uuidString: rawID),
                          let bank = store.state.company.effectiveBankAccounts.first(where: { $0.id == parsed }),
                          bank.accountCode == text(payload, "account") else {
                        throw LedgerError("Bankkontoen som er valgt for importen, finnes ikke blant firmaets bankkontoer eller hører til en annen hovedbokskonto.")
                    }
                    bankAccountID = parsed
                }
                let statement=BankStatement(account:text(payload,"account"),bankAccountID:bankAccountID,fileName:name,lines:rows,periodStart:text(payload,"periodStart"),periodEnd:text(payload,"periodEnd"),openingBalanceOre:opening,closingBalanceOre:closing)
                try commit{try $0.addBankStatement(statement)}
                return statement.id.uuidString
            }
            return rows.map{["id":$0.id.uuidString,"date":$0.date,"description":$0.description,"amount":Double($0.amountOre)/100,"reference":$0.reference] as [String:Any]}
        case "unmatchBankLine":
            guard let statement=identifier(text(payload,"statementID")),let line=identifier(text(payload,"lineID")) else{throw LedgerError("Velg banklinje og bilag.")}
            try commit{try $0.unmatchBankLine(statementID:statement,lineID:line)};return true
        case "matchBankLine":
            guard let statement=identifier(text(payload,"statementID")),let line=identifier(text(payload,"lineID")),let journal=identifier(text(payload,"journalID")) else{throw LedgerError("Velg banklinje og bilag.")}
            try commit{try $0.matchBankLine(statementID:statement,lineID:line,journalID:journal)};return true
        case "assignBankStatement":
            // Round 9 Architecture (§7, W9A-09 / directive §8.4): the manual-review path for
            // a legacy statement imported without a bank identity.
            // A named reviewer assigns it to one configured bank;
            // accepts evidence (bilagsbevis) and reviewerRole (attestasjon).
            guard let statement=identifier(text(payload,"statementID")),let bank=identifier(text(payload,"bankAccountID")) else{throw LedgerError("Velg kontoutskrift og bank.")}
            let evidence = (payload["evidence"] as? [String]) ?? []
            let reviewerRole = payload["reviewerRole"] as? String
            try commit{_ = try BankReconciliation.assignStatement(
                statementID: statement,
                to: bank,
                reviewedOn: text(payload, "reviewedOn"),
                reviewer: text(payload, "reviewer"),
                rationale: text(payload, "rationale"),
                evidence: evidence,
                reviewerRole: reviewerRole,
                state: &$0
            )};return true
        case "verifyLegacyVATOrigin":
            guard let invoiceID = identifier(text(payload, "invoiceID")),
                  let journalID = identifier(text(payload, "journalID")),
                  let year = payload["year"] as? Int, let term = payload["term"] as? Int else {
                throw LedgerError("Velg faktura, bilag og opprinnelig MVA-termin.")
            }
            let priorText = text(payload, "priorEventID")
            let priorID = priorText.isEmpty ? nil : identifier(priorText)
            guard priorText.isEmpty || priorID != nil else { throw LedgerError("Ugyldig referanse til tidligere kontroll.") }
            let staged = try stageFilesStrictWhenSupplied(payload)
            let paths = ((payload["evidencePaths"] as? [String]) ?? []) + staged.paths
            var recorded: ManualVATOriginVerification?
            try commitStaged(staged) { state in
                let event = ManualVATOriginVerification(invoiceID: invoiceID, journalID: journalID,
                    companyOrganizationNumber: state.company.organizationNumber, year: year, term: term,
                    declaredBy: text(payload, "declaredBy"), reviewedBy: text(payload, "reviewedBy"),
                    reviewedOn: text(payload, "reviewedOn", DateOnly.today), evidencePaths: paths,
                    rationale: text(payload, "rationale"), priorEventID: priorID)
                recorded = try BadDebtEngine.verifyLegacyVATOrigin(event, state: &state)
            }
            return ["id": recorded?.id.uuidString ?? "", "year": year, "term": term] as [String: Any]
        case "recordCollectionWorkflowEvent":
            guard let invoiceID = identifier(text(payload, "invoiceID")),
                  let kind = CollectionWorkflowKind(rawValue: text(payload, "kind")) else {
                throw LedgerError("Velg faktura og type hendelse.")
            }
            let staged = try stageFilesStrictWhenSupplied(payload)
            let paths = ((payload["evidencePaths"] as? [String]) ?? []) + staged.paths
            var recorded: CollectionWorkflowEvent?
            try commitStaged(staged) { state in
                let deadlineText = text(payload, "deadline")
                let event = CollectionWorkflowEvent(invoiceID: invoiceID,
                    companyOrganizationNumber: state.company.organizationNumber, kind: kind,
                    occurredOn: text(payload, "occurredOn"), recordedOn: text(payload, "recordedOn", DateOnly.today),
                    channel: text(payload, "channel"), deadline: deadlineText.isEmpty ? nil : deadlineText,
                    evidencePaths: paths, declaredBy: text(payload, "declaredBy"), reviewedBy: text(payload, "reviewedBy"),
                    rationale: text(payload, "rationale"))
                recorded = try BadDebtEngine.recordCollectionWorkflowEvent(event, state: &state)
            }
            return ["id": recorded?.id.uuidString ?? ""] as [String: Any]
        case "recordSecurityEvent":
            // Round 9 Architecture (OD-5 / directive §8.1-§8.2 / directive §10)
            guard let invoiceID = identifier(text(payload, "invoiceID")),
                  let kindStr = payload["kind"] as? String,
                  let kind = SecurityEventKind(rawValue: kindStr) else {
                throw LedgerError("Velg faktura og gyldig type sikkerhetshendelse.")
            }
            let recoverable: Int64
            if let rawOre = payload["recoverableAmountOre"] as? Int64 {
                recoverable = rawOre
            } else if let rawOre = payload["recoverableAmountOre"] as? Int {
                recoverable = Int64(rawOre)
            } else if let rawOre = payload["recoverableAmountOre"] as? NSNumber {
                recoverable = rawOre.int64Value
            } else {
                recoverable = try amount(payload["recoverableAmount"] ?? payload["amount"] ?? 0)
            }
            let effectiveOn = text(payload, "effectiveOn", DateOnly.today)
            let recordedOn = text(payload, "recordedOn", DateOnly.today)
            let staged = try stageFilesStrictWhenSupplied(payload)
            let evidence = ((payload["evidence"] as? [String]) ?? []) + staged.paths
            let note = text(payload, "note", "")
            let reviewer = payload["reviewer"] as? String
            let reviewerRole = payload["reviewerRole"] as? String
            let attestationStatement = payload["attestationStatement"] as? String
            let priorIDStr = text(payload, "priorEventID", "")
            let priorEventID = priorIDStr.isEmpty ? nil : identifier(priorIDStr)
            let securityType = payload["securityType"] as? String
            var recorded: SecurityEvent?
            try commitStaged(staged) { state in
                recorded = try BadDebtEngine.recordSecurityEvent(
                    invoiceID: invoiceID,
                    kind: kind,
                    securityType: securityType,
                    recoverableAmountOre: recoverable,
                    effectiveOn: effectiveOn,
                    recordedOn: recordedOn,
                    evidence: evidence,
                    note: note,
                    reviewer: reviewer,
                    reviewerRole: reviewerRole,
                    attestationStatement: attestationStatement,
                    priorEventID: priorEventID,
                    state: &state
                )
            }
            return recorded?.id.uuidString ?? ""
        case "recordCollectionReminder":
            // Round 9 Architecture (OD-5 / directive §8.2-§8.3 / directive §10)
            guard let invoiceID = identifier(text(payload, "invoiceID")) else {
                throw LedgerError("Velg faktura.")
            }
            let sentOn = text(payload, "sentOn")
            let recordedOn = text(payload, "recordedOn", DateOnly.today)
            let evidence = (payload["evidence"] as? [String]) ?? []
            let note = text(payload, "note", "")
            let reviewer = payload["reviewer"] as? String
            let reviewerRole = payload["reviewerRole"] as? String
            let attestationStatement = payload["attestationStatement"] as? String
            var recorded: CollectionReminderEvent?
            try commit { state in
                recorded = try BadDebtEngine.recordCollectionReminder(
                    invoiceID: invoiceID,
                    sentOn: sentOn,
                    recordedOn: recordedOn,
                    evidence: evidence,
                    note: note,
                    reviewer: reviewer,
                    reviewerRole: reviewerRole,
                    attestationStatement: attestationStatement,
                    state: &state
                )
            }
            return recorded?.id.uuidString ?? ""
        case "evaluateBadDebt", "previewBadDebtWriteOff":
            guard let invoiceID = identifier(text(payload, "invoiceID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Velg faktura.")
            }
            let state = store.state
            let companyOrg = text(payload, "companyOrganizationNumber", state.company.organizationNumber)
            guard !companyOrg.isEmpty, companyOrg == state.company.organizationNumber else {
                throw LedgerError("Krever manuell avklaring: oppgitt foretak samsvarer ikke med regnskapets foretak.")
            }
            let groundRaw = text(payload, "ground")
            let ground: BadDebtVATGround
            switch groundRaw {
            case "debtRemissionOrComposition", "remissionOrComposition":
                ground = .debtRemissionOrComposition
            case "sixMonthsAfterDueWithThreeReminders":
                ground = .sixMonthsThreeReminders
            case "overallInabilityAssessment":
                ground = .clearlyNonRecoverable
            default:
                if let parsed = BadDebtVATGround(rawValue: groundRaw) {
                    ground = parsed
                } else {
                    throw LedgerError("Velg et gyldig MVA-grunnlag (FMVA § 4-7-1 a–d).")
                }
            }
            let amountVal: Int64
            if let rawOre = payload["amountOre"] as? Int64 {
                amountVal = rawOre
            } else if let rawOre = payload["amountOre"] as? Int {
                amountVal = Int64(rawOre)
            } else if let rawOre = payload["amountOre"] as? NSNumber {
                amountVal = rawOre.int64Value
            } else {
                amountVal = try amount(payload["amount"])
            }
            var previewPaths = (payload["evidencePaths"] as? [String]) ?? []
            for file in try payloadFileList(payload) {
                if let path = file["nativePath"] as? String {
                    guard let url = store.attachmentURL(path), FileManager.default.fileExists(atPath: url.path) else {
                        throw LedgerError("Vedlegget finnes ikke.")
                    }
                    previewPaths.append(path)
                } else {
                    guard let encoded = file["contentBase64"] as? String,
                          let bytes = Data(base64Encoded: encoded),
                          bytes.count <= 25 * 1024 * 1024 else {
                        throw LedgerError("Vedlegget er ugyldig eller større enn 25 MB.")
                    }
                    previewPaths.append("Bilag/\(UUID().uuidString).pdf")
                }
            }
            let reviewerStr = text(payload, "reviewedBy")
            let extPeriods: [VATDeadlineExtensionPeriod] = (payload["extensionPeriods"] as? [[String: Any]] ?? []).compactMap { (item: [String: Any]) -> VATDeadlineExtensionPeriod? in
                guard let kind = VATDeadlineExtensionKind(rawValue: text(item, "kind")) else { return nil }
                let endStr = text(item, "endOn", text(item, "endedOn"))
                return VATDeadlineExtensionPeriod(
                    kind: kind,
                    startOn: text(item, "startOn", text(item, "startedOn")),
                    endOn: endStr.isEmpty ? nil : endStr,
                    evidence: (item["evidence"] as? [String]) ?? previewPaths,
                    reviewer: text(item, "reviewer", reviewerStr)
                )
            }
            let dateVal = text(payload, "date", DateOnly.today)
            let factsVal = text(payload, "factsEstablishedOn", dateVal)
            let isRemissionGround = (groundRaw == "debtRemissionOrComposition" || groundRaw == "remissionOrComposition")
            let enforcementDoc = payload["enforcementDocumented"] as? Bool ?? (ground == .unsuccessfulEnforcement)
            // FIX-D (K2-F04): collection activity is never inferred from the ground
            // choice or reminder counts — only an explicit attestation sets it.
            let collectionDoc = payload["collectionActivityDocumented"] as? Bool ?? false
            let insolvencyDoc = payload["insolvencyDocumented"] as? Bool ?? (ground == .insolvencyProceedings && !isRemissionGround)
            let remissionDoc = payload["remissionOrCompositionDocumented"] as? Bool ?? isRemissionGround
            let overallDoc = payload["overallAssessmentDocumented"] as? Bool ?? (ground == .clearlyNonRecoverable)
            let inabilityWaiver = payload["isInabilityOrAccordWaiver"] as? Bool ?? true
            let goodwillWaiver = payload["isCommercialGoodwillWaiver"] as? Bool ?? false
            // FIX-A (K2-F01): tri-state relationship. A missing/invalid field decodes
            // as unknown — never as a silently confirmed unrelated party.
            let relationship: K2RelationshipAndFactsInput = {
                let statusRaw = text(payload, "relationshipStatus", text(payload, "relatedPartyStatus"))
                let status = RelationshipStatusInput(rawValue: statusRaw) ?? .unknown
                let basisRaw = text(payload, "invoicingBasis")
                let basis = InvoicingBasis(rawValue: basisRaw)
                let attested = text(payload, "invoicedOnAttested", text(payload, "verifiedInvoicedOn"))
                return K2RelationshipAndFactsInput(
                    relationshipStatus: status,
                    relatedPartyEvidence: (payload["relatedPartyEvidence"] as? [String]) ?? [],
                    relatedPartyBasisText: text(payload, "relatedPartyBasisText", text(payload, "relationshipBasisText")),
                    invoicingBasis: basis,
                    invoicedOnAttested: attested.isEmpty ? nil : attested,
                    invoicedOnEvidence: (payload["invoicedOnEvidence"] as? [String]) ?? [],
                    invoicedOnReviewer: text(payload, "invoicedOnReviewer").isEmpty ? nil : text(payload, "invoicedOnReviewer"),
                    intervalReviewReviewer: text(payload, "intervalReviewReviewer").isEmpty ? nil : text(payload, "intervalReviewReviewer"),
                    intervalReviewReviewedOn: text(payload, "intervalReviewReviewedOn").isEmpty ? nil : text(payload, "intervalReviewReviewedOn"),
                    intervalReviewRationale: text(payload, "intervalReviewRationale").isEmpty ? nil : text(payload, "intervalReviewRationale")
                )
            }()
            let finallyLost = payload["finallyLostDocumented"] as? Bool ?? true
            let claimedTax = payload["actuallyClaimedTax"] as? Bool
            let claimedYear = (payload["claimedTaxYear"] as? NSNumber)?.intValue ?? Int(text(payload, "claimedTaxYear"))

            // FIX2-B (K2-F16): the plain evaluation stays read-only. The
            // PREVIEW now issues a Core-stored receipt in its own commit —
            // bound to the canonical payload, the ledger revision and the
            // SHA-256 digests of the evidence CONTENT it actually saw
            // (imported paths hash their bytes; base64 uploads hash the
            // decoded bytes). Only the commit that can present that
            // receipt may book.
            var eval: BadDebtWorkflowEvaluation
            var preview: BadDebtWriteOffPreview? = nil
            if action == "previewBadDebtWriteOff" {
                var previewDigestPaths = (payload["evidencePaths"] as? [String]) ?? []
                for file in try payloadFileList(payload) {
                    if let native = file["nativePath"] as? String { previewDigestPaths.append(native) }
                }
                let digests = try payloadEvidenceDigests(
                    paths: previewDigestPaths,
                    files: try payloadFileList(payload))
                try commit { state in
                    preview = try BadDebtEngine.previewWriteOffWorkflow(
                        invoiceID: invoiceID,
                        amountOre: amountVal,
                        on: dateVal,
                        factsEstablishedOn: factsVal,
                        ground: ground,
                        enforcementDocumented: enforcementDoc,
                        collectionActivityDocumented: collectionDoc,
                        insolvencyDocumented: insolvencyDoc,
                        remissionOrCompositionDocumented: remissionDoc,
                        overallAssessmentDocumented: overallDoc,
                        isInabilityOrAccordWaiver: inabilityWaiver,
                        isCommercialGoodwillWaiver: goodwillWaiver,
                        relationship: relationship,
                        extensionPeriods: extPeriods,
                        finallyLostDocumented: finallyLost,
                        actuallyClaimedTax: claimedTax,
                        claimedTaxYear: claimedYear,
                        declaredBy: text(payload, "declaredBy"),
                        reviewedBy: text(payload, "reviewedBy"),
                        rationale: text(payload, "rationale"),
                        evidencePaths: previewPaths,
                        evidenceDigests: digests,
                        state: &state
                    )
                }
                guard let issued = preview else { throw LedgerError("Forhåndsvisningen kunne ikke utstedes.") }
                eval = issued.evaluation
            } else {
                eval = try BadDebtEngine.evaluateWorkflow(
                    invoiceID: invoiceID,
                    amountOre: amountVal,
                    on: dateVal,
                    factsEstablishedOn: factsVal,
                    ground: ground,
                    enforcementDocumented: enforcementDoc,
                    collectionActivityDocumented: collectionDoc,
                    insolvencyDocumented: insolvencyDoc,
                    remissionOrCompositionDocumented: remissionDoc,
                    overallAssessmentDocumented: overallDoc,
                    isInabilityOrAccordWaiver: inabilityWaiver,
                    isCommercialGoodwillWaiver: goodwillWaiver,
                    relationship: relationship,
                    extensionPeriods: extPeriods,
                    finallyLostDocumented: finallyLost,
                    actuallyClaimedTax: claimedTax,
                    claimedTaxYear: claimedYear,
                    declaredBy: text(payload, "declaredBy"),
                    reviewedBy: text(payload, "reviewedBy"),
                    rationale: text(payload, "rationale"),
                    evidencePaths: previewPaths,
                    state: store.state
                )
            }
            var cutoffDict: Any = NSNull()
            if let c = eval.relatedPartyCutoff {
                let baseCutoff = BadDebtEngine.addMonths(24, to: c.vatInvoicedDate) ?? ""
                cutoffDict = [
                    "invoicedOn": c.vatInvoicedDate,
                    "baseCutoffDate": baseCutoff,
                    "effectiveCutoffDate": c.deadlineDate ?? baseCutoff,
                    "extensionDays": c.extensionDays,
                    "isExpired": c.isExpired,
                    "approachingExpiry": c.isApproachingExpiry,
                    "daysRemaining": c.daysRemaining as Any? ?? NSNull(),
                    "transitionExemptPre2026": c.isPre2026,
                    "mvaBranchPermanentlyLocked": c.isExpired && !c.isPre2026,
                    "explanation": c.statusNote
                ] as [String: Any]
            }
            let normDecision: (AssessmentDecision) -> String = { d in
                d == .notEligible ? "ineligible" : d.rawValue
            }
            var response: [String: Any] = [
                "accounting": [
                    "decision": normDecision(eval.accounting.decision),
                    "rawDecision": eval.accounting.decision.rawValue,
                    "eligibleAmountOre": eval.accounting.decision == .eligible ? eval.vat.eligibleAmountOre : Int64(0),
                    "eligibleAmount": Double(eval.accounting.decision == .eligible ? eval.vat.eligibleAmountOre : Int64(0)) / 100,
                    "securedAmountOre": eval.vat.securedAmountOre,
                    "securedAmount": Double(eval.vat.securedAmountOre) / 100,
                    "note": eval.accounting.note
                ] as [String: Any],
                "incomeTax": [
                    "decision": normDecision(eval.incomeTax.decision),
                    "rawDecision": eval.incomeTax.decision.rawValue,
                    "eligibleAmountOre": eval.incomeTax.decision == .eligible ? eval.vat.eligibleAmountOre : Int64(0),
                    "eligibleAmount": Double(eval.incomeTax.decision == .eligible ? eval.vat.eligibleAmountOre : Int64(0)) / 100,
                    "securedAmountOre": eval.vat.securedAmountOre,
                    "securedAmount": Double(eval.vat.securedAmountOre) / 100,
                    "actuallyClaimed": eval.incomeTax.deductionActuallyClaimed as Any? ?? NSNull(),
                    "claimedTaxYear": eval.incomeTax.deductionTaxYear as Any? ?? NSNull(),
                    "note": eval.incomeTax.note
                ] as [String: Any],
                "vat": [
                    "decision": normDecision(eval.vat.decision),
                    "rawDecision": eval.vat.decision.rawValue,
                    "eligibleAmountOre": eval.vat.eligibleAmountOre,
                    "eligibleAmount": Double(eval.vat.eligibleAmountOre) / 100,
                    "securedAmountOre": eval.vat.securedAmountOre,
                    "securedAmount": Double(eval.vat.securedAmountOre) / 100,
                    "ground": eval.vat.ground?.rawValue ?? ground.rawValue,
                    "relatedParty": eval.vat.relatedParty,
                    "note": eval.vat.note
                ] as [String: Any],
                "commercialWaiverGuidance7835": eval.commercialWaiverGuidance7835 as Any? ?? NSNull(),
                "missingPrerequisites": eval.missingPrerequisites,
                "relatedPartyCutoff": cutoffDict,
                // FIX-G (K2-F12): DFØ remark surfaced with the preview.
                "dfoRemarkRequired": eval.dfoPositiveTapPaKravRemarkRequired,
                "dfoRemarkText": eval.dfoRemarkText ?? ""
            ]
            if action == "previewBadDebtWriteOff", let preview = preview {
                response["allowanceUsedOre"] = preview.allowanceUsedOre
                response["allowanceUsed"] = Double(preview.allowanceUsedOre) / 100
                response["expenseOre"] = preview.expenseOre
                response["expense"] = Double(preview.expenseOre) / 100
                response["vatCorrectionOre"] = preview.vatCorrectionOre
                response["vatCorrection"] = Double(preview.vatCorrectionOre) / 100
                // FIX2-B (K2-F16): the receipt the COMMIT must present — a
                // Core-issued id, not a client-fabricable token. The state
                // revision the receipt is valid for rides along.
                response["previewReceiptID"] = preview.previewReceiptID?.uuidString ?? ""
                response["stateRevision"] = preview.stateRevision
                response["expectedPostings"] = preview.expectedPostings.map { [
                    "account": $0.account,
                    "name": store.accountName($0.account),
                    "amountOre": $0.amountOre,
                    "amount": Double($0.amountOre) / 100
                ] as [String: Any] }
                response["expectedVATBreakdowns"] = preview.expectedVATBreakdowns.map { [
                    "code": $0.code.rawValue,
                    "baseOre": $0.baseOre,
                    "taxOre": $0.taxOre,
                    "specification": $0.specification as Any? ?? NSNull()
                ] as [String: Any] }
            }
            return response
        case "commitBadDebtWriteOff":
            guard let invoiceID = identifier(text(payload, "invoiceID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Velg faktura.")
            }
            let idempotencyKey = text(payload, "idempotencyKey", text(payload, "operationID")).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !idempotencyKey.isEmpty else {
                throw LedgerError("Idempotensnøkkel (idempotencyKey) mangler for tapsføringen.")
            }
            let groundRaw = text(payload, "ground")
            let ground: BadDebtVATGround
            switch groundRaw {
            case "debtRemissionOrComposition", "remissionOrComposition":
                ground = .debtRemissionOrComposition
            case "sixMonthsAfterDueWithThreeReminders":
                ground = .sixMonthsThreeReminders
            case "overallInabilityAssessment":
                ground = .clearlyNonRecoverable
            default:
                if let parsed = BadDebtVATGround(rawValue: groundRaw) {
                    ground = parsed
                } else {
                    throw LedgerError("Velg et gyldig MVA-grunnlag (FMVA § 4-7-1 a–d).")
                }
            }
            let amountVal: Int64
            if let rawOre = payload["amountOre"] as? Int64 {
                amountVal = rawOre
            } else if let rawOre = payload["amountOre"] as? Int {
                amountVal = Int64(rawOre)
            } else if let rawOre = payload["amountOre"] as? NSNumber {
                amountVal = rawOre.int64Value
            } else {
                amountVal = try amount(payload["amount"])
            }
            let expectedRevision = (payload["expectedRevision"] as? NSNumber)?.intValue ?? Int(text(payload, "expectedRevision"))
            // FIX2-B (K2-F16): the commit must present the receipt of the
            // preview the user actually saw — a Core-issued receipt id that
            // exists in the ledger, is unconsumed and matches this payload,
            // revision and evidence content. A stale or missing preview is
            // rejected before any mutation.
            let receiptIDText = text(payload, "previewReceiptID", text(payload, "previewToken")).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let previewReceiptID = UUID(uuidString: receiptIDText) else {
                throw LedgerError("Forhåndsvisning mangler: forhåndsvis tapsføringen og bekreft før bokføring.")
            }
            let staged = try stageFilesStrictWhenSupplied(payload)
            let evidencePaths = ((payload["evidencePaths"] as? [String]) ?? []) + staged.paths
            let reviewerStr = text(payload, "reviewedBy")
            let extPeriods: [VATDeadlineExtensionPeriod] = (payload["extensionPeriods"] as? [[String: Any]] ?? []).compactMap { (item: [String: Any]) -> VATDeadlineExtensionPeriod? in
                guard let kind = VATDeadlineExtensionKind(rawValue: text(item, "kind")) else { return nil }
                let endStr = text(item, "endOn", text(item, "endedOn"))
                return VATDeadlineExtensionPeriod(
                    kind: kind,
                    startOn: text(item, "startOn", text(item, "startedOn")),
                    endOn: endStr.isEmpty ? nil : endStr,
                    evidence: (item["evidence"] as? [String]) ?? evidencePaths,
                    reviewer: text(item, "reviewer", reviewerStr)
                )
            }
            let dateVal = text(payload, "date", DateOnly.today)
            let factsVal = text(payload, "factsEstablishedOn", dateVal)
            let isRemissionGround = (groundRaw == "debtRemissionOrComposition" || groundRaw == "remissionOrComposition")
            let enforcementDoc = payload["enforcementDocumented"] as? Bool ?? (ground == .unsuccessfulEnforcement)
            // FIX-D (K2-F04): see the preview branch — explicit attestation only.
            let collectionDoc = payload["collectionActivityDocumented"] as? Bool ?? false
            let insolvencyDoc = payload["insolvencyDocumented"] as? Bool ?? (ground == .insolvencyProceedings && !isRemissionGround)
            let remissionDoc = payload["remissionOrCompositionDocumented"] as? Bool ?? isRemissionGround
            let overallDoc = payload["overallAssessmentDocumented"] as? Bool ?? (ground == .clearlyNonRecoverable)
            let inabilityWaiver = payload["isInabilityOrAccordWaiver"] as? Bool ?? true
            let goodwillWaiver = payload["isCommercialGoodwillWaiver"] as? Bool ?? false
            // FIX-A (K2-F01): tri-state relationship, same decoding as the preview branch.
            let relationship: K2RelationshipAndFactsInput = {
                let statusRaw = text(payload, "relationshipStatus", text(payload, "relatedPartyStatus"))
                let status = RelationshipStatusInput(rawValue: statusRaw) ?? .unknown
                let basisRaw = text(payload, "invoicingBasis")
                let basis = InvoicingBasis(rawValue: basisRaw)
                let attested = text(payload, "invoicedOnAttested", text(payload, "verifiedInvoicedOn"))
                return K2RelationshipAndFactsInput(
                    relationshipStatus: status,
                    relatedPartyEvidence: (payload["relatedPartyEvidence"] as? [String]) ?? [],
                    relatedPartyBasisText: text(payload, "relatedPartyBasisText", text(payload, "relationshipBasisText")),
                    invoicingBasis: basis,
                    invoicedOnAttested: attested.isEmpty ? nil : attested,
                    invoicedOnEvidence: (payload["invoicedOnEvidence"] as? [String]) ?? [],
                    invoicedOnReviewer: text(payload, "invoicedOnReviewer").isEmpty ? nil : text(payload, "invoicedOnReviewer"),
                    intervalReviewReviewer: text(payload, "intervalReviewReviewer").isEmpty ? nil : text(payload, "intervalReviewReviewer"),
                    intervalReviewReviewedOn: text(payload, "intervalReviewReviewedOn").isEmpty ? nil : text(payload, "intervalReviewReviewedOn"),
                    intervalReviewRationale: text(payload, "intervalReviewRationale").isEmpty ? nil : text(payload, "intervalReviewRationale")
                )
            }()
            let finallyLost = payload["finallyLostDocumented"] as? Bool ?? true
            let claimedTax = payload["actuallyClaimedTax"] as? Bool
            let claimedYear = (payload["claimedTaxYear"] as? NSNumber)?.intValue ?? Int(text(payload, "claimedTaxYear"))
            let allowAccountingOnly = payload["allowAccountingOnlyWhenVATIneligible"] as? Bool ?? false

            var committedOutcome: BadDebtWriteOffOutcome?
            var commitDigests: [String] = []
            try commitStaged(staged) { state in
                let companyOrg = self.text(payload, "companyOrganizationNumber", state.company.organizationNumber)
                // FIX2-B: the digests of the evidence content as it stands at
                // commit time (staged imports included) — the receipt must
                // have seen exactly these bytes.
                commitDigests = try self.payloadEvidenceDigests(paths: evidencePaths, files: [])
                committedOutcome = try BadDebtEngine.commitWriteOffWorkflow(
                    idempotencyKey: idempotencyKey,
                    expectedRevision: expectedRevision,
                    companyOrganizationNumber: companyOrg,
                    invoiceID: invoiceID,
                    amountOre: amountVal,
                    on: dateVal,
                    factsEstablishedOn: factsVal,
                    ground: ground,
                    enforcementDocumented: enforcementDoc,
                    collectionActivityDocumented: collectionDoc,
                    insolvencyDocumented: insolvencyDoc,
                    remissionOrCompositionDocumented: remissionDoc,
                    overallAssessmentDocumented: overallDoc,
                    isInabilityOrAccordWaiver: inabilityWaiver,
                    isCommercialGoodwillWaiver: goodwillWaiver,
                    relationship: relationship,
                    extensionPeriods: extPeriods,
                    finallyLostDocumented: finallyLost,
                    actuallyClaimedTax: claimedTax,
                    claimedTaxYear: claimedYear,
                    allowAccountingOnlyWhenVATIneligible: allowAccountingOnly,
                    previewReceiptID: previewReceiptID,
                    evidenceDigests: commitDigests,
                    declaredBy: self.text(payload, "declaredBy"),
                    reviewedBy: self.text(payload, "reviewedBy"),
                    rationale: self.text(payload, "rationale"),
                    evidencePaths: evidencePaths,
                    state: &state
                )
            }
            guard let committedOutcome else { throw LedgerError("Tapsføringen kunne ikke lagres.") }
            return [
                "id": committedOutcome.updatedCase.id.uuidString,
                "writeOffJournalID": committedOutcome.journalID?.uuidString ?? committedOutcome.updatedCase.writeOffJournalID?.uuidString ?? "",
                "writtenOffOre": committedOutcome.updatedCase.writtenOffOre,
                "vatCorrectionOre": committedOutcome.updatedCase.vatCorrectionOre,
                "expenseOre": committedOutcome.updatedCase.expenseOre,
                "allowanceUsedOre": committedOutcome.updatedCase.allowanceUsedOre,
                // FIX2-A (K2-F15): a replay of the same operation is reported
                // as such — the UI must never present it as a fresh booking.
                "replayed": committedOutcome.replayed
            ] as [String: Any]
        case "recordBadDebtRecovery":
            guard let caseID = identifier(text(payload, "caseID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Velg en tapssak.")
            }
            // FIX-B (K2-F02): the recovery carries its own idempotency key and
            // expected revision, exactly like the write-off commit.
            let recoveryKey = text(payload, "idempotencyKey", text(payload, "operationID")).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !recoveryKey.isEmpty else {
                throw LedgerError("Idempotensnøkkel (idempotencyKey) mangler for innbetalingen.")
            }
            let recoveryExpectedRevision = (payload["expectedRevision"] as? NSNumber)?.intValue ?? Int(text(payload, "expectedRevision"))
            let amountVal: Int64
            if let rawOre = payload["amountOre"] as? Int64 {
                amountVal = rawOre
            } else if let rawOre = payload["amountOre"] as? Int {
                amountVal = Int64(rawOre)
            } else if let rawOre = payload["amountOre"] as? NSNumber {
                amountVal = rawOre.int64Value
            } else {
                amountVal = try amount(payload["amount"])
            }
            let declaredBy = text(payload, "declaredBy").trimmingCharacters(in: .whitespacesAndNewlines)
            let reviewedBy = text(payload, "reviewedBy").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !declaredBy.isEmpty, !reviewedBy.isEmpty,
                  declaredBy.caseInsensitiveCompare(reviewedBy) != .orderedSame else {
                throw LedgerError("Inngang på tapsført krav krever to ulike personer (oppgitt av og kontrollert av).")
            }
            let dateVal = text(payload, "date", DateOnly.today)
            let paymentAccount = text(payload, "paymentAccount", "1920")
            // FIX2-D (K2-F18): the stable identity of the bank the user
            // selected, when one was — the GL posted is resolved by Core from
            // that bank's own mapping, never from a free-standing GL choice.
            let bankAccountID = UUID(uuidString: text(payload, "bankAccountID"))
            let staged = try stageFilesStrictWhenSupplied(payload)
            let evidencePaths = ((payload["evidencePaths"] as? [String]) ?? []) + staged.paths
            var recoveryOutcome: BadDebtRecoveryOutcome?
            var recoveryEntry: JournalEntry?
            try commitStaged(staged) { state in
                let companyOrg = self.text(payload, "companyOrganizationNumber", state.company.organizationNumber)
                guard !companyOrg.isEmpty, companyOrg == state.company.organizationNumber else {
                    throw LedgerError("Krever manuell avklaring: oppgitt foretak samsvarer ikke med regnskapets foretak.")
                }
                recoveryOutcome = try BadDebtEngine.recordRecovery(
                    caseID: caseID,
                    idempotencyKey: recoveryKey,
                    expectedRevision: recoveryExpectedRevision,
                    companyOrganizationNumber: companyOrg,
                    amountOre: amountVal,
                    on: dateVal,
                    bankAccount: paymentAccount,
                    bankAccountID: bankAccountID,
                    declaredBy: declaredBy,
                    reviewedBy: reviewedBy,
                    attachmentPaths: evidencePaths,
                    state: &state
                )
                if let jID = recoveryOutcome?.journalID,
                   let jIdx = state.journal.firstIndex(where: { $0.id == jID }) {
                    recoveryEntry = state.journal[jIdx]
                }
            }
            guard let recoveryOutcome else { throw LedgerError("Inngang på tapsført krav kunne ikke bokføres.") }
            guard let recoveryEntry else { throw LedgerError("Inngang på tapsført krav kunne ikke bokføres.") }
            return [
                "journalID": recoveryEntry.id.uuidString,
                "number": recoveryEntry.number,
                "date": recoveryEntry.date,
                // FIX2-A (K2-F14): a retry replaying the same operation is
                // reported as already-booked — the UI must say so, not
                // "booked now".
                "replayed": recoveryOutcome.replayed
            ] as [String: Any]
        case "reverseBadDebtWriteOff":
            guard let caseID = identifier(text(payload, "caseID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Velg en tapssak å reversere.")
            }
            let dateVal = text(payload, "date", DateOnly.today)
            let reason = text(payload, "reason")
            let declaredBy = text(payload, "declaredBy")
            let reviewedBy = text(payload, "reviewedBy")
            let staged = try stageFilesStrictWhenSupplied(payload)
            let evidencePaths = ((payload["evidencePaths"] as? [String]) ?? []) + staged.paths
            var reversalEntry: JournalEntry?
            try commitStaged(staged) { state in
                let companyOrg = self.text(payload, "companyOrganizationNumber", state.company.organizationNumber)
                guard !companyOrg.isEmpty, companyOrg == state.company.organizationNumber else {
                    throw LedgerError("Krever manuell avklaring: oppgitt foretak samsvarer ikke med regnskapets foretak.")
                }
                let updatedCase = try BadDebtEngine.reverseWriteOff(
                    caseID: caseID,
                    on: dateVal,
                    reason: reason,
                    declaredBy: declaredBy,
                    reviewedBy: reviewedBy,
                    evidencePaths: evidencePaths,
                    state: &state
                )
                if let revJID = updatedCase.writeOffReversalJournalID {
                    reversalEntry = state.journal.first(where: { $0.id == revJID })
                }
            }
            guard let reversalEntry else { throw LedgerError("Reverseringen kunne ikke bokføres.") }
            return [
                "journalID": reversalEntry.id.uuidString,
                "number": reversalEntry.number,
                "date": reversalEntry.date
            ] as [String: Any]
        case "reverseBadDebtRecovery":
            // FIX2-K: reverses ONE recorded recovery through the dedicated
            // bad-debt path, with an operation ID + revision guard like every
            // K2 commit (FIX2-A). Reversing a recovery restores the case's
            // recovered total; a write-off stays un-reversible while any
            // recovery is still active.
            guard let caseID = identifier(text(payload, "caseID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Velg en tapssak.")
            }
            guard let recoveryJournalID = identifier(text(payload, "recoveryJournalID")) else {
                throw LedgerError("Velg innbetalingen som skal reverseres.")
            }
            let reversalKey = text(payload, "idempotencyKey", text(payload, "operationID")).trimmingCharacters(in: .whitespacesAndNewlines)
            let reversalExpectedRevision = (payload["expectedRevision"] as? NSNumber)?.intValue ?? Int(text(payload, "expectedRevision"))
            let dateVal = text(payload, "date", DateOnly.today)
            let reason = text(payload, "reason")
            let declaredBy = text(payload, "declaredBy")
            let reviewedBy = text(payload, "reviewedBy")
            let staged = try stageFilesStrictWhenSupplied(payload)
            let evidencePaths = ((payload["evidencePaths"] as? [String]) ?? []) + staged.paths
            var recoveryReversalEntry: JournalEntry?
            try commitStaged(staged) { state in
                let companyOrg = self.text(payload, "companyOrganizationNumber", state.company.organizationNumber)
                _ = try BadDebtEngine.reverseRecovery(
                    caseID: caseID,
                    recoveryJournalID: recoveryJournalID,
                    on: dateVal,
                    reason: reason,
                    declaredBy: declaredBy,
                    reviewedBy: reviewedBy,
                    evidencePaths: evidencePaths,
                    idempotencyKey: reversalKey.isEmpty ? nil : reversalKey,
                    expectedRevision: reversalExpectedRevision,
                    companyOrganizationNumber: companyOrg,
                    state: &state
                )
                if let idx = state.journal.firstIndex(where: { $0.reversesID == recoveryJournalID && $0.source == .badDebtRecovery }) {
                    recoveryReversalEntry = state.journal[idx]
                }
            }
            guard let recoveryReversalEntry else { throw LedgerError("Reverseringen av innbetalingen kunne ikke bokføres.") }
            return [
                "journalID": recoveryReversalEntry.id.uuidString,
                "number": recoveryReversalEntry.number,
                "date": recoveryReversalEntry.date
            ] as [String: Any]
        case "cacheEditorFiles":
            return try importFiles(payload).map{["nativePath":$0,"name":store.attachmentDisplayName($0)]}
        case "saveEditorSession":
            guard let id=identifier(text(payload,"id")),let kind=InboxKind(rawValue:text(payload,"kind")),
                  let fields=payload["fields"] as? [String:Any] else{throw LedgerError("Ugyldig skjema.")}
            if store.state.documents.contains(where:{$0.id==id}) || store.state.purchases.contains(where:{$0.id==id}){return false}
            // R4-A.1: serialize the session fields BEFORE staging files —
            // a serialization failure after staging would orphan them.
            let fieldsData=try JSONSerialization.data(withJSONObject:fields)
            let (staged,qr)=try stageInvoiceFiles(payload)
            let session=EditingSession(id:id,kind:kind,fields:fieldsData,attachmentPaths:staged.paths,paymentQRCodePath:qr)
            try commitStaged(staged){try EditingSessionEngine.save(session,in:&$0)};return true
        case "saveDraft", "postPurchase":
            if text(payload, "type") == "income" {
                let (staged, qr) = try stageInvoiceFiles(payload)
                try commitStaged(staged) { state in let draft = try invoiceDraft(payload, files: staged.paths, qr: qr, state: &state); try LedgerEngine.saveDraft(draft, state: &state);state.editingSessions.removeAll{$0.id==draft.id} }
            } else {
                let staged = try stageFiles(payload)
                do {
                    let draft = try purchaseDraft(payload, files: staged.paths)
                    try commitStaged(staged) { state in if action == "postPurchase" { _ = try PurchaseEngine.post(draft, in: &state) } else { try PurchaseEngine.saveDraft(draft, in: &state) };state.editingSessions.removeAll{$0.id==draft.id} }
                } catch { store.discardStagedAttachments(staged.imported); throw error }
            }
            return true
        case "issueInvoice":
            let id = identifier(text(payload, "id")) ?? identifier(text(payload, "idempotencyKey"))
            if let document = store.state.documents.first(where: { $0.id == id }) { return issuedSnapshot(document, language: text(payload, "language", "no")) }
            let (staged, qr) = try stageInvoiceFiles(payload); var issued: SalesDocument?
            try commitStaged(staged) { state in
                let draft = try invoiceDraft(payload, files: staged.paths, qr: qr, state: &state)
                try LedgerEngine.saveDraft(draft, state: &state)
                let document = try LedgerEngine.issueInvoice(draftID: draft.id, on: draft.invoiceDate, state: &state)
                if payload["paid"] as? Bool == true { _ = try LedgerEngine.recordPayment(invoiceID: document.id, on: text(payload, "paymentDate", document.issuedOn), amountOre: document.totalOre, account: text(payload, "paymentAccount", "1920"), state: &state) }
                state.editingSessions.removeAll{$0.id==document.id}
                issued = document
            }
            guard let issued else { throw LedgerError("Fakturaen kunne ikke utstedes.") }
            return issuedSnapshot(issued, language: text(payload, "language", "no"))
        case "previewSAFT", "commitSAFT":
            guard let encoded = payload["contentBase64"] as? String, let bytes = Data(base64Encoded: encoded), !bytes.isEmpty, bytes.count <= 100 * 1024 * 1024 else {
                throw LedgerError("Velg en SAF-T XML-fil (høyst 100 MB).")
            }
            // The numbers are always re-read from the file in Swift; the web view only sends the file and the date.
            let xml = try SAFTInputFile.xml(from: bytes, fileName: text(payload, "fileName", "SAF-T.xml"))
            let preview = try SAFTImportPreview.read(xml)
            let sourceSystem = text(payload, "sourceSystem", "other")
            guard ["fiken", "tripletex", "other"].contains(sourceSystem) else {
                throw LedgerError("Velg et gyldig regnskapssystem.")
            }
            let software = preview.softwareID.lowercased()
            if !software.isEmpty, sourceSystem != "other", (software.contains("fiken") || software.contains("tripletex")),
               !software.contains(sourceSystem) {
                throw LedgerError("SAF-T-filen kommer fra \(preview.softwareID), ikke valgt system. Velg riktig kilde før import.")
            }
            let suggestedPaymentAccounts = preview.accounts.filter { MigrationEngine.isImportedPaymentAccount($0.code) }
            let selectedPaymentCodes = (payload["paymentAccountCodes"] as? [String]).map(Set.init)
            if action == "commitSAFT" {
                // FIX3-E (OD-FIX2-01): reject stamdata-only imports before commit
                guard !preview.isStamdataOnly else {
                    throw LedgerError("SAF-T-filen inneholder bare stamdata (kontoplan, kunder eller leverandører) uten regnskapstall. Migrering krever inngående balanse eller transaksjoner.")
                }
                var summary: MigrationCommitSummary?
                try commit { summary = try MigrationEngine.commit(preview, migrationDate: text(payload, "migrationDate"),
                                                                  paymentAccountCodes: selectedPaymentCodes, state: &$0) }
                guard let summary else { throw LedgerError("Migreringen kunne ikke lagres.") }
                let saved = store.state
                return ["migrationDate": summary.migrationDate, "openingBalanceCount": saved.openingBalances.count,
                        "addedAccounts": summary.addedAccounts, "addedCustomers": summary.addedCustomers, "addedSuppliers": summary.addedSuppliers,
                        "totalDebit": Double(summary.totalDebitOre) / 100, "totalCredit": Double(summary.totalCreditOre) / 100,
                        "importedJournalCount": summary.importedJournalCount, "openItemCount": summary.openItemCount] as [String: Any]
            }
            let lines = preview.extractedOpeningBalances.filter { $0.amountOre != 0 }
            let debit = lines.filter { $0.amountOre > 0 }.reduce(Int64(0)) { $0 + $1.amountOre }
            let credit = lines.filter { $0.amountOre < 0 }.reduce(Int64(0)) { $0 - $1.amountOre }
            let suggestedDate = MigrationEngine.suggestedMigrationDate(for: preview)
            var preflightError = ""
            do {
                var dryRun = store.state
                _ = try MigrationEngine.commit(preview, migrationDate: suggestedDate,
                                               paymentAccountCodes: selectedPaymentCodes, state: &dryRun)
            } catch {
                preflightError = error.localizedDescription
            }
            return ["fileName": (text(payload, "fileName", "SAF-T.xml") as NSString).lastPathComponent,
                    "companyName": preview.companyName, "organizationNumber": preview.organizationNumber,
                    "softwareID": preview.softwareID,
                    "paymentAccounts": suggestedPaymentAccounts.map { ["code": $0.code, "name": $0.name] },
                    "startDate": preview.startDate ?? "", "endDate": preview.endDate ?? "",
                    "suggestedDate": suggestedDate, "preflightError": preflightError,
                    "transactionCount": preview.sourceTransactionCount,
                    // FIX2-I: master-data-only mode, surfaced so the user knows
                    // this is not a full import.
                    "stamdataOnly": preview.isStamdataOnly,
                    "importedJournalCount": preview.extractedJournalEntries.count,
                    "openItemCount": preview.extractedOpenItems.count,
                    "alreadyImported": !store.state.openingBalances.isEmpty,
                    "customers": preview.extractedCustomers.map { ["name": $0.name, "orgnr": $0.organizationNumber, "city": $0.city] },
                    "suppliers": preview.extractedSuppliers.map { ["name": $0.name, "orgnr": $0.organizationNumber, "city": $0.city] },
                    "openingBalances": lines.map { line in
                        ["account": line.account, "name": preview.accounts.first { $0.code == line.account }?.name ?? "Konto \(line.account)",
                         "debit": line.amountOre > 0 ? Double(line.amountOre) / 100 : 0, "credit": line.amountOre < 0 ? Double(-line.amountOre) / 100 : 0] as [String: Any]
                    },
                    "totalDebit": Double(debit) / 100, "totalCredit": Double(credit) / 100] as [String: Any]
        case "postFreeEntry":
            guard let rows = payload["postings"] as? [[String: Any]] else { throw LedgerError("Oppgi minst to posteringslinjer.") }
            var postings: [Posting] = []
            for row in rows {
                let account = text(row, "account")
                let debitText = text(row, "debit").trimmingCharacters(in: .whitespaces), creditText = text(row, "credit").trimmingCharacters(in: .whitespaces)
                if debitText.isEmpty && creditText.isEmpty { continue }
                guard debitText.isEmpty || creditText.isEmpty else { throw LedgerError("Konto \(account): fyll ut enten debet eller kredit, ikke begge.") }
                let ore = debitText.isEmpty ? -(try amount(creditText)) : try amount(debitText)
                guard ore != 0 else { continue }
                postings.append(Posting(account: account, amountOre: ore))
            }
            var vatBreakdowns: [VATBreakdown] = []
            if let vatRows = payload["vat"] as? [[String: Any]] {
                for r in vatRows {
                    let codeStr = text(r, "code")
                    if let code = VATCode(rawValue: codeStr), code != .none {
                        let baseOre = (try? amount(text(r, "base", "0"))) ?? 0
                        let taxOre = (try? amount(text(r, "tax", "0"))) ?? 0
                        if baseOre != 0 || taxOre != 0 {
                            vatBreakdowns.append(VATBreakdown(code: code, baseOre: baseOre, taxOre: taxOre))
                        }
                    }
                }
            }
            // M-01: parse the guided context strictly BEFORE importing any
            // attachment. An absent field is a manual posting; a present but
            // malformed field throws here and never degrades into one.
            let guided = try guidedContext(from: payload)
            let staged = try stageFiles(payload)
            var entry: JournalEntry?
            try commitStaged(staged) {
                if let guided {
                    try LedgerEngine.validateGuidedFreeEntry(guided, date: text(payload, "date"), postings: postings, state: $0)
                }
                entry = try LedgerEngine.postFreeEntry(date: text(payload, "date"), memo: text(payload, "memo"), reference: text(payload, "reference"), postings: postings, attachmentPaths: staged.paths, vat: vatBreakdowns, state: &$0)
            }
            guard let entry, store.state.journal.contains(where: { $0.id == entry.id }) else { throw LedgerError("Bilaget kunne ikke bokføres.") }
            return ["id": entry.id.uuidString, "number": entry.number, "date": entry.date, "attachments": entry.attachmentPaths]
        case "postExternalSale":
            // FIX3-H (H.1): Atomic commit of external sale with staged attachments
            let staged = try stageFiles(payload)
            do {
                let input = try externalSaleInput(payload, files: staged.paths)
                var entry: JournalEntry?
                try commitStaged(staged) { state in
                    entry = try LedgerEngine.postExternalSale(input, state: &state)
                }
                guard let posted = entry else { throw LedgerError("Salgsoppgjøret kunne ikke bokføres.") }
                return ["id": posted.id.uuidString, "number": posted.number, "date": posted.date]
            } catch {
                store.discardStagedAttachments(staged.imported)
                throw error
            }
        case "reverseEntry":
            // FIX3-H (H.1): Reverse a journal entry (.manual or .externalSale)
            guard let id = identifier(text(payload, "id")) ?? identifier(text(payload, "journalID")) else {
                throw LedgerError("Ugyldig bilags-ID.")
            }
            let on = text(payload, "date", DateOnly.today)
            let rawReason = text(payload, "reason").trimmingCharacters(in: .whitespacesAndNewlines)
            let reason = rawReason.isEmpty ? "Tilbakeføring av bilag" : rawReason
            var reversed: JournalEntry?
            try commit { state in
                reversed = try LedgerEngine.reverseEntry(id: id, on: on, reason: reason, state: &state)
            }
            guard let result = reversed else { throw LedgerError("Bilaget kunne ikke tilbakeføres.") }
            return ["id": result.id.uuidString, "number": result.number, "date": result.date]
        case "settleOpenItem":
            guard let itemID = identifier(text(payload, "id")) else { throw LedgerError("Ugyldig post-ID.") }
            let date = text(payload, "date")
            let paymentAccount = text(payload, "paymentAccount", "1920")
            let reference = text(payload, "reference")
            let amountVal = try amount(text(payload, "amount"))
            var entry: JournalEntry?
            try commit { entry = try LedgerEngine.settleMigratedOpenItem(itemID: itemID, on: date, amountOre: amountVal, paymentAccount: paymentAccount, reference: reference, state: &$0) }
            guard let entry else { throw LedgerError("Kunne ikke oppgjøre posten.") }
            return ["id": entry.id.uuidString, "number": entry.number, "date": entry.date]
        case "cancelPurchase":
            guard let id=identifier(text(payload,"purchaseID")),
                  store.state.purchases.contains(where:{$0.id==id}) else {throw LedgerError("Kjøpet ble ikke funnet.")}
            let reason=text(payload,"reason").trimmingCharacters(in:.whitespacesAndNewlines)
            guard !reason.isEmpty else {throw LedgerError("Oppgi hvorfor kjøpet skal angres.")}
            try commit { state in
                let activePayments = state.purchasePayments.filter { $0.purchaseID == id && !PurchaseEngine.isReversed($0, in: state) }
                for payment in activePayments {
                    _ = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: reason, in: &state)
                }
                _ = try PurchaseEngine.cancel(purchaseID: id, reason: reason, in: &state)
            }
            return true
        case "reversePayment":
            guard let id = identifier(text(payload, "paymentID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Ugyldig betalings-ID.")
            }
            let rawReason = text(payload, "reason").trimmingCharacters(in: .whitespacesAndNewlines)
            let reason = rawReason.isEmpty ? "Angret betaling" : rawReason
            if store.state.purchasePayments.contains(where: { $0.id == id }) {
                try commit { state in
                    _ = try PurchaseEngine.reversePayment(paymentID: id, reason: reason, in: &state)
                }
                return true
            } else if store.state.payments.contains(where: { $0.id == id }) {
                try commit { state in
                    _ = try LedgerEngine.reversePayment(paymentID: id, reason: reason, state: &state)
                }
                return true
            } else {
                throw LedgerError("Betalingen ble ikke funnet.")
            }
        case "recordPayment":
            guard let id = identifier(text(payload, "id")) ?? identifier(text(payload, "invoiceID")) ?? identifier(text(payload, "purchaseID")) ?? identifier(text(payload, "documentID")) else {
                throw LedgerError("Ugyldig bilag- eller faktura-ID.")
            }
            let date = text(payload, "date", DateOnly.today)
            let account = text(payload, "account", "1920")
            let reference = text(payload, "reference")
            let amountVal = try amount(text(payload, "principalAmount", text(payload, "amount")))
            let allocations: [ClaimAllocation] = try (payload["claimAllocations"] as? [[String: Any]] ?? []).map { item in
                guard let claimID = UUID(uuidString: text(item, "claimID")) else { throw LedgerError("Ugyldig tilleggskrav.") }
                return ClaimAllocation(claimID: claimID, amountOre: try amount(item["amount"]))
            }
            guard try Money.sum([amountVal] + allocations.map(\.amountOre)) == amount(payload["amount"]) else {
                throw LedgerError("Fordelingen må stemme med betalingsbeløpet.")
            }

            if let purchase = store.state.purchases.first(where: { $0.id == id || $0.journalID == id }) {
                try commit {
                    _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: date, amountOre: amountVal, account: account, reference: reference, foreign: nil, claimAllocations: allocations, in: &$0)
                }
                return true
            } else if let doc = store.state.documents.first(where: { $0.id == id || $0.journalID == id }) {
                try commit {
                    _ = try LedgerEngine.recordPayment(invoiceID: doc.id, on: date, amountOre: amountVal, account: account, reference: reference, claimAllocations: allocations, state: &$0)
                }
                return true
            } else if let item = store.state.migratedOpenItems.first(where: { $0.id == id }) {
                guard allocations.isEmpty else { throw LedgerError("Tilleggskrav kan ikke fordeles på en migrert åpen post.") }
                try commit {
                    _ = try LedgerEngine.settleMigratedOpenItem(itemID: item.id, on: date, amountOre: amountVal, paymentAccount: account, reference: reference, state: &$0)
                }
                return true
            } else {
                throw LedgerError("Fant ikke tilhørende faktura eller kjøp å registrere betaling for.")
            }
        case "nonCashCandidates":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Velg et åpent bilag.") }
            let state = store.state
            if let purchase = state.purchases.first(where: { $0.id == id }) {
                let org = purchase.supplierOrganizationNumber.filter(\.isNumber)
                guard LedgerEngine.organizationNumberIsValid(org) else { return [] as [[String: Any]] }
                return state.documents.filter { $0.kind == .invoice && $0.buyer.organizationNumber.filter(\.isNumber) == org && LedgerEngine.outstanding(invoiceID: $0.id, state: state) > 0 }.map {
                    ["id": $0.id.uuidString, "name": $0.buyer.name, "number": $0.displayNumber,
                     "remaining": Double(LedgerEngine.outstanding(invoiceID: $0.id, state: state)) / 100] as [String: Any]
                }
            }
            if let invoice = state.documents.first(where: { $0.id == id && $0.kind == .invoice }) {
                let org = invoice.buyer.organizationNumber.filter(\.isNumber)
                guard LedgerEngine.organizationNumberIsValid(org) else { return [] as [[String: Any]] }
                return state.purchases.filter { !$0.isCashPurchase && $0.foreignDetails == nil && $0.supplierOrganizationNumber.filter(\.isNumber) == org && PurchaseEngine.outstanding(purchaseID: $0.id, in: state) > 0 }.map {
                    ["id": $0.id.uuidString, "name": $0.supplierName, "number": $0.invoiceNumber,
                     "remaining": Double(PurchaseEngine.outstanding(purchaseID: $0.id, in: state)) / 100] as [String: Any]
                }
            }
            throw LedgerError("Fant ikke et åpent kjøp eller en faktura.")
        case "previewDebtForgiveness", "createDebtForgiveness":
            guard let invoiceID = identifier(text(payload, "invoiceID")),
                  let operationID = identifier(text(payload, "operationID")),
                  let relationship = ForgivenessRelationship(rawValue: text(payload, "relationship")) else {
                throw LedgerError("Velg faktura og oppgi om partene er nærstående.")
            }
            let value = try amount(payload["amount"])
            if action == "createDebtForgiveness" && payload["confirmed"] as? Bool != true { throw LedgerError("Bekreft ettergivelsen før bokføring.") }
            if action == "createDebtForgiveness" && relationship != .unrelated && payload["taxRiskConfirmed"] as? Bool != true {
                throw LedgerError("Bekreft at risiko for skattefradrag og mulig utbytte er vurdert før bokføring.")
            }
            let staged = action == "previewDebtForgiveness" ? StagedFiles() : try stageFilesStrictWhenSupplied(payload)
            let paths = action == "previewDebtForgiveness" ? ["Bilag/forhandsvisning.pdf"] : staged.paths
            let apply: (inout LedgerState) throws -> DebtForgiveness = { state in
                let assessment = ForgivenessAssessment(invoiceID: invoiceID, companyOrganizationNumber: state.company.organizationNumber,
                    assessedOn: self.text(payload, "date", DateOnly.today), basis: .commercial, relationship: relationship,
                    declarant: self.text(payload, "declaredBy"), reviewer: self.text(payload, "reviewedBy"),
                    reason: self.text(payload, "reason"), evidencePaths: paths)
                return try ForgivenessEngine.create(id: operationID, idempotencyKey: operationID, assessment: assessment,
                    date: self.text(payload, "date", DateOnly.today), amountOre: value, state: &state)
            }
            if action == "previewDebtForgiveness" {
                var candidate = store.state
                let result = try apply(&candidate)
                return ["amount": Double(result.amountOre) / 100, "debit": "7835", "credit": "1500",
                        "accountName": candidate.accounts.first(where: { $0.code == "7835" })?.name ?? ""] as [String: Any]
            }
            try commitStaged(staged) { state in _ = try apply(&state) }
            return true
        case "reverseDebtForgiveness":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Ugyldig ettergivelse.") }
            try commit { state in _ = try ForgivenessEngine.reverse(id: id, date: text(payload, "date", DateOnly.today), reason: text(payload, "reason"), state: &state) }
            return true
        case "previewNonCashSettlement", "createNonCashSettlement":
            guard let kind = NonCashSettlementKind(rawValue: text(payload, "kind")),
                  let purchaseID = identifier(text(payload, "purchaseID")),
                  let operationID = identifier(text(payload, "operationID")) else { throw LedgerError("Ugyldig oppgjør.") }
            let invoiceID = identifier(text(payload, "invoiceID"))
            let settlementAmount = try amount(payload["amount"])
            if action == "createNonCashSettlement" && payload["confirmed"] as? Bool != true { throw LedgerError("Bekreft oppgjøret før bokføring.") }
            if action == "createNonCashSettlement" && store.state.nonCashSettlements.contains(where: { $0.id == operationID || $0.idempotencyKey == operationID }) {
                throw LedgerError("Oppgjøret er allerede registrert.")
            }
            let staged = action == "previewNonCashSettlement" ? StagedFiles() : try stageFiles(payload)
            let paths = action == "previewNonCashSettlement" ? ["Bilag/forhandsvisning.pdf"] : staged.paths
            let apply: (inout LedgerState) throws -> NonCashSettlement = { state in
                try NonCashSettlementEngine.create(id: operationID, kind: kind, purchaseID: purchaseID, invoiceID: invoiceID,
                    date: self.text(payload, "date", DateOnly.today), amountOre: settlementAmount, reason: self.text(payload, "reason"),
                    attachmentPaths: paths, offsetAgreementConfirmed: payload["offsetAgreementConfirmed"] as? Bool ?? false,
                    ownerName: self.text(payload, "ownerName"), ownerRepaymentShortTerm: payload["ownerRepaymentShortTerm"] as? Bool ?? false, state: &state)
            }
            if action == "previewNonCashSettlement" {
                var candidate = store.state
                let result = try apply(&candidate)
                return ["amount": Double(result.amountOre) / 100, "debit": "2400", "credit": result.counterAccount,
                        "accountName": candidate.accounts.first(where: { $0.code == result.counterAccount })?.name ?? ""] as [String: Any]
            }
            try commitStaged(staged) { state in _ = try apply(&state) }
            return true
        case "reverseNonCashSettlement":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Ugyldig oppgjør.") }
            try commit { state in _ = try NonCashSettlementEngine.reverse(id: id, date: text(payload, "date", DateOnly.today), reason: text(payload, "reason"), state: &state) }
            return true
        case "evaluateAllocationCapacity":
            // FIX-K (K1-F11): read-only capacity evaluation for the re-link form.
            // Runs the SAME `AllocationEligibilityValidator.assess` Core uses at
            // commit, at the date and for the source posting the user has chosen,
            // so the form can show the real capacity instead of a guess. Nothing
            // is written; Core stays the final gate.
            // FIX2-E (K1-F22): a single-date capacity answer is NOT enough —
            // inserting an allocation at the chosen date can break capacity at
            // a LATER date where other allocations/unlinks exist. The preview
            // therefore also SIMULATES the insertion on a copy of the state and
            // runs the engine's own full-timeline validation (the same check
            // commit runs). Only when the whole timeline holds can the form
            // say "can be allocated"; a conflict names the engine's reason.
            guard let id = identifier(text(payload, "id")),
                  let journalID = identifier(text(payload, "journalID")),
                  let postingIndex = payload["postingIndex"] as? Int ?? Int(text(payload, "postingIndex")) else {
                throw LedgerError("Velg bilag, kildepostering og dato.")
            }
            do {
                let state = store.state
                let targetKind: AllocationOpenItemKind
                if state.documents.contains(where: { $0.id == id && $0.kind == .invoice }) {
                    targetKind = .invoice
                } else if state.purchases.contains(where: { $0.id == id }) {
                    targetKind = .purchase
                } else {
                    throw LedgerError("Fant ikke bilaget.")
                }
                let dateVal = text(payload, "date", DateOnly.today)
                let amountOre: Int64
                if let rawOre = payload["amountOre"] as? NSNumber {
                    amountOre = rawOre.int64Value
                } else {
                    amountOre = try amount(payload["amount"])
                }
                let ref = PostingReference(journalID: journalID, postingIndex: postingIndex)
                let assessment = try AllocationEligibilityValidator.assess(
                    source: ref,
                    companyOrganizationNumber: state.company.organizationNumber,
                    targetKind: targetKind,
                    targetID: id,
                    effectiveDate: dateVal,
                    state: state
                )
                // FIX3-B (OD-FIX3-01): shared date-sliced capacity evaluator across whole timeline
                var timelineConflict = false
                var conflictReason = ""
                var conflictDate: String?
                var overageOre: Int64?
                var conflictSide: String?
                if assessment.status == .eligible {
                    let counterpartyID: UUID
                    switch targetKind {
                    case .invoice:
                        guard let invoice = state.documents.first(where: { $0.id == id && $0.kind == .invoice }) else {
                            throw LedgerError("Fakturaen finnes ikke.")
                        }
                        counterpartyID = invoice.buyer.id
                    case .purchase:
                        guard let purchase = state.purchases.first(where: { $0.id == id }) else {
                            throw LedgerError("Kjøpet finnes ikke.")
                        }
                        let suppliers = state.suppliers.filter {
                            $0.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber)
                        }
                        counterpartyID = suppliers.count == 1 ? suppliers[0].id : (state.suppliers.first(where: { $0.name == purchase.supplierName })?.id ?? UUID())
                    case .saleClaim, .purchaseClaim:
                        throw LedgerError("Fordeling til tilleggskrav støttes ikke.")
                    }

                    let simulatedEvidence = state.postingAttributions.first(where: { $0.source == ref && $0.verified })?.evidencePaths ?? ["Bilag/preview-\(UUID().uuidString).pdf"]
                    let candidateAllocation = OpenItemAllocation(
                        id: UUID(),
                        idempotencyKey: UUID(),
                        companyOrganizationNumber: state.company.organizationNumber,
                        openItemKind: targetKind,
                        openItemID: id,
                        source: ref,
                        amountOre: amountOre,
                        effectiveDate: dateVal,
                        counterpartyID: counterpartyID,
                        evidencePaths: simulatedEvidence,
                        settlementSequence: max(1, state.nextSettlementSequence),
                        anchoredVoucherNumber: max(0, state.nextVoucherNumber - 1)
                    )

                    let timelineEval = DateSlicedAllocationCapacityEvaluator.evaluate(
                        candidate: candidateAllocation,
                        state: state
                    )
                    if !timelineEval.isValid, let c = timelineEval.conflict {
                        timelineConflict = true
                        conflictReason = c.reason
                        conflictDate = c.conflictDate
                        overageOre = c.overageOre
                        conflictSide = c.side.rawValue
                    }
                }
                return [
                    "status": timelineConflict ? "rejected" : assessment.status.rawValue,
                    "availableOre": timelineConflict ? NSNull() : (assessment.availableOre as Any? ?? NSNull()),
                    "available": !timelineConflict && assessment.availableOre != nil ? Double(assessment.availableOre!) / 100 : NSNull(),
                    "requestedOre": amountOre,
                    "sufficient": !timelineConflict && assessment.availableOre != nil && amountOre <= assessment.availableOre!,
                    "bankMatched": assessment.bankMatched,
                    "postingAmountOre": assessment.postingAmountOre,
                    // FIX2-E / FIX3-B: the honest whole-timeline verdict with structured conflict details.
                    "timelineValid": !timelineConflict,
                    "conflictReason": timelineConflict ? conflictReason : "",
                    "conflictDate": conflictDate as Any? ?? NSNull(),
                    "overageOre": overageOre as Any? ?? NSNull(),
                    "overage": overageOre != nil ? Double(overageOre!) / 100 : NSNull(),
                    "conflictSide": conflictSide as Any? ?? NSNull()
                ] as [String: Any]
            } catch {
                // A structural rejection (wrong direction, closed period, invalid
                // reference) is a valid ANSWER for the form, not a bridge failure.
                return [
                    "status": "rejected",
                    "reason": (error as? LedgerError)?.message ?? String(describing: error),
                    "availableOre": NSNull(),
                    "available": NSNull(),
                    "requestedOre": NSNull(),
                    "sufficient": false,
                    "bankMatched": false,
                    "postingAmountOre": Int64(0),
                    "timelineValid": false,
                    "conflictReason": (error as? LedgerError)?.message ?? String(describing: error),
                    "conflictDate": NSNull(),
                    "overageOre": NSNull(),
                    "overage": NSNull(),
                    "conflictSide": NSNull()
                ] as [String: Any]
            }
        case "getAllocationCandidates":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Velg et bilag.") }
            let state = store.state
            let targetKind: AllocationOpenItemKind
            let expectedAccount: String
            let expectedDirectionPositive: Bool
            let counterpartyID: UUID?
            if let doc = state.documents.first(where: { $0.id == id && $0.kind == .invoice }) {
                targetKind = .invoice
                expectedAccount = "1500"
                expectedDirectionPositive = false
                counterpartyID = doc.buyer.id
            } else if let purchase = state.purchases.first(where: { $0.id == id }) {
                targetKind = .purchase
                expectedAccount = "2400"
                expectedDirectionPositive = true
                let supplier = state.suppliers.first(where: {
                    !purchase.supplierOrganizationNumber.isEmpty &&
                    $0.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber)
                }) ?? state.suppliers.first(where: { $0.name == purchase.supplierName })
                counterpartyID = supplier?.id
            } else {
                throw LedgerError("Fant ikke bilaget.")
            }

            var candidates: [[String: Any]] = []
            for entry in state.journal where !state.journal.contains(where: { $0.reversesID == entry.id }) {
                for (index, posting) in entry.postings.enumerated() {
                    guard posting.account == expectedAccount else { continue }
                    if expectedDirectionPositive && posting.amountOre <= 0 { continue }
                    if !expectedDirectionPositive && posting.amountOre >= 0 { continue }
                    let ref = PostingReference(journalID: entry.id, postingIndex: index)
                    if let assessment = try? AllocationEligibilityValidator.assess(
                        source: ref,
                        companyOrganizationNumber: state.company.organizationNumber,
                        targetKind: targetKind,
                        targetID: id,
                        effectiveDate: DateOnly.today,
                        state: state
                    ) {
                        let cpName: String
                        if let cid = counterpartyID {
                            if targetKind == .invoice {
                                cpName = state.customers.first(where: { $0.id == cid })?.name ?? ""
                            } else {
                                cpName = state.suppliers.first(where: { $0.id == cid })?.name ?? ""
                            }
                        } else {
                            cpName = ""
                        }
                        candidates.append([
                            "journalID": entry.id.uuidString,
                            "postingIndex": index,
                            "journalNumber": entry.number,
                            "entryNumber": entry.number,
                            "account": posting.account,
                            "date": entry.date,
                            "memo": entry.memo,
                            "reference": entry.reference,
                            "postingAmount": Double(assessment.postingAmountOre) / 100,
                            "postingAmountOre": assessment.postingAmountOre,
                            "available": assessment.availableOre != nil ? Double(assessment.availableOre!) / 100 : 0.0,
                            "availableAmount": assessment.availableOre != nil ? Double(assessment.availableOre!) / 100 : 0.0,
                            "availableOre": assessment.availableOre as Any? ?? NSNull(),
                            "status": assessment.status.rawValue,
                            "bankMatched": assessment.bankMatched,
                            "counterpartyName": cpName,
                            "earliestAllocatableDate": self.earliestAllocatableDate(for: ref, targetKind: targetKind, targetID: id, state: state) as Any? ?? NSNull()
                        ])
                    }
                }
            }
            return candidates
        case "allocateExistingPosting":
            guard let id = identifier(text(payload, "id")),
                  let journalID = identifier(text(payload, "journalID")),
                  let postingIndex = payload["postingIndex"] as? Int ?? Int(text(payload, "postingIndex")) else {
                throw LedgerError("Ugyldig bilags- eller postering-ID.")
            }
            let state = store.state
            let targetKind: AllocationOpenItemKind
            let counterpartyID: UUID
            if let doc = state.documents.first(where: { $0.id == id && $0.kind == .invoice }) {
                targetKind = .invoice
                counterpartyID = doc.buyer.id
            } else if let purchase = state.purchases.first(where: { $0.id == id }) {
                targetKind = .purchase
                guard let supplier = state.suppliers.first(where: {
                    !purchase.supplierOrganizationNumber.isEmpty &&
                    $0.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber)
                }) ?? state.suppliers.first(where: { $0.name == purchase.supplierName }) else {
                    throw LedgerError("Leverandøren må være registrert før kildeposteringen kan kobles.")
                }
                counterpartyID = supplier.id
            } else {
                throw LedgerError("Fant ikke faktura eller kjøp å fordele mot.")
            }
            let amountVal = try amount(payload["amount"])
            let dateVal = text(payload, "date", DateOnly.today)
            let opID = identifier(text(payload, "operationID")) ?? UUID()
            let sourceRef = PostingReference(journalID: journalID, postingIndex: postingIndex)

            let staged = try stageFilesStrictWhenSupplied(payload)
            var evidence = staged.paths
            if evidence.isEmpty, let p = payload["evidencePaths"] as? [String] {
                evidence = p
            }
            if evidence.isEmpty, let existingAttr = state.postingAttributions.first(where: { $0.source == sourceRef && $0.verified }) {
                evidence = existingAttr.evidencePaths
            }
            if evidence.isEmpty {
                if let entry = state.journal.first(where: { $0.id == journalID }), !entry.attachmentPaths.isEmpty {
                    evidence = entry.attachmentPaths
                }
            }
            guard !evidence.isEmpty else {
                throw LedgerError("Dokumentasjon for kildeposteringen må legges ved.")
            }

            try commitStaged(staged) { s in
                if !s.postingAttributions.contains(where: { $0.source == sourceRef && $0.verified }) {
                    _ = try LedgerEngine.attributePosting(
                        source: sourceRef,
                        counterpartyID: counterpartyID,
                        sourceReference: self.text(payload, "reference"),
                        eventType: targetKind == .invoice ? "receipt" : "disbursement",
                        provenance: "userVerified",
                        evidencePaths: evidence,
                        verified: true,
                        state: &s
                    )
                }
                _ = try LedgerEngine.allocateExistingPosting(
                    id: opID,
                    idempotencyKey: opID,
                    targetKind: targetKind,
                    targetID: id,
                    source: sourceRef,
                    amountOre: amountVal,
                    effectiveDate: dateVal,
                    evidencePaths: evidence,
                    state: &s
                )
            }
            return true
        case "unlinkAllocation":
            guard let allocID = identifier(text(payload, "allocationID")) ?? identifier(text(payload, "id")) else {
                throw LedgerError("Ugyldig fordelings-ID.")
            }
            let reason = text(payload, "reason")
            guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LedgerError("Oppgi en begrunnelse for å fjerne fordelingen.")
            }
            let date = text(payload, "date", DateOnly.today)
            let staged = try stageFilesStrictWhenSupplied(payload)
            try commitStaged(staged) { s in
                _ = try LedgerEngine.unlinkAllocation(
                    allocationID: allocID,
                    effectiveDate: date,
                    reason: reason,
                    evidencePaths: staged.paths,
                    state: &s
                )
            }
            return true
        case "saveInterestSettings":
            guard let method = InterestMethod(rawValue: text(payload, "method")) else { throw LedgerError("Ugyldig rentemetode.") }
            try commit { state in state.company.defaultInterestMethod = method }
            return true
        case "calculateLateInterest":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Velg en kundefaktura.") }
            let terms = try interestTerms(payload)
            let preview = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: id,
                through: terms.calculatedThrough, state: store.state, terms: terms)
            let official = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: id, through: terms.calculatedThrough, state: store.state)
            return ["amount": Double(preview.amountOre) / 100, "firstDay": preview.firstInterestDay,
                    "lastDay": preview.lastInterestDay,
                    "officialAmount": Double(official.amountOre) / 100,
                    "rates": preview.appliedRates.map { ["percent": Double($0.basisPoints) / 100, "from": $0.effectiveFrom, "through": $0.effectiveThrough, "source": $0.sourceURL] as [String: Any] }] as [String: Any]
        case "previewSupplementaryClaim":
            guard payload["isDisputed"] as? Bool != true else { throw LedgerError("Bestridte krav krever særskilt vurdering før bokføring.") }
            let side = ClaimSide(rawValue: text(payload, "side"))
            let kind = SupplementaryClaimKind(rawValue: text(payload, "kind"))
            guard let side, let kind, let id = identifier(text(payload, "id")) else { throw LedgerError("Velg faktura og kravtype.") }
            let account = try SupplementaryClaimEngine.expectedAccount(for: side, kind: kind)
            let terms = side == .sale && kind == .lateInterest ? try interestTerms(payload) : nil
            let amountOre: Int64
            if let terms, terms.method != .manual {
                amountOre = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: id,
                    through: terms.calculatedThrough, state: store.state, terms: terms).amountOre
            } else {
                amountOre = try amount(payload["amount"])
            }
            guard amountOre > 0 else { throw LedgerError("Ingen rente eller gebyr å kreve på valgt dato.") }
            var candidate = store.state
            _ = try SupplementaryClaimEngine.issue(side: side, obligationID: id, kind: kind,
                on: text(payload, "date", DateOnly.today), dueOn: text(payload, "dueDate"),
                amountOre: amountOre, reference: text(payload, "reference"), basis: text(payload, "basis"),
                attachmentPaths: ["Bilag/forhandsvisning.pdf"],
                statutoryCollectionCostConfirmed: payload["statutoryCollectionCostConfirmed"] as? Bool ?? false,
                collectionNoticeDate: text(payload, "collectionNoticeDate"),
                interestTerms: terms,
                reasonCode: text(payload, "reasonCode").isEmpty ? nil : text(payload, "reasonCode"),
                state: &candidate)
            var officialAmount: Any = NSNull()
            if let terms, let official = try? SupplementaryClaimEngine.saleInterestPreview(invoiceID: id, through: terms.calculatedThrough, state: store.state) { officialAmount = Double(official.amountOre) / 100 }
            return ["amount": Double(amountOre) / 100, "officialAmount": officialAmount, "basis": text(payload, "basis"), "reasonCode": text(payload, "reasonCode"), "account": account.code, "accountName": account.name,
                    "debit": side == .purchase ? account.code : "1500",
                    "credit": side == .purchase ? "2400" : account.code,
                    "vat": "Ingen MVA", "bankPosted": false] as [String: Any]
        case "issueSupplementaryClaim":
            guard payload["isDisputed"] as? Bool != true else { throw LedgerError("Bestridte krav krever særskilt vurdering før bokføring.") }
            guard payload["claimConfirmed"] as? Bool == true else {
                throw LedgerError("Bekreft at kravet er sendt eller mottatt og godkjent for bokføring.")
            }
            guard let side = ClaimSide(rawValue: text(payload, "side")),
                  let kind = SupplementaryClaimKind(rawValue: text(payload, "kind")),
                  let id = identifier(text(payload, "id")) else { throw LedgerError("Velg faktura og kravtype.") }
            // R4-A.1: parse and validate the amount and interest terms
            // BEFORE staging files. Work's Round 3 probe showed an invalid
            // amount rejected after staging left the PDF orphaned in Bilag.
            let amountOre = try amount(payload["amount"])
            let terms = side == .sale && kind == .lateInterest ? try interestTerms(payload) : nil
            let staged = try stageFiles(payload)
            try commitStaged(staged) { state in
                _ = try SupplementaryClaimEngine.issue(side: side, obligationID: id, kind: kind,
                    on: text(payload, "date", DateOnly.today), dueOn: text(payload, "dueDate"),
                    amountOre: amountOre, reference: text(payload, "reference"),
                    basis: text(payload, "basis"), attachmentPaths: staged.paths,
                    statutoryCollectionCostConfirmed: payload["statutoryCollectionCostConfirmed"] as? Bool ?? false,
                    collectionNoticeDate: text(payload, "collectionNoticeDate"),
                    interestTerms: terms,
                    reasonCode: text(payload, "reasonCode").isEmpty ? nil : text(payload, "reasonCode"),
                    state: &state)
            }
            return true
        case "reverseSupplementaryClaim":
            guard let id = identifier(text(payload, "id")) else { throw LedgerError("Ugyldig krav-ID.") }
            try commit { state in
                _ = try SupplementaryClaimEngine.reverse(claimID: id, on: text(payload, "date", DateOnly.today),
                                                          reason: text(payload, "reason"), state: &state)
            }
            return true
        case "getReports":
            let year = (payload["year"] as? NSNumber)?.intValue ?? store.selectedYear
            guard (2000...2199).contains(year) else { throw LedgerError("Ugyldig år.") }
            let state = store.state, encoder = JSONEncoder()
            func json<T: Encodable>(_ value: T) throws -> Any { try JSONSerialization.jsonObject(with: encoder.encode(value)) }
            let saldo = ReportingEngine.generateSaldobalanse(state: state, year: year)
            let balanse = ReportingEngine.generateBalanserapport(state: state, year: year)
            let accountNames = Dictionary(uniqueKeysWithValues: state.accounts.map { ($0.code, $0.name) })
            let bilagsjournal: [[String: Any]] = state.journal.filter { $0.date.hasPrefix("\(year)-") }.sorted { $0.number < $1.number }.map { entry in
                ["id": entry.id.uuidString, "number": entry.number, "date": entry.date,
                 "memo": entry.memo, "reference": entry.reference, "source": entry.source.rawValue,
                 "attachmentCount": entry.attachmentPaths.count,
                 "postings": entry.postings.map { posting in
                    ["account": posting.account, "accountName": accountNames[posting.account] ?? "",
                     "amountOre": posting.amountOre] as [String: Any]
                 }] as [String: Any]
            }
            let vatPeriods: [[String: Any]] = (state.vatSettings.annualReportingAllowed ? [0] : Array(1...6)).compactMap { term in
                let period = VATPeriod(year: year, term: term)
                let saved = state.vatSettlements.first { $0.period == period }
                guard let report = saved?.frozenReport ?? (try? VATEngine.report(period: period, state: state)) else { return nil }
                let output = report.rows.filter { $0.code.isOutput }.reduce(Int64(0)) { $0 + $1.taxOre }
                let input = report.rows.filter { $0.code.isInput }.reduce(Int64(0)) { $0 - $1.taxOre }
                return ["id": period.id, "label": period.label, "startDate": period.startDate,
                        "endDate": period.endDate, "outputVAT": Double(output) / 100,
                        "inputVAT": Double(input) / 100, "payable": Double(report.payableOre) / 100,
                        "issues": report.issues] as [String: Any]
            }
            return ["year": year, "saldobalanse": try json(saldo), "saldobalanseBalanced": saldo.isBalanced,
                    "resultat": try json(ReportingEngine.generateResultatregnskap(state: state, year: year)),
                    "balanse": try json(balanse), "balanseBalanced": balanse.isBalanced,
                    "hovedbok": try json(ReportingEngine.generateHovedbok(state: state, year: year)),
                    "bilagsjournal": bilagsjournal, "vatPeriods": vatPeriods] as [String: Any]
        case "exportSAFT":
            let year = (payload["year"] as? NSNumber)?.intValue ?? store.selectedYear
            guard (2000...2199).contains(year) else { throw LedgerError("Ugyldig år.") }
            let version = text(payload, "version", "1.40")
            let xml = SAFTExporter.export(state: store.state, year: year, version: version)
            let orgnr = store.state.company.organizationNumber.isEmpty ? "foretak" : store.state.company.organizationNumber
            let fileName = "SAF-T-\(orgnr)-\(year).xml"
            return ["fileName": fileName, "content": xml, "mimeType": "application/xml"]
        case "saveTextFile":
            let fileName = URL(fileURLWithPath: text(payload, "fileName", "eksport.txt")).lastPathComponent
            let content = text(payload, "content")
            let panel = NSSavePanel()
            panel.nameFieldStringValue = fileName
            if panel.runModal() == .OK, let url = panel.url {
                try Data(content.utf8).write(to: url, options: .atomic)
                return ["saved": true, "fileName": url.lastPathComponent]
            }
            return ["saved": false, "cancelled": true]
        case "exportReportCSV":
            let year = (payload["year"] as? NSNumber)?.intValue ?? store.selectedYear
            guard (2000...2199).contains(year) else { throw LedgerError("Ugyldig år.") }
            guard let kind = ReportingEngine.ReportExportKind(rawValue: text(payload, "kind", "saldobalanse")) else {
                throw LedgerError("Ukjent rapporttype.")
            }
            let csv = ReportingEngine.exportToCSV(kind: kind, state: store.state, year: year)
            let fileName = "\(kind.rawValue)-\(year).csv"
            return ["fileName": fileName, "content": csv, "mimeType": "text/csv;charset=utf-8"]
        case "exportArchive":
            guard let kind = ExportArchiveKind(rawValue: text(payload, "kind")) else { throw LedgerError("Ukjent eksportgruppe.") }
            let name = try store.exportArchive(kind)
            return ["saved": name != nil, "fileName": name ?? ""]
        case "sourceArchiveImport":
            let record = try store.importCompanySourceArchive()
            return ["saved": record != nil, "fileCount": record?.entries.filter { !$0.hasSuffix("/") }.count ?? 0]
        case "sourceArchiveEntries":
            guard let id = UUID(uuidString: text(payload, "id")),
                  let record = try store.companySourceArchives().first(where: { $0.id == id }) else {
                throw LedgerError("Kildearkivet finnes ikke.")
            }
            return ["entries": record.entries.filter { !$0.hasSuffix("/") }]
        case "sourceArchiveOpen":
            guard let id = UUID(uuidString: text(payload, "id")) else { throw LedgerError("Kildearkivet finnes ikke.") }
            try store.openCompanySourceArchiveFile(id: id, entry: text(payload, "entry"))
            return true
        default: throw LedgerError("Ukjent handling.")
        }
    }
    /// Z-1 (CLOSURE-03): display-only suggestion of the earliest date a NEW
    /// allocation on this source posting can still be valid. Constraints mirror
    /// the commit-time guards without weakening any of them: at least the source
    /// journal date and the target's issue date; at least the most recent unlink
    /// date of any allocation on this source (an unlink only releases capacity
    /// from its own date onwards, so an earlier re-link would double-spend the
    /// source's history); and never inside a locked (approved/submitted) VAT
    /// period. LedgerEngine re-validates everything at commit; this value is
    /// never used to move or alter any date.
    private func earliestAllocatableDate(for ref: PostingReference, targetKind: AllocationOpenItemKind,
                                         targetID: UUID, state: LedgerState) -> String? {
        guard let entry = state.journal.first(where: { $0.id == ref.journalID }) else { return nil }
        var base = entry.date
        switch targetKind {
        case .invoice:
            if let invoice = state.documents.first(where: { $0.id == targetID && $0.kind == .invoice }),
               invoice.issuedOn > base { base = invoice.issuedOn }
        case .purchase:
            if let purchase = state.purchases.first(where: { $0.id == targetID }),
               purchase.invoiceDate > base { base = purchase.invoiceDate }
        case .saleClaim, .purchaseClaim:
            break
        }
        let sourceAllocations = Set(state.openItemAllocations.filter { $0.source == ref }.map(\.id))
        if let latestUnlink = state.openItemAllocationUnlinks
            .filter({ sourceAllocations.contains($0.allocationID) })
            .map(\.effectiveDate).max(), latestUnlink > base {
            base = latestUnlink
        }
        var candidate = base
        for _ in 0..<900 {
            guard let locked = state.vatSettlements.first(where: {
                ($0.status == .approved || $0.status == .submittedExternal) && $0.period.contains(candidate)
            }) else { return candidate }
            let next = DateOnly.addDays(1, to: locked.period.endDate)
            guard next != locked.period.endDate else { return nil }
            candidate = next
        }
        return nil
    }
    func emailDraft(_ payload: [String:Any]) throws -> InvoiceEmailDraft {
        guard let id=identifier(text(payload,"documentID")) else {throw LedgerError("Fakturaen finnes ikke.")}
        let (document,data)=try store.presentationPDF(documentID:id)
        return try InvoiceEmailDraft(recipient:text(payload,"recipient"),subject:text(payload,"subject"),body:text(payload,"body"),attachment:data,filename:"Faktura-\(document.number).pdf")
    }
    func issuedSnapshot(_ document: SalesDocument, language: String) -> [String: Any] {
        ["paid":LedgerEngine.outstanding(invoiceID:document.id,state:store.state)==0,"paymentQRCodeDataURL":qrDataURL(document.paymentQRCodePath) ?? "","id":document.id.uuidString,"number":document.number,"template":document.pdfTemplate,"date":document.issuedOn,"dueDate":document.dueOn,"currency":"NOK","language":document.pdfLanguage,"draft":false,"reference":document.reference,"note":document.note,
         "company":["name":document.seller.name,"orgNumber":document.seller.organizationNumber,"address":[document.seller.address, document.seller.postalCode, document.seller.city].filter{!$0.isEmpty}.joined(separator:", "),"email":document.seller.email,"bankAccount":document.seller.bankAccount,"vatRegistered":document.vatRegistered],
         "customer":["name":document.buyer.name,"orgNumber":document.buyer.organizationNumber,"address":[document.buyer.address,document.buyer.postalCode,document.buyer.city].filter{!$0.isEmpty}.joined(separator:", "),"email":document.buyer.email],
         "lines":document.lines.map { ["description":$0.description,"quantity":NSDecimalNumber(decimal:$0.quantity).doubleValue,"unitPrice":Double($0.unitPriceOre)/100,"discountPercent":Double($0.discountBasisPoints)/100,"account":$0.revenueAccount,"vatRate":$0.taxCode.ratePercent] as [String:Any] }]
    }
    func files(_ paths: [String]) -> [[String: Any]] {
        paths.compactMap { path in
            guard let url = store.attachmentURL(path) else { return nil }
            return ["id":path,"nativePath":path,"name":store.attachmentDisplayName(path),"url":server?.registerDocument(url) ?? "","type":url.pathExtension.lowercased() == "pdf" ? "application/pdf" : "image/\(url.pathExtension.lowercased())","size":(try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0]
        }
    }
    func snapshot() throws -> [String: Any] {
        let state = store.state, year = store.selectedYear
        func claimBalance(_ side: ClaimSide, _ id: UUID) throws -> Int64 {
            try Money.sum(state.supplementaryClaims.filter { $0.side == side && $0.obligationID == id }
                .map { SupplementaryClaimEngine.outstanding(claimID: $0.id, state: state) })
        }
        let income = store.accountTotal(category:.income,year:year), expenses = store.accountTotal(category:.expense,year:year)
        var monthly = (1...12).map { ["label":String($0),"value":0.0] as [String:Any] }
        var transactions: [[String:Any]] = []
        for entry in store.entries(in:year).sorted(by:{$0.number > $1.number}) {
            let isSales = [JournalSource.invoice,.creditNote,.payment,.paymentReversal,.externalSale].contains(entry.source)
            let isIncome = entry.postings.contains { posting in state.accounts.contains{$0.code == posting.account && $0.category == .income} }
            let reversed = [.creditNote,.paymentReversal,.purchaseReversal,.purchasePaymentReversal,.reversal].contains(entry.source)
            let debit = entry.postings.filter{$0.amountOre>0}.reduce(Int64(0)){$0+$1.amountOre}
            var status="approved"
            if let purchase=state.purchases.first(where:{$0.journalID==entry.id}) {
                let claimOutstanding = try claimBalance(.purchase, purchase.id)
                if PurchaseEngine.isReversed(purchase,in:state){status="reversed"}
                else if !purchase.isCashPurchase && (PurchaseEngine.outstanding(purchaseID:purchase.id,in:state)>0 || claimOutstanding > 0){status="pending"}
            }
            if let document=state.documents.first(where:{$0.journalID==entry.id && $0.kind == .invoice}) {
                let claimOutstanding = try claimBalance(.sale, document.id)
                if LedgerEngine.outstanding(invoiceID:document.id,state:state)>0 || claimOutstanding > 0{status="pending"}
                else if state.documents.filter({$0.originalInvoiceID==document.id}).reduce(Int64(0),{$0+$1.totalOre})==document.totalOre{status="credited"}
            }
            if entry.source == .payment,let payment=state.payments.first(where:{$0.journalID==entry.id}),LedgerEngine.isPaymentReversed(payment,in:state){status="reversed"}
            if entry.source == .purchasePayment,let payment=state.purchasePayments.first(where:{$0.journalID==entry.id}),PurchaseEngine.isReversed(payment,in:state){status="reversed"}
            if state.journal.contains(where: { $0.reversesID == entry.id }) { status = "reversed" }
            var tx: [String: Any] = [
                "id": entry.id.uuidString,
                "journalID": entry.id.uuidString,
                "name": entry.memo,
                "reference": entry.reference.isEmpty ? "#\(entry.number)" : entry.reference,
                "date": entry.date,
                "amount": Double(debit)/100,
                "type": (isSales || isIncome) ? "income" : "expense",
                "signedAmount": Double(debit)/100 * ((isSales || isIncome) ? 1.0 : -1.0) * (reversed ? -1.0 : 1.0),
                "status": status,
                "isReversed": (status == "reversed" || reversed),
                "canReverse": [.manual, .externalSale].contains(entry.source) && status != "reversed" && !state.journal.contains(where: { $0.reversesID == entry.id }),
                "source": entry.source.rawValue,
                "number": entry.number,
                "sourceID": entry.sourceID?.uuidString as Any? ?? NSNull(),
                "postings": entry.postings.map { [
                    "account": $0.account,
                    "name": store.accountName($0.account),
                    "amount": Double($0.amountOre) / 100
                ] as [String: Any] }
            ]
            if let purchase = state.purchases.first(where: { $0.journalID == entry.id || $0.id == entry.sourceID }) {
                tx["purchaseID"] = purchase.id.uuidString
                if entry.source == .purchase, let createdAt = purchase.createdAt { tx["createdAt"] = createdAt }
                tx["canCreateSupplementaryClaim"] = entry.source == .purchase && !purchase.isCashPurchase && !PurchaseEngine.isReversed(purchase, in: state)
                tx["partnerName"] = purchase.supplierName
                if entry.source == .purchase {
                    tx["name"] = purchase.supplierName
                }
                tx["invoiceNumber"] = purchase.invoiceNumber
                tx["invoiceDate"] = purchase.invoiceDate
                tx["dueDate"] = purchase.dueDate
                tx["totalAmount"] = Double(purchase.totalOre) / 100
                let outstandingOre = PurchaseEngine.outstanding(purchaseID: purchase.id, in: state)
                let claimData = state.supplementaryClaims.filter { $0.side == .purchase && $0.obligationID == purchase.id }.map { claim in
                    ["id": claim.id.uuidString, "kind": claim.kind.rawValue, "date": claim.issuedOn,
                     "dueDate": claim.dueOn, "reference": claim.reference, "amount": Double(claim.amountOre) / 100,
                     "remainingAmount": Double(SupplementaryClaimEngine.outstanding(claimID: claim.id, state: state)) / 100,
                     "account": claim.account, "basis": claim.basis, "reasonCode": claim.reasonCode ?? "", "reversed": SupplementaryClaimEngine.isReversed(claim, state: state)] as [String: Any]
                }
                let claimRemaining = try claimBalance(.purchase, purchase.id)
                tx["claims"] = claimData
                tx["nonCashSettlements"] = state.nonCashSettlements.filter { $0.purchaseID == purchase.id }.map { item in
                    ["id": item.id.uuidString, "kind": item.kind.rawValue, "date": item.date,
                     "amount": Double(item.amountOre) / 100, "reversed": NonCashSettlementEngine.isReversed(item, in: state)] as [String: Any]
                }
                let pUnlinkedIDs = Set(state.openItemAllocationUnlinks.map(\.allocationID))
                tx["openItemAllocations"] = state.openItemAllocations.filter { $0.openItemKind == .purchase && $0.openItemID == purchase.id }.map { alloc in
                    let sourceEntry = state.journal.first { $0.id == alloc.source.journalID }
                    return [
                        "id": alloc.id.uuidString,
                        "date": alloc.effectiveDate,
                        "amount": Double(alloc.amountOre) / 100,
                        "journalNumber": sourceEntry?.number ?? 0,
                        "memo": sourceEntry?.memo ?? "",
                        "reference": sourceEntry?.reference ?? "",
                        "unlinked": pUnlinkedIDs.contains(alloc.id)
                    ] as [String: Any]
                }
                tx["principalRemainingAmount"] = Double(outstandingOre) / 100
                tx["remainingAmount"] = Double(try Money.sum([outstandingOre, claimRemaining])) / 100
                tx["isSettled"] = (outstandingOre == 0 && claimRemaining == 0)
                tx["isOverdue"] = (outstandingOre > 0 && !purchase.dueDate.isEmpty && purchase.dueDate <= DateOnly.today)
                let pFiles = files(purchase.attachmentPaths.isEmpty ? entry.attachmentPaths : purchase.attachmentPaths)
                tx["files"] = pFiles
                tx["lines"] = purchase.lines.map { line in
                    let net = (try? Money.net(fromGross: line.grossOre, percent: line.taxCode.ratePercent)) ?? line.grossOre
                    let vat = line.grossOre - net
                    return [
                        "description": line.description,
                        "net": Double(net) / 100,
                        "vat": Double(vat) / 100,
                        "amount": Double(line.grossOre) / 100,
                        "vatRate": line.taxCode.ratePercent,
                        "account": line.expenseAccount
                    ] as [String: Any]
                }
                tx["payments"] = state.purchasePayments.filter { $0.purchaseID == purchase.id && !PurchaseEngine.isReversed($0, in: state) }.map { p in
                    let pEntry = state.journal.first { $0.id == p.journalID }
                    return [
                        "id": p.id.uuidString,
                        "journalID": p.journalID.uuidString,
                        "number": pEntry?.number ?? 0,
                        "date": p.date,
                        "amount": Double(p.bankAmountOre) / 100,
                        "principalAmount": Double(p.amountOre) / 100,
                        "account": p.account,
                        "postings": (pEntry?.postings ?? []).map { [
                            "account": $0.account,
                            "name": store.accountName($0.account),
                            "amount": Double($0.amountOre) / 100
                        ] as [String: Any] }
                    ] as [String: Any]
                }
            } else if let document = state.documents.first(where: { $0.journalID == entry.id || $0.id == entry.sourceID }) {
                tx["documentID"] = document.id.uuidString
                tx["debtForgiveness"] = state.debtForgiveness.filter { $0.invoiceID == document.id }.map { item in
                    ["id": item.id.uuidString, "date": item.date, "amount": Double(item.amountOre) / 100,
                     "reversed": ForgivenessEngine.isReversed(item, in: state)] as [String: Any]
                }
                tx["collectionWorkflowEvents"] = state.collectionWorkflowEvents.filter { $0.invoiceID == document.id }.map { event in
                    ["id": event.id.uuidString, "kind": event.kind.rawValue, "occurredOn": event.occurredOn,
                     "recordedOn": event.recordedOn, "channel": event.channel, "deadline": event.deadline ?? ""] as [String: Any]
                }
                tx["securityEvents"] = state.securityEvents.filter { $0.invoiceID == document.id }.map { event in
                    ["id": event.id.uuidString, "kind": event.kind.rawValue, "effectiveOn": event.effectiveOn,
                     "recordedOn": event.recordedOn] as [String: Any]
                }
                if let origin = BadDebtEngine.originalVATOrigin(invoiceID: document.id, state: state) {
                    tx["vatOrigin"] = ["journalID": origin.journalID.uuidString, "year": origin.year, "term": origin.term,
                                      "provenance": origin.provenance.rawValue,
                                      "verificationID": state.manualVATOriginVerifications.last(where: { $0.invoiceID == document.id })?.id.uuidString ?? ""] as [String: Any]
                    tx["canVerifyLegacyVATOrigin"] = origin.provenance == .derivedFromJournalDate || origin.provenance == .verifiedManual
                }
                let latestDispute = state.collectionWorkflowEvents.filter { $0.invoiceID == document.id && ($0.kind == .dispute || $0.kind == .disputeResolved) }.last
                tx["isDisputed"] = latestDispute?.kind == .dispute || state.badDebtCases.contains { $0.invoiceID == document.id && $0.status == .disputed }
                tx["companyOrganizationNumber"] = state.company.organizationNumber
                tx["ledgerRevision"] = state.revision
                var collectedPaths = entry.attachmentPaths
                for ev in state.collectionWorkflowEvents where ev.invoiceID == document.id {
                    collectedPaths.append(contentsOf: ev.evidencePaths)
                }
                for sec in state.securityEvents where sec.invoiceID == document.id {
                    collectedPaths.append(contentsOf: sec.evidence)
                }
                for ver in state.manualVATOriginVerifications where ver.invoiceID == document.id {
                    collectedPaths.append(contentsOf: ver.evidencePaths)
                }
                tx["existingEvidencePaths"] = Array(Set(collectedPaths)).sorted()
                // FIX2-H (FIX-L UI): per-path evidence integrity status from the
                // attachment-digest machinery. A digest proves integrity from the
                // moment it was first observed — nothing more. The four honest
                // states: verified (bytes match the first-observed digest),
                // legacy (no digest recorded yet; integrity is only observable
                // from the first future observation), missing (file gone) and
                // changed (bytes differ from the recorded digest).
                var digestStatus: [String: [String: Any]] = [:]
                for path in Array(Set(collectedPaths)).sorted() {
                    let recorded = state.attachmentDigests[path]
                    let current = evidenceFileDigest(path)
                    let status: String
                    if recorded == nil {
                        status = "legacy"
                    } else if current == nil {
                        status = "missing"
                    } else if current != recorded {
                        status = "changed"
                    } else {
                        status = "verified"
                    }
                    digestStatus[path] = ["status": status, "digest": recorded ?? ""]
                }
                tx["evidenceDigestStatus"] = digestStatus
                tx["badDebtCases"] = state.badDebtCases.filter { $0.invoiceID == document.id }.map { badCase in
                    [
                        "id": badCase.id.uuidString,
                        "status": badCase.status.rawValue,
                        "writtenOffOre": badCase.writtenOffOre,
                        "writtenOffAmount": Double(badCase.writtenOffOre) / 100,
                        "recoveredOre": badCase.recoveredOre,
                        "recoveredAmount": Double(badCase.recoveredOre) / 100,
                        "vatCorrectionOre": badCase.vatCorrectionOre,
                        "vatCorrectionAmount": Double(badCase.vatCorrectionOre) / 100,
                        "expenseOre": badCase.expenseOre,
                        "expenseAmount": Double(badCase.expenseOre) / 100,
                        "allowanceUsedOre": badCase.allowanceUsedOre,
                        "allowanceUsedAmount": Double(badCase.allowanceUsedOre) / 100,
                        "writeOffDate": badCase.writeOffDate ?? "",
                        "writeOffJournalID": badCase.writeOffJournalID?.uuidString ?? "",
                        "isReversed": BadDebtEngine.isWriteOffReversed(badCase, in: state),
                        "writeOffReversedOn": badCase.writeOffReversedOn ?? "",
                        "writeOffReversalReason": badCase.writeOffReversalReason ?? "",
                        "writeOffReversalJournalID": badCase.writeOffReversalJournalID?.uuidString ?? "",
                        "ground": badCase.vat.ground?.rawValue ?? "",
                        "declaredBy": badCase.declaredBy ?? "",
                        "reviewedBy": badCase.reviewedBy ?? "",
                        // FIX-A/F (K2-F01/F09): legacy cases recorded before the
                        // attested tri-state inputs are flagged for review — never
                        // silently re-labelled.
                        "relationshipReviewRequired": (badCase.vat.relationshipAttested != true) as Bool,
                        "taxFactReviewRequired": (badCase.incomeTax.deductionClaimAttested != true) as Bool,
                        // FIX-B (K2-F13): the persisted recovery attestations; empty
                        // means the recoveries are legacy ("not recorded").
                        "recoveryAttestations": badCase.recoveryAttestations.map { att in
                            [
                                "journalID": att.journalID.uuidString,
                                "idempotencyKey": att.idempotencyKey,
                                "amountOre": att.amountOre,
                                "amount": Double(att.amountOre) / 100,
                                "date": att.date,
                                "bankAccount": att.bankAccount,
                                // FIX2-D (K2-F18): the stable bank identity —
                                // two banks sharing a GL stay distinguishable
                                // on reopen. Empty on legacy records.
                                "bankAccountID": att.bankAccountID?.uuidString ?? "",
                                "declaredBy": att.declaredBy,
                                "reviewedBy": att.reviewedBy,
                                "evidence": att.evidence,
                                "recordedOn": att.recordedOn,
                                // FIX2-K: a recovery that has itself been
                                // reversed (by a reversing journal) is shown
                                // as reversed, never silently removed.
                                "reversed": state.journal.contains { $0.reversesID == att.journalID }
                            ] as [String: Any]
                        }
                    ] as [String: Any]
                }
                let originYear = BadDebtEngine.originalVATOrigin(invoiceID: document.id, state: state)?.year
                    ?? (Int(document.issuedOn.prefix(4)) ?? year)
                let isPre2026 = originYear <= 2025
                let baseCutoff = BadDebtEngine.addMonths(24, to: document.issuedOn) ?? ""
                let deadline = BadDebtEngine.relatedPartyDeadline(vatInvoicedDate: document.issuedOn, vatPeriodYear: originYear, extensionDays: 0) ?? baseCutoff
                let isExpired = !isPre2026 && !deadline.isEmpty && DateOnly.today > deadline
                tx["relatedPartyCutoff"] = [
                    "invoicedOn": document.issuedOn,
                    "baseCutoffDate": baseCutoff,
                    "effectiveCutoffDate": deadline,
                    "extensionDays": 0,
                    "isExpired": isExpired,
                    "approachingExpiry": false,
                    "daysRemaining": NSNull(),
                    "transitionExemptPre2026": isPre2026,
                    "mvaBranchPermanentlyLocked": isExpired,
                    "explanation": isPre2026
                        ? "Overgangsregel (LOV-2025-12-22-121 del III): Opprinnelig MVA-termin i \(originYear) (<= 2025) har ingen 24-måneders avskjæringsfrist."
                        : (isExpired
                            ? "24-måneders avskjæringsfristen for nærstående (FMVA § 4-7-2) er passert per \(deadline) på grunnlag av de oppgitte opplysningene. Har det vært offentlig gjeldsforhandling, bobehandling eller rekonstruksjon, må disse periodene deklareres — de kan forlenge fristen."
                            : "24-måneders avskjæringsfrist for nærstående (FMVA § 4-7-2): tapet må være endelig konstatert senest \(deadline).")
                ] as [String: Any]

                if entry.source == .invoice, let createdAt = document.createdAt { tx["createdAt"] = createdAt }
                tx["canCreateSupplementaryClaim"] = entry.source == .invoice && document.kind == .invoice
                tx["partnerName"] = document.buyer.name
                if entry.source == .invoice {
                    tx["name"] = document.buyer.name
                }
                tx["invoiceNumber"] = document.displayNumber
                tx["invoiceDate"] = document.issuedOn
                tx["dueDate"] = document.dueOn
                tx["totalAmount"] = Double(document.totalOre) / 100
                let outstandingOre = LedgerEngine.outstanding(invoiceID: document.id, state: state)
                let claimData = state.supplementaryClaims.filter { $0.side == .sale && $0.obligationID == document.id }.map { claim in
                    ["id": claim.id.uuidString, "kind": claim.kind.rawValue, "date": claim.issuedOn,
                     "dueDate": claim.dueOn, "reference": claim.reference, "amount": Double(claim.amountOre) / 100,
                     "remainingAmount": Double(SupplementaryClaimEngine.outstanding(claimID: claim.id, state: state)) / 100,
                     "account": claim.account, "basis": claim.basis, "reasonCode": claim.reasonCode ?? "", "reversed": SupplementaryClaimEngine.isReversed(claim, state: state)] as [String: Any]
                }
                let claimRemaining = try claimBalance(.sale, document.id)
                tx["claims"] = claimData
                tx["nonCashSettlements"] = state.nonCashSettlements.filter { $0.invoiceID == document.id }.map { item in
                    ["id": item.id.uuidString, "kind": item.kind.rawValue, "date": item.date,
                     "amount": Double(item.amountOre) / 100, "reversed": NonCashSettlementEngine.isReversed(item, in: state)] as [String: Any]
                }
                let sUnlinkedIDs = Set(state.openItemAllocationUnlinks.map(\.allocationID))
                tx["openItemAllocations"] = state.openItemAllocations.filter { $0.openItemKind == .invoice && $0.openItemID == document.id }.map { alloc in
                    let sourceEntry = state.journal.first { $0.id == alloc.source.journalID }
                    return [
                        "id": alloc.id.uuidString,
                        "date": alloc.effectiveDate,
                        "amount": Double(alloc.amountOre) / 100,
                        "journalNumber": sourceEntry?.number ?? 0,
                        "memo": sourceEntry?.memo ?? "",
                        "reference": sourceEntry?.reference ?? "",
                        "unlinked": sUnlinkedIDs.contains(alloc.id)
                    ] as [String: Any]
                }
                tx["principalRemainingAmount"] = Double(outstandingOre) / 100
                tx["remainingAmount"] = Double(try Money.sum([outstandingOre, claimRemaining])) / 100
                tx["isSettled"] = (outstandingOre == 0 && claimRemaining == 0)
                tx["isOverdue"] = (outstandingOre > 0 && !document.dueOn.isEmpty && document.dueOn <= DateOnly.today)
                var docFiles = files(entry.attachmentPaths)
                if let pdfURL = store.documentPDFURL(number: document.number), FileManager.default.fileExists(atPath: pdfURL.path) {
                    docFiles.insert(["id": "pdf-\(document.id.uuidString)", "name": "Faktura-\(document.displayNumber).pdf", "url": server?.registerDocument(pdfURL) ?? "", "nativePath": pdfURL.path, "type": "application/pdf"], at: 0)
                }
                tx["files"] = docFiles
                tx["lines"] = document.lines.map { [
                    "description": $0.description,
                    "quantity": NSDecimalNumber(decimal: $0.quantity).doubleValue,
                    "unitPrice": Double($0.unitPriceOre) / 100,
                    "net": Double($0.netTotalOre) / 100,
                    "vat": Double($0.vatTotalOre) / 100,
                    "amount": Double($0.grossTotalOre) / 100,
                    "vatRate": $0.taxCode.ratePercent,
                    "account": $0.revenueAccount
                ] as [String: Any] }
                tx["payments"] = state.payments.filter { $0.invoiceID == document.id && !LedgerEngine.isPaymentReversed($0, in: state) }.map { p in
                    let pEntry = state.journal.first { $0.id == p.journalID }
                    return [
                        "id": p.id.uuidString,
                        "journalID": p.journalID.uuidString,
                        "number": pEntry?.number ?? 0,
                        "date": p.date,
                        "amount": Double(p.bankAmountOre) / 100,
                        "principalAmount": Double(p.amountOre) / 100,
                        "account": p.account,
                        "postings": (pEntry?.postings ?? []).map { [
                            "account": $0.account,
                            "name": store.accountName($0.account),
                            "amount": Double($0.amountOre) / 100
                        ] as [String: Any] }
                    ] as [String: Any]
                }
            } else {
                tx["files"] = files(entry.attachmentPaths)
                let expenseOrIncomePostings = entry.postings.filter { p in
                    state.accounts.contains { $0.code == p.account && ($0.category == .expense || $0.category == .income) }
                }
                let vatPostings = entry.postings.filter { p in p.account.hasPrefix("27") }
                let vatSumOre = abs(vatPostings.reduce(Int64(0)) { $0 + $1.amountOre })
                if !expenseOrIncomePostings.isEmpty {
                    tx["lines"] = expenseOrIncomePostings.map { p in
                        [
                            "description": p.account + " · " + store.accountName(p.account),
                            "net": Double(abs(p.amountOre)) / 100,
                            "vat": Double(vatSumOre) / 100,
                            "amount": Double(abs(p.amountOre) + vatSumOre) / 100
                        ] as [String: Any]
                    }
                }
            }
            transactions.append(tx)
            if let month=Int(entry.date.dropFirst(5).prefix(2)), (1...12).contains(month) {
                let result=entry.postings.filter { posting in state.accounts.contains{$0.code == posting.account && [.income,.expense].contains($0.category)} }.reduce(Int64(0)){$0-$1.amountOre}
                monthly[month-1]["value"]=(monthly[month-1]["value"] as? Double ?? 0)+Double(result)/100
            }
        }
        for draft in state.drafts {
            let customer=state.customers.first{$0.id==draft.customerID}
            let lines=draft.lines.map{["id":$0.id.uuidString,"description":$0.description,"quantity":NSDecimalNumber(decimal:$0.quantity).doubleValue,"unitPrice":Double($0.unitPriceOre)/100,"discountPercent":Double($0.discountBasisPoints)/100,"account":$0.revenueAccount,"vatRate":$0.taxCode.ratePercent] as [String:Any]}
            transactions.insert(["id":draft.id.uuidString,"createdAt":draft.createdAt as Any? ?? NSNull(),"name":customer?.name ?? "Utkast","date":draft.invoiceDate,"dueDate":draft.dueDate,"reference":draft.reference,"amount":Double(try Money.sum(draft.lines.map(\.grossTotalOre)))/100,"type":"income","status":"draft","pdfTemplate":draft.pdfTemplate,"pdfLanguage":draft.pdfLanguage,"lines":lines,"customerAddress":customer?.address ?? "","customerPostalCode":customer?.postalCode ?? "","customerCity":customer?.city ?? "","customerOrgNumber":customer?.organizationNumber ?? "","customerEmail":customer?.email ?? "","note":draft.note,"paymentQRCode":files(draft.paymentQRCodePath.map{[$0]} ?? []).first ?? [:],"files":files(draft.attachmentPaths.filter{$0 != draft.paymentQRCodePath})],at:0)
        }
        for draft in state.purchaseDrafts { transactions.insert(["id":draft.id.uuidString,"createdAt":draft.createdAt as Any? ?? NSNull(),"name":draft.supplierName,"date":draft.invoiceDate,"dueDate":draft.dueDate,"reference":draft.invoiceNumber,"amount":Double(try Money.sum(draft.lines.map(\.grossOre)))/100,"description":draft.lines.first?.description ?? "","account":draft.lines.first?.expenseAccount ?? "4000","vat":draft.lines.first?.taxCode.ratePercent ?? 0,"paid":draft.paid,"paymentDate":draft.paymentDate,"paymentAccount":draft.paymentAccount,"type":"expense","status":"draft","files":files(draft.attachmentPaths)],at:0) }
        let editingSessions:[[String:Any]]=state.editingSessions.compactMap {session in
            guard let fields=try? JSONSerialization.jsonObject(with:session.fields) as? [String:Any] else{return nil}
            return ["id":session.id.uuidString,"kind":session.kind.rawValue,"fields":fields,
                    "files":files(session.attachmentPaths.filter{$0 != session.paymentQRCodePath}),
                    "paymentQRCode":files(session.paymentQRCodePath.map{[$0]} ?? []).first ?? [:]]
        }
        for session in editingSessions {
            guard let fields=session["fields"] as? [String:Any],var editor=fields["editor"] as? [String:Any] else{continue}
            let id=session["id"] as? String ?? ""
            let sName = (editor["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sAmount = (fields["previewAmount"] as? NSNumber)?.doubleValue ?? Double(editor["amount"] as? String ?? "") ?? (editor["amount"] as? Double ?? 0)
            let sFiles = session["files"] as? [[String: Any]] ?? []
            if sName.isEmpty && sAmount <= 0 && sFiles.isEmpty {
                continue
            }
            editor["id"]=id;editor["editingSession"]=true;editor["type"]=session["kind"] as? String == "sale" ? "income":"expense";editor["status"]="draft"
            editor["lines"]=fields["lines"];editor["pdfTemplate"]=fields["template"];editor["pdfLanguage"]=fields["pdfLanguage"]
            editor["amount"]=(fields["previewAmount"] as? NSNumber)?.doubleValue ?? Double(editor["amount"] as? String ?? "") ?? (editor["amount"] as? Double ?? 0)
            editor["files"]=session["files"];editor["paymentQRCode"]=session["paymentQRCode"]
            transactions.removeAll{($0["id"] as? String)?.lowercased()==id.lowercased()}
            transactions.insert(editor,at:0)
        }
        var pending:[[String:Any]]=[]
        for document in state.documents where document.kind == .invoice {
            let balance=try Money.sum([max(0, LedgerEngine.outstanding(invoiceID:document.id,state:state)), claimBalance(.sale, document.id)])
            if balance>0 { pending.append(["id":document.journalID.uuidString,"name":document.buyer.name,"reference":document.displayNumber,"dueDate":document.dueOn,"amount":Double(balance)/100,"type":"receivable","urgent":document.dueOn<=DateOnly.today]) }
        }
        for purchase in state.purchases where !PurchaseEngine.isReversed(purchase,in:state) {
            let balance=try Money.sum([PurchaseEngine.outstanding(purchaseID:purchase.id,in:state), claimBalance(.purchase, purchase.id)])
            if balance>0 && !purchase.isCashPurchase { pending.append(["id":purchase.journalID.uuidString,"name":purchase.supplierName,"reference":purchase.invoiceNumber,"dueDate":purchase.dueDate,"amount":Double(balance)/100,"type":"payable","urgent":purchase.dueDate<=DateOnly.today]) }
        }
        for item in state.migratedOpenItems where !item.settled && item.remainingAmountOre > 0 {
            pending.append([
                "id": item.id.uuidString,
                "name": item.partyName,
                "reference": item.invoiceNumber.isEmpty ? (item.type == .receivable ? "Kundefordring" : "Leverandørgjeld") : item.invoiceNumber,
                "dueDate": item.dueDate,
                "amount": Double(item.remainingAmountOre) / 100,
                "type": item.type == .receivable ? "receivable" : "payable",
                "urgent": !item.dueDate.isEmpty && item.dueDate <= DateOnly.today,
                "isMigrated": true
            ])
        }
        let accounts=(store.accounts(category:.expense)+store.salesAccounts()).map { account in ["code":account.code,"name":account.name,"kind":account.category == .income ? "income":"expense","defaultVAT":VATSelectionPolicy.defaultCode(for:account,on:DateOnly.today,settings:state.vatSettings).ratePercent] as [String:Any] }
        var contacts: [[String: Any]] = state.customers.map { [
            "id": $0.id.uuidString,
            "name": $0.name,
            "type": "Khách hàng",
            "email": $0.email,
            "phone": $0.phone,
            "address": $0.address,
            "postalCode": $0.postalCode,
            "city": $0.city,
            "orgNumber": $0.organizationNumber
        ] }
        contacts += state.suppliers.map { [
            "id": $0.id.uuidString,
            "name": $0.name,
            "type": "Nhà cung cấp",
            "email": $0.email,
            "phone": $0.phone,
            "address": $0.address,
            "postalCode": $0.postalCode,
            "city": $0.city,
            "orgNumber": $0.organizationNumber
        ] }
        let vatPeriods: [[String:Any]] = (state.vatSettings.annualReportingAllowed ? [0] : Array(1...6)).compactMap { term in
            let period=VATPeriod(year:year,term:term)
            let saved=state.vatSettlements.first{$0.period==period}
            guard let report=saved?.frozenReport ?? (try? VATEngine.report(period:period,state:state)) else{return nil}
            let remaining=saved.flatMap{try? VATEngine.remainingOre(for:$0)} ?? abs(report.payableOre)
            let movements=saved?.movements.map {movement in ["id":movement.id.uuidString,"date":movement.date,"account":movement.paymentAccount,"amount":Double(movement.amountOre)/100,"voucherNumber":state.journal.first{$0.id==movement.journalID}?.number ?? 0] as [String:Any]} ?? []
            return ["id":period.id,"year":period.year,"term":period.term,"startDate":period.startDate,"endDate":period.endDate,"payable":Double(report.payableOre)/100,"remaining":Double(remaining)/100,"status":saved?.status.rawValue ?? "draft","completedOn":(saved?.completedOn as Any?) ?? NSNull(),"movements":movements]
        }
        let inboxFiles=state.inboxDocuments.compactMap {item -> [String:Any]? in
            guard var file=files([item.attachmentPath]).first else{return nil}
            file["id"]=item.id.uuidString;file["kind"]=item.kind.rawValue;file["processingDraftID"]=item.processingDraftID?.uuidString ?? "";return file
        }
        let duplicateDocuments=state.purchases.filter{!PurchaseEngine.isReversed($0,in:state)}.map{["id":$0.id.uuidString,"name":$0.supplierName,"reference":$0.invoiceNumber,"date":$0.invoiceDate]}
        let events=DeadlinePlanner.upcoming(in:state,asOf:DateOnly.today,horizonDays:365,includeHandled:true).map { deadline in
            let saved=state.vatSettlements.first{deadline.id == "vat-\($0.period.id)" || deadline.id == "vat-betaling-\($0.period.id)"}
            let completed = deadline.kind == .vatPayment ? saved?.completedOn != nil : (state.reminderEvents.last{$0.deadlineID == deadline.id}?.handled ?? DeadlinePlanner.isHandled(deadline,in:state))
            let canComplete = saved?.status == .submittedExternal && (saved.flatMap{try? VATEngine.remainingOre(for:$0)}) == 0
            return ["id":deadline.id,"kind":deadline.kind.rawValue,"title":store.localizedUIString(deadline.title),"description":deadline.coverageEnd,"date":deadline.dueOn,"category":deadline.kind == .vat ? "mva":"tax","completed":completed,"canComplete":canComplete] as [String:Any]
        }
        let bankStatements:[[String:Any]]=state.bankStatements.map { statement in
            let used=Set(statement.activeMatches.map(\.journalID))
            let start=statement.start,end=statement.end
            let missing=state.journal.filter{$0.date>=start && $0.date<=end && !used.contains($0.id) && $0.postings.contains{$0.account==statement.account}}.map{["id":$0.id.uuidString,"number":$0.number,"date":$0.date,"memo":$0.memo] as [String:Any]}
            let rows:[[String:Any]]=statement.lines.map { line in
                let match=statement.activeMatches.first{$0.statementLineID==line.id}
                let entry=match.flatMap{value in state.journal.first{$0.id==value.journalID}}
                let suggestions=BankReconciliation.suggestions(for:line,account:statement.account,state:state).map{["id":$0.journalID.uuidString,"number":$0.voucherNumber,"date":$0.date,"memo":$0.memo] as [String:Any]}
                return ["id":line.id.uuidString,"date":line.date,"description":line.description,"reference":line.reference,"amount":Double(line.amountOre)/100,"matched":match != nil,"voucherNumber":entry?.number ?? 0,"suggestions":suggestions]
            }
            let attr = BankReconciliation.attribution(statement: statement, state: state)
            let attrString: String
            switch attr {
            case .stamped: attrString = "stamped"
            case .assigned: attrString = "assigned"
            case .unattributed: attrString = "unattributed"
            case .conflicted: attrString = "conflicted"
            }
            let assignment = state.bankStatementAssignments.first(where: { $0.statementID == statement.id })
            return ["id":statement.id.uuidString,"account":statement.account,"bankAccountID":statement.bankAccountID?.uuidString as Any? ?? NSNull(),"assignedBankAccountID":assignment?.bankAccountID.uuidString as Any? ?? NSNull(),"attribution":attrString,"assignedEvidence":assignment?.evidence ?? [],"assignedReviewer":(assignment?.reviewer as Any?) ?? NSNull(),"assignedRationale":(assignment?.rationale as Any?) ?? NSNull(),"sharedGLCode":BankReconciliation.hasSharedGLCode(statement,state:state),"fileName":statement.fileName,"importedAt":statement.importedAt,"start":start,"end":end,"complete":BankReconciliation.isReconciled(statement,state:state),"lines":rows,"unmatchedEntries":missing,
                    "bankBalance":statement.closingBalanceOre.map{Double($0)/100} as Any? ?? NSNull(),
                    "bookBalance":Double((try? BankReconciliation.bookBalance(account:statement.account,through:end,state:state)) ?? 0)/100,
                    "difference":(try? BankReconciliation.closingDifference(for:statement,state:state)).map{Double($0)/100} as Any? ?? NSNull()]
        }
        // Round 8B addendum (bankavstemming): the Overview card's
        // rows are the company's CONFIGURED bank accounts
        // (Company.effectiveBankAccounts — stable bank identity, each
        // bound to a ledger account via accountCode), never GL chart
        // templates. The previous selector promoted every 19xx
        // payment account (except 1900/1905) plus any account with
        // activity into a "bank" tile, so a fresh company showed
        // 1920, 1930 "Bankinnskudd skattetrekk", 1950 "Bankinnskudd
        // for skattetrekk" and 1901 "Kontanter" (cash) as four
        // unreconciled banks although no bank was configured at all.
        // A configured legacy skattetrekk bank stays listed for as
        // long as it is configured — including with historical
        // statements — because the 2026 removal of the
        // skattetrekkskonto requirement (Skatteetaten) abolishes the
        // mandate, not the accounts or their history. Cash (1900/
        // 1901/1905) can never appear: it is not a configured bank.
        // Round 9 (P1-B1/B2): attribution is by bank IDENTITY, not
        // by GL code alone. A statement belongs to a bank when it
        // is stamped with the bank's id, or — for legacy statements
        // imported before stamping existed — when a reviewer has
        // recorded an assignment for it. Round 9's read-time
        // sole-bank inference was REMOVED by the Round 9
        // Architecture remediation (§7): Work's audit showed the
        // same nil-ID statement rebinding A → neither → B as the
        // configuration changed, so attribution is never inferred
        // from the current configuration
        // (BankReconciliation.belongs takes the recorded
        // assignments explicitly). Each bank row also reports
        // sharesGLCode: two capable banks on one GL code can never
        // reconcile independently, and the overview must say so
        // instead of showing two banks quietly unreconciled.
        // The snapshot also carries the bank's type and its
        // statement-reconciliation capability (a payment service
        // such as Vipps, GL 1925, is configured data but never a
        // reconciliation bank), the persisted
        // hideFromReconciliation flag, and BOTH status facts the
        // overview needs: the last period actually reconciled
        // through (lastReconciledThrough; reconciledOn kept as its
        // alias) AND the newest still-pending statement
        // (hasPending/pendingThrough). Round 8B's single
        // "reconciled" value let a completed January statement hide
        // an unreconciled February statement entirely.
        let allBanks = state.company.effectiveBankAccounts
        let bankAccounts: [[String: Any]] = allBanks.map { bank in
            let code = bank.accountCode
            let own = state.bankStatements.filter { BankReconciliation.belongs($0, to: bank, among: allBanks, assignments: state.bankStatementAssignments) }
            let reconciled = own.filter { BankReconciliation.isReconciled($0, state: state) }.sorted { $0.end > $1.end }.first
            let pending = own.filter { !BankReconciliation.isReconciled($0, state: state) }.sorted { $0.end > $1.end }.first
            let ledgerName = state.accounts.first { $0.code == code }?.name
            return ["id": bank.id.uuidString, "code": code,
                    "accountCode": code,
                    "provider": bank.provider,
                    "name": bank.name.isEmpty ? (ledgerName ?? code) : bank.name,
                    "accountNumber": bank.accountNumber,
                    "iban": bank.iban ?? "",
                    "type": bank.type,
                    "sharesGLCode": bank.supportsBankStatementReconciliation && BankReconciliation.capableBanks(on: code, among: allBanks).count >= 2,
                    "supportsBankStatementReconciliation": bank.supportsBankStatementReconciliation,
                    "hideFromReconciliation": bank.hideFromReconciliation,
                    "reconciledOn": reconciled?.end as Any? ?? NSNull(),
                    "lastReconciledThrough": reconciled?.end as Any? ?? NSNull(),
                    "balance": reconciled?.closingBalanceOre.map { Double($0) / 100 } as Any? ?? NSNull(),
                    "hasStatement": !own.isEmpty,
                    "hasPending": pending != nil,
                    "pendingThrough": pending?.end as Any? ?? NSNull()]
        }
        let language=UserDefaults.standard.string(forKey:"miniRegnskapLanguage") ?? "nb"
        let profiles=store.companyProfiles.map{["id":$0.id.uuidString,"name":$0.name,"organizationNumber":$0.organizationNumber]}
        let archived=store.archivedCompanyProfiles.map{["id":$0.id.uuidString,"name":$0.name,"organizationNumber":$0.organizationNumber]}
        let sourceArchives = try store.companySourceArchives().map { record in
            ["id":record.id.uuidString,"name":record.originalName,"sourceSystem":record.sourceSystem,
             "importedAt":record.importedAt,"bytes":record.byteCount,
             "fileCount":record.entries.filter { !$0.hasSuffix("/") }.count] as [String:Any]
        }
        let transferPreview:Any=store.saftPreview.map{preview -> Any in
            let balances=preview.extractedOpeningBalances.filter{$0.amountOre != 0}
            let debit=balances.filter{$0.amountOre>0}.reduce(Int64(0)){$0+$1.amountOre}
            let credit=balances.filter{$0.amountOre<0}.reduce(Int64(0)){$0-$1.amountOre}
            let paymentAccounts=preview.accounts.filter{MigrationEngine.isImportedPaymentAccount($0.code)}
            return ["companyName":preview.companyName,"organizationNumber":preview.organizationNumber,
                    "fileName":store.saftPreviewFileName ?? "","version":preview.version,"softwareID":preview.softwareID,
                    "sourceSystem":store.saftPreviewSource ?? "","accountCount":preview.accounts.count,
                    "transactionCount":preview.sourceTransactionCount,"customerCount":preview.extractedCustomers.count,
                    "supplierCount":preview.extractedSuppliers.count,"lastTransactionDate":preview.transactionEndDate ?? "",
                    "suggestedDate":MigrationEngine.suggestedMigrationDate(for:preview),
                    "openingDebitOre":debit,"openingCreditOre":credit,
                    "invalidTransactionCount":preview.invalidTransactionCount,
                    "unbalancedTransactionCount":preview.unbalancedTransactionCount,
                    "missingAccountLineCount":preview.missingAccountLineCount,
                    "hasVATEntries":preview.extractedJournalEntries.contains(where:{!$0.vat.isEmpty}),
                    "unsupportedTaxCodes":preview.unsupportedTaxCodes,
                    "paymentAccounts":paymentAccounts.map{["code":$0.code,"name":$0.name]}] as [String:Any]
        } ?? NSNull()
        let chartOfAccounts = state.accounts.map {
            [
                "code": $0.code,
                "name": $0.name,
                "category": $0.category.rawValue,
                "payment": $0.payment,
                "businessForm": $0.businessForm?.rawValue as Any? ?? NSNull()
            ] as [String: Any]
        }
        let saldoReport = ReportingEngine.generateSaldobalanse(state: state, year: year)
        let accountBalances = Dictionary(uniqueKeysWithValues: saldoReport.rows.map { ($0.accountCode, Double($0.utgaendeBalanseOre) / 100) })
        let businessFormStr = state.company.selectedBusinessForm.rawValue
        let companyTypeStr = state.company.selectedBusinessForm == .asCompany ? "AS" : "ENK"
        let openItemsData = state.migratedOpenItems.map { [
            "id": $0.id.uuidString,
            "type": $0.type.rawValue,
            "partyName": $0.partyName,
            "partyOrgnr": $0.partyOrgnr,
            "invoiceNumber": $0.invoiceNumber,
            "invoiceDate": $0.invoiceDate,
            "dueDate": $0.dueDate,
            "originalAmount": Double($0.originalAmountOre) / 100,
            "remainingAmount": Double($0.remainingAmountOre) / 100,
            "settled": $0.settled
        ] as [String: Any] }
        let exportYears=Set(state.journal.compactMap{Int($0.date.prefix(4))} +
                            state.openingBalances.compactMap{Int($0.date.prefix(4))} +
                            state.documents.compactMap{Int($0.issuedOn.prefix(4))} + [year]).sorted()
        return ["interestSettings":["method": state.company.defaultInterestMethod?.rawValue ?? "automatic", "rates": LateInterestCalculator.verifiedRates.map { ["from": $0.effectiveFrom, "through": $0.effectiveThrough, "percent": Double($0.basisPoints) / 100, "source": $0.sourceURL] as [String: Any] }] as [String: Any], "companyProfiles":profiles,"archivedCompanyProfiles":archived,"saftPreview":transferPreview,"exportYears":exportYears,"sourceArchives":sourceArchives,"emailClients":InvoiceEmailComposer.clients,"sidebarWidth":UserDefaults.standard.object(forKey:"miniRegnskapSidebarWidth") as? Double ?? 296,"appearance":UserDefaults.standard.string(forKey:"miniRegnskapAppearance") ?? "system","theme":UserDefaults.standard.string(forKey:"miniRegnskapTheme") ?? "standard","profileID":store.activeCompanyProfileID?.uuidString ?? "local","companyName":state.company.name,"orgNumber":state.company.organizationNumber,"companyIndustry":state.company.industry ?? "","companyType":companyTypeStr,"businessForm":businessFormStr,"accountBalances":accountBalances,"companyDetails":["address":state.company.address,"postalCode":state.company.postalCode,"city":state.company.city,"email":state.company.email,"bankAccount":state.company.bankAccount,"bankAccounts":state.company.effectiveBankAccounts.map{["id":$0.id.uuidString,"type":$0.type,"provider":$0.provider,"name":$0.name,"accountNumber":$0.accountNumber,"accountCode":$0.accountCode,"iban":$0.iban ?? "","bic":$0.bic ?? "","isDefault":$0.isDefault,"hideFromReconciliation":$0.hideFromReconciliation]},"industry":state.company.industry ?? "","businessForm":businessFormStr,"companyType":companyTypeStr],"companyVATRegistered":state.vatSettings.enabled && state.vatSettings.registered,"currentYear":year,"currency":"NOK","language":language == "nb" ? "no":language,"demo":false,"financialData":["income":Double(income)/100,"expenses":Double(expenses)/100,"result":Double(income-expenses)/100],"transactions":transactions,"pendingActions":pending,"migratedOpenItems":openItemsData,"upcomingEvents":events,"monthlyData":monthly,"accounts":accounts,"chartOfAccounts":chartOfAccounts,"contactsData":contacts,"vatPeriods":vatPeriods,"duplicateDocuments":duplicateDocuments,"inboxFiles":inboxFiles,"editingSessions":editingSessions,"bankStatements":bankStatements,"bankAccounts":bankAccounts,"paymentAccounts":store.paymentAccounts().map{["code":$0.code,"name":$0.name]}]
    }
}
