import AppKit
import MiniRegnskapCore
import SwiftUI

/// One clear, keyboard-accessible target for recent vouchers and sales rows.
struct JournalShortcutRow: View {
    let entry: JournalEntry
    var amount: Int64? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: entry.source == .externalSale ? "arrow.down.doc" : "doc.text")
                    .foregroundStyle(AppPalette.accent).frame(width: 30, height: 30)
                    .background(AppPalette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.memo).font(AppTypography.body.weight(.medium)).lineLimit(1)
                    HStack(spacing: 4) {
                        Text("#\(String(entry.number)) ·")
                        AppDateText(value: entry.date)
                        Text("· \(sourceName(entry.source))")
                    }.font(AppTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let amount { Text(Money.format(amount)).font(AppTypography.body).monospacedDigit().fixedSize() }
                Image(systemName: "chevron.right").font(.caption.weight(.medium))
                    .foregroundStyle(hovering ? Color.accentColor : Color.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Color.accentColor.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Åpne bilaget for å se detaljer eller korrigere")
        .onHover { value in
            hovering = value
            if value { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .onDisappear { if hovering { NSCursor.arrow.set() } }
    }
}

/// Routes related journal records to their original business document, including payment undos.
struct JournalEntryDetail: View {
    @EnvironmentObject private var store: AppStore
    let entry: JournalEntry

    private var document: SalesDocument? {
        if [.invoice, .creditNote].contains(entry.source) {
            return store.state.documents.first { $0.id == entry.sourceID || $0.journalID == entry.id }
        }
        if [.payment, .paymentReversal].contains(entry.source),
           let payment = store.state.payments.first(where: { $0.id == entry.sourceID || $0.journalID == entry.id }) {
            return store.state.documents.first { $0.id == payment.invoiceID }
        }
        return store.state.documents.first { $0.journalID == entry.id }
    }

    var body: some View {
        Group {
            if let document { IssuedDocumentDetail(document: document) }
            else { JournalVoucherDetail(entry: entry) }
        }.frame(minWidth: 760, idealWidth: 860, minHeight: 560, idealHeight: 720)
    }
}

private struct JournalVoucherDetail: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    let entry: JournalEntry
    @State private var reverse = false
    @State private var paying = false
    @State private var paymentToReverse: PurchasePayment?
    @State private var confirmPaymentReversal = false

    private var purchase: PurchaseRecord? {
        if [.purchase, .purchaseReversal].contains(entry.source) {
            return store.state.purchases.first { $0.id == entry.sourceID || $0.journalID == entry.id }
        }
        if [.purchasePayment, .purchasePaymentReversal].contains(entry.source),
           let payment = store.state.purchasePayments.first(where: { $0.id == entry.sourceID || $0.journalID == entry.id }) {
            return store.state.purchases.first { $0.id == payment.purchaseID }
        }
        return store.state.purchases.first { $0.journalID == entry.id }
    }
    private var reversal: JournalEntry? { store.state.journal.first { $0.reversesID == entry.id } }

    private var debetTotalOre: Int64 {
        entry.postings.filter { $0.amountOre > 0 }.map(\.amountOre).reduce(0, +)
    }

    private var kreditTotalOre: Int64 {
        entry.postings.filter { $0.amountOre < 0 }.map { -$0.amountOre }.reduce(0, +)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.memo)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.primary)
                            HStack(spacing: 8) {
                                Text("Bilag #\(entry.number)")
                                    .font(AppTypography.caption.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(AppPalette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                                    .foregroundStyle(AppPalette.accent)
                                HStack(spacing: 4) {
                                    Image(systemName: "calendar")
                                    AppDateText(value: entry.date)
                                }
                                .font(AppTypography.caption)
                                .foregroundStyle(.secondary)
                                Text("· \(sourceName(entry.source))")
                                    .font(AppTypography.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    if !entry.reference.isEmpty {
                        Text("Referanse: \(entry.reference)")
                            .font(AppTypography.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(18)
                .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))

                // Posteringer / Entries Card
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Konto og beskrivelse")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Debet")
                            .frame(width: 120, alignment: .trailing)
                        Text("Kredit")
                            .frame(width: 120, alignment: .trailing)
                    }
                    .font(AppTypography.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(AppSurface.quiet.opacity(0.5))

                    Divider()

                    ForEach(Array(entry.postings.enumerated()), id: \.offset) { index, posting in
                        VStack(spacing: 0) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.accountName(posting.account))
                                        .font(AppTypography.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .textSelection(.enabled)
                                    Text("Konto \(posting.account)")
                                        .font(AppTypography.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                if posting.amountOre >= 0 {
                                    Text(Money.format(posting.amountOre))
                                        .monospacedDigit()
                                        .font(AppTypography.body.weight(.semibold))
                                        .foregroundStyle(AppPalette.accent)
                                        .frame(width: 120, alignment: .trailing)
                                    Text("—")
                                        .font(AppTypography.caption)
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 120, alignment: .trailing)
                                } else {
                                    Text("—")
                                        .font(AppTypography.caption)
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 120, alignment: .trailing)
                                    Text(Money.format(-posting.amountOre))
                                        .monospacedDigit()
                                        .font(AppTypography.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .frame(width: 120, alignment: .trailing)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if index < entry.postings.count - 1 {
                                Divider().opacity(0.6)
                            }
                        }
                    }

                    Divider()

                    // Balance / Totals Row
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: debetTotalOre == kreditTotalOre ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(debetTotalOre == kreditTotalOre ? Color.green : Color.orange)
                            Text(debetTotalOre == kreditTotalOre ? "Balansert bilag" : "Ubalanse i bilaget")
                                .font(AppTypography.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(Money.format(debetTotalOre))
                            .monospacedDigit()
                            .font(AppTypography.body.weight(.bold))
                            .frame(width: 120, alignment: .trailing)

                        Text(Money.format(kreditTotalOre))
                            .monospacedDigit()
                            .font(AppTypography.body.weight(.bold))
                            .frame(width: 120, alignment: .trailing)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(AppSurface.quiet.opacity(0.3))
                }
                .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))

                // Attachments Card (if any)
                if !entry.attachmentPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Vedlagte dokumenter", systemImage: "paperclip")
                            .font(AppTypography.body.weight(.semibold))
                        HStack(spacing: 8) {
                            ForEach(entry.attachmentPaths, id: \.self) { path in
                                Button {
                                    store.openAttachment(path)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "doc.fill")
                                        Text(store.attachmentDisplayName(path))
                                        Image(systemName: "arrow.up.right")
                                            .font(.caption2)
                                    }
                                    .font(AppTypography.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(AppSurface.quiet, in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))
                }

                if let purchase {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(purchase.supplierName).font(AppTypography.rowTitle)
                                Text("Faktura \(purchase.invoiceNumber)").font(AppTypography.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 8) {
                                Button("Korriger kjøp") { openCorrection(purchase) }
                                    .disabled(!PurchaseEngine.canCorrect(purchase, in: store.state))
                                if PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state) > 0 {
                                    Button("Registrer betaling …") { paying = true }
                                }
                            }
                        }
                        if !store.state.purchasePayments.filter({ $0.purchaseID == purchase.id }).isEmpty {
                            Divider()
                            ForEach(store.state.purchasePayments.filter { $0.purchaseID == purchase.id }) { payment in
                                HStack {
                                    AppDateText(value: payment.date)
                                    Text(store.accountName(payment.account)).foregroundStyle(.secondary)
                                    Spacer()
                                    Text(Money.format(payment.amountOre)).monospacedDigit()
                                    if PurchaseEngine.isReversed(payment, in: store.state) {
                                        Text("Angret").font(AppTypography.caption).foregroundStyle(.secondary)
                                    } else {
                                        Button("Angre betaling", role: .destructive) {
                                            paymentToReverse = payment
                                            confirmPaymentReversal = true
                                        }.disabled((try? VATEngine.requireOpen(date: payment.date, state: store.state)) == nil)
                                    }
                                }.font(AppTypography.body)
                            }
                        }
                    }
                    .padding(16)
                    .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))
                }

                if [.manual, .externalSale].contains(entry.source) && reversal == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Korriger / angre bilaget …") { reverse = true }
                            .disabled((try? VATEngine.requireOpen(date: entry.date, state: store.state)) == nil)
                        Text("Den opprinnelige føringen beholdes i historikken. Tilbakefør feilføringen før du registrerer riktige opplysninger.")
                            .font(AppTypography.caption).foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 14))
                }

                if let reversal {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .foregroundStyle(.orange)
                        Text("Tilbakeført med bilag #\(reversal.number)")
                            .font(AppTypography.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppSurface.card, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(20)
        }
        .sheet(isPresented: $reverse) { ReverseEntryEditor(entry: entry) }
        .sheet(isPresented: $paying) { if let purchase { PurchasePaymentEditor(purchase: purchase) } }
        .confirmationDialog("Angre registrert betaling?", isPresented: $confirmPaymentReversal, titleVisibility: .visible) {
            Button("Angre betaling", role: .destructive) {
                guard let payment = paymentToReverse else { return }
                _ = store.perform { _ = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Feilregistrert betaling", in: &$0) }
                paymentToReverse = nil
            }
        } message: { Text("Betalingen tilbakeføres på den opprinnelige betalingsdatoen. Historikken beholdes.") }
    }

    private func openCorrection(_ purchase: PurchaseRecord) {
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
        store.preparePurchaseDraftWindow(draft)
        openWindow(id: "purchase-editor", value: draft.id)
    }
}
