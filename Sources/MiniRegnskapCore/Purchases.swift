import Foundation

public struct ForeignPurchaseDetails: Codable, Equatable {
    public let currencyCode: String
    public let originalAmountMinor: Int64
    public let conversionDate: String
    public let conversionSource: String
    public let remoteService: Bool
    /// NOK per foreign currency unit, scaled by 10,000. Optional for older ledgers.
    public let exchangeRateTenThousandths: Int64?
    public init(currencyCode: String, originalAmountMinor: Int64, conversionDate: String,
                conversionSource: String, remoteService: Bool, exchangeRateTenThousandths: Int64? = nil) {
        self.currencyCode = currencyCode; self.originalAmountMinor = originalAmountMinor
        self.conversionDate = conversionDate; self.conversionSource = conversionSource
        self.remoteService = remoteService; self.exchangeRateTenThousandths = exchangeRateTenThousandths
    }
}

public struct ForeignPaymentDetails: Codable, Equatable {
    public let paidForeignMinor: Int64
    public let actualDebitOre: Int64
    public let bankFeeOre: Int64
    public init(paidForeignMinor: Int64, actualDebitOre: Int64, bankFeeOre: Int64 = 0) {
        self.paidForeignMinor = paidForeignMinor; self.actualDebitOre = actualDebitOre; self.bankFeeOre = bankFeeOre
    }
}

public struct PurchaseLine: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var description = ""
    public var expenseAccount = "4000"
    public var grossOre: Int64 = 0
    /// Original-currency line amount, present for new foreign-currency purchases.
    public var foreignGrossMinor: Int64?
    public var taxCode: VATCode = .none
    public init() {}
}

public struct PurchaseDraft: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var createdAt: String?
    /// Set only when this draft is correcting an unpaid, already-booked purchase.
    public var correctsPurchaseID: UUID?
    public var supplierName = ""
    public var supplierOrganizationNumber = ""
    public var invoiceNumber = ""
    public var invoiceDate = DateOnly.today
    public var dueDate = DateOnly.addDays(14, to: DateOnly.today)
    public var isCashPurchase = false
    public var paid = false
    public var paymentDate = DateOnly.today
    public var paymentAccount = "1920"
    public var foreignDetails: ForeignPurchaseDetails?
    public var foreignPayment: ForeignPaymentDetails?
    public var lines: [PurchaseLine] = [PurchaseLine()]
    public var attachmentPaths: [String] = []
    public init() {}
}

public struct PurchaseRecord: Codable, Equatable, Identifiable {
    public let id: UUID
    public let createdAt: String?
    public let supplierName: String
    public let supplierOrganizationNumber: String
    public let invoiceNumber: String
    public let invoiceDate: String
    public let dueDate: String
    public let isCashPurchase: Bool
    public let lines: [PurchaseLine]
    public let attachmentPaths: [String]
    public let journalID: UUID
    public let foreignDetails: ForeignPurchaseDetails?
    public var totalOre: Int64 { Money.safeSum(lines.map(\.grossOre)) }

    public init(id: UUID, supplierName: String, supplierOrganizationNumber: String, invoiceNumber: String,
                invoiceDate: String, dueDate: String, isCashPurchase: Bool, lines: [PurchaseLine],
                attachmentPaths: [String], journalID: UUID, foreignDetails: ForeignPurchaseDetails? = nil, createdAt: String? = nil) {
        self.createdAt = createdAt
        self.id = id; self.supplierName = supplierName; self.supplierOrganizationNumber = supplierOrganizationNumber
        self.invoiceNumber = invoiceNumber; self.invoiceDate = invoiceDate; self.dueDate = dueDate
        self.isCashPurchase = isCashPurchase; self.lines = lines; self.attachmentPaths = attachmentPaths; self.journalID = journalID
        self.foreignDetails = foreignDetails
    }
}

public struct PurchasePayment: Codable, Equatable, Identifiable {
    public let id: UUID
    public let purchaseID: UUID
    public let date: String
    public let amountOre: Int64
    public let account: String
    public let reference: String
    public let journalID: UUID
    public let foreignDetails: ForeignPaymentDetails?
    public let claimAllocations: [ClaimAllocation]
    public var bankAmountOre: Int64 { Money.safeSum([amountOre] + claimAllocations.map(\.amountOre)) }
    public init(id: UUID, purchaseID: UUID, date: String, amountOre: Int64, account: String,
                reference: String, journalID: UUID, foreignDetails: ForeignPaymentDetails? = nil,
                claimAllocations: [ClaimAllocation] = []) {
        self.id = id; self.purchaseID = purchaseID; self.date = date; self.amountOre = amountOre
        self.account = account; self.reference = reference; self.journalID = journalID; self.foreignDetails = foreignDetails
        self.claimAllocations = claimAllocations
    }
    private enum CodingKeys: String, CodingKey { case id, purchaseID, date, amountOre, account, reference, journalID, foreignDetails, claimAllocations }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), purchaseID: try c.decode(UUID.self, forKey: .purchaseID),
                  date: try c.decode(String.self, forKey: .date), amountOre: try c.decode(Int64.self, forKey: .amountOre),
                  account: try c.decode(String.self, forKey: .account), reference: try c.decode(String.self, forKey: .reference),
                  journalID: try c.decode(UUID.self, forKey: .journalID),
                  foreignDetails: try c.decodeIfPresent(ForeignPaymentDetails.self, forKey: .foreignDetails),
                  claimAllocations: try c.decodeIfPresent([ClaimAllocation].self, forKey: .claimAllocations) ?? [])
    }
}

