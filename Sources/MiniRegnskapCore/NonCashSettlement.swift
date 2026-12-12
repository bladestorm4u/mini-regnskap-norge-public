import Foundation

/// A documented settlement of existing open items, without a company bank payment.
public enum NonCashSettlementKind: String, Codable { case offset, ownerPaid }
public struct NonCashSettlement: Codable, Equatable, Identifiable {
    public let id: UUID
    public let idempotencyKey: UUID
    public let kind: NonCashSettlementKind
    public let purchaseID: UUID
    public let invoiceID: UUID?
    public let date: String
    public let amountOre: Int64
    public let counterAccount: String
    public let reason: String
    public let attachmentPaths: [String]
    public let journalID: UUID
    public let offsetAgreementConfirmed: Bool
    public let ownerName: String?
    public let ownerRepaymentShortTerm: Bool
}

public enum NonCashSettlementEngine {
    public static func isReversed(_ settlement: NonCashSettlement, in state: LedgerState, through: String? = nil) -> Bool {
        state.journal.contains { $0.source == .nonCashSettlementReversal && $0.reversesID == settlement.journalID && (through == nil || $0.date <= through!) }
    }
    public static func activeForPurchase(_ id: UUID, in state: LedgerState, through: String? = nil) -> [NonCashSettlement] {
        state.nonCashSettlements.filter { $0.purchaseID == id && (through == nil || $0.date <= through!) && !isReversed($0, in: state, through: through) }
    }
    public static func activeForInvoice(_ id: UUID, in state: LedgerState, through: String? = nil) -> [NonCashSettlement] {
        state.nonCashSettlements.filter { $0.invoiceID == id && (through == nil || $0.date <= through!) && !isReversed($0, in: state, through: through) }
    }
    public static func account(for kind: NonCashSettlementKind, company: Company) -> String {
        if kind == .offset { return "1500" }
        return company.selectedBusinessForm == .enk ? "2055" : "2915"
    }
    @discardableResult public static func create(id: UUID, idempotencyKey: UUID? = nil, kind: NonCashSettlementKind, purchaseID: UUID,
        invoiceID: UUID? = nil, date: String, amountOre: Int64, reason: String,
        attachmentPaths: [String], offsetAgreementConfirmed: Bool = false,
        ownerName: String = "", ownerRepaymentShortTerm: Bool = false,
        state: inout LedgerState) throws -> NonCashSettlement {
        let key = idempotencyKey ?? id
        guard !state.nonCashSettlements.contains(where: { $0.id == id || $0.idempotencyKey == key }),
              let purchase = state.purchases.first(where: { $0.id == purchaseID }),
              !purchase.isCashPurchase, purchase.foreignDetails == nil, !PurchaseEngine.isReversed(purchase, in: state),
              DateOnly.isValid(date), date >= purchase.invoiceDate, amountOre > 0,
              amountOre <= PurchaseEngine.outstanding(purchaseID: purchaseID, in: state),
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !attachmentPaths.isEmpty,
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else {
            throw LedgerError("Kontroller dokumentasjon, åpent kjøp, dato og beløp. Oppgjøret kan ikke registreres to ganger.")
        }
        try VATEngine.requireOpen(date: date, state: state)
        for path in attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        let counter = account(for: kind, company: state.company)
        var candidate = state
        if kind == .ownerPaid && counter == "2915" && !candidate.accounts.contains(where: { $0.code == counter }),
           let standard = Account.defaults.first(where: { $0.code == counter }) {
            candidate.accounts.append(standard)
        }
        guard let acc = candidate.accounts.first(where: { $0.code == counter }), !acc.payment,
              acc.category == (kind == .offset ? .asset : state.company.selectedBusinessForm == .enk ? .equity : .liability) else {
            throw LedgerError("Oppgjørskontoen mangler eller har feil kontotype.")
        }
        if kind == .offset {
            guard offsetAgreementConfirmed, let invoiceID,
                  let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }),
                  date >= invoice.issuedOn, amountOre <= LedgerEngine.outstanding(invoiceID: invoiceID, state: state),
                  amountOre <= LedgerEngine.outstanding(invoiceID: invoiceID, state: state, through: date),
                  LedgerEngine.organizationNumberIsValid(invoice.buyer.organizationNumber),
                  invoice.buyer.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber) else {
                throw LedgerError("Motregning krever dokumentert grunnlag og samme identifiserte juridiske motpart på begge fakturaer.")
            }
            guard !state.supplementaryClaims.contains(where: { $0.side == .sale && $0.obligationID == invoiceID && $0.kind == .lateInterest && !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") >= date }) else {
                throw LedgerError("Tilbakefør først rentekrav som bygger på saldoen på oppgjørsdatoen.")
            }
        } else {
            guard invoiceID == nil, !ownerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  state.company.selectedBusinessForm != .asCompany || ownerRepaymentShortTerm else {
                throw LedgerError("Oppgi hvem som har betalt. For AS må kortsiktig gjeld til eier være bekreftet; andre forhold krever særskilt vurdering.")
            }
        }
        let journalID = UUID()
        let settlement = NonCashSettlement(id: id, idempotencyKey: key, kind: kind, purchaseID: purchaseID, invoiceID: invoiceID,
            date: date, amountOre: amountOre, counterAccount: counter, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
            attachmentPaths: attachmentPaths, journalID: journalID, offsetAgreementConfirmed: offsetAgreementConfirmed,
            ownerName: kind == .ownerPaid ? ownerName.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            ownerRepaymentShortTerm: ownerRepaymentShortTerm)
        let entry = JournalEntry(id: journalID, number: state.nextVoucherNumber, date: date,
            memo: (kind == .offset ? "Motregning: " : "Eierbetalt kostnad: ") + settlement.reason,
            reference: purchase.invoiceNumber, postings: [Posting(account: "2400", amountOre: amountOre), Posting(account: counter, amountOre: -amountOre)],
            attachmentPaths: attachmentPaths, source: .nonCashSettlement, sourceID: id)
        candidate.nonCashSettlements.append(settlement); candidate.journal.append(entry); candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return settlement
    }
    @discardableResult public static func reverse(id: UUID, date: String, reason: String, state: inout LedgerState) throws -> JournalEntry {
        guard let settlement = state.nonCashSettlements.first(where: { $0.id == id }),
              !isReversed(settlement, in: state), DateOnly.isValid(date), date >= settlement.date,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let original = state.journal.first(where: { $0.id == settlement.journalID }),
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else { throw LedgerError("Oppgjøret kan ikke tilbakeføres.") }
        try VATEngine.requireOpen(date: date, state: state)
        if let invoiceID = settlement.invoiceID, state.supplementaryClaims.contains(where: { $0.side == .sale && $0.obligationID == invoiceID && $0.kind == .lateInterest && !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") >= date }) {
            throw LedgerError("Tilbakefør først rentekrav som bygger på saldoen på denne datoen.")
        }
        var candidate = state
        let entry = try LedgerEngine.reversed(original, number: candidate.nextVoucherNumber, on: date,
            reason: reason.trimmingCharacters(in: .whitespacesAndNewlines), source: .nonCashSettlementReversal)
        candidate.journal.append(entry); candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return entry
    }
    public static func validate(_ state: LedgerState) throws {
        guard Set(state.nonCashSettlements.map(\.id)).count == state.nonCashSettlements.count,
              Set(state.nonCashSettlements.map(\.idempotencyKey)).count == state.nonCashSettlements.count,
              Set(state.nonCashSettlements.map(\.journalID)).count == state.nonCashSettlements.count else { throw LedgerError("Dupliserte oppgjør.") }
        for settlement in state.nonCashSettlements {
            guard let purchase = state.purchases.first(where: { $0.id == settlement.purchaseID }),
                  purchase.foreignDetails == nil, !purchase.isCashPurchase,
                  DateOnly.isValid(settlement.date), settlement.date >= purchase.invoiceDate,
                  settlement.amountOre > 0, !settlement.reason.isEmpty, !settlement.attachmentPaths.isEmpty,
                  let entry = state.journal.first(where: { $0.id == settlement.journalID }),
                  entry.source == .nonCashSettlement, entry.sourceID == settlement.id,
                  entry.date == settlement.date, entry.reference == purchase.invoiceNumber,
                  entry.attachmentPaths == settlement.attachmentPaths, entry.vat.isEmpty,
                  entry.postings == [Posting(account: "2400", amountOre: settlement.amountOre), Posting(account: settlement.counterAccount, amountOre: -settlement.amountOre)] else { throw LedgerError("Oppgjøret samsvarer ikke med dokumentert bilag.") }
            guard let account = state.accounts.first(where: { $0.code == settlement.counterAccount }), !account.payment else { throw LedgerError("Ugyldig oppgjørskonto.") }
            if settlement.kind == .offset {
                guard settlement.offsetAgreementConfirmed, settlement.counterAccount == "1500", account.category == .asset, let invoiceID = settlement.invoiceID,
                      let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }),
                      invoice.issuedOn <= settlement.date, LedgerEngine.organizationNumberIsValid(invoice.buyer.organizationNumber),
                      invoice.buyer.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber) else { throw LedgerError("Motregningen mangler samme juridiske motpart.") }
            } else {
                guard settlement.invoiceID == nil, ["2055", "2915"].contains(settlement.counterAccount),
                      !(settlement.ownerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      settlement.counterAccount != "2915" || settlement.ownerRepaymentShortTerm,
                      account.category == (settlement.counterAccount == "2055" ? .equity : .liability) else { throw LedgerError("Ugyldig eierbetalt kostnad.") }
            }
            for path in settlement.attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        }
    }
}

