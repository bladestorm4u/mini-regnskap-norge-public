import Foundation

public enum ClaimSide: String, Codable { case purchase, sale }
public enum SupplementaryClaimKind: String, Codable {
    case lateInterest, reminderFee, ownCollectionFee, supplierCollectionCost, businessCompensation
    public var norwegianName: String {
        switch self {
        case .lateInterest: return "Forsinkelsesrenter"
        case .reminderFee: return "Purregebyr"
        case .ownCollectionFee: return "Egeninkasso"
        case .supplierCollectionCost: return "Inkassosalær"
        case .businessCompensation: return "Standardkompensasjon"
        }
    }
}

public struct ClaimAllocation: Codable, Equatable {
    public let claimID: UUID
    public let amountOre: Int64
    public init(claimID: UUID, amountOre: Int64) {
        self.claimID = claimID; self.amountOre = amountOre
    }
}

/// A documented and approved claim. A calculation preview is never a claim.
/// The original invoice and its principal remain immutable.
public struct SupplementaryClaim: Codable, Equatable, Identifiable {
    public let id: UUID
    public let side: ClaimSide
    public let obligationID: UUID
    public let kind: SupplementaryClaimKind
    public let issuedOn: String
    public let dueOn: String
    public let amountOre: Int64
    public let account: String
    public let reference: String
    public let basis: String
    public let reasonCode: String?
    public let attachmentPaths: [String]
    public let journalID: UUID
    public let interestThrough: String?
    public let collectionNoticeDate: String?
    public let statutoryCollectionCostConfirmed: Bool?
    public let interestTerms: InterestTerms?
    public init(id: UUID = UUID(), side: ClaimSide, obligationID: UUID, kind: SupplementaryClaimKind,
                issuedOn: String, dueOn: String, amountOre: Int64, account: String,
                reference: String, basis: String, attachmentPaths: [String], journalID: UUID = UUID(),
                interestThrough: String? = nil, collectionNoticeDate: String? = nil,
                statutoryCollectionCostConfirmed: Bool? = nil, interestTerms: InterestTerms? = nil, reasonCode: String? = nil) {
        self.id = id; self.side = side; self.obligationID = obligationID; self.kind = kind
        self.issuedOn = issuedOn; self.dueOn = dueOn; self.amountOre = amountOre
        self.account = account; self.reference = reference; self.basis = basis
        self.attachmentPaths = attachmentPaths; self.journalID = journalID; self.interestThrough = interestThrough
        self.collectionNoticeDate = collectionNoticeDate
        self.statutoryCollectionCostConfirmed = statutoryCollectionCostConfirmed
        self.interestTerms = interestTerms
        self.reasonCode = reasonCode
    }
}