/// An append-only counter-entry that cancels a mistakenly registered supplier payment.
public struct PurchasePaymentReversal: Codable, Equatable, Identifiable {
    public let id: UUID
    public let paymentID: UUID
    public let date: String
    public let reason: String
    public let journalID: UUID
    public init(id: UUID = UUID(), paymentID: UUID, date: String, reason: String, journalID: UUID) {
        self.id = id; self.paymentID = paymentID; self.date = date; self.reason = reason; self.journalID = journalID
    }
}

public enum PurchaseEngine {
    public static func possibleDuplicate(of draft: PurchaseDraft, in state: LedgerState) -> PurchaseRecord? {
        let number = normalizedInvoiceNumber(draft.invoiceNumber)
        guard !number.isEmpty else { return nil }
        let organizationNumber = normalizedDigits(draft.supplierOrganizationNumber)
        let supplierName = normalizedSupplierName(draft.supplierName)
        return state.purchases.first { purchase in
            guard !isReversed(purchase, in: state) else { return false }
            guard normalizedInvoiceNumber(purchase.invoiceNumber) == number else { return false }
            let oldOrganizationNumber = normalizedDigits(purchase.supplierOrganizationNumber)
            if !organizationNumber.isEmpty && !oldOrganizationNumber.isEmpty {
                return organizationNumber == oldOrganizationNumber
            }
            return normalizedSupplierName(purchase.supplierName) == supplierName
        }
    }

    public static func isReversed(_ purchase: PurchaseRecord, in state: LedgerState) -> Bool {
        state.journal.contains { $0.source == .purchaseReversal && $0.reversesID == purchase.journalID }
    }

    public static func canCorrect(_ purchase: PurchaseRecord, in state: LedgerState) -> Bool {
        !purchase.isCashPurchase &&
            !state.purchasePayments.contains(where: { $0.purchaseID == purchase.id && !isReversed($0, in: state) }) &&
            !state.supplementaryClaims.contains(where: { $0.side == .purchase && $0.obligationID == purchase.id && !SupplementaryClaimEngine.isReversed($0, state: state) }) &&
            NonCashSettlementEngine.activeForPurchase(purchase.id, in: state).isEmpty &&
            !isReversed(purchase, in: state)
    }

    public static func canCancel(_ purchase: PurchaseRecord, in state: LedgerState) -> Bool {
        !state.purchasePayments.contains(where: { $0.purchaseID == purchase.id && !isReversed($0, in: state) }) &&
            !state.supplementaryClaims.contains(where: { $0.side == .purchase && $0.obligationID == purchase.id && !SupplementaryClaimEngine.isReversed($0, state: state) }) &&
            NonCashSettlementEngine.activeForPurchase(purchase.id, in: state).isEmpty &&
            !isReversed(purchase, in: state)
    }

    public static func isReversed(_ payment: PurchasePayment, in state: LedgerState) -> Bool {
        state.purchasePaymentReversals.contains { $0.paymentID == payment.id }
    }