/// Assessment of an existing posting for open-item allocation.
/// Existing payments, credit notes, and settlements are already reflected by the
/// legacy balance models and are conservatively considered fully consumed.
public enum AllocationSourceStatus: String, Equatable { case eligible, legacyConsumed, manualReview }
public struct AllocationSourceAssessment: Equatable {
    public let source: PostingReference
    public let postingAmountOre: Int64
    public let legacyConsumedOre: Int64
    public let availableOre: Int64?
    public let bankMatched: Bool
    public let status: AllocationSourceStatus
}
public enum AllocationEligibilityValidator {
    public static func assess(source: PostingReference, companyOrganizationNumber: String,
                              targetKind: AllocationOpenItemKind, targetID: UUID,
                              effectiveDate: String, attribution: PostingAttribution? = nil,
                              state: LedgerState) throws -> AllocationSourceAssessment {
        guard !companyOrganizationNumber.isEmpty,
              companyOrganizationNumber == state.company.organizationNumber,
              DateOnly.isValid(effectiveDate),
              state.journal.filter({ $0.id == source.journalID }).count == 1,
              let entry = state.journal.first(where: { $0.id == source.journalID }),
              entry.postings.indices.contains(source.postingIndex),
              entry.date <= effectiveDate,
              !state.journal.contains(where: { $0.reversesID == entry.id }) else {
            throw LedgerError("Bilaget, firmaet eller datoen er ugyldig, eller bilaget er tilbakeført.")
        }
        try VATEngine.requireOpen(date: effectiveDate, state: state)
        let posting = entry.postings[source.postingIndex]
        let expectedAccount: String
        let targetCounterpartyID: UUID?
        switch targetKind {
        case .invoice:
            guard let invoice = state.documents.first(where: { $0.id == targetID && $0.kind == .invoice }),
                  invoice.issuedOn <= effectiveDate, invoice.buyer.id != UUID(uuidString: "00000000-0000-0000-0000-000000000000") else {
                throw LedgerError("Fakturaen eller kunden kan ikke identifiseres.")
            }
            expectedAccount = "1500"
            guard posting.amountOre < 0 else { throw LedgerError("Posteringen har feil retning for kundefordring.") }
            targetCounterpartyID = invoice.buyer.id
        case .purchase:
            guard let purchase = state.purchases.first(where: { $0.id == targetID }),
                  purchase.invoiceDate <= effectiveDate, !purchase.isCashPurchase,
                  !PurchaseEngine.isReversed(purchase, in: state),
                  LedgerEngine.organizationNumberIsValid(purchase.supplierOrganizationNumber) else {
                throw LedgerError("Kjøpet eller leverandøren kan ikke identifiseres.")
            }
            expectedAccount = "2400"
            guard posting.amountOre > 0 else { throw LedgerError("Posteringen har feil retning for leverandørgjeld.") }
            // A display name is not proof of counterparty identity. Even an
            // organization-number match must be unique; ambiguous historical
            // contacts require manual review rather than an arbitrary match.
            let suppliers = state.suppliers.filter {
                $0.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber)
            }
            targetCounterpartyID = suppliers.count == 1 ? suppliers[0].id : nil
        case .saleClaim, .purchaseClaim:
            throw LedgerError("Fordeling til tilleggskrav krever manuell avklaring.")
        }
        guard posting.account == expectedAccount, posting.amountOre != Int64.min else {
            throw LedgerError("Posteringen tilhører ikke riktig reskontrokonto.")
        }
        let amount = posting.amountOre < 0 ? try Money.negate(posting.amountOre) : posting.amountOre
        let legacyConsumed: Bool
        switch entry.source {
        case .payment: legacyConsumed = state.payments.contains { $0.journalID == entry.id }
        case .purchasePayment: legacyConsumed = state.purchasePayments.contains { $0.journalID == entry.id }
        case .creditNote: legacyConsumed = state.documents.contains { $0.journalID == entry.id && $0.kind == .creditNote }
        case .nonCashSettlement: legacyConsumed = state.nonCashSettlements.contains { $0.journalID == entry.id }
        default: legacyConsumed = false
        }
        let legacyConsumedOre = legacyConsumed ? amount : 0
        let unlinkedIDs = Set(state.openItemAllocationUnlinks.filter { $0.effectiveDate <= effectiveDate }.map(\.allocationID))
        let activeAllocations = state.openItemAllocations.filter {
            $0.source == source && $0.effectiveDate <= effectiveDate && !unlinkedIDs.contains($0.id)
        }
        let previouslyAllocatedOre = Money.safeSum(activeAllocations.map(\.amountOre))
        let remainingCapacityOre = max(0, amount - legacyConsumedOre - previouslyAllocatedOre)
        let matched = state.bankStatements.flatMap(\.activeMatches).contains { $0.journalID == entry.id }