public enum SupplementaryClaimEngine {
    public static func validReasonCode(_ code: String, kind: SupplementaryClaimKind) -> Bool {
        if code == "other" { return true }
        switch kind {
        case .lateInterest: return ["unpaid_due", "partial_late", "paid_late", "agreed_interest"].contains(code)
        case .reminderFee: return ["payment_reminder", "repeat_reminder"].contains(code)
        case .ownCollectionFee: return ["collection_notice", "collection_demand"].contains(code)
        case .supplierCollectionCost: return ["supplier_collection_cost"].contains(code)
        case .businessCompensation: return ["business_compensation"].contains(code)
        }
    }
    public static func isReversed(_ claim: SupplementaryClaim, state: LedgerState) -> Bool {
        state.journal.contains { $0.source == .supplementaryClaimReversal && $0.reversesID == claim.journalID }
    }
    /// Validates a manual B2B period when an official comparison is unavailable.
    /// Missing official rates are never guessed, and consumer claims remain blocked.
    private static func validateManualBusinessWithoutRates(invoiceID: UUID, through: String, terms: InterestTerms, state: LedgerState) throws {
        guard terms.method == .manual, terms.debtorType == .business, terms.businessConfirmed == true,
              let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }),
              LedgerEngine.organizationNumberIsValid(invoice.buyer.organizationNumber), DateOnly.isValid(through) else { throw LedgerError("Kontrollert offentlig sats mangler; dette kravet krever særskilt vurdering.") }
        let previous = state.supplementaryClaims.filter { $0.side == .sale && $0.obligationID == invoiceID && $0.kind == .lateInterest && !isReversed($0, state: state) }.compactMap(\.interestThrough).max()
        let start = max(invoice.dueOn, previous ?? invoice.dueOn)
        guard let days = DateOnly.days(from: start, to: through), days > 0, days <= 3650 else { throw LedgerError("Ugyldig eller overlappende beregningsperiode.") }
        var date = DateOnly.addDays(1, to: start), missing = false, hadPrincipal = false
        for _ in 0..<days {
            if !LateInterestCalculator.verifiedRates.contains(where: { $0.effectiveFrom <= date && date <= $0.effectiveThrough }) { missing = true }
            if LedgerEngine.outstanding(invoiceID: invoiceID, state: state, through: DateOnly.addDays(-1, to: date)) > 0 { hadPrincipal = true }
            date = DateOnly.addDays(1, to: date)
        }
        guard missing, hadPrincipal else { throw LedgerError("Rentekravet mangler ubetalt hovedstol eller dokumentert grunnlag.") }
    }

    /// Calculates only interest not already included in a confirmed claim.
    public static func saleInterestPreview(invoiceID: UUID, through: String, state: LedgerState,
        terms: InterestTerms? = nil) throws -> LateInterestPreview {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        let lastThrough = state.supplementaryClaims
            .filter { $0.side == .sale && $0.obligationID == invoiceID && $0.kind == .lateInterest && !isReversed($0, state: state) }
            .compactMap(\.interestThrough).max()
        let startAfter = max(invoice.dueOn, lastThrough ?? invoice.dueOn)
        guard through > startAfter else { throw LedgerError("Beregningsperioden overlapper et tidligere rentekrav eller er før forfall.") }
        var rates = LateInterestCalculator.verifiedRates
        if let terms {
            guard terms.calculatedThrough == through else { throw LedgerError("Ugyldig beregningsdato.") }
            if terms.method != .automatic {
                guard let debtor = terms.debtorType else { throw LedgerError("Velg om kunden er virksomhet eller forbruker.") }
                if debtor == .business && (!LedgerEngine.organizationNumberIsValid(invoice.buyer.organizationNumber) || terms.businessConfirmed != true) {
                    throw LedgerError("Bekreft at kravet gjelder virksomheten og oppgi gyldig organisasjonsnummer.")
                }
            }
            if terms.method == .agreed {
                guard let bp = terms.agreedBasisPoints, (0...100_000).contains(bp),
                      let effective = terms.agreedEffectiveFrom, DateOnly.isValid(effective), effective <= through else {
                    throw LedgerError("Oppgi avtalt rentesats og gyldig dato for avtalen.")
                }
                var mapped: [LateInterestRate] = []
                for rate in rates {
                    if rate.effectiveFrom < effective {
                        let end = min(rate.effectiveThrough, DateOnly.addDays(-1, to: effective))
                        if rate.effectiveFrom <= end { mapped.append(.init(effectiveFrom: rate.effectiveFrom, effectiveThrough: end, basisPoints: rate.basisPoints, sourceURL: rate.sourceURL)) }
                    }
                    let start = max(rate.effectiveFrom, effective)
                    if start <= rate.effectiveThrough {
                        if terms.debtorType == .consumer && max(start, DateOnly.addDays(1, to: startAfter)) <= min(rate.effectiveThrough, through) && bp > rate.basisPoints {
                            throw LedgerError("Avtalt forsinkelsesrente kan ikke overstige lovbestemt sats for forbruker.")
                        }
                        mapped.append(.init(effectiveFrom: start, effectiveThrough: rate.effectiveThrough, basisPoints: bp, sourceURL: "Avtale"))
                    }
                }
                rates = mapped
            }
        }
        return try LateInterestCalculator.preview(dueOn: startAfter, through: through, rates: rates) { day in
            let previousDay = DateOnly.addDays(-1, to: day)
            return max(0, LedgerEngine.outstanding(invoiceID: invoiceID, state: state, through: previousDay))
        }
    }
    public static func expectedAccount(for side: ClaimSide, kind: SupplementaryClaimKind) throws -> Account {
        switch (side, kind) {
        case (.purchase, .lateInterest):
            return Account(code: "8155", name: "Rentekostnad leverandørgjeld", category: .expense)
        case (.purchase, .reminderFee), (.purchase, .supplierCollectionCost):
            return Account(code: "7798", name: "Annen kostnad, fradragsberettiget", category: .expense)
        case (.sale, .lateInterest):
            return Account(code: "8055", name: "Renteinntekt kundefordringer", category: .income)
        case (.sale, .reminderFee), (.sale, .ownCollectionFee), (.sale, .businessCompensation):
            return Account(code: "3900", name: "Annen driftsrelatert inntekt", category: .income)
        default:
            throw LedgerError("Denne kravtypen krever særskilt regnskapsvurdering.")
        }
    }

    /// Creates an additional claim only after the user has reviewed its
    /// evidence and debit/credit preview. No bank movement is posted here.
    @discardableResult public static func issue(side: ClaimSide, obligationID: UUID,
        kind: SupplementaryClaimKind, on issuedOn: String, dueOn: String, amountOre: Int64,
        reference: String, basis: String, attachmentPaths: [String],
        statutoryCollectionCostConfirmed: Bool = false,
        collectionNoticeDate: String? = nil, interestTerms: InterestTerms? = nil, reasonCode: String? = nil,
        state: inout LedgerState) throws -> SupplementaryClaim {
        guard DateOnly.isValid(issuedOn), DateOnly.isValid(dueOn), dueOn >= issuedOn,
              amountOre > 0, !reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !basis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !attachmentPaths.isEmpty else {
            throw LedgerError("Oppgi dato, beløp, referanse, begrunnelse og dokumentasjon for kravet.")
        }
        for path in attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        if let reasonCode, !validReasonCode(reasonCode, kind: kind) { throw LedgerError("Ugyldig grunnlag for kravtypen.") }
        try VATEngine.requireOpen(date: issuedOn, state: state)
        guard kind != .supplierCollectionCost || statutoryCollectionCostConfirmed else {
            throw LedgerError("Bekreft at dette er et lovlig inkassosalær uten MVA. En inkassotjeneste med MVA må føres som eget kjøp.")
        }
        guard !state.supplementaryClaims.contains(where: {
            $0.side == side && $0.obligationID == obligationID && $0.kind == kind && !isReversed($0, state: state) &&
            $0.reference.caseInsensitiveCompare(reference) == .orderedSame
        }) else { throw LedgerError("Et tilleggskrav med samme type og referanse finnes allerede.") }
        let originalDue: String
        switch side {
        case .purchase:
            guard let purchase = state.purchases.first(where: { $0.id == obligationID }),
                  !purchase.isCashPurchase, !PurchaseEngine.isReversed(purchase, in: state),
                  issuedOn >= purchase.invoiceDate else {
                throw LedgerError("Velg et åpent, bokført leverandørkjøp.")
            }
            originalDue = purchase.dueDate
            guard purchase.foreignDetails == nil else {
                throw LedgerError("Tilleggskrav i utenlandsk valuta krever særskilt valutavurdering.")
            }
            guard kind != .businessCompensation && kind != .ownCollectionFee else {
                throw LedgerError("Denne kravtypen gjelder ikke leverandørkjøp.")
            }
        case .sale:
            guard let invoice = state.documents.first(where: { $0.id == obligationID && $0.kind == .invoice }),
                  issuedOn >= invoice.issuedOn else {
                throw LedgerError("Velg en utstedt kundefaktura. Z-rapporter kan ikke purres her.")
            }
            originalDue = invoice.dueOn
            guard kind != .supplierCollectionCost else {
                throw LedgerError("Inkassotjenester fra leverandør krever et eget kjøpsbilag.")
            }
            if kind == .businessCompensation {
                guard LedgerEngine.organizationNumberIsValid(invoice.buyer.organizationNumber) else {
                    throw LedgerError("Standardkompensasjon kan ikke kreves fra en forbruker.")
                }
                let rates: [(String, String, Int64)] = [
                    ("2025-01-01", "2025-06-30", 47_000), ("2025-07-01", "2025-12-31", 46_000),
                    ("2026-01-01", "2026-06-30", 46_000), ("2026-07-01", "2026-12-31", 43_000)
                ]
                guard let maximum = rates.first(where: { $0.0 <= issuedOn && issuedOn <= $0.1 })?.2,
                      amountOre <= maximum else {
                    throw LedgerError("Satsen for standardkompensasjon på denne datoen må kontrolleres.")
                }
            }
            if kind == .reminderFee || kind == .ownCollectionFee {
                guard issuedOn >= DateOnly.addDays(14, to: originalDue),
                      dueOn >= DateOnly.addDays(14, to: issuedOn),
                      issuedOn.hasPrefix("2026-") else {
                    throw LedgerError("Gebyr krever gyldig skriftlig varsel og minst 14 dagers betalingsfrist.")
                }
                let maxOre: Int64 = kind == .reminderFee ? 3_800 : 11_300
                guard amountOre <= maxOre else { throw LedgerError("Gebyret er høyere enn dokumentert 2026-sats.") }
                let priorFees = state.supplementaryClaims.filter {
                    $0.side == .sale && $0.obligationID == obligationID && !isReversed($0, state: state) &&
                    ($0.kind == .reminderFee || $0.kind == .ownCollectionFee)
                }
                guard (kind == .reminderFee && priorFees.filter({ $0.kind == .reminderFee }).count < 2) ||
                      (kind == .ownCollectionFee && priorFees.filter({ $0.kind == .ownCollectionFee }).isEmpty &&
                       collectionNoticeDate.map({ DateOnly.isValid($0) && $0 > originalDue &&
                           DateOnly.addDays(14, to: $0) <= issuedOn }) == true),
                      !state.supplementaryClaims.contains(where: { $0.side == .sale && $0.obligationID == obligationID && $0.kind == .businessCompensation && !isReversed($0, state: state) }) else {
                    throw LedgerError("Kontroller tidligere varsel, gebyrgrense og eventuell standardkompensasjon.")
                }
            }
        }
        guard issuedOn > originalDue || kind == .supplierCollectionCost else {
            throw LedgerError("Et forsinkelseskrav kan først opprettes etter forfall.")
        }
        if kind == .lateInterest {
            guard side == .sale || (issuedOn >= "2025-01-01" && issuedOn <= "2026-12-31") else {
                throw LedgerError("Rentesatsen for denne datoen må kontrolleres før krav opprettes.")
            }
            if side == .sale {
                let terms = interestTerms ?? InterestTerms(method: .automatic, calculatedThrough: issuedOn)
                guard terms.calculatedThrough <= issuedOn else { throw LedgerError("Renten kan ikke beregnes etter kravdatoen.") }
                let preview: LateInterestPreview?
                do { preview = try saleInterestPreview(invoiceID: obligationID, through: terms.calculatedThrough, state: state, terms: terms) }
                catch let error as LedgerError {
                    guard error.message.hasPrefix("Forsinkelsesrenten for ") else { throw error }
                    try validateManualBusinessWithoutRates(invoiceID: obligationID, through: terms.calculatedThrough, terms: terms, state: state)
                    preview = nil
                }
                if terms.method != .automatic && basis.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 {
                    throw LedgerError("Forklar og dokumenter grunnlaget for rentekravet.")
                }
                if terms.method == .manual {
                    if terms.debtorType == .consumer && (preview == nil || amountOre > preview!.amountOre) { throw LedgerError("Manuelt beløp overstiger lovbestemt sammenligningsbeløp for forbruker.") }
                } else if preview == nil || preview!.amountOre <= 0 || preview!.amountOre != amountOre {
                    throw LedgerError("Rentebeløpet er endret. Beregn kravet på nytt før bokføring.")
                }
            }
        }
        if kind == .businessCompensation {
            guard !state.supplementaryClaims.contains(where: {
                $0.side == .sale && $0.obligationID == obligationID && !isReversed($0, state: state) &&
                [.reminderFee, .ownCollectionFee, .businessCompensation].contains($0.kind)
            }) else { throw LedgerError("Standardkompensasjon kan ikke kombineres med purre- eller inkassogebyr.") }
        }
        let standard = try expectedAccount(for: side, kind: kind)
        guard state.nextVoucherNumber > 0 && state.nextVoucherNumber < Int.max else {
            throw LedgerError("Bilagsnummer er ikke tilgjengelig.")
        }
        if let existing = state.accounts.first(where: { $0.code == standard.code }) {
            guard existing.category == standard.category && !existing.payment else {
                throw LedgerError("Konto \(standard.code) finnes med feil kontotype. Kontroller kontoplanen.")
            }
        } else {
            state.accounts.append(standard)
            state.accounts.sort { $0.code < $1.code }
        }
        let claim = SupplementaryClaim(side: side, obligationID: obligationID, kind: kind,
            issuedOn: issuedOn, dueOn: dueOn, amountOre: amountOre, account: standard.code,
            reference: reference, basis: basis, attachmentPaths: attachmentPaths,
            interestThrough: side == .sale && kind == .lateInterest ? (interestTerms?.calculatedThrough ?? issuedOn) : nil,
            collectionNoticeDate: kind == .ownCollectionFee ? collectionNoticeDate : nil,
            statutoryCollectionCostConfirmed: kind == .supplierCollectionCost ? statutoryCollectionCostConfirmed : nil,
            interestTerms: side == .sale && kind == .lateInterest ? interestTerms : nil, reasonCode: reasonCode)
        let postings = postings(for: claim)
        let entry = JournalEntry(id: claim.journalID, number: state.nextVoucherNumber, date: issuedOn,
            memo: "Tilleggskrav · \(kind.norwegianName) · \(basis)", reference: reference,
            postings: postings, attachmentPaths: attachmentPaths, source: .supplementaryClaim,
            sourceID: claim.id)
        state.supplementaryClaims.append(claim)
        state.journal.append(entry)
        state.nextVoucherNumber += 1
        return claim
    }

    public static func postings(for claim: SupplementaryClaim) -> [Posting] {
        claim.side == .purchase
          ? [Posting(account: claim.account, amountOre: claim.amountOre),
             Posting(account: "2400", amountOre: -claim.amountOre)]
          : [Posting(account: "1500", amountOre: claim.amountOre),
             Posting(account: claim.account, amountOre: -claim.amountOre)]
    }

    public static func outstanding(claimID: UUID, state: LedgerState) -> Int64 {
        guard let claim = state.supplementaryClaims.first(where: { $0.id == claimID }) else { return 0 }
        if isReversed(claim, state: state) { return 0 }
        return (try? checkedOutstanding(claim: claim, state: state)) ?? 0
    }

    private static func checkedOutstanding(claim: SupplementaryClaim, state: LedgerState) throws -> Int64 {
        let sales = state.payments.filter { !LedgerEngine.isPaymentReversed($0, in: state) }
            .flatMap(\.claimAllocations).filter { $0.claimID == claim.id }.map(\.amountOre)
        let purchases = state.purchasePayments.filter { !PurchaseEngine.isReversed($0, in: state) }
            .flatMap(\.claimAllocations).filter { $0.claimID == claim.id }.map(\.amountOre)
        return try Money.sum([claim.amountOre, try Money.negate(Money.sum(sales + purchases))])
    }

    @discardableResult public static func reverse(claimID: UUID, on date: String, reason: String,
                                                   state: inout LedgerState) throws -> JournalEntry {
        guard let claim = state.supplementaryClaims.first(where: { $0.id == claimID }),
              !isReversed(claim, state: state), DateOnly.isValid(date), date >= claim.issuedOn,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !(claim.side == .sale && claim.kind == .lateInterest && state.supplementaryClaims.contains(where: {
                  $0.id != claim.id && $0.side == .sale && $0.kind == .lateInterest &&
                  $0.obligationID == claim.obligationID && !isReversed($0, state: state) &&
                  ($0.interestThrough ?? "") > (claim.interestThrough ?? "")
              })),
              try checkedOutstanding(claim: claim, state: state) == claim.amountOre,
              let original = state.journal.first(where: { $0.id == claim.journalID }),
              state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else {
            throw LedgerError("Kravet kan ikke tilbakeføres. Angre tilhørende betalinger først.")
        }
        try VATEngine.requireOpen(date: date, state: state)
        var candidate = state
        let entry = try LedgerEngine.reversed(original, number: candidate.nextVoucherNumber,
            on: date, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines), source: .supplementaryClaimReversal)
        candidate.journal.append(entry); candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return entry
    }

    public static func validatedAllocationTotal(_ allocations: [ClaimAllocation], side: ClaimSide,
        obligationID: UUID, on date: String, state: LedgerState) throws -> Int64 {
        guard Set(allocations.map(\.claimID)).count == allocations.count else {
            throw LedgerError("Samme tilleggskrav er fordelt flere ganger.")
        }
        for allocation in allocations {
            guard allocation.amountOre > 0,
                  let claim = state.supplementaryClaims.first(where: { $0.id == allocation.claimID }),
                  claim.side == side, claim.obligationID == obligationID, claim.issuedOn <= date,
                  allocation.amountOre <= outstanding(claimID: claim.id, state: state) else {
                throw LedgerError("Fordelingen overstiger et utestående tilleggskrav.")
            }
        }
        return try Money.sum(allocations.map(\.amountOre))
    }

    public static func validate(_ state: LedgerState) throws {
        guard Set(state.supplementaryClaims.map(\.id)).count == state.supplementaryClaims.count,
              Set(state.supplementaryClaims.map(\.journalID)).count == state.supplementaryClaims.count else {
            throw LedgerError("Dupliserte tilleggskrav.")
        }
        for claim in state.supplementaryClaims {
            let expected = try expectedAccount(for: claim.side, kind: claim.kind)
            if let code = claim.reasonCode, !validReasonCode(code, kind: claim.kind) { throw LedgerError("Ugyldig lagret kravgrunnlag.") }
            guard claim.amountOre > 0, DateOnly.isValid(claim.issuedOn), DateOnly.isValid(claim.dueOn),
                  claim.dueOn >= claim.issuedOn, claim.account == expected.code,
                  state.accounts.contains(where: { $0.code == expected.code && $0.category == expected.category }),
                  !claim.reference.isEmpty, !claim.basis.isEmpty, !claim.attachmentPaths.isEmpty,
                  let entry = state.journal.first(where: { $0.id == claim.journalID }),
                  entry.source == .supplementaryClaim, entry.sourceID == claim.id,
                  entry.date == claim.issuedOn, entry.reference == claim.reference,
                  entry.attachmentPaths == claim.attachmentPaths, entry.postings == postings(for: claim),
                  entry.vat.isEmpty else { throw LedgerError("Tilleggskravet mangler gyldig dokumentasjon eller bokføring.") }
            if claim.side == .sale && claim.kind == .lateInterest {
                guard let through = claim.interestThrough, DateOnly.isValid(through), through <= claim.issuedOn,
                      claim.interestTerms == nil || claim.interestTerms?.calculatedThrough == through else { throw LedgerError("Rentekravet mangler beregningsperiode.") }
                if let terms = claim.interestTerms {
                    if terms.method != .automatic && terms.debtorType == nil { throw LedgerError("Rentekravet mangler kundetype.") }
                    if terms.debtorType == .business && terms.method != .automatic && terms.businessConfirmed != true { throw LedgerError("Rentekravet mangler bekreftelse på næringsforhold.") }
                    if terms.method == .agreed {
                        guard let bp = terms.agreedBasisPoints, (0...100_000).contains(bp), let effective = terms.agreedEffectiveFrom,
                              DateOnly.isValid(effective), effective <= through else { throw LedgerError("Avtalt rentesats mangler grunnlag.") }
                    }
                }
            }
            if claim.kind == .supplierCollectionCost && claim.statutoryCollectionCostConfirmed != true {
                throw LedgerError("Inkassosalæret mangler bekreftelse på grunnlag uten MVA.")
            }
            if claim.kind == .ownCollectionFee {
                guard let notice = claim.collectionNoticeDate, DateOnly.isValid(notice),
                      DateOnly.addDays(14, to: notice) <= claim.issuedOn else {
                    throw LedgerError("Egeninkasso mangler dokumentert varsel.")
                }
            }
            for path in claim.attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
            switch claim.side {
            case .purchase:
                guard state.purchases.contains(where: { $0.id == claim.obligationID }) else {
                    throw LedgerError("Tilleggskravet mangler leverandørkjøp.")
                }
            case .sale:
                guard state.documents.contains(where: { $0.id == claim.obligationID && $0.kind == .invoice }) else {
                    throw LedgerError("Tilleggskravet mangler kundefaktura.")
                }
            }
            let balance = try checkedOutstanding(claim: claim, state: state)
            guard balance >= 0, !isReversed(claim, state: state) || balance == claim.amountOre else {
                throw LedgerError("Et tilleggskrav er betalt med mer enn kravet.")
            }
        }
    }
}
