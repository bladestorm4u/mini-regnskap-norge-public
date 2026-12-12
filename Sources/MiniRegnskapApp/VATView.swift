import AppKit
import MiniRegnskapCore
import SwiftUI

private let officialVATURL = URL(string: "https://www.skatteetaten.no/bedrift-og-organisasjon/avgifter/mva/mva-melding/")!

struct VATView: View {
    @EnvironmentObject private var store: AppStore
    @State private var term = 1
    init(initialTerm: Int = 1) { _term = State(initialValue: initialTerm) }
    @State private var checkedDocuments = false
    @State private var checkedBank = false
    @State private var checkedTax = false
    @State private var showApprove = false
    @State private var showSubmission = false
    @State private var showReopen = false
    @State private var movementKind: VATMovementKind?
    @State private var showComplete = false
    @State private var showReopenFollowUp = false
    @State private var followUpReason = ""
    @State private var reason = ""

    private var period: VATPeriod { VATPeriod(year: store.selectedYear, term: term) }
    private var settlement: VATSettlement? { store.state.vatSettlements.first { $0.period == period } }
    private var liveReport: VATReport? { try? VATEngine.report(period: period, state: store.state) }
    private var reviewedReportMatchesLive: Bool {
        guard let frozen = settlement?.frozenReport, let live = liveReport,
              !VATEngine.interpretationRequiresReview(frozen: frozen) else { return false }
        return frozen.period == live.period && frozen.rows == live.rows && frozen.payableOre == live.payableOre &&
            frozen.issues == live.issues && frozen.sourceJournalIDs == live.sourceJournalIDs
    }
    private var report: VATReport? { (status == .approved || status == .submittedExternal) ? settlement?.frozenReport : liveReport }
    private var status: VATStatus { settlement?.status ?? .draft }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    SectionTitle(title: "MVA-oppgjør", subtitle: "Kontroller, godkjenn internt og dokumenter manuell levering.")
                    YearPicker()
                }
                HStack {
                    Picker("Periode", selection: $term) {
                        ForEach(1...6, id: \.self) { value in Text("Termin \(value)").tag(value) }
                        if store.state.vatSettings.annualReportingAllowed { Text("Årstermin").tag(0) }
                    }.frame(width: 240)
                    Spacer()
                    Text(LocalizedStringKey(statusTitle(status))).font(AppTypography.body.bold()).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                }
                AppDateRangeText(start: period.startDate, end: period.endDate).foregroundStyle(.secondary)
                if !store.state.vatSettings.registered {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Virksomheten er ikke registrert i Merverdiavgiftsregisteret", systemImage: "switch.2").font(AppTypography.rowTitle)
                            Text("Bekreft registrering under Firmainnstillinger hvis virksomheten er registrert. Ingen MVA beregnes før registrering og virkningsdato er lagt inn.")
                        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if !store.state.vatSettings.enabled {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("MVA-funksjoner er slått av", systemImage: "switch.2").font(AppTypography.rowTitle)
                            Text("Legg inn en gyldig registreringsdato under Firmainnstillinger og lagre. Da aktiveres MVA-funksjonene automatisk.")
                        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let report {
                    reportTable(report)
                    HStack {
                        Text(report.payableOre >= 0 ? "Netto MVA å betale" : "Netto MVA til gode").font(AppTypography.rowTitle)
                        Spacer()
                        Text(Money.format(report.payableOre)).font(.title2.bold()).monospacedDigit()
                    }.padding(18).background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
                    if !report.issues.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Label("Må avklares før godkjenning", systemImage: "exclamationmark.triangle").font(AppTypography.rowTitle)
                            ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in Text("• \(issue)") }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.38), in: RoundedRectangle(cornerRadius: 12))
                    }
                    HStack {
                        Button("Eksporter MVA-oversikt CSV …") { store.exportCSV(reportCSV(report), name: "MVA-\(period.id).csv") }
                        Button("Kopier tall") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(reportCSV(report), forType: .string) }
                    }
                } else {
                    Text("Velg et gyldig år og en tillatt periode. Årstermin krever bekreftet tillatelse i innstillingene.").foregroundStyle(.secondary)
                }
                if status == .draft || status == .reviewed {
                    GroupBox("Intern kontroll") {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle("Alle bilag og kreditnotaer for perioden er registrert og kontrollert", isOn: $checkedDocuments)
                            Toggle("Bank og betalinger er avstemt", isOn: $checkedBank)
                            Toggle("MVA-koder, satser og fradragsrett for perioden er kontrollert", isOn: $checkedTax)
                            Button(status == .reviewed ? "Kontroller tallene på nytt" : "Marker kontrollert") {
                                _ = store.perform { _ = try VATEngine.review(period: period, state: &$0) }
                            }.disabled(!checkedDocuments || !checkedBank || !checkedTax || report == nil)
                        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let settlement, !settlement.history.isEmpty {
                    DisclosureGroup("Kontrollhistorikk · \(settlement.history.count) hendelser") {
                        ForEach(settlement.history) { event in
                            HStack(alignment: .top) {
                                AppDateText(value: event.date).frame(width: 125, alignment: .leading)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(LocalizedStringKey(auditTitle(event.action))).font(AppTypography.body.bold())
                                    if !event.note.isEmpty { Text(event.note).font(AppTypography.caption).foregroundStyle(.secondary) }
                                    if let snapshot = event.report { Text("Netto MVA: \(Money.format(snapshot.payableOre)) · \(snapshot.sourceJournalIDs.count) bilag").font(AppTypography.caption) }
                                }
                                Spacer()
                            }.padding(.vertical, 6)
                        }
                    }
                }
                if status == .reviewed {
                    if !reviewedReportMatchesLive {
                        Label("Tallene er endret etter kontrollen. Kontroller på nytt før godkjenning.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Label("Kontrollen er lagret. Godkjenning låser perioden mot nye føringer.", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    Button("Godkjenn internt …") { showApprove = true }.buttonStyle(.borderedProminent)
                }
                if status == .approved || status == .submittedExternal {
                    if status == .approved {
                        manualInstructions
                        HStack {
                            Button("Registrer manuell levering …") { showSubmission = true }.buttonStyle(.borderedProminent)
                            Button("Åpne godkjent periode igjen …") { showReopen = true }
                        }
                    } else if let saved = settlement {
                        GroupBox("Registrert som levert utenfor appen") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Referanse: \(saved.externalReference)").textSelection(.enabled)
                                if let date = saved.submittedOn {
                                    HStack(spacing: 5) { Text("Levert:"); AppDateText(value: date) }
                                }
                                if !saved.receiptPath.isEmpty { Button("Åpne lagret kvittering") { store.openAttachment(saved.receiptPath) } }
                                Text("Opplysningen er registrert av brukeren. Appen har ingen bekreftelse fra Skatteetaten og låser denne perioden. Korrigering etter levering støttes ikke i MVP.").font(AppTypography.body).foregroundStyle(.secondary)
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        settlementFollowUp(saved)
                    }
                }
                Divider()
                Text("MVP støtter innenlandske kjøp og salg med 25 %, 15 % og 12 %. Import, omvendt avgiftsplikt, nullsats, unntatt og særordninger krever annen behandling. Ingen MVA på en inntekt er en uavklart klassifisering når MVA er aktivert, og blokkerer kontrollen.").font(AppTypography.body).foregroundStyle(.secondary)
                Link("Kontroller gjeldende satser og regler hos Skatteetaten", destination: URL(string: "https://www.skatteetaten.no/satser/merverdiavgift/")!)
            }.padding(28)
        }
        .onChange(of: term) { _, _ in resetChecks() }
        .onChange(of: store.selectedYear) { _, _ in resetChecks() }
        .confirmationDialog("Godkjenn \(period.label) internt?", isPresented: $showApprove, titleVisibility: .visible) {
            Button("Godkjenn og lås perioden") { _ = store.perform { _ = try VATEngine.approve(period: period, state: &$0) } }
            Button("Avbryt", role: .cancel) {}
        } message: { Text("Tallene fryses lokalt. Dette sender ingen melding til Skatteetaten.") }
        .sheet(isPresented: $showSubmission) { VATSubmissionEditor(period: period) }
        .sheet(item: $movementKind) { kind in VATMovementEditor(period: period, kind: kind) }
        .confirmationDialog("Marker MVA-oppgjøret som fullført?", isPresented: $showComplete, titleVisibility: .visible) {
            Button("Ja, oppgjøret er avstemt") { _ = store.perform { try VATEngine.markComplete(period: period, on: DateOnly.today, state: &$0) } }
            Button("Avbryt", role: .cancel) {}
        } message: { Text("Bruk dette bare når MVA-meldingen er levert og hele MVA-beløpet er betalt eller mottatt. Appen registrerer ingen ny betaling når du krysser av.") }
        .sheet(isPresented: $showReopenFollowUp) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Åpne MVA-oppfølging igjen").font(.title2.bold())
                Text("Bruk dette hvis det kom et nytt krav eller en betaling etter fullføring. Tidligere bilag beholdes.")
                TextField("Hvorfor åpnes den igjen?", text: $followUpReason).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Avbryt") { showReopenFollowUp = false }
                    Spacer()
                    Button("Åpne igjen") {
                        if store.perform({ try VATEngine.reopenFollowUp(period: period, on: DateOnly.today, reason: followUpReason, state: &$0) }) {
                            showReopenFollowUp = false; followUpReason = ""
                        }
                    }.disabled(followUpReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(28).frame(width: 550)
        }
        .sheet(isPresented: $showReopen) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Åpne godkjent periode igjen").font(.title2.bold())
                Text("Den interne godkjenningen oppheves. Perioden må kontrolleres og godkjennes på nytt.")
                TextField("Begrunnelse", text: $reason).textFieldStyle(.roundedBorder)
                HStack { Button("Avbryt") { showReopen = false }; Spacer(); Button("Åpne perioden") {
                    if store.perform({ try VATEngine.reopenApproved(period: period, reason: reason, state: &$0) }) { showReopen = false; resetChecks(); reason = "" }
                }.disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }.padding(28).frame(width: 550)
        }
    }

    private var manualInstructions: some View {
        GroupBox("Manuell levering hos Skatteetaten") {
            VStack(alignment: .leading, spacing: 12) {
                Text("1. Åpne den offisielle siden og velg «Levere mva-melding». Logg inn med riktig tilgang for firmaet.")
                Text("2. Velg firma og riktig år/periode. Legg til de aktuelle MVA-kodene og bruk den godkjente oversikten over. Utgående grunnlag vises ekskl. MVA. Inngående MVA vises med minus som fradrag; følg fortegnene og feltene i portalen.")
                Text("3. Kontroller alle beløp og lever selv i portalen. Lagre kvitteringen på Macen.")
                Text("4. Registrer leveringsdato, referanse og kvittering her. Godkjent internt betyr ikke levert.")
                Link("Åpne Skatteetatens offisielle MVA-side ↗", destination: officialVATURL).font(AppTypography.rowTitle)
            }.font(AppTypography.body).padding(10).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func settlementFollowUp(_ saved: VATSettlement) -> some View {
        let remaining = (try? VATEngine.remainingOre(for: saved)) ?? 0
        return GroupBox("Betaling og ferdigstilling") {
            VStack(alignment: .leading, spacing: 14) {
                Text("MVA-beløpet ble bokført på konto 2740 ved intern godkjenning. Registrer bankbevegelsen her etter at den faktisk er betalt eller mottatt. Renter og gebyrer føres separat.")
                    .foregroundStyle(.secondary)
                HStack {
                    Text(saved.frozenReport?.payableOre ?? 0 < 0 ? "Til gode" : "Å betale").font(AppTypography.rowTitle)
                    Spacer()
                    Text(Money.format(abs(saved.frozenReport?.payableOre ?? 0))).monospacedDigit()
                }
                ForEach(saved.movements) { movement in
                    HStack {
                        Label(movement.kind.label, systemImage: movement.kind == .refund ? "arrow.down.left" : "arrow.up.right")
                        AppDateText(value: movement.date).foregroundStyle(.secondary)
                        Spacer()
                        Text(Money.format(movement.amountOre)).monospacedDigit()
                        if let entry = store.state.journal.first(where: { $0.id == movement.journalID }) {
                            Text("#\(entry.number)").foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Text("Gjenstår").font(AppTypography.rowTitle)
                    Spacer()
                    Text(Money.format(remaining)).font(AppTypography.rowTitle).monospacedDigit()
                }
                if saved.completedOn == nil {
                    HStack {
                        if remaining > 0 {
                            Button(saved.frozenReport?.payableOre ?? 0 < 0 ? "Registrer mottatt MVA …" : "Registrer betaling …") {
                                movementKind = saved.frozenReport?.payableOre ?? 0 < 0 ? .refund : .payment
                            }.buttonStyle(.borderedProminent)
                        }
                        Button("Registrer rente …") { movementKind = .interest }
                        Button("Registrer gebyr …") { movementKind = .fee }
                    }
                    Button { showComplete = true } label: {
                        Label("Marker oppgjøret som fullført", systemImage: "square")
                    }.disabled(remaining != 0)
                    Text(remaining == 0 ? "Kontroller bank og kvittering før du markerer fullført." : "Fullføring blir tilgjengelig når gjenstående MVA er null.")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                } else {
                    Label("Fullført og avstemt \(saved.completedOn ?? "")", systemImage: "checkmark.square.fill")
                        .foregroundStyle(.green).font(AppTypography.rowTitle)
                    Button("Åpne oppfølging igjen …") { showReopenFollowUp = true }
                }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func reportTable(_ report: VATReport) -> some View {
        VStack(spacing: 0) {
            HStack { Text("Kode / behandling").frame(maxWidth: .infinity, alignment: .leading); Text("Grunnlag uten MVA").frame(width: 170, alignment: .trailing); Text("MVA med fortegn").frame(width: 160, alignment: .trailing) }.font(AppTypography.caption.bold()).padding(14).background(.quaternary)
            ForEach(Array(report.rows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(LocalizedStringKey(codeTitle(row.code))).frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.baseOre.map(Money.format) ?? "—").frame(width: 170, alignment: .trailing)
                    Text(Money.format(row.taxOre)).frame(width: 160, alignment: .trailing)
                }.monospacedDigit().padding(14)
                Divider()
            }
            if report.rows.isEmpty { Text("Ingen støttede MVA-poster i perioden.").foregroundStyle(.secondary).padding(24) }
        }.background(.background, in: RoundedRectangle(cornerRadius: 12)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func resetChecks() { checkedDocuments = false; checkedBank = false; checkedTax = false }
    private func reportCSV(_ report: VATReport) -> String {
        var rows = ["\u{FEFF}Periode;Status;Kode;Grunnlag NOK (kun utgående);MVA NOK med fortegn"]
        for row in report.rows { rows.append("\(period.id);\(status.rawValue);\(officialCode(row.code));\(row.baseOre.map(AppStore.moneyInput) ?? "");\(AppStore.moneyInput(row.taxOre))") }
        rows.append("\(period.id);\(status.rawValue);NETTO;;\(AppStore.moneyInput(report.payableOre))")
        return rows.joined(separator: "\r\n") + "\r\n"
    }
}

private struct VATMovementEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let period: VATPeriod
    let kind: VATMovementKind
    @State private var date = DateOnly.today
    @State private var amount = ""
    @State private var account = "1920"
    @State private var costAccount = "8150"
    @State private var reference = ""
    @State private var attachments: [String] = []
    @State private var confirmed = false
    private var remaining: Int64 {
        guard let settlement = store.state.vatSettlements.first(where: { $0.period == period }) else { return 0 }
        return (try? VATEngine.remainingOre(for: settlement)) ?? 0
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(kind.label).font(.title2.bold())
            Text("Før bare en faktisk bankbevegelse. Dette lager et bilag i regnskapet; det sender ingenting til Skatteetaten.")
                .foregroundStyle(.secondary)
            if kind == .payment || kind == .refund { Text("MVA som gjenstår: \(Money.format(remaining))") }
            DateEntry(title: "Dato på bankbevegelsen", value: $date)
            TextField("Beløp i NOK", text: $amount).textFieldStyle(.roundedBorder)
            AccountSearchField(title: kind == .refund ? "Mottatt på" : "Betalt fra", selection: $account,
                               accounts: store.paymentAccounts(), bankAccount: store.state.company.bankAccount,
                               companyName: store.state.company.name)
            if kind == .interest || kind == .fee {
                AccountSearchField(title: "Kostnadskonto", selection: $costAccount,
                                   accounts: store.state.accounts.filter { $0.category == .expense },
                                   bankAccount: store.state.company.bankAccount, companyName: store.state.company.name)
            }
            TextField("KID eller referanse på bankutskriften", text: $reference).textFieldStyle(.roundedBorder)
            Button("Legg ved betalingsdokument …") { attachments.append(contentsOf: store.importAttachments()) }
            ForEach(attachments, id: \.self) { path in Text(store.attachmentDisplayName(path)).font(AppTypography.caption) }
            if kind == .interest || kind == .fee {
                Text("Kontroller kostnadskontoen mot kravet og bankutskriften. Appen beregner ikke renter eller gebyrer automatisk.")
                    .font(AppTypography.caption).foregroundStyle(.secondary)
            }
            Toggle("Jeg har kontrollert beløp, dato og konto mot bankutskriften", isOn: $confirmed)
            HStack {
                Button("Avbryt") { dismiss() }
                Spacer()
                Button("Bokfør bankbevegelsen") {
                    if store.perform({ _ = try VATEngine.registerMovement(period: period, kind: kind, on: date,
                                                                          amountOre: Money.parse(amount), paymentAccount: account,
                                                                          costAccount: (kind == .interest || kind == .fee) ? costAccount : nil,
                                                                          reference: reference, attachmentPaths: attachments, state: &$0) }) { dismiss() }
                }.buttonStyle(.borderedProminent).disabled(!confirmed || amount.isEmpty || reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(28).frame(width: 620).onAppear { costAccount = kind == .interest ? "8150" : "7790" }
    }
}

private struct VATSubmissionEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let period: VATPeriod
    @State private var date = DateOnly.today
    @State private var reference = ""
    @State private var receipt: String?
    @State private var confirmed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Registrer manuell levering").font(.title2.bold())
            Text("Bruk dette først etter at du selv har levert \(period.label) på Skatteetaten. Appen sender ingen data og sjekker ikke mottaksstatus.").foregroundStyle(.secondary)
            DateEntry(title: "Leveringsdato", value: $date)
            TextField("Referanse fra kvitteringen", text: $reference).textFieldStyle(.roundedBorder)
            Button(receipt == nil ? "Legg ved kvittering (PDF/bilde) …" : "Velg en annen kvittering …") { receipt = store.importAttachments().first ?? receipt }
            if let receipt { Text(store.attachmentDisplayName(receipt)).font(AppTypography.caption).foregroundStyle(.secondary) }
            Toggle("Jeg har levert manuelt og kontrollert at kvitteringen gjelder denne perioden", isOn: $confirmed)
            HStack {
                Button("Avbryt") { dismiss() }
                Spacer()
                Button("Lagre som levert utenfor appen") {
                    guard let receipt else { return }
                    if store.perform({ try VATEngine.markSubmitted(period: period, on: date, externalReference: reference, receiptPath: receipt, state: &$0) }) { dismiss() }
                }.buttonStyle(.borderedProminent).disabled(!confirmed || receipt == nil || reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(28).frame(width: 640)
    }
}

private func officialCode(_ code: VATCode) -> String {
    switch code { case .none: return ""; case .output25: return "3"; case .output15: return "31"; case .output12: return "33"; case .input25: return "1"; case .input15: return "11"; case .input12: return "13" }
}
private func codeTitle(_ code: VATCode) -> String {
    switch code {
    case .none: return "Ingen MVA-behandling"
    case .output25: return "3 · Utgående 25 %"
    case .output15: return "31 · Utgående 15 %"
    case .output12: return "33 · Utgående 12 %"
    case .input25: return "1 · Inngående 25 %"
    case .input15: return "11 · Inngående 15 %"
    case .input12: return "13 · Inngående 12 %"
    }
}
private func statusTitle(_ status: VATStatus) -> String {
    switch status { case .draft: return "Utkast"; case .reviewed: return "Kontrollert"; case .approved: return "Godkjent internt · ikke levert"; case .submittedExternal: return "Levert utenfor appen · brukerregistrert" }
}
private func auditTitle(_ action: String) -> String {
    switch action {
    case "reviewed": return "Kontrollert internt"
    case "approved": return "Godkjent internt"
    case "reopened": return "Godkjenning opphevet"
    case "submittedExternal": return "Manuell levering registrert"
    case "completed": return "Oppgjør fullført"
    case "followUpReopened": return "Oppfølging åpnet igjen"
    case VATMovementKind.payment.rawValue: return "MVA-betaling bokført"
    case VATMovementKind.refund.rawValue: return "MVA-refusjon bokført"
    case VATMovementKind.interest.rawValue: return "Rente bokført"
    case VATMovementKind.fee.rawValue: return "Gebyr bokført"
    default: return action
    }
}