        if legacyConsumed {
            return AllocationSourceAssessment(source: source, postingAmountOre: amount,
                legacyConsumedOre: legacyConsumedOre, availableOre: 0, bankMatched: matched,
                status: .legacyConsumed)
        }

        let effectiveAttribution = attribution ?? state.postingAttributions.first(where: {
            $0.source == source && $0.companyOrganizationNumber == companyOrganizationNumber && $0.verified
        })

        guard let effectiveAttribution else {
            return AllocationSourceAssessment(source: source, postingAmountOre: amount,
                legacyConsumedOre: 0, availableOre: nil, bankMatched: matched,
                status: .manualReview)
        }

        // Validate counterparty match and supporting evidence
        let counterpartyMatches: Bool
        if let targetCounterpartyID {
            counterpartyMatches = (effectiveAttribution.counterpartyID == targetCounterpartyID)
        } else {
            counterpartyMatches = false
        }

        let hasValidEvidence = !effectiveAttribution.evidencePaths.isEmpty &&
            effectiveAttribution.evidencePaths.allSatisfy { (try? LedgerEngine.validateAttachmentPath($0)) != nil }

        guard counterpartyMatches && hasValidEvidence else {
            return AllocationSourceAssessment(source: source, postingAmountOre: amount,
                legacyConsumedOre: 0, availableOre: nil, bankMatched: matched,
                status: .manualReview)
        }