    private static func normalizedInvoiceNumber(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).joined().uppercased()
    }
    private static func normalizedSupplierName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nb_NO"))
    }
    private static func normalizedDigits(_ value: String) -> String {
        String(value.filter(\.isNumber))
    }

    public static func saveDraft(_ draft: PurchaseDraft, in state: inout LedgerState) throws {
        guard DateOnly.isValid(draft.invoiceDate), DateOnly.isValid(draft.dueDate),
              DateOnly.isValid(draft.paymentDate), Set(draft.lines.map(\.id)).count == draft.lines.count else {
            throw LedgerError("Kjøpsutkastet inneholder ugyldige datoer eller linjer.")
        }
        for path in draft.attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        var stored = draft
        if let index = state.purchaseDrafts.firstIndex(where: { $0.id == draft.id }) {
            stored.createdAt = state.purchaseDrafts[index].createdAt
            state.purchaseDrafts[index] = stored
        } else {
            stored.createdAt = ISO8601DateFormatter().string(from: Date())
            state.purchaseDrafts.append(stored)
        }
    }

    @discardableResult public static func post(_ draft: PurchaseDraft, allowDuplicate: Bool = false, in state: inout LedgerState) throws -> PurchaseRecord {
        if let originalID = draft.correctsPurchaseID {
            return try correct(draft, purchaseID: originalID, in: &state)
        }
        guard !draft.supplierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              DateOnly.isValid(draft.invoiceDate), DateOnly.isValid(draft.dueDate),
              draft.dueDate >= draft.invoiceDate, !draft.lines.isEmpty, !draft.attachmentPaths.isEmpty else {
            throw LedgerError("Fyll ut leverandør, datoer, beløp og legg ved kjøpsdokumentasjon før bokføring.")
        }
        guard !draft.isCashPurchase || draft.paid else { throw LedgerError("Kontantkjøp må markeres som betalt.") }
        if let foreign = draft.foreignDetails {
            try validateForeign(foreign)
            guard !foreign.remoteService else {
                throw LedgerError("Utenlandske nettjenester, som ChatGPT, trenger egen MVA-behandling. Lagre utkastet; denne typen kan ikke bokføres med innenlandsk MVA-kode ennå.")
            }
            guard draft.lines.allSatisfy({ $0.taxCode == .none }) else {
                throw LedgerError("Ikke bruk innenlandsk inngående MVA på en utenlandsk faktura.")
            }
        }
        if !draft.supplierOrganizationNumber.isEmpty {
            guard LedgerEngine.organizationNumberIsValid(draft.supplierOrganizationNumber) else { throw LedgerError("Leverandørens organisasjonsnummer er ugyldig.") }
        }
        if !allowDuplicate, possibleDuplicate(of: draft, in: state) != nil {
            throw LedgerError("En faktura fra denne leverandøren med samme fakturanummer finnes allerede. Kontroller før du fortsetter.")
        }
        guard !state.purchases.contains(where: { $0.id == draft.id }) else { throw LedgerError("Kjøpet er allerede bokført.") }
        try VATEngine.requireOpen(date: draft.invoiceDate, state: state)
        for path in draft.attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        let record = PurchaseRecord(id: draft.id, supplierName: draft.supplierName.trimmingCharacters(in: .whitespacesAndNewlines),
            supplierOrganizationNumber: draft.supplierOrganizationNumber, invoiceNumber: draft.invoiceNumber,
            invoiceDate: draft.invoiceDate, dueDate: draft.dueDate, isCashPurchase: draft.isCashPurchase,
            lines: draft.lines, attachmentPaths: draft.attachmentPaths, journalID: UUID(), foreignDetails: draft.foreignDetails,
            createdAt: state.purchaseDrafts.first(where: { $0.id == draft.id }).map { $0.createdAt } ?? ISO8601DateFormatter().string(from: Date()))
        try validateForeignLines(record)
        let (postings, vat) = try expectedPosting(for: record, state: state)
        if draft.paid {
            guard DateOnly.isValid(draft.paymentDate), draft.paymentDate >= record.invoiceDate,
                  state.accounts.contains(where: { $0.code == draft.paymentAccount && $0.category == .asset && $0.payment }) else {
                throw LedgerError("Kontroller betalingsdato og faktisk betalingskonto.")
            }
            try VATEngine.requireOpen(date: draft.paymentDate, state: state)
            _ = try paymentPostings(amountOre: record.totalOre, account: draft.paymentAccount,
                purchase: record, foreign: draft.foreignPayment)
            if let original = record.foreignDetails, let foreign = draft.foreignPayment {
                guard foreign.paidForeignMinor == original.originalAmountMinor else {
                    throw LedgerError("Hele fakturaen i utenlandsk valuta må være betalt når kjøpet markeres som oppgjort.")
                }
            }
        }
        guard state.nextVoucherNumber > 0 && state.nextVoucherNumber < (draft.paid ? Int.max - 1 : Int.max) else {
            throw LedgerError("Bilagsnummer er ikke tilgjengelig.")
        }
        let entry = JournalEntry(id: record.journalID, number: state.nextVoucherNumber, date: record.invoiceDate,
            memo: "Kjøp fra \(record.supplierName)", reference: record.invoiceNumber,
            postings: postings, attachmentPaths: record.attachmentPaths,
            source: .purchase, sourceID: record.id, vat: vat)
        state.purchases.append(record); state.journal.append(entry); state.nextVoucherNumber += 1
        if draft.paid {
            guard DateOnly.isValid(draft.paymentDate) else { throw LedgerError("Betalingsdatoen er ugyldig.") }
            _ = try recordPayment(purchaseID: record.id, on: draft.paymentDate, amountOre: record.totalOre,
                account: draft.paymentAccount, reference: draft.invoiceNumber,
                foreign: draft.foreignPayment, in: &state)
        }
        state.purchaseDrafts.removeAll { $0.id == draft.id }
        DocumentInboxEngine.complete(.purchase, draftID: draft.id, in: &state)
        return record
    }

    /// Keeps the original voucher in the append-only ledger, reverses it and posts the corrected
    /// purchase in one state change. Paid/cash purchases use a separate payment correction flow.
    @discardableResult public static func correct(_ draft: PurchaseDraft, purchaseID: UUID,
        in state: inout LedgerState) throws -> PurchaseRecord {
        guard let original = state.purchases.first(where: { $0.id == purchaseID }),
              canCorrect(original, in: state) else {
            throw LedgerError("Dette kjøpet kan ikke redigeres fordi det allerede er betalt eller korrigert. Betalinger må korrigeres separat.")
        }
        guard !draft.paid, !draft.isCashPurchase else {
            throw LedgerError("Lagre rettingen først. Registrer eventuell betaling etterpå.")
        }
        guard DateOnly.isValid(original.invoiceDate),
              !state.vatSettlements.contains(where: {
                  ($0.status == .approved || $0.status == .submittedExternal) && $0.period.contains(original.invoiceDate)
              }) else {
            throw LedgerError("Kjøpet tilhører en låst MVA-periode. Denne perioden støtter ikke retting av bokførte kjøp.")
        }
        guard let originalEntry = state.journal.first(where: { $0.id == original.journalID }),
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else {
            throw LedgerError("Det opprinnelige kjøpsbilaget mangler, eller bilagsnummer er ikke tilgjengelig.")
        }
        try VATEngine.requireOpen(date: original.invoiceDate, state: state)

        var candidate = state
        let reversal = try LedgerEngine.reversed(originalEntry, number: candidate.nextVoucherNumber,
            on: original.invoiceDate, reason: "Korrigert kjøpsregistrering", source: .purchaseReversal)
        candidate.journal.append(reversal)
        candidate.nextVoucherNumber += 1

        var correctedDraft = draft
        correctedDraft.correctsPurchaseID = nil
        correctedDraft.paid = false
        correctedDraft.isCashPurchase = false
        let corrected = try post(correctedDraft, allowDuplicate: true, in: &candidate)
        state = candidate
        return corrected
    }

    /// Keeps the original purchase and appends its exact counter-entry, so a mistaken purchase
    /// can be removed from the books without deleting its audit trail.
    @discardableResult public static func cancel(purchaseID: UUID, reason: String,
        in state: inout LedgerState) throws -> JournalEntry {
        guard let original = state.purchases.first(where: { $0.id == purchaseID }),
              canCancel(original, in: state),
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              DateOnly.isValid(original.invoiceDate),
              let originalEntry = state.journal.first(where: { $0.id == original.journalID && $0.source == .purchase }),
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else {
            throw LedgerError("Dette kjøpet kan ikke slettes. Angre eventuell aktiv betaling først.")
        }
        guard !state.vatSettlements.contains(where: {
            ($0.status == .approved || $0.status == .submittedExternal) && $0.period.contains(original.invoiceDate)
        }) else {
            throw LedgerError("Kjøpet tilhører en låst MVA-periode. Det kan ikke slettes i denne perioden.")
        }
        try VATEngine.requireOpen(date: original.invoiceDate, state: state)

        var candidate = state
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let reversal = try LedgerEngine.reversed(originalEntry, number: candidate.nextVoucherNumber,
            on: original.invoiceDate, reason: cleanReason, source: .purchaseReversal)
        candidate.journal.append(reversal)
        candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return reversal
    }

    public static func outstanding(purchaseID: UUID, in state: LedgerState, through: String? = nil) -> Int64 {
        guard let purchase = state.purchases.first(where: { $0.id == purchaseID }) else { return 0 }
        guard through == nil || purchase.invoiceDate <= through! else { return 0 }
        guard !isReversed(purchase, in: state) else { return 0 }
        let paid = state.purchasePayments.filter {
            $0.purchaseID == purchaseID &&
            (through == nil || $0.date <= through!) &&
            !isReversed($0, in: state)
        }.map(\.amountOre)
        let settled = NonCashSettlementEngine.activeForPurchase(purchaseID, in: state, through: through).map(\.amountOre)
        // Round 5 (R5-05B): booked FX revaluations are part of the
        // authoritative carrying amount. The Round 4 model kept them in
        // a side calculation (FXRevaluationEngine.carryingAmountOre),
        // so after revaluation + settlement at the revalued amount this
        // function returned −32 kr on a fully settled invoice while the
        // FX engine said 0. Only revaluations effective on or before
        // `through` count, so historical balances are never restated by
        // later valuations.
        let revaluations = state.fxRevaluations.filter {
            $0.purchaseID == purchaseID && (through == nil || $0.date <= through!)
        }.map(\.differenceOre)
        let unlinkedIDs = Set(state.openItemAllocationUnlinks.filter { through == nil || $0.effectiveDate <= through! }.map(\.allocationID))
        let allocations = state.openItemAllocations.filter { alloc in
            guard alloc.openItemKind == .purchase, alloc.openItemID == purchaseID,
                  !unlinkedIDs.contains(alloc.id),
                  (through == nil || alloc.effectiveDate <= through!) else { return false }
            guard let entry = state.journal.first(where: { $0.id == alloc.source.journalID }),
                  entry.postings.indices.contains(alloc.source.postingIndex) else { return false }
            let posting = entry.postings[alloc.source.postingIndex]
            return posting.account == "2400" && posting.amountOre > 0
        }.map(\.amountOre)
        return (try? Money.sum([purchase.totalOre, Money.sum(revaluations), -Money.sum(paid), -Money.sum(settled), -Money.sum(allocations)])) ?? 0
    }

    /// Reverses the payment on its original date so the payable and payment account return to
    /// their pre-payment balances. The original payment remains visible in the audit history.
    @discardableResult public static func reversePayment(paymentID: UUID, reason: String,
        in state: inout LedgerState) throws -> PurchasePaymentReversal {
        guard let payment = state.purchasePayments.first(where: { $0.id == paymentID }),
              !isReversed(payment, in: state),
              let purchase = state.purchases.first(where: { $0.id == payment.purchaseID }),
              let originalEntry = state.journal.first(where: { $0.id == payment.journalID }),
              originalEntry.source == .purchasePayment, originalEntry.sourceID == payment.id,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Betalingen kan ikke angres. Kontroller at den ikke allerede er angret.")
        }
        try VATEngine.requireOpen(date: payment.date, state: state)
        // Round 6 (R6-03/F-08): a booked FX revaluation of this
        // purchase was calculated on the foreign remainder AFTER this
        // payment. Reversing the payment would silently invalidate
        // the revaluation's basis — Work's probe paid 60 EUR, revalued
        // the remaining 40 EUR, then reversed the payment, leaving a
        // 100 EUR balance carrying a valuation made on 40 EUR, and the
        // state persisted. Fail closed (the directive's preferred
        // option): the reversal is rejected while a dependent
        // revaluation stands; historical valuations are never silently
        // recalculated.
        guard !state.fxRevaluations.contains(where: { $0.purchaseID == payment.purchaseID && $0.date >= payment.date }) else {
            throw LedgerError("Betalingen kan ikke angres: en valutarevaluering for kjøpet bygger på saldoen etter denne betalingen, og angringen ville ugyldiggjøre revalueringens grunnlag.")
        }
        guard state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else {
            throw LedgerError("Bilagsnummer er ikke tilgjengelig.")
        }

        var candidate = state
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = try LedgerEngine.reversed(originalEntry, number: candidate.nextVoucherNumber,
            on: payment.date, reason: cleanReason, source: .purchasePaymentReversal)
        let reversal = PurchasePaymentReversal(paymentID: payment.id, date: payment.date,
            reason: cleanReason, journalID: entry.id)
        candidate.purchasePaymentReversals.append(reversal)
        candidate.journal.append(entry)
        candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        _ = purchase
        return reversal
    }

    @discardableResult public static func recordPayment(purchaseID: UUID, on date: String, amountOre: Int64,
        account: String, reference: String = "", foreign: ForeignPaymentDetails? = nil,
        claimAllocations: [ClaimAllocation] = [],
        in state: inout LedgerState) throws -> PurchasePayment {
        guard let purchase = state.purchases.first(where: { $0.id == purchaseID }), DateOnly.isValid(date),
              date >= purchase.invoiceDate, amountOre >= 0, amountOre <= FXRevaluationEngine.carryingAmountOre(purchaseID: purchaseID, state: state),
              state.accounts.contains(where: { $0.code == account && $0.category == .asset && $0.payment }) else {
            throw LedgerError("Kontroller kjøp, betalingsdato, beløp og faktisk betalingskonto.")
        }
        // Round 5 (R5-05A): a payment may not be backdated before a
        // booked revaluation. The revaluation restated the liability as
        // of its date; inserting a settlement before it would silently
        // invalidate the revaluation's basis. Fail closed —
        // chronological replay of later events is not supported.
        if let latestRevaluation = state.fxRevaluations.filter({ $0.purchaseID == purchaseID }).map(\.date).max(),
           date < latestRevaluation {
            throw LedgerError("Betalingen kan ikke dateres før siste valutarevaluering (\(latestRevaluation)). Revalueringen bygger på den ubetalte saldoen per den datoen.")
        }
        // Round 9 Architecture (§6): a payment on a purchase whose
        // carrying amount rests on an UNREVIEWED legacy revaluation
        // is a dependent posting — its realised FX difference is
        // computed against exactly that unverified carrying (Work's
        // Round 9 probe booked D2400 1 180 / D8160 20 / K1920 1 200
        // on a blank-source revaluation, full and partial alike).
        // Round 9 deliberately left payments ungated; the Round 9
        // audit reversed that decision (directive §1, decision 4).
        // The posting is therefore blocked until the source review
        // is recorded. This denies the POSTING, never the payment:
        // the money may already have left the bank in the real
        // world, the purchase document stays untouched, nothing is
        // half-booked and nothing is deleted — the payment is
        // recorded as soon as the review exists. Reversals of
        // payments are not gated (they unwind a posting, they do
        // not create a new dependent one), and a purchase without
        // an unreviewed record is never affected. The same rule is
        // enforced at the repository commit boundary
        // (LocalRepository.validateFXTransition), so a payment
        // assembled outside this API cannot slip past it either.
        guard !FXRevaluationEngine.recordsBlockingNewActivity(state).contains(where: { $0.purchaseID == purchaseID }) else {
            throw LedgerError("Betalingen kan ikke bokføres ennå: kjøpets bokførte balanse bygger på en valutarevaluering uten dokumentert kurskilde, og valutadifferansen i betalingen ville bygget på det samme uverifiserte grunnlaget. Betalingen kan allerede være utført i banken — bare bokføringen av den venter. Registrer kildekontrollen for revalueringen først; kjøpet og betalingsopplysningene beholdes, og ingenting er bokført eller slettet.")
        }
        let claimOre = try SupplementaryClaimEngine.validatedAllocationTotal(claimAllocations,
            side: .purchase, obligationID: purchaseID, on: date, state: state)
        guard amountOre > 0 || claimOre > 0, claimOre == 0 || (purchase.foreignDetails == nil && foreign == nil) else {
            throw LedgerError("Utenlandske tilleggskrav krever særskilt valutavurdering.")
        }
        let bankAmount = try Money.sum([amountOre, claimOre])
        try VATEngine.requireOpen(date: date, state: state)
        let postings = try paymentPostings(amountOre: bankAmount, account: account, purchase: purchase,
            foreign: foreign)
        if let original = purchase.foreignDetails, let foreign {
            // Round 6 (R6-02/F-09): the NOK carrying allocation is
            // DERIVED from the accounting state, never trusted from
            // the caller. Work's probe settled 100 EUR in full with
            // amountOre = 100 kr against a 1,100 kr carrying amount:
            // the engine booked a fictitious 1,000 kr FX loss to 8160
            // and left a 1,000 kr NOK liability on a purchase whose
            // foreign principal was fully settled, and it persisted.
            // The carrying share of a foreign payment is the current
            // carrying amount (original NOK + booked revaluation
            // differences − earlier settlements) apportioned by the
            // foreign amount paid over the whole timeline. A payment
            // settling the last of the foreign principal takes the
            // ENTIRE remaining carrying amount, so foreign principal
            // and NOK carrying always reach zero together; partial
            // shares are rounded half-up to the nearest øre and the
            // final settlement absorbs any rounding residual. The
            // genuine FX result is then only the difference between
            // the actual bank debit (less any fee) and this share.
            let priorPaidForeign = try Money.sum(state.purchasePayments.filter {
                $0.purchaseID == purchaseID && !isReversed($0, in: state)
            }.compactMap { $0.foreignDetails?.paidForeignMinor })
            let remainingForeign = original.originalAmountMinor - priorPaidForeign
            guard remainingForeign > 0, foreign.paidForeignMinor <= remainingForeign else {
                throw LedgerError("Betalt beløp i utenlandsk valuta overstiger gjenstående fakturabeløp.")
            }
            let carrying = outstanding(purchaseID: purchaseID, in: state)
            let expectedShare: Int64
            if foreign.paidForeignMinor == remainingForeign {
                expectedShare = carrying
            } else {
                let (product, overflow) = carrying.multipliedReportingOverflow(by: foreign.paidForeignMinor)
                guard !overflow else { throw LedgerError("Valutabetalingen kan ikke beregnes innenfor heltallsgrensene.") }
                expectedShare = (product + remainingForeign / 2) / remainingForeign
            }
            guard amountOre == expectedShare else {
                throw LedgerError("NOK-andelen av oppgjøret må utledes av bokført balanse og valutabeløpet: forventet \(expectedShare) øre, ikke \(amountOre) øre. Bare differansen mot faktisk bankbelastning er valutagevinst/-tap.")
            }
            let sum = try Money.sum(state.purchasePayments.filter { $0.purchaseID == purchaseID && !isReversed($0, in: state) }
                .compactMap { $0.foreignDetails?.paidForeignMinor } + [foreign.paidForeignMinor])
            guard sum <= original.originalAmountMinor else {
                throw LedgerError("Betalt beløp i utenlandsk valuta overstiger fakturaen.")
            }
            if amountOre == FXRevaluationEngine.carryingAmountOre(purchaseID: purchaseID, state: state), sum != original.originalAmountMinor {
                throw LedgerError("Restbeløpet i utenlandsk valuta må stemme når fakturaen lukkes.")
            }
        }
        guard state.nextVoucherNumber > 0 && state.nextVoucherNumber < Int.max else { throw LedgerError("Bilagsnummer er ikke tilgjengelig.") }
        let payment = PurchasePayment(id: UUID(), purchaseID: purchaseID, date: date, amountOre: amountOre,
            account: account, reference: reference, journalID: UUID(), foreignDetails: foreign,
            claimAllocations: claimAllocations)
        let entry = JournalEntry(id: payment.journalID, number: state.nextVoucherNumber, date: date,
            memo: "Betaling kjøp · \(purchase.supplierName)", reference: reference,
            postings: postings,
            source: .purchasePayment, sourceID: payment.id)
        state.purchasePayments.append(payment); state.journal.append(entry); state.nextVoucherNumber += 1
        return payment
    }

    private static func validateForeign(_ foreign: ForeignPurchaseDetails) throws {
        guard ["USD", "EUR", "GBP", "SEK", "DKK"].contains(foreign.currencyCode),
              foreign.originalAmountMinor > 0, DateOnly.isValid(foreign.conversionDate),
              !foreign.conversionSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              foreign.exchangeRateTenThousandths.map({ $0 > 0 }) ?? true else {
            throw LedgerError("Oppgi valuta, fakturabeløp, kursdato og dokumentert kilde for NOK-beløpet.")
        }
    }

    private static func validateForeignLines(_ purchase: PurchaseRecord) throws {
        guard let foreign = purchase.foreignDetails else {
            guard purchase.lines.allSatisfy({ $0.foreignGrossMinor == nil }) else {
                throw LedgerError("En kjøpslinje i utenlandsk valuta mangler fakturavaluta.")
            }
            return
        }
        let hasForeignLineAmounts = purchase.lines.contains { $0.foreignGrossMinor != nil }
        // Older ledgers stored only the converted NOK line values. Keep these immutable records valid.
        guard hasForeignLineAmounts || foreign.exchangeRateTenThousandths != nil else { return }
        guard let rate = foreign.exchangeRateTenThousandths,
              purchase.lines.allSatisfy({ ($0.foreignGrossMinor ?? 0) > 0 && $0.taxCode == .none }),
              try Money.sum(purchase.lines.compactMap(\.foreignGrossMinor)) == foreign.originalAmountMinor else {
            throw LedgerError("Fordel hele fakturabeløpet i utenlandsk valuta på kostnadskontoene og oppgi kursen på fakturadatoen.")
        }
        for line in purchase.lines {
            guard let foreignAmount = line.foreignGrossMinor,
                  try Money.convertForeignMinorToNOKOre(foreignAmount, rateTenThousandths: rate) == line.grossOre else {
                throw LedgerError("Kjøpslinjens NOK-beløp samsvarer ikke med fakturabeløpet og den lagrede valutakursen.")
            }
        }
    }

    private static func paymentPostings(amountOre: Int64, account: String, purchase: PurchaseRecord,
        foreign: ForeignPaymentDetails?) throws -> [Posting] {
        guard let purchaseForeign = purchase.foreignDetails else {
            guard foreign == nil else { throw LedgerError("Utenlandske betalingsbeløp krever en faktura i utenlandsk valuta.") }
            return [Posting(account: "2400", amountOre: amountOre), Posting(account: account, amountOre: -amountOre)]
        }
        guard let foreign, foreign.paidForeignMinor > 0, foreign.actualDebitOre > 0,
              foreign.bankFeeOre >= 0, foreign.bankFeeOre <= foreign.actualDebitOre else {
            throw LedgerError("Oppgi beløpet i \(purchaseForeign.currencyCode), faktisk belastet NOK og eventuelt synlig bankgebyr.")
        }
        let difference = try Money.sum([foreign.actualDebitOre, -foreign.bankFeeOre, -amountOre])
        var postings = [Posting(account: "2400", amountOre: amountOre)]
        if foreign.bankFeeOre > 0 { postings.append(Posting(account: "7770", amountOre: foreign.bankFeeOre)) }
        // Approved Kontoplan mapping (Round 5, R5-05C): realized
        // settlement differences use the same FX accounts as period-end
        // revaluations — 8160 loss / 8060 gain. The journal source
        // (.purchasePayment vs .fxRevaluation) keeps realized and
        // unrealized differences distinguishable. Entries booked before
        // Round 5 keep their historical 8170/8070 postings untouched.
        if difference > 0 { postings.append(Posting(account: FXRevaluationEngine.lossAccount, amountOre: difference)) }
        if difference < 0 { postings.append(Posting(account: FXRevaluationEngine.gainAccount, amountOre: difference)) }
        postings.append(Posting(account: account, amountOre: -foreign.actualDebitOre))
        guard try Money.sum(postings.map(\.amountOre)) == 0 else { throw LedgerError("Valutabetalingen er ikke i balanse.") }
        return postings
    }

    private static func expectedPosting(for purchase: PurchaseRecord, state: LedgerState) throws -> ([Posting], [VATBreakdown]) {
        var postings: [Posting] = [], vat: [VATBreakdown] = []
        guard Set(purchase.lines.map(\.id)).count == purchase.lines.count else { throw LedgerError("Kjøpet har dupliserte linjer.") }
        for line in purchase.lines {
            guard !line.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, line.grossOre > 0,
                  state.accounts.contains(where: { $0.code == line.expenseAccount && $0.category == .expense }),
                  line.taxCode == .none || (line.taxCode.isInput && state.vatSettings.enabled && state.vatSettings.registered &&
                      DateOnly.isValid(state.vatSettings.registrationDate) && purchase.invoiceDate >= state.vatSettings.registrationDate) else {
                throw LedgerError("Kontroller tekst, beløp, kostnadskonto og fradragsrett på hver kjøpslinje.")
            }
            let net = try Money.net(fromGross: line.grossOre, percent: line.taxCode.ratePercent)
            let tax = line.grossOre - net
            postings.append(Posting(account: line.expenseAccount, amountOre: net))
            if line.taxCode != .none {
                postings.append(Posting(account: "2710", amountOre: tax))
                vat.append(VATBreakdown(code: line.taxCode, baseOre: net, taxOre: -tax))
            }
        }
        let total = try Money.sum(purchase.lines.map(\.grossOre))
        postings.append(Posting(account: "2400", amountOre: -total))
        guard try Money.sum(postings.map(\.amountOre)) == 0 else { throw LedgerError("Kjøpsbilaget er ikke i balanse.") }
        return (postings, vat)
    }

    internal static func validate(_ state: LedgerState) throws {
        guard Set(state.purchaseDrafts.map(\.id)).count == state.purchaseDrafts.count,
              Set(state.purchases.map(\.id)).count == state.purchases.count,
              Set(state.purchasePayments.map(\.id)).count == state.purchasePayments.count,
              Set(state.purchasePaymentReversals.map(\.id)).count == state.purchasePaymentReversals.count,
              Set(state.purchasePaymentReversals.map(\.paymentID)).count == state.purchasePaymentReversals.count else { throw LedgerError("Dupliserte kjøps-ID-er.") }
        for purchase in state.purchases {
            if let foreign = purchase.foreignDetails {
                try validateForeign(foreign)
                try validateForeignLines(purchase)
                guard !foreign.remoteService, purchase.lines.allSatisfy({ $0.taxCode == .none }) else {
                    throw LedgerError("Utenlandsk kjøp har en MVA-behandling som ikke støttes.")
                }
            }
            guard !purchase.supplierName.isEmpty, DateOnly.isValid(purchase.invoiceDate), DateOnly.isValid(purchase.dueDate),
                  purchase.dueDate >= purchase.invoiceDate, !purchase.lines.isEmpty, !purchase.attachmentPaths.isEmpty,
                  let entry = state.journal.first(where: { $0.id == purchase.journalID }),
                  entry.source == .purchase, entry.sourceID == purchase.id, entry.date == purchase.invoiceDate,
                  entry.reference == purchase.invoiceNumber, entry.memo == "Kjøp fra \(purchase.supplierName)",
                  entry.attachmentPaths == purchase.attachmentPaths else { throw LedgerError("Kjøpet mangler gyldig dokumentasjon eller bilag.") }
            let (expected, expectedVAT) = try expectedPosting(for: purchase, state: state)
            guard entry.postings == expected, entry.vat == expectedVAT else { throw LedgerError("Kjøpsbilaget samsvarer ikke med låste kjøpslinjer.") }
        }
        for reversal in state.journal where reversal.source == .purchaseReversal {
            guard let original = state.purchases.first(where: { $0.id == reversal.sourceID }),
                  isReversed(original, in: state),
                  state.purchasePayments.allSatisfy({ $0.purchaseID != original.id || isReversed($0, in: state) }),
                  let entry = state.journal.first(where: { $0.id == original.journalID }),
                  reversal.reversesID == entry.id, reversal.date == original.invoiceDate,
                  reversal.postings == (try entry.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }),
                  reversal.vat == (try entry.vat.map { VATBreakdown(code: $0.code, baseOre: try Money.negate($0.baseOre), taxOre: try Money.negate($0.taxOre)) }),
                  state.journal.filter({ $0.source == .purchaseReversal && $0.reversesID == entry.id }).count == 1 else {
                throw LedgerError("En korrigering av kjøp er ugyldig eller mangler det opprinnelige bilaget.")
            }
        }
        for reversal in state.purchasePaymentReversals {
            guard let payment = state.purchasePayments.first(where: { $0.id == reversal.paymentID }),
                  let original = state.journal.first(where: { $0.id == payment.journalID && $0.source == .purchasePayment }),
                  let entry = state.journal.first(where: { $0.id == reversal.journalID }),
                  DateOnly.isValid(reversal.date), reversal.date == payment.date,
                  !reversal.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  entry.source == .purchasePaymentReversal, entry.sourceID == payment.id,
                  entry.reversesID == original.id, entry.date == reversal.date,
                  entry.memo == "Tilbakeføring #\(original.number): \(reversal.reason)",
                  entry.reference == original.reference, entry.attachmentPaths.isEmpty, entry.vat.isEmpty,
                  entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }) else {
                throw LedgerError("Angringen av kjøpsbetalingen samsvarer ikke med originalbilaget.")
            }
        }
        for payment in state.purchasePayments {
            guard let purchase = state.purchases.first(where: { $0.id == payment.purchaseID }),
                  (payment.amountOre > 0 || !payment.claimAllocations.isEmpty), payment.amountOre >= 0,
                  payment.claimAllocations.isEmpty || (purchase.foreignDetails == nil && payment.foreignDetails == nil),
                  DateOnly.isValid(payment.date), payment.date >= purchase.invoiceDate,
                  state.accounts.contains(where: { $0.code == payment.account && $0.payment && $0.category == .asset }),
                  let entry = state.journal.first(where: { $0.id == payment.journalID }),
                  entry.source == .purchasePayment, entry.sourceID == payment.id, entry.date == payment.date,
                  entry.memo == "Betaling kjøp · \(purchase.supplierName)", entry.reference == payment.reference,
                  entry.attachmentPaths.isEmpty, entry.vat.isEmpty,
                  entry.postings == (try paymentPostingsForValidation(payment, purchase: purchase, state: state)) else {
                throw LedgerError("Betaling av kjøp samsvarer ikke med bilaget.")
            }
            guard Set(payment.claimAllocations.map(\.claimID)).count == payment.claimAllocations.count,
                  payment.claimAllocations.allSatisfy({ allocation in
                    allocation.amountOre > 0 && state.supplementaryClaims.contains(where: {
                        $0.id == allocation.claimID && $0.side == .purchase &&
                        $0.obligationID == purchase.id && $0.issuedOn <= payment.date
                    })
                  }) else { throw LedgerError("Fordelingen av leverandørbetalingen er ugyldig.") }
        }
        for purchase in state.purchases {
            let activePayments = state.purchasePayments.filter { $0.purchaseID == purchase.id && !isReversed($0, in: state) }
            let paid = try Money.sum(activePayments.map(\.amountOre) + NonCashSettlementEngine.activeForPurchase(purchase.id, in: state).map(\.amountOre))
            // K3: booked FX revaluations adjust the NOK amount that can
            // still be settled; without them the cap is the invoice total.
            let revaluationDifference = Money.safeSum(state.fxRevaluations.filter { $0.purchaseID == purchase.id }.map(\.differenceOre))
            guard paid <= purchase.totalOre + revaluationDifference else { throw LedgerError("Kjøpet er betalt med mer enn totalbeløpet.") }
            // Check the historical balance as well as the current one: a later reversal
            // must not make an earlier, excessive allocation appear valid.
            var events: [(date: String, number: Int, amount: Int64)] = []
            for payment in activePayments where payment.amountOre > 0 {
                if let entry = state.journal.first(where: { $0.id == payment.journalID }) {
                    events.append((payment.date, entry.number, payment.amountOre))
                }
            }
            for settlement in state.nonCashSettlements where settlement.purchaseID == purchase.id {
                guard let entry = state.journal.first(where: { $0.id == settlement.journalID }) else { continue }
                events.append((settlement.date, entry.number, settlement.amountOre))
                if let reversal = state.journal.first(where: { $0.source == .nonCashSettlementReversal && $0.reversesID == settlement.journalID }) {
                    events.append((reversal.date, reversal.number, try Money.negate(settlement.amountOre)))
                }
            }
            // K3: a revaluation changes the settleable amount from its
            // date (a loss increases it, a gain decreases it).
            for revaluation in state.fxRevaluations where revaluation.purchaseID == purchase.id {
                guard let entry = state.journal.first(where: { $0.id == revaluation.journalID }) else { continue }
                events.append((revaluation.date, entry.number, try Money.negate(revaluation.differenceOre)))
            }
            events.sort { $0.date == $1.date ? $0.number < $1.number : $0.date < $1.date }
            var remaining = purchase.totalOre
            for event in events {
                if event.amount > 0 && event.amount > remaining { throw LedgerError("Oppgjøret overstiger kjøpets restbeløp på datoen.") }
                remaining = try Money.sum([remaining, try Money.negate(event.amount)])
            }
            if let foreign = purchase.foreignDetails {
                let foreignPaid = try Money.sum(activePayments
                    .compactMap { $0.foreignDetails?.paidForeignMinor })
                guard foreignPaid <= foreign.originalAmountMinor else {
                    throw LedgerError("Utenlandsk faktura er betalt med mer enn originalbeløpet.")
                }
                guard paid != purchase.totalOre + revaluationDifference || foreignPaid == foreign.originalAmountMinor else {
                    throw LedgerError("Oppgjort utenlandsk faktura har feil restbeløp i originalvaluta.")
                }
            }
        }
    }

    private static func paymentPostingsForValidation(_ payment: PurchasePayment,
        purchase: PurchaseRecord, state: LedgerState) throws -> [Posting] {
        let amount = try Money.sum([payment.amountOre] + payment.claimAllocations.map(\.amountOre))
        return try paymentPostings(amountOre: amount, account: payment.account,
            purchase: purchase, foreign: payment.foreignDetails)
    }
}