        if remainingCapacityOre > 0 {
            return AllocationSourceAssessment(source: source, postingAmountOre: amount,
                legacyConsumedOre: 0, availableOre: remainingCapacityOre, bankMatched: matched,
                status: .eligible)
        } else {
            return AllocationSourceAssessment(source: source, postingAmountOre: amount,
                legacyConsumedOre: 0, availableOre: 0, bankMatched: matched,
                status: .legacyConsumed)
        }
    }
}

/// Commercial waiver is a separate decision from a tax/VAT bad-debt loss.
/// Related-party and debt-composition situations require separate assessment.
public enum ForgivenessBasis: String, Codable { case commercial }
public enum ForgivenessRelationship: String, Codable { case unrelated, related, unknown }

/// Immutable review record; reviewer names are attestations, not identity verification.
public struct ForgivenessAssessment: Codable, Equatable, Identifiable {
    public let id: UUID
    public let invoiceID: UUID
    public let companyOrganizationNumber: String
    public let assessedOn: String
    public let basis: ForgivenessBasis
    public let relationship: ForgivenessRelationship
    public let declarant: String
    public let reviewer: String
    public let reason: String
    public let evidencePaths: [String]
    public init(id: UUID = UUID(), invoiceID: UUID, companyOrganizationNumber: String, assessedOn: String,
                basis: ForgivenessBasis, relationship: ForgivenessRelationship, declarant: String,
                reviewer: String, reason: String, evidencePaths: [String]) {
        self.id = id; self.invoiceID = invoiceID; self.companyOrganizationNumber = companyOrganizationNumber
        self.assessedOn = assessedOn; self.basis = basis; self.relationship = relationship
        self.declarant = declarant; self.reviewer = reviewer; self.reason = reason; self.evidencePaths = evidencePaths
    }
}
public struct DebtForgiveness: Codable, Equatable, Identifiable {
    public let id: UUID
    public let idempotencyKey: UUID
    public let invoiceID: UUID
    public let assessmentID: UUID
    public let date: String
    public let amountOre: Int64
    public let journalID: UUID
    public init(id: UUID, idempotencyKey: UUID, invoiceID: UUID, assessmentID: UUID,
                date: String, amountOre: Int64, journalID: UUID) {
        self.id = id; self.idempotencyKey = idempotencyKey; self.invoiceID = invoiceID
        self.assessmentID = assessmentID; self.date = date; self.amountOre = amountOre; self.journalID = journalID
    }
}

public enum ForgivenessEngine {
    public static let account = "7835"
    public static func isReversed(_ record: DebtForgiveness, in state: LedgerState, through: String? = nil) -> Bool {
        state.journal.contains { $0.source == .debtForgivenessReversal && $0.reversesID == record.journalID && (through == nil || $0.date <= through!) }
    }
    public static func activeForInvoice(_ invoiceID: UUID, in state: LedgerState, through: String? = nil) -> [DebtForgiveness] {
        state.debtForgiveness.filter { $0.invoiceID == invoiceID && (through == nil || $0.date <= through!) && !isReversed($0, in: state, through: through) }
    }
    private static func validateAssessment(_ assessment: ForgivenessAssessment, invoice: SalesDocument, company: Company?, date: String) throws {
        let declarant = assessment.declarant.trimmingCharacters(in: .whitespacesAndNewlines)
        let reviewer = assessment.reviewer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard assessment.invoiceID == invoice.id, invoice.kind == .invoice,
              !assessment.companyOrganizationNumber.isEmpty,
              assessment.companyOrganizationNumber == invoice.seller.organizationNumber,
              company == nil || company?.organizationNumber == assessment.companyOrganizationNumber,
              DateOnly.isValid(assessment.assessedOn), assessment.assessedOn <= date,
              assessment.basis == .commercial,
              !declarant.isEmpty, !reviewer.isEmpty,
              declarant.localizedCaseInsensitiveCompare(reviewer) != .orderedSame,
              !assessment.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !assessment.evidencePaths.isEmpty else {
            throw LedgerError("Krever manuell avklaring: dokumentert kommersiell ettergivelse, partenes tilknytning og uavhengig kontroll må oppgis.")
        }
        for path in assessment.evidencePaths {
            try LedgerEngine.validateAttachmentPath(path)
            guard path.hasPrefix("Bilag/") else { throw LedgerError("Ettergivelsen krever vedlagt dokumentasjon i bilagsarkivet.") }
        }
    }
    /// Book a documented commercial waiver without asserting VAT or tax treatment.
    /// The decision does not assert tax deduction and adds no VAT breakdown.
    @discardableResult public static func create(id: UUID, idempotencyKey: UUID, assessment: ForgivenessAssessment,
                                                  date: String, amountOre: Int64, state: inout LedgerState) throws -> DebtForgiveness {
        guard DateOnly.isValid(date), let invoice = state.documents.first(where: { $0.id == assessment.invoiceID }),
              date >= invoice.issuedOn, amountOre > 0,
              amountOre <= LedgerEngine.outstanding(invoiceID: invoice.id, state: state),
              amountOre <= LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: date),
              !state.forgivenessAssessments.contains(where: { $0.id == assessment.id }),
              !state.debtForgiveness.contains(where: { $0.id == id || $0.idempotencyKey == idempotencyKey }),
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max,
              !state.badDebtCases.contains(where: { $0.invoiceID == invoice.id && $0.status == .disputed }) else {
            throw LedgerError("Ettergivelsen kan ikke registreres: kontroller faktura, saldo, dato og tidligere oppgjør.")
        }
        try validateAssessment(assessment, invoice: invoice, company: state.company, date: date)
        try VATEngine.requireOpen(date: date, state: state)
        guard !state.supplementaryClaims.contains(where: { $0.side == .sale && $0.obligationID == invoice.id && $0.kind == .lateInterest && !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") >= date }) else {
            throw LedgerError("Tilbakefør først rentekrav som bygger på saldoen på oppgjørsdatoen.")
        }
        var candidate = state
        if !candidate.accounts.contains(where: { $0.code == account }) {
            try LedgerEngine.addAccount(Account(code: account, name: "Ettergivelse av fordring uten skattefradrag", category: .expense), state: &candidate)
        }
        guard let acc = candidate.accounts.first(where: { $0.code == account }), acc.category == .expense, !acc.payment,
              (acc.name.lowercased().contains("fordring") || acc.name.lowercased().contains("ettergivelse")),
              acc.name.lowercased().contains("uten"), acc.name.lowercased().contains("fradrag") else {
            throw LedgerError("Konto 7835 mangler eller har et annet innhold. Krever manuell avklaring.")
        }
        let idJournal = UUID()
        let record = DebtForgiveness(id: id, idempotencyKey: idempotencyKey, invoiceID: invoice.id,
                                     assessmentID: assessment.id, date: date, amountOre: amountOre, journalID: idJournal)
        let entry = JournalEntry(id: idJournal, number: candidate.nextVoucherNumber, date: date,
            memo: "Kommersiell ettergivelse: " + assessment.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            reference: invoice.displayNumber, postings: [Posting(account: account, amountOre: amountOre), Posting(account: "1500", amountOre: -amountOre)],
            attachmentPaths: assessment.evidencePaths, source: .debtForgiveness, sourceID: id)
        candidate.forgivenessAssessments.append(assessment); candidate.debtForgiveness.append(record)
        candidate.journal.append(entry); candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return record
    }
    @discardableResult public static func reverse(id: UUID, date: String, reason: String, state: inout LedgerState) throws -> JournalEntry {
        guard DateOnly.isValid(date), !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let record = state.debtForgiveness.first(where: { $0.id == id }), date >= record.date,
              !isReversed(record, in: state), let original = state.journal.first(where: { $0.id == record.journalID }),
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else { throw LedgerError("Ettergivelsen kan ikke tilbakeføres.") }
        try VATEngine.requireOpen(date: date, state: state)
        guard !state.supplementaryClaims.contains(where: { $0.side == .sale && $0.obligationID == record.invoiceID && $0.kind == .lateInterest && !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") >= date }) else {
            throw LedgerError("Tilbakefør først rentekrav som bygger på saldoen på denne datoen.")
        }
        var candidate = state
        let reversal = try LedgerEngine.reversed(original, number: candidate.nextVoucherNumber, on: date,
                                                  reason: reason.trimmingCharacters(in: .whitespacesAndNewlines), source: .debtForgivenessReversal)
        candidate.journal.append(reversal); candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return reversal
    }
    public static func validate(_ state: LedgerState) throws {
        guard Set(state.forgivenessAssessments.map(\.id)).count == state.forgivenessAssessments.count,
              Set(state.debtForgiveness.map(\.id)).count == state.debtForgiveness.count,
              Set(state.debtForgiveness.map(\.idempotencyKey)).count == state.debtForgiveness.count,
              Set(state.debtForgiveness.map(\.assessmentID)).count == state.debtForgiveness.count,
              Set(state.debtForgiveness.map(\.journalID)).count == state.debtForgiveness.count,
              state.forgivenessAssessments.count == state.debtForgiveness.count else { throw LedgerError("Ettergivelsens vurdering eller identitet er duplisert.") }
        for record in state.debtForgiveness {
            guard let invoice = state.documents.first(where: { $0.id == record.invoiceID }),
                  let assessment = state.forgivenessAssessments.first(where: { $0.id == record.assessmentID }),
                  DateOnly.isValid(record.date), record.date >= invoice.issuedOn, record.amountOre > 0,
                  let entry = state.journal.first(where: { $0.id == record.journalID }),
                  entry.source == .debtForgiveness, entry.sourceID == record.id, entry.date == record.date,
                  entry.reference == invoice.displayNumber, entry.attachmentPaths == assessment.evidencePaths, entry.vat.isEmpty,
                  entry.postings == [Posting(account: account, amountOre: record.amountOre), Posting(account: "1500", amountOre: -record.amountOre)],
                  let acc = state.accounts.first(where: { $0.code == account }), acc.category == .expense, !acc.payment else {
                throw LedgerError("Ettergivelsen samsvarer ikke med vurderingen eller bilaget.")
            }
            try validateAssessment(assessment, invoice: invoice, company: nil, date: record.date)
        }
    }
    /// The repository calls this against the loaded revision before atomic write.
    public static func validateTransition(from previous: LedgerState, to candidate: LedgerState) throws {
        try validate(candidate)
        let newRecords = Array(candidate.debtForgiveness.dropFirst(previous.debtForgiveness.count))
        let newAssessments = Array(candidate.forgivenessAssessments.dropFirst(previous.forgivenessAssessments.count))
        let addedJournal = Array(candidate.journal.dropFirst(previous.journal.count))
        let addedForgivenessEntries = addedJournal.filter { $0.source == .debtForgiveness || $0.source == .debtForgivenessReversal }
        guard newRecords.count == newAssessments.count else { throw LedgerError("Vurdering og ettergivelse må lagres samlet.") }
        if !newRecords.isEmpty || !addedForgivenessEntries.isEmpty {
            guard newRecords.count <= 1, addedForgivenessEntries.count == 1,
                  addedJournal.count == 1, candidate.company == previous.company else {
                throw LedgerError("Ettergivelsen må lagres i en separat transaksjon.")
            }
            for entry in addedForgivenessEntries { try VATEngine.requireOpen(date: entry.date, state: previous) }
            for record in newRecords {
                guard let invoice = previous.documents.first(where: { $0.id == record.invoiceID }),
                      newAssessments.contains(where: { $0.id == record.assessmentID && $0.companyOrganizationNumber == previous.company.organizationNumber }),
                      previous.debtForgiveness.allSatisfy({ $0.id != record.id && $0.idempotencyKey != record.idempotencyKey }),
                      record.amountOre <= LedgerEngine.outstanding(invoiceID: invoice.id, state: previous),
                      record.amountOre <= LedgerEngine.outstanding(invoiceID: invoice.id, state: previous, through: record.date) else {
                    throw LedgerError("Ettergivelsen samsvarer ikke med den åpne fakturaen i forrige revisjon.")
                }
            }
        }
    }
}

// MARK: - FIX3-B (OD-FIX3-01): Date-Sliced Capacity Evaluator

public enum AllocationConflictSide: String, Codable, Equatable {
    case source
    case target
    case both
}

public struct AllocationTimelineConflict: Equatable {
    public let conflictDate: String
    public let side: AllocationConflictSide
    public let overageOre: Int64
    public let reason: String

    public init(conflictDate: String, side: AllocationConflictSide, overageOre: Int64, reason: String) {
        self.conflictDate = conflictDate
        self.side = side
        self.overageOre = overageOre
        self.reason = reason
    }
}

public struct AllocationTimelineEvaluation: Equatable {
    public let isValid: Bool
    public let conflict: AllocationTimelineConflict?
    public let checkedDates: [String]

    public init(isValid: Bool, conflict: AllocationTimelineConflict? = nil, checkedDates: [String] = []) {
        self.isValid = isValid
        self.conflict = conflict
        self.checkedDates = checkedDates
    }
}

public enum DateSlicedAllocationCapacityEvaluator {
    /// Evaluates capacity across the entire timeline for both source and target.
    /// Used as the single authoritative evaluator for both preview and commit.
    public static func evaluate(
        candidate: OpenItemAllocation,
        state: LedgerState
    ) -> AllocationTimelineEvaluation {
        var candidateAllocations = state.openItemAllocations
        if !candidateAllocations.contains(where: { $0.id == candidate.id }) {
            candidateAllocations.append(candidate)
        }
        let unlinks = state.openItemAllocationUnlinks

        guard let sourceEntry = state.journal.first(where: { $0.id == candidate.source.journalID }),
              sourceEntry.postings.indices.contains(candidate.source.postingIndex) else {
            return AllocationTimelineEvaluation(
                isValid: false,
                conflict: AllocationTimelineConflict(
                    conflictDate: candidate.effectiveDate,
                    side: .source,
                    overageOre: candidate.amountOre,
                    reason: "Kildeposteringen for fordelingen finnes ikke."
                ),
                checkedDates: [candidate.effectiveDate]
            )
        }
        let sourcePosting = sourceEntry.postings[candidate.source.postingIndex]
        let sourceMagnitude = sourcePosting.amountOre < 0 ? -sourcePosting.amountOre : sourcePosting.amountOre

        var legacyConsumed = false
        switch sourceEntry.source {
        case .payment: legacyConsumed = state.payments.contains { $0.journalID == sourceEntry.id }
        case .purchasePayment: legacyConsumed = state.purchasePayments.contains { $0.journalID == sourceEntry.id }
        case .creditNote: legacyConsumed = state.documents.contains { $0.journalID == sourceEntry.id && $0.kind == .creditNote }
        case .nonCashSettlement: legacyConsumed = state.nonCashSettlements.contains { $0.journalID == sourceEntry.id }
        default: legacyConsumed = false
        }
        let legacyConsumedOre = legacyConsumed ? sourceMagnitude : 0

        var dateSet = Set<String>()
        if DateOnly.isValid(candidate.effectiveDate) { dateSet.insert(candidate.effectiveDate) }
        if DateOnly.isValid(sourceEntry.date) { dateSet.insert(sourceEntry.date) }

        for alloc in candidateAllocations where alloc.source == candidate.source {
            if DateOnly.isValid(alloc.effectiveDate) { dateSet.insert(alloc.effectiveDate) }
            for u in unlinks where u.allocationID == alloc.id {
                if DateOnly.isValid(u.effectiveDate) { dateSet.insert(u.effectiveDate) }
            }
        }

        switch candidate.openItemKind {
        case .invoice:
            if let inv = state.documents.first(where: { $0.id == candidate.openItemID && $0.kind == .invoice }) {
                if DateOnly.isValid(inv.issuedOn) { dateSet.insert(inv.issuedOn) }
                for p in state.payments where p.invoiceID == inv.id && DateOnly.isValid(p.date) { dateSet.insert(p.date) }
                for c in state.documents where c.originalInvoiceID == inv.id && DateOnly.isValid(c.issuedOn) { dateSet.insert(c.issuedOn) }
                for s in state.nonCashSettlements where s.invoiceID == inv.id && DateOnly.isValid(s.date) { dateSet.insert(s.date) }
                for f in state.debtForgiveness where f.invoiceID == inv.id && DateOnly.isValid(f.date) { dateSet.insert(f.date) }
                for b in state.badDebtCases where b.invoiceID == inv.id {
                    if let d = b.writeOffDate, DateOnly.isValid(d) { dateSet.insert(d) }
                }
            }
            for alloc in candidateAllocations where alloc.openItemKind == .invoice && alloc.openItemID == candidate.openItemID {
                if DateOnly.isValid(alloc.effectiveDate) { dateSet.insert(alloc.effectiveDate) }
                for u in unlinks where u.allocationID == alloc.id {
                    if DateOnly.isValid(u.effectiveDate) { dateSet.insert(u.effectiveDate) }
                }
            }
        case .purchase:
            if let pur = state.purchases.first(where: { $0.id == candidate.openItemID }) {
                if DateOnly.isValid(pur.invoiceDate) { dateSet.insert(pur.invoiceDate) }
                for p in state.purchasePayments where p.purchaseID == pur.id && DateOnly.isValid(p.date) { dateSet.insert(p.date) }
                for s in state.nonCashSettlements where s.purchaseID == pur.id && DateOnly.isValid(s.date) { dateSet.insert(s.date) }
                for fx in state.fxRevaluations where fx.purchaseID == pur.id && DateOnly.isValid(fx.date) { dateSet.insert(fx.date) }
            }
            for alloc in candidateAllocations where alloc.openItemKind == .purchase && alloc.openItemID == candidate.openItemID {
                if DateOnly.isValid(alloc.effectiveDate) { dateSet.insert(alloc.effectiveDate) }
                for u in unlinks where u.allocationID == alloc.id {
                    if DateOnly.isValid(u.effectiveDate) { dateSet.insert(u.effectiveDate) }
                }
            }
        case .saleClaim, .purchaseClaim:
            break
        }

        let sortedDates = dateSet.filter(DateOnly.isValid).sorted()

        var simState = state
        simState.openItemAllocations = candidateAllocations

        for date in sortedDates {
            let unlinkedOnDate = Set(unlinks.filter { $0.effectiveDate <= date }.map(\.allocationID))
            let activeOnDate = candidateAllocations.filter {
                $0.source == candidate.source && $0.effectiveDate <= date && !unlinkedOnDate.contains($0.id)
            }
            let activeSourceSum = Money.safeSum(activeOnDate.map(\.amountOre))
            let sourceAvailable = sourceMagnitude - legacyConsumedOre
            let sourceConflict = activeSourceSum > sourceAvailable
            let sourceOverage = sourceConflict ? (activeSourceSum - sourceAvailable) : Int64(0)

            var targetConflict = false
            var targetOverage: Int64 = 0
            switch candidate.openItemKind {
            case .invoice:
                let out = LedgerEngine.outstanding(invoiceID: candidate.openItemID, state: simState, through: date)
                if out < 0 {
                    targetConflict = true
                    targetOverage = -out
                }
            case .purchase:
                let out = PurchaseEngine.outstanding(purchaseID: candidate.openItemID, in: simState, through: date)
                if out < 0 {
                    targetConflict = true
                    targetOverage = -out
                }
            case .saleClaim, .purchaseClaim:
                break
            }

            if sourceConflict || targetConflict {
                let side: AllocationConflictSide
                let overage: Int64
                let reason: String
                if sourceConflict && targetConflict {
                    side = .both
                    overage = max(sourceOverage, targetOverage)
                    reason = "Både kildepostering og bilag overtrekkes den \(date) med \(Money.format(overage))."
                } else if sourceConflict {
                    side = .source
                    overage = sourceOverage
                    reason = "Kildeposteringen overtrekkes den \(date) med \(Money.format(overage)) (tilgjengelig kapasitet er overskredet)."
                } else {
                    side = .target
                    overage = targetOverage
                    reason = "Bilaget overtrekkes den \(date) med \(Money.format(overage)) (gjenstående beløp er overskredet)."
                }
                return AllocationTimelineEvaluation(
                    isValid: false,
                    conflict: AllocationTimelineConflict(
                        conflictDate: date,
                        side: side,
                        overageOre: overage,
                        reason: reason
                    ),
                    checkedDates: sortedDates
                )
            }
        }

        return AllocationTimelineEvaluation(isValid: true, conflict: nil, checkedDates: sortedDates)
    }
}
