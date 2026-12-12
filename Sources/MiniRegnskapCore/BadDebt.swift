import Foundation

// MARK: - K2: Receivables, inkasso and bad debt
//
// Accounting loss, income-tax deduction and VAT correction are three
// independent decisions (MVAL § 4-7, FMVA §§ 4-7-1 and 4-7-2;
// Skatteloven § 6-2, FSFIN § 6-2-1). A receivable can be impaired in
// the accounts without qualifying for a tax deduction or a VAT
// correction, so no single flag in this file authorizes more than one
// outcome. Every assessment stores its own evidence, rule basis and
// date. The engine never guesses a VAT account or code.
//
// VAT reporting contract (Round 5, R5-02 — Work's Round 4 audit proved
// the Round 4 approach wrong): the correction is posted to GL account
// 2700 like the original output VAT, but its VAT breakdown uses the
// INPUT code of the same rate (25 % → code 1, 15 % → code 11,
// 12 % → code 13) with the deductible (negative) sign. In the loss
// period's VAT report the correction therefore appears as an input-VAT
// adjustment with no sales base — the original period's sales and
// output VAT stay untouched, exactly as MVAL § 4-7 and
// MVA-håndboken M-4-7.2 require. Recovery mirrors the breakdown with
// the opposite sign. MVA V2 (Antigravity's module) is not touched.
//
// Round 8A (Work Round 7 findings R7-02…R7-06): assessments are
// consumed only against authoritative state. A booking compares the
// invoice's immutable seller snapshot with the ledger's own company
// (R7-02), refuses an assessment superseded by a recorded newer
// revision (R7-03, via the append-only `LedgerState.assessmentHistory`
// and the cases themselves), re-derives the FMVA § 4-7-1 (1) b
// reminder ground and the secured cap AS OF the write-off date from
// current facts instead of trusting the mutable assessment object
// (R7-04, R7-05), and requires a real assessment date on the
// accounting leg too (R7-06). Every rejection happens before any
// mutation; consumption is recorded in the same atomic state as the
// case and journal it authorizes.
//
// Round 8B (Work Round 8A findings R8A-A/B/C, R7-06; owner decisions
// D8B-1…D8B-4): the repository commit boundary now enforces the
// assessment history's append-only prefix and validates appended
// entries, so a recorded superseding decision can no longer be
// deleted and replayed around (D8B-1). Security is an authoritative,
// versioned ledger fact — append-only `LedgerState.securityEvents`
// with type, recoverable value, effective date and evidence — and a
// booking derives the secured portion from the latest effective
// event, with the evaluator's own stamped arithmetic detecting a
// lowered `securedAmountOre` before any event exists (D8B-2). The
// six-month/three-reminder ground additionally requires one document
// reference per reminder and a recorded normal-interval review at
// booking (D8B-3), and the accounting leg separates the review date
// from the documented fact date exactly like the VAT leg (D8B-4).
//
// Round 9 Architecture (Work Round 9 audit; directive
// MUSE_ROUND9_ARCHITECTURE_REMEDIATION_DIRECTIVE §§4–5): facts beat
// assertions at every booking boundary. (1) A booking no longer
// ESTABLISHES the security position from the assessment — the
// position (including zero) must already exist as a recorded,
// verified security event; a text-only unreviewed event is history,
// not a fact that can carry a correction. (2) The FMVA § 4-7-1 (1) b
// reminders must exist as recorded `collectionReminderEvents`, one
// sending event per claimed date; several events may share one
// evidence file. (3) The related-party extension is computed from
// documented `VATDeadlineExtensionPeriod`s — a bare day count is
// unverified and fails closed. (4) The two related-party origins are
// verified separately: the 24-month clock against the invoice's own
// issued date, the transition term against the original VAT posting.
// (5) The evaluated-outstanding stamp is re-derived at FIRST
// consumption only, so the designed flow of several partial
// write-offs under one assessment survives its own first booking.

/// Collection and assessment lifecycle of one customer receivable.
public enum BadDebtStatus: String, Codable, CaseIterable {
    case outstanding, overdue, reminderIssued, inkassovarselIssued, disputed,
         collectionInProgress, settled, badDebtAssessment, writtenOff, recoveredAfterWriteOff
}

/// The alternative grounds in FMVA § 4-7-1 first paragraph. They are
/// alternatives, not cumulative requirements.
public enum BadDebtVATGround: String, Codable, CaseIterable {
    /// a) unsuccessful enforcement or collection (tvangsinndrivelse/inkasso)
    case unsuccessfulEnforcement
    /// b) unpaid six months after due date, at least three reminders at
    /// normal intervals and appropriate collection activity
    case sixMonthsThreeReminders
    /// c) public debt negotiation, bankruptcy, liquidation or winding-up
    /// showing insufficient coverage
    case insolvencyProceedings
    /// d) an overall assessment clearly establishes non-recoverability
    /// because of the debtor's inability to pay
    case clearlyNonRecoverable

    public static let debtRemissionOrComposition: BadDebtVATGround = .insolvencyProceedings
}

public enum AssessmentDecision: String, Codable {
    case eligible, notEligible, undecided

    public static let ineligible: AssessmentDecision = .notEligible
}

/// Accounting impairment assessment (regnskapsloven): the receivable is
/// written down because recovery is doubtful, regardless of the tax and
/// VAT outcomes.
public struct AccountingLossAssessment: Codable, Equatable {
    public var decision: AssessmentDecision
    public var evidence: [String]
    public var note: String
    public var assessedOn: String
    /// Round 8A (R7-02/R7-03): durable, versioned assessment identity,
    /// mirroring the VAT assessment's Round 7 identity. The evaluator
    /// stamps `id`, `invoiceID`, `revision` and the issuing company's
    /// organization number (taken from the invoice's immutable seller
    /// snapshot) when it is given the invoice. When a booking consumes
    /// an identified accounting assessment, the stamp is enforced at
    /// the booking boundary (company and invoice binding, supersession
    /// against the append-only assessment history) and the consumption
    /// is recorded. All four fields are optional so legacy assessments
    /// decode unchanged; an unidentified accounting assessment keeps
    /// the pre-Round-8A behaviour (decision + reviewable evidence +
    /// a valid assessment date — R7-06), because the supplied test
    /// suite and the current UI construct accounting assessments
    /// without an invoice context.
    public var id: UUID?
    public var invoiceID: UUID?
    public var revision: Int?
    public var companyOrganizationNumber: String?
    /// Round 8B (D8B-4): the date the FACTS behind the assessment
    /// were established, when documented separately from the review
    /// date. `assessedOn` is when a reviewer looked at the case; it
    /// is not, by itself, proof the loss existed then. A review made
    /// on 1 September may document a loss whose facts demonstrably
    /// existed on 1 August, and only the documented fact date can
    /// carry a booking back to August — Work's Round 8A probe booked
    /// an August write-off on a September assessment with no fact
    /// date at all. When nil, the assessment date is the earliest
    /// verifiable date and it governs (the same rule the VAT leg has
    /// applied since Round 6). Optional so legacy assessments decode
    /// unchanged.
    public var factsEstablishedOn: String?
    public init(decision: AssessmentDecision = .undecided, evidence: [String] = [], note: String = "", assessedOn: String = "",
                id: UUID? = nil, invoiceID: UUID? = nil, revision: Int? = nil, companyOrganizationNumber: String? = nil,
                factsEstablishedOn: String? = nil) {
        self.decision = decision; self.evidence = evidence; self.note = note; self.assessedOn = assessedOn
        self.id = id; self.invoiceID = invoiceID; self.revision = revision
        self.companyOrganizationNumber = companyOrganizationNumber
        self.factsEstablishedOn = factsEstablishedOn
    }
}

/// Income-tax deduction assessment (Skatteloven § 6-2, FSFIN § 6-2-1),
/// decided independently of the accounting and VAT assessments.
public struct IncomeTaxDeductionAssessment: Codable, Equatable {
    public var decision: AssessmentDecision
    public var relatedParty: Bool
    /// Whether the deduction was ACTUALLY claimed in the tax return —
    /// a separate fact from eligibility (Round 6, R6-07/F-05). A loss
    /// can be eligible yet never deducted, and only the actual
    /// treatment decides whether a later recovery is taxable income.
    /// nil means the fact has not been recorded. Round 7 (NEW-03 /
    /// owner decision C-2): an unrecorded fact no longer falls back
    /// to the eligibility decision — recovery classification fails
    /// closed with "Krever manuell avklaring" until the actual
    /// treatment is documented (see BadDebtEngine.recordRecovery).
    /// Optional so legacy assessments decode unchanged.
    public var deductionActuallyClaimed: Bool?
    /// Tax year the deduction was claimed in, when claimed.
    public var deductionTaxYear: Int?
    /// FIX-F (K2-F09): true when the claimed/not-claimed fact was explicitly chosen
    /// in the UI. nil on legacy assessments recorded with the old silent `true`
    /// default — flagged for review, never silently re-labelled.
    public var deductionClaimAttested: Bool?
    public var evidence: [String]
    public var note: String
    public var assessedOn: String
    public init(decision: AssessmentDecision = .undecided, relatedParty: Bool = false, deductionActuallyClaimed: Bool? = nil, deductionTaxYear: Int? = nil, deductionClaimAttested: Bool? = nil, evidence: [String] = [], note: String = "", assessedOn: String = "") {
        self.decision = decision; self.relatedParty = relatedParty
        self.deductionActuallyClaimed = deductionActuallyClaimed; self.deductionTaxYear = deductionTaxYear
        self.deductionClaimAttested = deductionClaimAttested
        self.evidence = evidence; self.note = note; self.assessedOn = assessedOn
    }
}

/// VAT correction assessment (MVAL § 4-7, FMVA §§ 4-7-1, 4-7-2),
/// decided independently of the accounting and tax assessments.
/// Round 9 (P0-C3): the recorded human review behind the FMVA
/// § 4-7-1 (1) b interval judgement. Round 8B required one document
/// reference per reminder plus a Boolean `normalIntervalsReviewed`;
/// Work's Round 8B probe satisfied both with the same nonexistent
/// path three times and the flag set — a Boolean is an assertion,
/// not a review. A review is a traceable decision record: WHO
/// reviewed, WHEN, and on WHAT basis they concluded the reminders
/// were sent at normal intervals with appropriate collection
/// activity. No fixed interval in days is encoded anywhere: the
/// law sets no number, so the judgement stays human — but it must
/// exist as attributable content, and the booking boundary checks
/// that it postdates the last reminder it covers.
public struct ReminderIntervalReview: Codable, Equatable {
    public var reviewer: String
    public var reviewedOn: String
    public var rationale: String
    public init(reviewer: String, reviewedOn: String, rationale: String) {
        self.reviewer = reviewer; self.reviewedOn = reviewedOn; self.rationale = rationale
    }
}

/// Round 9 Architecture (directive §4.2): the kind of proceeding
/// that extends the 24-month related-party period under FMVA
/// § 4-7-2 (1) — the period extends while the debtor is in public
/// debt negotiations (gjeldsforhandling), estate administration
/// (bobehandling) or reconstruction negotiations
/// (rekonstruksjonsforhandlinger).
public enum VATDeadlineExtensionKind: String, Codable, CaseIterable {
    case gjeldsforhandling
    case bobehandling
    case rekonstruksjon
}

/// One documented period that extends the 24-month related-party
/// deadline (Round 9 Architecture, directive §4.2; W9A-01/W9A-02). An
/// extension is a structured fact — the kind of proceeding, its start
/// date, optional end date (nil = ongoing proceeding), the evidence it
/// rests on and the named reviewer — and the extension in days is
/// COMPUTED from the periods (overlapping periods counted once) up to
/// the evaluation anchor. An ongoing period counts up to the anchor.
public struct VATDeadlineExtensionPeriod: Codable, Equatable {
    public var kind: VATDeadlineExtensionKind
    public var startOn: String
    public var endOn: String?
    public var evidence: [String]
    public var reviewer: String
    public init(kind: VATDeadlineExtensionKind, startOn: String, endOn: String? = nil,
                evidence: [String] = [], reviewer: String) {
        self.kind = kind; self.startOn = startOn; self.endOn = endOn
        self.evidence = evidence; self.reviewer = reviewer
    }
}

/// Round 9 Architecture (W9A-07 / directive §7.1): basis for the
/// statutory 24-month clock start under FMVA § 4-7-2 (1).
public enum InvoicingBasis: String, Codable {
    case issued
    case shouldHaveBeen
}

/// Round 9 Architecture (W9A-07 / directive §7.5 / audit §5): tri-state
/// related-party basis across the claim's lifetime (FMVA § 4-7-2 (2)).
public enum RelatedPartyBasis: Codable, Equatable {
    case related(evidence: [String])
    case confirmedUnrelated(basisText: String, reviewer: String)
    case unknown

    private enum CodingKeys: String, CodingKey {
        case type, evidence, basisText, reviewer
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "related":
            let ev = try c.decodeIfPresent([String].self, forKey: .evidence) ?? []
            self = .related(evidence: ev)
        case "confirmedUnrelated":
            let text = try c.decode(String.self, forKey: .basisText)
            let rev = try c.decode(String.self, forKey: .reviewer)
            self = .confirmedUnrelated(basisText: text, reviewer: rev)
        case "unknown":
            self = .unknown
        default:
            self = .unknown
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .related(let ev):
            try c.encode("related", forKey: .type)
            try c.encode(ev, forKey: .evidence)
        case .confirmedUnrelated(let text, let rev):
            try c.encode("confirmedUnrelated", forKey: .type)
            try c.encode(text, forKey: .basisText)
            try c.encode(rev, forKey: .reviewer)
        case .unknown:
            try c.encode("unknown", forKey: .type)
        }
    }
}

/// FIX-A (K2-F01): explicit tri-state relationship input from UI → Bridge → Core.
/// `unknown` is the fail-closed default: a missing field in the bridge payload
/// decodes as unknown, never as a silently confirmed unrelated party.
public enum RelationshipStatusInput: String, Codable, Equatable {
    case unknown
    case related
    case confirmedUnrelated
}

/// FIX-A/C/D (K2-F01/F03/F04): the explicitly attested K2 workflow facts that
/// previously defaulted silently. The bridge always fills this from the UI;
/// Core never infers any of these facts on its own. Every field is optional
/// or `unknown` so a half-filled form fails closed instead of guessing.
public struct K2RelationshipAndFactsInput: Codable, Equatable {
    public var relationshipStatus: RelationshipStatusInput
    /// Evidence backing a `.related` declaration.
    public var relatedPartyEvidence: [String] = []
    /// Ownership-specific rationale backing `.confirmedUnrelated` — a fact of its
    /// own, never the loss-basis rationale (K2-F01).
    public var relatedPartyBasisText: String = ""
    /// FIX-C (K2-F03): the attested invoicing basis for the 24-month clock.
    /// nil means the question has not been answered — the VAT branch blocks.
    public var invoicingBasis: InvoicingBasis?
    /// The attested date MVA was (or should have been) invoiced. For
    /// `.shouldHaveBeen` this must be ≤ the actual issuedOn date.
    public var invoicedOnAttested: String? = nil
    public var invoicedOnEvidence: [String] = []
    public var invoicedOnReviewer: String? = nil
    /// FIX-D (K2-F04): the separately attested reminder-interval / collection
    /// activity review behind FMVA § 4-7-1 (1) b. All three fields must be
    /// supplied for ground b; reminder counts never imply this review.
    public var intervalReviewReviewer: String? = nil
    public var intervalReviewReviewedOn: String? = nil
    public var intervalReviewRationale: String? = nil
    public init(relationshipStatus: RelationshipStatusInput = .unknown,
                relatedPartyEvidence: [String] = [],
                relatedPartyBasisText: String = "",
                invoicingBasis: InvoicingBasis? = nil,
                invoicedOnAttested: String? = nil,
                invoicedOnEvidence: [String] = [],
                invoicedOnReviewer: String? = nil,
                intervalReviewReviewer: String? = nil,
                intervalReviewReviewedOn: String? = nil,
                intervalReviewRationale: String? = nil) {
        self.relationshipStatus = relationshipStatus
        self.relatedPartyEvidence = relatedPartyEvidence
        self.relatedPartyBasisText = relatedPartyBasisText
        self.invoicingBasis = invoicingBasis
        self.invoicedOnAttested = invoicedOnAttested
        self.invoicedOnEvidence = invoicedOnEvidence
        self.invoicedOnReviewer = invoicedOnReviewer
        self.intervalReviewReviewer = intervalReviewReviewer
        self.intervalReviewReviewedOn = intervalReviewReviewedOn
        self.intervalReviewRationale = intervalReviewRationale
    }
}

/// FIX-B (K2-F02 / K2-F13): append-only attestation for one recorded recovery.
/// Carries the idempotency key so a retried submit replays the same journal,
/// plus the declared/ reviewed-by names and evidence that were previously
/// collected but never persisted (F13). Names are attestations, not identity
/// verification.
public struct RecoveryAttestation: Codable, Equatable, Identifiable {
    public let id: UUID
    public let journalID: UUID
    public let idempotencyKey: String
    public let amountOre: Int64
    public let date: String
    public let bankAccount: String
    /// FIX2-D (K2-F18): the stable identity of the bank account the user
    /// actually selected, when one was selected. The GL code in
    /// `bankAccount` is the code posted at record time (derived from the
    /// bank's mapping); two banks sharing a GL stay distinguishable on
    /// reopen. Legacy recoveries recorded before this field decode as
    /// nil and are never re-assigned from the GL.
    public let bankAccountID: UUID?
    public let declaredBy: String
    public let reviewedBy: String
    public let evidence: [String]
    public let recordedOn: String
    public init(id: UUID = UUID(), journalID: UUID, idempotencyKey: String, amountOre: Int64,
                date: String, bankAccount: String, bankAccountID: UUID? = nil,
                declaredBy: String, reviewedBy: String,
                evidence: [String], recordedOn: String) {
        self.id = id; self.journalID = journalID; self.idempotencyKey = idempotencyKey
        self.amountOre = amountOre; self.date = date; self.bankAccount = bankAccount
        self.bankAccountID = bankAccountID
        self.declaredBy = declaredBy; self.reviewedBy = reviewedBy
        self.evidence = evidence; self.recordedOn = recordedOn
    }

    private enum CodingKeys: String, CodingKey {
        case id, journalID, idempotencyKey, amountOre, date, bankAccount, bankAccountID,
             declaredBy, reviewedBy, evidence, recordedOn
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        journalID = try c.decode(UUID.self, forKey: .journalID)
        idempotencyKey = try c.decode(String.self, forKey: .idempotencyKey)
        amountOre = try c.decode(Int64.self, forKey: .amountOre)
        date = try c.decode(String.self, forKey: .date)
        bankAccount = try c.decode(String.self, forKey: .bankAccount)
        bankAccountID = try c.decodeIfPresent(UUID.self, forKey: .bankAccountID)
        declaredBy = try c.decode(String.self, forKey: .declaredBy)
        reviewedBy = try c.decode(String.self, forKey: .reviewedBy)
        evidence = try c.decode([String].self, forKey: .evidence)
        recordedOn = try c.decode(String.self, forKey: .recordedOn)
    }
}

/// FIX2-A (K2-F14 / K2-F15): one committed K2 business operation, keyed by
/// the random operation ID the UI mints per business intent (never derived
/// from business fields). The registry enforces uniqueness of
/// (company, operation ID): the same ID with the same canonical payload
/// replays the recorded result (the outcome is marked `replayed`), and the
/// same ID with a different payload is rejected — two genuinely identical
/// recoveries or write-offs carry two different IDs and both book.
public struct CommittedOperationRecord: Codable, Equatable, Identifiable {
    public let id: UUID
    public let operationID: String
    /// "badDebtRecovery" / "badDebtWriteOff" / "badDebtRecoveryReversal".
    public let kind: String
    public let companyOrganizationNumber: String
    /// Canonical fingerprint of the whole payload the operation committed.
    public let payloadFingerprint: String
    public let badDebtCaseID: UUID?
    public let journalID: UUID?
    public let recordedOn: String
    public init(id: UUID = UUID(), operationID: String, kind: String,
                companyOrganizationNumber: String, payloadFingerprint: String,
                badDebtCaseID: UUID? = nil, journalID: UUID? = nil, recordedOn: String) {
        self.id = id; self.operationID = operationID; self.kind = kind
        self.companyOrganizationNumber = companyOrganizationNumber
        self.payloadFingerprint = payloadFingerprint
        self.badDebtCaseID = badDebtCaseID; self.journalID = journalID
        self.recordedOn = recordedOn
    }
}

/// FIX2-B (K2-F16): a preview receipt ISSUED AND STORED BY CORE when a
/// write-off preview runs. The commit must present this receipt (by id);
/// the receipt binds the preview to the company, the invoice, the exact
/// canonical payload, the ledger revision it was issued against and the
/// SHA-256 digests of the evidence bytes the preview actually saw — not
/// an evidence count. Changing any evidence bytes between preview and
/// commit, presenting another case's receipt, a stale revision or a
/// different payload all fail closed. A receipt is single-use: it is
/// consumed by the journal of the commit that used it, and a newer
/// preview for the same invoice supersedes the unconsumed older ones.
/// Receipts persist in the ledger, so a restart between preview and
/// commit keeps the receipt valid as long as the state revision is
/// unchanged; any other committed change invalidates it cleanly and
/// forces a fresh preview. Digests protect integrity from the moment of
/// observation only — never the legal authenticity of a document.
public struct WriteOffPreviewReceipt: Codable, Equatable, Identifiable {
    public let id: UUID
    public let companyOrganizationNumber: String
    public let invoiceID: UUID
    public let payloadFingerprint: String
    /// The ledger revision the receipt is valid for (the revision of the
    /// state as persisted by the preview's own commit).
    public let stateRevision: Int
    /// SHA-256 digests (hex) of the evidence content the preview saw.
    public let evidenceDigests: [String]
    public let issuedOn: String
    public internal(set) var consumedByJournalID: UUID?
    public internal(set) var supersededByReceiptID: UUID?
    public init(id: UUID = UUID(), companyOrganizationNumber: String, invoiceID: UUID,
                payloadFingerprint: String, stateRevision: Int, evidenceDigests: [String],
                issuedOn: String, consumedByJournalID: UUID? = nil, supersededByReceiptID: UUID? = nil) {
        self.id = id; self.companyOrganizationNumber = companyOrganizationNumber; self.invoiceID = invoiceID
        self.payloadFingerprint = payloadFingerprint; self.stateRevision = stateRevision
        self.evidenceDigests = evidenceDigests; self.issuedOn = issuedOn
        self.consumedByJournalID = consumedByJournalID
        self.supersededByReceiptID = supersededByReceiptID
    }
}

/// FIX2-A (K2-F14): outcome of a recovery recording, distinguishing a
/// genuine first booking from an idempotent replay of the same operation.
public struct BadDebtRecoveryOutcome: Equatable {
    public let updatedCase: BadDebtCase
    public let replayed: Bool
    public let journalID: UUID?
    public init(updatedCase: BadDebtCase, replayed: Bool, journalID: UUID?) {
        self.updatedCase = updatedCase; self.replayed = replayed; self.journalID = journalID
    }
}

/// FIX2-A (K2-F15): outcome of a write-off commit, same replay distinction.
public struct BadDebtWriteOffOutcome: Equatable {
    public let updatedCase: BadDebtCase
    public let replayed: Bool
    public let journalID: UUID?
    public init(updatedCase: BadDebtCase, replayed: Bool, journalID: UUID?) {
        self.updatedCase = updatedCase; self.replayed = replayed; self.journalID = journalID
    }
}

/// A reviewed legacy VAT-origin assertion. Names are recorded attestations,
/// not authentication; evidence must be an imported, immutable bilag.
public struct ManualVATOriginVerification: Codable, Equatable, Identifiable {
    public let id: UUID
    public let invoiceID: UUID
    public let journalID: UUID
    public let companyOrganizationNumber: String
    public let year: Int
    public let term: Int
    public let declaredBy: String
    public let reviewedBy: String
    public let reviewedOn: String
    public let evidencePaths: [String]
    public let rationale: String
    public let priorEventID: UUID?
    public init(id: UUID = UUID(), invoiceID: UUID, journalID: UUID, companyOrganizationNumber: String,
                year: Int, term: Int, declaredBy: String, reviewedBy: String, reviewedOn: String,
                evidencePaths: [String], rationale: String, priorEventID: UUID? = nil) {
        self.id=id; self.invoiceID=invoiceID; self.journalID=journalID; self.companyOrganizationNumber=companyOrganizationNumber
        self.year=year; self.term=term; self.declaredBy=declaredBy; self.reviewedBy=reviewedBy; self.reviewedOn=reviewedOn
        self.evidencePaths=evidencePaths; self.rationale=rationale; self.priorEventID=priorEventID
    }
}

public enum CollectionWorkflowKind: String, Codable { case reminder, inkassoNotice, collectionCase, dispute, disputeResolved }
public struct CollectionWorkflowEvent: Codable, Equatable, Identifiable {
    public let id: UUID
    public let invoiceID: UUID
    public let companyOrganizationNumber: String
    public let kind: CollectionWorkflowKind
    public let occurredOn: String
    public let recordedOn: String
    public let channel: String
    public let deadline: String?
    public let evidencePaths: [String]
    public let declaredBy: String
    public let reviewedBy: String
    public let rationale: String
    public init(id: UUID = UUID(), invoiceID: UUID, companyOrganizationNumber: String, kind: CollectionWorkflowKind,
                occurredOn: String, recordedOn: String, channel: String, deadline: String?, evidencePaths: [String],
                declaredBy: String, reviewedBy: String, rationale: String) {
        self.id=id; self.invoiceID=invoiceID; self.companyOrganizationNumber=companyOrganizationNumber; self.kind=kind
        self.occurredOn=occurredOn; self.recordedOn=recordedOn; self.channel=channel; self.deadline=deadline
        self.evidencePaths=evidencePaths; self.declaredBy=declaredBy; self.reviewedBy=reviewedBy; self.rationale=rationale
    }
}

public enum OriginalVATProvenance: String, Codable, Equatable {
    case recorded
    case verifiedManual
    case derivedFromJournalDate
}

/// Round 9 Architecture (W9A-07 / directive §7.3, W9A-R2): the original VAT reporting
/// term and journal origin.
public struct OriginalVATOrigin: Equatable {
    public let journalID: UUID
    public let date: String
    public let year: Int
    public let term: Int
    public let provenance: OriginalVATProvenance
    public var isPre2026: Bool {
        // Transition rule in LOV-2025-12-22-121 part III:
        // VAT calculated in a term ending <= 2025 follows pre-2026 law;
        // from term 1/2026 new rules apply.
        return year <= 2025
    }
}

public struct VATAdjustmentAssessment: Codable, Equatable {
    public var decision: AssessmentDecision
    public var ground: BadDebtVATGround?
    /// Portion of the receivable covered by collateral, guarantees or
    /// other security; that portion is not lost.
    public var securedAmountOre: Int64
    public var eligibleAmountOre: Int64
    public var reminderDates: [String]
    public var enforcementDocumented: Bool
    public var collectionActivityDocumented: Bool
    public var insolvencyDocumented: Bool
    public var overallAssessmentDocumented: Bool
    public var relatedParty: Bool
    /// Date the VAT was invoiced or should have been invoiced; the
    /// 24-month period under FMVA § 4-7-2 (1) runs from this date,
    /// never from the due date.
    public var vatInvoicedDate: String
    /// Calendar year of the VAT reporting period the output VAT belongs
    /// to; periods in 2025 or earlier follow the pre-2026 law
    /// (transition rule in LOV-2025-12-22-121 part III).
    public var vatPeriodYear: Int
    /// Days the 24-month period is extended while the debtor is in
    /// public debt negotiations, bankruptcy estate administration or
    /// reconstruction negotiations (FMVA § 4-7-2 (1)). Round 9
    /// Architecture (§4.2): this number is no longer an input — the
    /// evaluator COMPUTES it from `extensionPeriods`, and the
    /// booking boundary re-computes it and fails closed when the
    /// stored number disagrees. The field is kept so the computed
    /// extension stays visible on the assessment and in history.
    public var extensionDays: Int
    /// Round 9 Architecture (§4.2): the documented proceeding
    /// periods the extension is computed from; see
    /// VATDeadlineExtensionPeriod. Optional so legacy assessments
    /// decode unchanged; a legacy assessment carrying
    /// `extensionDays > 0` without periods is unverified and fails
    /// closed at booking — it must be re-issued with the periods
    /// documented, never silently trusted.
    public var extensionPeriods: [VATDeadlineExtensionPeriod]?
    public var deadlineDate: String?
    /// Date the factual grounds for the assessment actually occurred
    /// (for example the date insolvency was declared), when documented
    /// separately from the assessment date. Round 6 (R6-06/F-10): a
    /// later assessment may document facts that genuinely existed
    /// earlier, but a VAT correction can only be booked in a period
    /// once its grounds existed. When this is nil, the assessment date
    /// is the earliest date the engine can verify, and it governs.
    /// Optional so legacy assessments decode unchanged.
    public var factsEstablishedOn: String?
    public var evidence: [String]
    public var note: String
    public var assessedOn: String
    /// Round 7 (NEW-02): durable, versioned assessment identity. The
    /// evaluator stamps `id`, the invoice the assessment was made for
    /// (`invoiceID`) and `revision` (1 for a first assessment). A
    /// write-off only consumes an ELIGIBLE assessment whose binding
    /// resolves to the very invoice being written off; an eligible
    /// assessment without a binding (created before this identity
    /// existed, or assembled by hand) is not trusted for a new VAT
    /// correction — it must be re-issued by the evaluator or manually
    /// clarified ("Krever manuell avklaring"). Round 8A (R7-02)
    /// showed the structural binding alone is not enough when a
    /// whole state is copied and re-labelled with another company:
    /// the evaluator therefore also stamps `companyOrganizationNumber`
    /// (below) from the invoice's seller snapshot, and the booking
    /// boundary compares both the stamp and the snapshot against the
    /// ledger's own company. All identity fields are optional so
    /// legacy assessments decode unchanged.
    public var id: UUID?
    public var invoiceID: UUID?
    public var revision: Int?
    /// Round 8A (R7-02): the organization number of the company the
    /// assessment was issued for, stamped by the evaluator from the
    /// invoice's immutable seller snapshot. Round 7 bound the
    /// assessment to the invoice ID only; Work's Round 7 probe copied
    /// a whole state, changed the company and re-used the same
    /// invoice UUID in the other company, and the correction booked.
    /// At the booking boundary the stamp — and, independently, the
    /// invoice's seller snapshot — must agree with the ledger's own
    /// company; a copied assessment can therefore never authorize a
    /// correction in a different company. Optional so legacy
    /// assessments decode unchanged.
    public var companyOrganizationNumber: String?
    /// Round 8B (D8B-2): the outstanding amount the evaluator
    /// actually computed this assessment from, stamped at evaluation
    /// time. Together with `eligibleAmountOre` it fixes the security
    /// position the evaluator relied on (eligible = outstanding −
    /// secured): a caller who later LOWERS `securedAmountOre` on the
    /// mutable object breaks that arithmetic and is detected at the
    /// booking boundary, while a caller who raises the secured
    /// amount afterwards (new security documented) stays consistent
    /// and simply shrinks the re-derived cap. Optional so legacy
    /// assessments decode unchanged; unidentifiable legacy
    /// assessments are not consumed for new corrections anyway
    /// (Round 7 binding rule).
    public var evaluatedOutstandingOre: Int64?
    /// Round 8B (D8B-3): for the six-month/three-reminder ground,
    /// one attributable document reference per recorded reminder
    /// date (same order), and the reviewer's recorded conclusion
    /// that the reminders were sent at normal intervals
    /// ("normale purringsintervaller") with appropriate collection
    /// activity. A bare list of dates plus the text "Three
    /// reminders" is not evidence: Work's Round 8A probe (R8A-C)
    /// qualified three reminders sent on three consecutive days.
    /// No fixed number of days is imposed — the interval judgement
    /// is a documented human conclusion, re-checked at booking.
    /// Optional so legacy assessments decode unchanged.
    public var reminderDocumentRefs: [String]?
    public var normalIntervalsReviewed: Bool?
    /// Round 8B (D8B-2): kind of security as documented (for example
    /// "pant" or "garanti"), carried into the authoritative security
    /// event when the assessment is first consumed. The engine never
    /// invents a type the facts do not state.
    public var securityType: String?
    /// Round 9 (P0-C3): the recorded interval review behind the
    /// FMVA § 4-7-1 (1) b ground — reviewer, date and rationale.
    /// Replaces the bare Boolean as booking evidence: the flag is
    /// kept for compatibility, but from Round 9 a (1) b correction
    /// requires this structured record as well. Optional so legacy
    /// assessments decode unchanged; a legacy (1) b assessment
    /// without one fails closed at booking and must be re-issued
    /// with the review recorded, never silently upgraded.
    public var intervalReview: ReminderIntervalReview?
    /// Round 9 Architecture (W9A-07 / directive §7.1): date the VAT should have been
    /// invoiced under the bookkeeping act, when different from issuedOn.
    public var shouldHaveBeenInvoicedOn: String?
    public var shouldHaveBeenInvoicedOnReviewer: String?
    public var shouldHaveBeenInvoicedOnEvidence: [String]?
    public var invoicingBasis: InvoicingBasis?
    /// Round 9 Architecture (W9A-07 / directive §7.3): original VAT reporting term and journal ID
    public var originalVATTerm: Int?
    public var originalVATJournalID: UUID?
    /// Round 9 Architecture (W9A-07 / directive §7.5): tri-state related party basis
    public var relatedPartyBasis: RelatedPartyBasis?
    /// FIX-A (K2-F01): true when the relationship was explicitly chosen through the
    /// attested tri-state input. nil on legacy assessments recorded before the fix —
    /// those cases are flagged "relationship review required" in the case list and are
    /// never silently re-labelled.
    public var relationshipAttested: Bool?
    /// Round 9 Architecture (W9A-08 / directive §8.3): specific reminder event IDs backing ground (1) b
    public var collectionReminderEventIDs: [UUID]?
    public init(decision: AssessmentDecision = .undecided, ground: BadDebtVATGround? = nil,
                securedAmountOre: Int64 = 0, eligibleAmountOre: Int64 = 0, reminderDates: [String] = [],
                enforcementDocumented: Bool = false, collectionActivityDocumented: Bool = false,
                insolvencyDocumented: Bool = false, overallAssessmentDocumented: Bool = false,
                relatedParty: Bool = false, vatInvoicedDate: String = "", vatPeriodYear: Int = 0,
                extensionDays: Int = 0, deadlineDate: String? = nil, factsEstablishedOn: String? = nil,
                evidence: [String] = [],
                note: String = "", assessedOn: String = "",
                id: UUID? = nil, invoiceID: UUID? = nil, revision: Int? = nil,
                companyOrganizationNumber: String? = nil,
                evaluatedOutstandingOre: Int64? = nil,
                reminderDocumentRefs: [String]? = nil, normalIntervalsReviewed: Bool? = nil,
                securityType: String? = nil, intervalReview: ReminderIntervalReview? = nil,
                extensionPeriods: [VATDeadlineExtensionPeriod]? = nil,
                shouldHaveBeenInvoicedOn: String? = nil,
                shouldHaveBeenInvoicedOnReviewer: String? = nil,
                shouldHaveBeenInvoicedOnEvidence: [String]? = nil,
                invoicingBasis: InvoicingBasis? = nil,
                originalVATTerm: Int? = nil,
                originalVATJournalID: UUID? = nil,
                relatedPartyBasis: RelatedPartyBasis? = nil,
                relationshipAttested: Bool? = nil,
                collectionReminderEventIDs: [UUID]? = nil) {
        self.decision = decision; self.ground = ground; self.securedAmountOre = securedAmountOre
        self.eligibleAmountOre = eligibleAmountOre; self.reminderDates = reminderDates
        self.enforcementDocumented = enforcementDocumented
        self.collectionActivityDocumented = collectionActivityDocumented
        self.insolvencyDocumented = insolvencyDocumented
        self.overallAssessmentDocumented = overallAssessmentDocumented
        self.relatedParty = relatedParty; self.vatInvoicedDate = vatInvoicedDate
        self.vatPeriodYear = vatPeriodYear; self.extensionDays = extensionDays
        self.deadlineDate = deadlineDate; self.factsEstablishedOn = factsEstablishedOn
        self.evidence = evidence; self.note = note
        self.assessedOn = assessedOn
        self.id = id; self.invoiceID = invoiceID; self.revision = revision
        self.companyOrganizationNumber = companyOrganizationNumber
        self.evaluatedOutstandingOre = evaluatedOutstandingOre
        self.reminderDocumentRefs = reminderDocumentRefs
        self.normalIntervalsReviewed = normalIntervalsReviewed
        self.securityType = securityType
        self.intervalReview = intervalReview
        self.extensionPeriods = extensionPeriods
        self.shouldHaveBeenInvoicedOn = shouldHaveBeenInvoicedOn
        self.shouldHaveBeenInvoicedOnReviewer = shouldHaveBeenInvoicedOnReviewer
        self.shouldHaveBeenInvoicedOnEvidence = shouldHaveBeenInvoicedOnEvidence
        self.invoicingBasis = invoicingBasis
        self.originalVATTerm = originalVATTerm
        self.originalVATJournalID = originalVATJournalID
        self.relatedPartyBasis = relatedPartyBasis
        self.relationshipAttested = relationshipAttested
        self.collectionReminderEventIDs = collectionReminderEventIDs
    }
}

/// One bad-debt case for one issued customer invoice. The invoice itself
/// stays immutable; the case carries the assessments, the write-off and
/// any later recovery, each with its journal reference.
public struct BadDebtCase: Codable, Equatable, Identifiable {
    public let id: UUID
    public let invoiceID: UUID
    public var status: BadDebtStatus
    public let createdOn: String
    public var accounting: AccountingLossAssessment
    public var incomeTax: IncomeTaxDeductionAssessment
    public var vat: VATAdjustmentAssessment
    public var vatAssessment: VATAdjustmentAssessment { vat }
    public var attachmentPaths: [String]
    public internal(set) var writtenOffOre: Int64
    public internal(set) var allowanceUsedOre: Int64
    public internal(set) var expenseOre: Int64
    public internal(set) var vatCorrectionOre: Int64
    /// VAT breakdowns posted with the write-off (input codes of the
    /// invoice's rates, negative/deductible sign — R5-02), mirrored
    /// proportionally if money is later recovered.
    public internal(set) var vatCorrectionBreakdown: [VATBreakdown]
    public internal(set) var writeOffJournalID: UUID?
    public internal(set) var writeOffDate: String?
    public internal(set) var recoveredOre: Int64
    public internal(set) var recoveryJournalIDs: [UUID]
    /// K2 workflow metadata & append-only write-off reversal tracking (ROUND2-1 / ROUND2-2 / CLOSURE-01).
    public internal(set) var idempotencyKey: String?
    public internal(set) var declaredBy: String?
    public internal(set) var reviewedBy: String?
    public internal(set) var writeOffReversalJournalID: UUID?
    public internal(set) var writeOffReversedOn: String?
    public internal(set) var writeOffReversalReason: String?
    public internal(set) var writeOffReversalEvidence: [String]
    public internal(set) var writeOffReversalDeclaredBy: String?
    public internal(set) var writeOffReversalReviewedBy: String?
    /// FIX-B (K2-F02 / K2-F13): append-only recovery attestations. Idempotency
    /// keys make a retried submit replay the same journal instead of booking a
    /// duplicate, and the declared/ reviewed-by names and evidence are persisted
    /// with the journal they belong to. Legacy recoveries recorded before this
    /// field decode as empty and display as "not recorded", never backfilled.
    public internal(set) var recoveryAttestations: [RecoveryAttestation]

    public init(id: UUID = UUID(), invoiceID: UUID, status: BadDebtStatus = .badDebtAssessment, createdOn: String,
                accounting: AccountingLossAssessment = AccountingLossAssessment(),
                incomeTax: IncomeTaxDeductionAssessment = IncomeTaxDeductionAssessment(),
                vat: VATAdjustmentAssessment = VATAdjustmentAssessment(),
                attachmentPaths: [String] = [],
                idempotencyKey: String? = nil,
                declaredBy: String? = nil,
                reviewedBy: String? = nil) {
        self.id = id; self.invoiceID = invoiceID; self.status = status; self.createdOn = createdOn
        self.accounting = accounting; self.incomeTax = incomeTax; self.vat = vat
        self.attachmentPaths = attachmentPaths
        self.writtenOffOre = 0; self.allowanceUsedOre = 0; self.expenseOre = 0
        self.vatCorrectionOre = 0; self.vatCorrectionBreakdown = []
        self.writeOffJournalID = nil; self.writeOffDate = nil
        self.recoveredOre = 0; self.recoveryJournalIDs = []
        self.idempotencyKey = idempotencyKey; self.declaredBy = declaredBy; self.reviewedBy = reviewedBy
        self.writeOffReversalJournalID = nil; self.writeOffReversedOn = nil
        self.writeOffReversalReason = nil; self.writeOffReversalEvidence = []
        self.writeOffReversalDeclaredBy = nil; self.writeOffReversalReviewedBy = nil
        self.recoveryAttestations = []
    }

    private enum CodingKeys: String, CodingKey {
        case id, invoiceID, status, createdOn, accounting, incomeTax, vat, attachmentPaths,
             writtenOffOre, allowanceUsedOre, expenseOre, vatCorrectionOre, vatCorrectionBreakdown,
             writeOffJournalID, writeOffDate, recoveredOre, recoveryJournalIDs,
             idempotencyKey, declaredBy, reviewedBy,
             writeOffReversalJournalID, writeOffReversedOn, writeOffReversalReason,
             writeOffReversalEvidence, writeOffReversalDeclaredBy, writeOffReversalReviewedBy,
             recoveryAttestations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        invoiceID = try c.decode(UUID.self, forKey: .invoiceID)
        status = try c.decode(BadDebtStatus.self, forKey: .status)
        createdOn = try c.decode(String.self, forKey: .createdOn)
        accounting = try c.decode(AccountingLossAssessment.self, forKey: .accounting)
        incomeTax = try c.decode(IncomeTaxDeductionAssessment.self, forKey: .incomeTax)
        vat = try c.decode(VATAdjustmentAssessment.self, forKey: .vat)
        attachmentPaths = try c.decodeIfPresent([String].self, forKey: .attachmentPaths) ?? []
        writtenOffOre = try c.decode(Int64.self, forKey: .writtenOffOre)
        allowanceUsedOre = try c.decode(Int64.self, forKey: .allowanceUsedOre)
        expenseOre = try c.decode(Int64.self, forKey: .expenseOre)
        vatCorrectionOre = try c.decode(Int64.self, forKey: .vatCorrectionOre)
        vatCorrectionBreakdown = try c.decodeIfPresent([VATBreakdown].self, forKey: .vatCorrectionBreakdown) ?? []
        writeOffJournalID = try c.decodeIfPresent(UUID.self, forKey: .writeOffJournalID)
        writeOffDate = try c.decodeIfPresent(String.self, forKey: .writeOffDate)
        recoveredOre = try c.decodeIfPresent(Int64.self, forKey: .recoveredOre) ?? 0
        recoveryJournalIDs = try c.decodeIfPresent([UUID].self, forKey: .recoveryJournalIDs) ?? []
        idempotencyKey = try c.decodeIfPresent(String.self, forKey: .idempotencyKey)
        declaredBy = try c.decodeIfPresent(String.self, forKey: .declaredBy)
        reviewedBy = try c.decodeIfPresent(String.self, forKey: .reviewedBy)
        writeOffReversalJournalID = try c.decodeIfPresent(UUID.self, forKey: .writeOffReversalJournalID)
        writeOffReversedOn = try c.decodeIfPresent(String.self, forKey: .writeOffReversedOn)
        writeOffReversalReason = try c.decodeIfPresent(String.self, forKey: .writeOffReversalReason)
        writeOffReversalEvidence = try c.decodeIfPresent([String].self, forKey: .writeOffReversalEvidence) ?? []
        writeOffReversalDeclaredBy = try c.decodeIfPresent(String.self, forKey: .writeOffReversalDeclaredBy)
        writeOffReversalReviewedBy = try c.decodeIfPresent(String.self, forKey: .writeOffReversalReviewedBy)
        recoveryAttestations = try c.decodeIfPresent([RecoveryAttestation].self, forKey: .recoveryAttestations) ?? []
    }
}

public enum BadDebtEngine {
    // MARK: Assessment issuance registry (Round 9, P0-C1)
    //
    // Work's Round 8B probe changed BOTH caller-controlled fields of
    // an evaluated VAT assessment (securedAmountOre 50 000 → 0 and
    // eligibleAmountOre 75 000 → 125 000) before the first booking.
    // The evaluator's arithmetic identity (eligible = outstanding −
    // secured) still held, because both sides of it were edited
    // consistently; no function of the presented object and the
    // ledger can separate that object from an honestly issued one —
    // the ledger contains no trace of the original security fact
    // before the first consumption. The missing anchor is the
    // issuance itself: every assessment the evaluator returns is
    // registered here, in-process, under its stamped identity, and
    // the booking boundary consumes ONLY an object that is exactly
    // the issued one. Any post-issuance edit — to the secured
    // amount, the eligible amount, the ground, the reminder facts,
    // the related-party inputs or the dates — fails closed with
    // "Krever manuell avklaring"; the lawful way to change the
    // security position is a documented security event, and the
    // lawful way to change an assessment is to issue a new one.
    //
    // Honest limits, stated plainly: the registry lives for the
    // process (app session). An assessment evaluated in a previous
    // session must be re-issued before booking — fail closed, never
    // silently trusted. The registry is an integrity check on the
    // Core API boundary, not cryptography: it does not authenticate
    // a ledger file rewritten while the app is stopped (the same
    // documented limit as D8B-1). Persisted cases keep their stored
    // assessments for audit and recovery; re-presentation of a
    // stored assessment for a NEW correction goes through the same
    // verification and will normally require re-issuance.
    private static var issuedVATAssessments: [UUID: VATAdjustmentAssessment] = [:]
    private static let issuedVATAssessmentsLock = NSLock()

    static func registerIssuedVATAssessment(_ assessment: VATAdjustmentAssessment) {
        guard let id = assessment.id else { return }
        issuedVATAssessmentsLock.lock()
        issuedVATAssessments[id] = assessment
        issuedVATAssessmentsLock.unlock()
    }

    static func verifyIssuedVATAssessment(_ presented: VATAdjustmentAssessment) throws {
        guard let id = presented.id else { return }
        issuedVATAssessmentsLock.lock()
        let issued = issuedVATAssessments[id]
        issuedVATAssessmentsLock.unlock()
        guard let issued else {
            throw LedgerError("Krever manuell avklaring: MVA-vurderingen er ikke registrert som utstedt av vurderingsmotoren i denne økten. Utsted vurderingen på nytt før tapsføring — en vurdering som ikke kan spores til sin egen utstedelse, kan ikke bære en MVA-korreksjon.")
        }
        guard issued == presented else {
            throw LedgerError("Krever manuell avklaring: MVA-vurderingen som legges frem, samsvarer ikke med vurderingen slik den ble utstedt. Sikkerhetsbeløp, berettiget beløp, grunnlag, purringsfakta eller datoer er endret etter utstedelsen. Sikkerhet kan bare endres gjennom dokumenterte sikkerhetshendelser, og vurderingen må ellers utstedes på nytt.")
        }
    }

    // MARK: Related parties (FMVA § 4-7-2 (2))

    /// Statutory related-party test. Related when the creditor at any
    /// point during the receivable's lifetime owned 90% or more of the
    /// debtor (or the reverse), directly; or indirectly where the 90%
    /// threshold is met in EVERY link of the ownership chain; or when
    /// companies jointly with other related companies meet the threshold;
    /// or when both companies are owned by the same company meeting the
    /// threshold (common ownership). Ordinary acquaintances or trading
    /// relationships are never, by themselves, related parties.
    public static func isRelatedParty(directBasisPoints: Int? = nil,
                                      indirectChainBasisPoints: [Int] = [],
                                      jointOwnershipMeetsThreshold: Bool = false,
                                      commonOwnership: Bool = false) -> Bool {
        if jointOwnershipMeetsThreshold || commonOwnership { return true }
        if let directBasisPoints, directBasisPoints >= 9_000 { return true }
        if !indirectChainBasisPoints.isEmpty, indirectChainBasisPoints.allSatisfy({ $0 >= 9_000 }) { return true }
        return false
    }

    /// Adds calendar months to a yyyy-MM-dd date, clamping the day to
    /// the target month's length. Returns nil for an invalid date.
    public static func addMonths(_ months: Int, to value: String) -> String? {
        guard DateOnly.isValid(value) else { return nil }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let base = calendar.date(from: components) else { return nil }
        components = calendar.dateComponents([.year, .month, .day], from: base)
        var monthIndex = (components.year! * 12 + (components.month! - 1)) + months
        let year = monthIndex / 12
        let month = monthIndex % 12 + 1
        monthIndex = year * 12 + (month - 1)
        let day = min(components.day!, calendar.range(of: .day, in: .month, for: calendar.date(from: DateComponents(year: year, month: month, day: 1))!)!.count)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// The 24-month related-party deadline (MVAL § 4-7 (1) second
    /// sentence, FMVA § 4-7-2 (1)). Applies only to VAT of periods in
    /// 2026 or later; for VAT periods in 2025 or earlier the pre-2026
    /// law applies and there is no 24-month deadline (nil).
    public static func relatedPartyDeadline(vatInvoicedDate: String, vatPeriodYear: Int, extensionDays: Int) -> String? {
        guard vatPeriodYear >= 2026, extensionDays >= 0,
              let base = addMonths(24, to: vatInvoicedDate) else { return nil }
        return DateOnly.addDays(extensionDays, to: base)
    }

    /// Round 9 Architecture (§4.2; W9A-01): structural validity of one
    /// documented extension period — real dates in order (optional end date
    /// for ongoing proceedings), reviewable evidence and a named reviewer.
    public static func isValidExtensionPeriod(_ period: VATDeadlineExtensionPeriod) -> Bool {
        DateOnly.isValid(period.startOn)
            && (period.endOn == nil || (DateOnly.isValid(period.endOn!) && period.endOn! >= period.startOn))
            && hasReviewableEvidence(period.evidence)
            && !period.reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The extension in days COMPUTED from documented periods (W9A-01 / W9A-02):
    /// union of valid periods clipped to [clockStart, asOf]. An ongoing period
    /// (endOn == nil) counts up to the anchor. Overlapping periods are counted once.
    /// Periods lying entirely after the anchor contribute 0.
    public static func computedExtensionDays(
        periods: [VATDeadlineExtensionPeriod],
        asOf: String? = nil,
        clockStart: String? = nil
    ) -> Int {
        let valid = periods.filter { isValidExtensionPeriod($0) }
        var intervals: [(start: String, end: String)] = []
        for p in valid {
            let pStart = p.startOn
            let pEnd = p.endOn ?? asOf ?? p.startOn
            if pEnd < pStart { continue }
            let clippedStart = clockStart != nil ? max(pStart, clockStart!) : pStart
            let clippedEnd = asOf != nil ? min(pEnd, asOf!) : pEnd
            if clippedStart <= clippedEnd {
                intervals.append((start: clippedStart, end: clippedEnd))
            }
        }
        guard !intervals.isEmpty else { return 0 }
        let sorted = intervals.sorted { $0.start < $1.start }
        var total = 0
        var mergedStart: String?
        var mergedEnd: String?
        for interval in sorted {
            if let start = mergedStart, let end = mergedEnd {
                if interval.start <= end {
                    if interval.end > end { mergedEnd = interval.end }
                    continue
                }
                total += DateOnly.days(from: start, to: end) ?? 0
                mergedStart = interval.start; mergedEnd = interval.end
            } else {
                mergedStart = interval.start; mergedEnd = interval.end
            }
        }
        if let start = mergedStart, let end = mergedEnd {
            total += DateOnly.days(from: start, to: end) ?? 0
        }
        return total
    }

    // MARK: Assessments

    /// Round 6 (R6-06/F-04): recorded evidence must have reviewable
    /// content. An array containing only empty or whitespace-only
    /// strings is not documentation — Work's Round 5 probe qualified a
    /// claimed insolvency on `evidence: [""]`. Authenticity itself
    /// remains a documented human judgement; the engine can only
    /// require that something attributable and non-blank is recorded.
    public static func hasReviewableEvidence(_ evidence: [String]) -> Bool {
        evidence.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Evaluates VAT-correction eligibility under MVAL § 4-7 and FMVA
    /// § 4-7-1. `outstandingOre` is the receivable still open, and
    /// `asOf` the assessment date. The secured portion is never treated
    /// as lost.
    public static func evaluateVATAdjustment(invoice: SalesDocument, outstandingOre: Int64,
        ground: BadDebtVATGround, reminderDates: [String] = [],
        reminderDocumentRefs: [String] = [], normalIntervalsReviewed: Bool = false,
        intervalReview: ReminderIntervalReview? = nil,
        securityType: String? = nil,
        enforcementDocumented: Bool = false, collectionActivityDocumented: Bool = false,
        insolvencyDocumented: Bool = false, overallAssessmentDocumented: Bool = false,
        securedAmountOre: Int64 = 0,
        directBasisPoints: Int? = nil, indirectChainBasisPoints: [Int] = [],
        jointOwnershipMeetsThreshold: Bool = false, commonOwnership: Bool = false,
        vatInvoicedDate: String, vatPeriodYear: Int, extensionDays: Int? = nil,
        extensionPeriods: [VATDeadlineExtensionPeriod] = [],
        factsEstablishedOn: String? = nil,
        shouldHaveBeenInvoicedOn: String? = nil,
        shouldHaveBeenInvoicedOnReviewer: String? = nil,
        shouldHaveBeenInvoicedOnEvidence: [String] = [],
        relatedPartyBasis: RelatedPartyBasis? = nil,
        collectionReminderEventIDs: [UUID]? = nil,
        evidence: [String] = [], asOf: String) -> VATAdjustmentAssessment {
        var related: Bool
        if let basis = relatedPartyBasis {
            switch basis {
            case .related:
                related = true
            case .confirmedUnrelated(let basisText, let rev):
                guard !basisText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !rev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    let res = VATAdjustmentAssessment(decision: .notEligible, ground: ground, vatInvoicedDate: vatInvoicedDate, vatPeriodYear: vatPeriodYear, extensionDays: 0, evidence: evidence, note: "Bekreftelse på at debitor ikke er nærstående krever begrunnelse og navngitt kontrollør.", assessedOn: asOf)
                    registerIssuedVATAssessment(res)
                    return res
                }
                related = false
            case .unknown:
                let res = VATAdjustmentAssessment(decision: .notEligible, ground: ground, vatInvoicedDate: vatInvoicedDate, vatPeriodYear: vatPeriodYear, extensionDays: 0, evidence: evidence, note: "Krever manuell avklaring: eierforhold for nærstående er uavklart (FMVA § 4-7-2 (2)). Automatisk MVA-korreksjon krever bekreftet grunnlag for hele fordringens levetid.", assessedOn: asOf)
                registerIssuedVATAssessment(res)
                return res
            }
        } else {
            related = isRelatedParty(directBasisPoints: directBasisPoints,
                indirectChainBasisPoints: indirectChainBasisPoints,
                jointOwnershipMeetsThreshold: jointOwnershipMeetsThreshold,
                commonOwnership: commonOwnership)
        }
        // Round 9 Architecture (W9A-07 / directive §7.1): clock start is effective invoicing date
        let effectiveInvoicingDate: String
        let basis: InvoicingBasis
        if let shouldDate = shouldHaveBeenInvoicedOn {
            guard DateOnly.isValid(shouldDate),
                  hasReviewableEvidence(shouldHaveBeenInvoicedOnEvidence),
                  let rev = shouldHaveBeenInvoicedOnReviewer,
                  !rev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                let res = VATAdjustmentAssessment(decision: .notEligible, ground: ground, vatInvoicedDate: vatInvoicedDate, vatPeriodYear: vatPeriodYear, extensionDays: 0, evidence: evidence, note: "Datoen for når MVA skulle vært fakturert mangler gyldig dato, etterprøvbart bevis eller navngitt kontrollør.", assessedOn: asOf)
                registerIssuedVATAssessment(res)
                return res
            }
            effectiveInvoicingDate = shouldDate
            basis = .shouldHaveBeen
        } else {
            effectiveInvoicingDate = vatInvoicedDate.isEmpty ? invoice.issuedOn : vatInvoicedDate
            basis = .issued
        }
        let evaluationAnchor = factsEstablishedOn ?? asOf
        let computedExtension = computedExtensionDays(periods: extensionPeriods, asOf: evaluationAnchor, clockStart: effectiveInvoicingDate)
        let deadline = related ? relatedPartyDeadline(vatInvoicedDate: effectiveInvoicingDate,
            vatPeriodYear: vatPeriodYear, extensionDays: computedExtension) : nil
        var result = VATAdjustmentAssessment(ground: ground, securedAmountOre: max(0, securedAmountOre),
            reminderDates: reminderDates, enforcementDocumented: enforcementDocumented,
            collectionActivityDocumented: collectionActivityDocumented,
            insolvencyDocumented: insolvencyDocumented,
            overallAssessmentDocumented: overallAssessmentDocumented,
            relatedParty: related, vatInvoicedDate: effectiveInvoicingDate, vatPeriodYear: vatPeriodYear,
            extensionDays: computedExtension, deadlineDate: deadline, factsEstablishedOn: factsEstablishedOn,
            evidence: evidence, assessedOn: asOf,
            id: UUID(), invoiceID: invoice.id, revision: 1,
            companyOrganizationNumber: invoice.seller.organizationNumber,
            evaluatedOutstandingOre: outstandingOre,
            reminderDocumentRefs: reminderDocumentRefs.isEmpty ? nil : reminderDocumentRefs,
            normalIntervalsReviewed: normalIntervalsReviewed ? true : nil,
            securityType: securityType, intervalReview: intervalReview,
            extensionPeriods: extensionPeriods.isEmpty ? nil : extensionPeriods,
            shouldHaveBeenInvoicedOn: shouldHaveBeenInvoicedOn,
            shouldHaveBeenInvoicedOnReviewer: shouldHaveBeenInvoicedOnReviewer,
            shouldHaveBeenInvoicedOnEvidence: shouldHaveBeenInvoicedOnEvidence.isEmpty ? nil : shouldHaveBeenInvoicedOnEvidence,
            invoicingBasis: basis,
            relatedPartyBasis: relatedPartyBasis,
            collectionReminderEventIDs: collectionReminderEventIDs)
        func deny(_ note: String) -> VATAdjustmentAssessment {
            result.decision = .notEligible; result.note = note; result.eligibleAmountOre = 0
            registerIssuedVATAssessment(result)
            return result
        }
        guard invoice.vatTotalOre > 0 else {
            return deny("Fakturaen har ingen utgående MVA å korrigere.")
        }
        guard outstandingOre > 0 else {
            return deny("Fordringen er ikke lenger utestående.")
        }
        guard hasReviewableEvidence(evidence) else {
            return deny("Vurderingen mangler dokumentert bevismateriale. Automatisk MVA-korreksjon krever etterprøvbar dokumentasjon (FMVA § 4-7-1).")
        }
        if let factsEstablishedOn, !DateOnly.isValid(factsEstablishedOn) {
            return deny("Datoen for det faktiske grunnlaget for vurderingen er ugyldig.")
        }
        if extensionPeriods.contains(where: { !isValidExtensionPeriod($0) }) {
            return deny("En forlengelsesperiode for nærstående-fristen er ikke dokumentert med gyldige datoer, etterprøvbart bevis og navngitt kontrollør (FMVA § 4-7-2 (1)).")
        }
        if let asserted = extensionDays {
            if asserted != computedExtension {
                return deny("Forlengelsen av nærstående-fristen (\(asserted) dager) er ikke dokumentert som daterte perioder med gjeldsforhandling, bobehandling eller rekonstruksjon (FMVA § 4-7-2 (1)). En udatert dagstørrelse alene forlenger ikke fristen.")
            }
        }
        switch ground {
        case .unsuccessfulEnforcement:
            guard enforcementDocumented else {
                return deny("Resultatløs tvangsinndrivelse eller inkasso er ikke dokumentert (FMVA § 4-7-1 (1) a).")
            }
        case .sixMonthsThreeReminders:
            let distinct = Array(Set(reminderDates)).sorted()
            guard distinct.count >= 3,
                  distinct.allSatisfy({ DateOnly.isValid($0) && $0 > invoice.dueOn && $0 <= asOf }),
                  collectionActivityDocumented,
                  let sixMonths = addMonths(6, to: invoice.dueOn), asOf >= sixMonths else {
                return deny("Vilkårene i FMVA § 4-7-1 (1) b er ikke oppfylt: minst tre reelle purringer etter forfall og før vurderingsdatoen, dokumentert egnet inkassovirksomhet og seks måneder uten betaling kreves.")
            }
        case .insolvencyProceedings:
            guard insolvencyDocumented else {
                return deny("Gjeldsforhandling, konkurs, likvidasjon eller avvikling med utilstrekkelig dekning er ikke dokumentert (FMVA § 4-7-1 (1) c).")
            }
        case .clearlyNonRecoverable:
            guard overallAssessmentDocumented else {
                return deny("En samlet vurdering som helt klart viser manglende betalingsevne er ikke dokumentert (FMVA § 4-7-1 (1) d).")
            }
        }
        let eligible = outstandingOre - max(0, securedAmountOre)
        guard eligible > 0 else {
            return deny("Hele fordringen er dekket av sikkerhet og kan ikke anses tapt.")
        }
        if let deadline, evaluationAnchor > deadline {
            return deny("Fristen på 24 måneder for nærstående (MVAL § 4-7) utløp \(deadline).")
        }
        result.decision = .eligible
        result.eligibleAmountOre = eligible
        result.note = "MVA-korreksjon kan vurderes for den usikrede delen av fordringen."
        registerIssuedVATAssessment(result)
        return result
    }

    /// Accounting impairment can be recognized on documented doubt
    /// about recoverability; it does not require a VAT ground.
    /// Round 8A (R7-02/R7-03): when the caller supplies the invoice,
    /// the assessment is stamped with the same durable identity as a
    /// VAT assessment (id, invoice binding, revision 1, company from
    /// the invoice's seller snapshot) and is then enforced and
    /// recorded at the booking boundary. Callers without an invoice
    /// context get the unidentified form, exactly as before.
    public static func evaluateAccountingLoss(evidence: [String], note: String = "", asOf: String,
        invoice: SalesDocument? = nil, factsEstablishedOn: String? = nil) -> AccountingLossAssessment {
        // Round 6 (R6-06/F-04): blank evidence is no evidence, here too.
        let documented = hasReviewableEvidence(evidence)
        return AccountingLossAssessment(
            decision: documented ? .eligible : .notEligible,
            evidence: evidence,
            note: documented ? note : "Dokumentert tvil om inndrivelse mangler.",
            assessedOn: asOf,
            id: invoice == nil ? nil : UUID(),
            invoiceID: invoice?.id,
            revision: invoice == nil ? nil : 1,
            companyOrganizationNumber: invoice?.seller.organizationNumber,
            factsEstablishedOn: factsEstablishedOn)
    }

    /// Income-tax deduction (Skatteloven § 6-2, FSFIN § 6-2-1). For
    /// related-party receivables the engine does not auto-approve: the
    /// deduction assessment is left undecided for documented manual
    /// review of the related-party conditions, instead of guessing.
    public static func evaluateIncomeTaxDeduction(finallyLostDocumented: Bool, relatedParty: Bool,
        actuallyClaimed: Bool? = nil, claimedTaxYear: Int? = nil,
        evidence: [String], asOf: String) -> IncomeTaxDeductionAssessment {
        // Round 6 (R6-07/F-05): eligibility and actual tax treatment
        // are recorded as separate facts. `actuallyClaimed` states
        // whether the deduction was really taken in the tax return
        // (with its year); it is carried on the assessment so a later
        // recovery is classified by what happened, not by what could
        // have happened.
        if relatedParty {
            return IncomeTaxDeductionAssessment(decision: .undecided, relatedParty: true,
                deductionActuallyClaimed: actuallyClaimed, deductionTaxYear: claimedTaxYear,
                evidence: evidence,
                note: "Fordring mot nærstående: fradrag etter FSFIN § 6-2-1 krever dokumentert særskilt vurdering og avgjøres ikke automatisk.",
                assessedOn: asOf)
        }
        return IncomeTaxDeductionAssessment(
            decision: finallyLostDocumented && hasReviewableEvidence(evidence) ? .eligible : .notEligible,
            relatedParty: false, deductionActuallyClaimed: actuallyClaimed, deductionTaxYear: claimedTaxYear,
            evidence: evidence,
            note: finallyLostDocumented ? "" : "Endelig konstatert tap er ikke dokumentert.",
            assessedOn: asOf)
    }

    // MARK: Inkasso

    /// Validates an inkassovarsel: written notice, the original claim
    /// already due, and at least 14 days to pay (Finanstilsynet's
    /// requirements for inkassovirksomhet). An inkassovarsel is not a
    /// betalingsoppfordring or an ordinary reminder.
    public static func validateInkassovarsel(written: Bool, claimDueOn: String, issuedOn: String, paymentDeadline: String) throws {
        guard written else { throw LedgerError("Inkassovarselet må være skriftlig.") }
        guard DateOnly.isValid(claimDueOn), DateOnly.isValid(issuedOn), DateOnly.isValid(paymentDeadline),
              claimDueOn < issuedOn else {
            throw LedgerError("Inkassovarsel kan først sendes etter at kravet er forfalt.")
        }
        guard paymentDeadline >= DateOnly.addDays(14, to: issuedOn) else {
            throw LedgerError("Inkassovarselet må gi minst 14 dagers betalingsfrist.")
        }
    }

    /// A genuinely disputed claim must not continue through ordinary
    /// inkasso.
    public static func assertCollectionAllowed(_ status: BadDebtStatus) throws {
        if status == .disputed {
            throw LedgerError("Kravet er bestridt og kan ikke gå videre i ordinær inkasso før tvisten er avklart.")
        }
    }

    /// Allowed status transitions. Disputed claims can only leave the
    /// disputed state back to assessment/outstanding, never directly
    /// into collection.
    public static func canTransition(from: BadDebtStatus, to: BadDebtStatus) -> Bool {
        if from == to { return true }
        switch (from, to) {
        case (.outstanding, .overdue), (.outstanding, .disputed),
             (.overdue, .reminderIssued), (.overdue, .disputed),
             (.reminderIssued, .inkassovarselIssued), (.reminderIssued, .disputed),
             (.inkassovarselIssued, .collectionInProgress), (.inkassovarselIssued, .disputed),
             (.collectionInProgress, .badDebtAssessment), (.collectionInProgress, .disputed),
             (.disputed, .outstanding), (.disputed, .badDebtAssessment),
             (.badDebtAssessment, .writtenOff),
             (.writtenOff, .recoveredAfterWriteOff),
             (.outstanding, .settled), (.overdue, .settled), (.reminderIssued, .settled),
             (.inkassovarselIssued, .settled), (.collectionInProgress, .settled),
             (.badDebtAssessment, .settled):
            return true
        default:
            return false
        }
    }

    public static func updateStatus(caseID: UUID, to newStatus: BadDebtStatus, state: inout LedgerState) throws {
        guard let index = state.badDebtCases.firstIndex(where: { $0.id == caseID }) else {
            throw LedgerError("Tapssaken finnes ikke.")
        }
        if newStatus == .inkassovarselIssued || newStatus == .collectionInProgress {
            try assertCollectionAllowed(state.badDebtCases[index].status)
        }
        guard canTransition(from: state.badDebtCases[index].status, to: newStatus) else {
            throw LedgerError("Ugyldig statusovergang for tapssaken.")
        }
        var candidate = state
        candidate.badDebtCases[index].status = newStatus
        try LedgerEngine.validate(candidate)
        state = candidate
    }

    // MARK: Write-off and recovery

    /// Whether a bad-debt write-off has been reversed (on or before `through` when supplied).
    public static func isWriteOffReversed(_ badCase: BadDebtCase, in state: LedgerState, through: String? = nil) -> Bool {
        if let revJournalID = badCase.writeOffReversalJournalID {
            if let revEntry = state.journal.first(where: { $0.id == revJournalID }) {
                return through == nil || revEntry.date <= through!
            }
            if let revDate = badCase.writeOffReversedOn {
                return through == nil || revDate <= through!
            }
            return true
        }
        guard let writeOffJournalID = badCase.writeOffJournalID,
              let revEntry = state.journal.first(where: {
                  $0.source == .badDebtWriteOff && $0.sourceID == badCase.id && $0.reversesID == writeOffJournalID
              }) else {
            return false
        }
        return through == nil || revEntry.date <= through!
    }

    /// Total already written off (and not reversed) for one invoice across all cases.
    public static func totalWrittenOff(invoiceID: UUID, state: LedgerState, through: String? = nil) -> Int64 {
        Money.safeSum(state.badDebtCases.filter {
            $0.invoiceID == invoiceID
                && (through == nil || ($0.writeOffDate ?? "") <= through!)
                && !isWriteOffReversed($0, in: state, through: through)
        }.map(\.writtenOffOre))
    }

    /// Open amount after recorded write-offs, as of `through`. Since
    /// Round 5 (R5-03) this IS the authoritative LedgerEngine contract:
    /// outstanding() itself nets write-offs effective on or before the
    /// query date, so a historical query is never reduced by a future
    /// write-off (the Round 4 version subtracted all write-offs
    /// regardless of date). The issued document stays immutable; the
    /// write-off is a reskontro event on account 1500, tracked by the
    /// case.
    public static func effectiveOutstanding(invoiceID: UUID, state: LedgerState, through: String? = nil) -> Int64 {
        LedgerEngine.outstanding(invoiceID: invoiceID, state: state, through: through)
    }

    /// The input VAT code of the same rate as an output code — the
    /// reporting classification of a bad-debt VAT correction (R5-02).
    /// The rate stays traceable; only the direction changes.
    static func vatCorrectionCode(for code: VATCode) -> VATCode {
        switch code {
        case .output25: return .input25
        case .output15: return .input15
        case .output12: return .input12
        default: return code
        }
    }

    /// Proportional VAT contained in `amount` of the invoice, split by
    /// the invoice's own VAT rates and expressed in the corresponding
    /// input codes (R5-02). Rounding residual goes to the code with the
    /// largest VAT share, so the parts always sum to the total.
    static func vatSplit(amountOre: Int64, invoice: SalesDocument) -> (total: Int64, breakdown: [VATBreakdown]) {
        guard invoice.totalOre > 0, invoice.vatTotalOre > 0, amountOre > 0 else { return (0, []) }
        var groups: [(code: VATCode, vat: Int64)] = []
        for line in invoice.lines where line.vatTotalOre != 0 {
            if let index = groups.firstIndex(where: { $0.code == line.taxCode }) {
                groups[index].vat += line.vatTotalOre
            } else {
                groups.append((line.taxCode, line.vatTotalOre))
            }
        }
        // VAT per code, proportional to the code's share of invoice VAT.
        var vatParts: [Int64] = groups.map { amountOre * $0.vat / invoice.totalOre }
        // Gross per code, proportional to the code's share of invoice gross.
        var grossParts: [Int64] = groups.map { group in
            let codeGross = invoice.lines.filter { $0.taxCode == group.code }.map(\.grossTotalOre).reduce(0, +)
            return amountOre * codeGross / invoice.totalOre
        }
        let totalVat = amountOre * invoice.vatTotalOre / invoice.totalOre
        if let largest = vatParts.indices.max(by: { vatParts[$0] < vatParts[$1] }) {
            vatParts[largest] += totalVat - vatParts.reduce(0, +)
            grossParts[largest] += amountOre - grossParts.reduce(0, +)
        }
        var breakdown: [VATBreakdown] = []
        for index in groups.indices {
            // Round 6 (R6-04/F-02): every bad-debt correction breakdown
            // carries the tapPåKrav specification from creation, so
            // the reporting contract never has to guess why an input
            // VAT amount exists (see VAT.swift).
            breakdown.append(VATBreakdown(code: vatCorrectionCode(for: groups[index].code),
                                          baseOre: -(grossParts[index] - vatParts[index]),
                                          taxOre: -vatParts[index],
                                          specification: VATSpecification.tapPaKrav))
        }
        return (totalVat, breakdown)
    }

    /// Round 7 (NEW-02): booking-boundary revalidation of a supplied
    /// VAT assessment. Assessment objects are untrusted, mutable
    /// input — an evaluator `decision` alone never authorizes a
    /// correction. Before a correction is booked, the engine
    /// independently re-checks, from the assessment's own recorded
    /// facts and the invoice in THIS ledger state:
    /// identity (the assessment is bound to this invoice via the
    /// evaluator-stamped `invoiceID`; an unbound eligible assessment
    /// is blocked as "Krever manuell avklaring" rather than trusted),
    /// evidence (reviewable content actually recorded), dates (the
    /// assessment date and any documented fact date are real ISO
    /// calendar dates — an invalid date can no longer bypass
    /// chronology; Work's probe used `factsEstablishedOn =
    /// "not-a-date"`), chronology (the factual grounds existed by
    /// the write-off date — the F-10 rule, now fail-closed), the
    /// claimed FMVA § 4-7-1 ground (re-derived from the stored
    /// documentation fields, not from the decision flag) and the
    /// related-party 24-month deadline when it applies. Every
    /// rejection happens before any file or ledger mutation.
    /// Round 9 (P0-C4): the ORIGINAL VAT origin of one invoice,
    /// derived from the ledger itself: the date of the journal entry
    /// that posted the invoice's output VAT (source `.invoice`,
    /// bound to the document, carrying its VAT breakdown) and the
    /// calendar year of the VAT term containing that date. FMVA
    /// § 4-7-2 (1) runs the 24-month period from when the VAT was
    /// invoiced or should have been invoiced, and the transition
    /// rule in LOV-2025-12-22-121 part III keys the applicable law
    /// to the TERM the VAT was calculated for — both are properties
    /// of this original posting, never of a date or year a caller
    /// supplies with an assessment. Nil when the ledger holds no
    /// such posting (imported or hand-built state): the caller then
    /// fails closed instead of trusting the claim.
    /// Round 9 (P0-C4; W9A-07 / directive §7.3): the ORIGINAL VAT origin of one
    /// invoice, derived from the ledger itself: the date and period (term) of the
    /// journal entry that posted the invoice's output VAT (source `.invoice`,
    /// bound to the document, carrying its VAT breakdown).
    /// Round 9 Architecture (W9A-R2 / directive §3): the ORIGINAL VAT origin of one
    /// invoice, using a posting stamp when available or a date-derived display hint.
    /// Never treats a mutable settlement or
    /// the current VAT settings as proof of the original invoice period.
    public static func originalVATOrigin(invoiceID: UUID, state: LedgerState) -> OriginalVATOrigin? {
        guard let entry = state.journal
                .filter({ $0.source == .invoice && $0.sourceID == invoiceID && !$0.vat.isEmpty })
                .sorted(by: { $0.number < $1.number }).first,
              let year = Int(entry.date.prefix(4)),
              let month = Int(entry.date.dropFirst(5).prefix(2)) else { return nil }

        // 1. Posting stamp (authoritative going forward)
        if let stamped = entry.vatPeriod {
            return OriginalVATOrigin(journalID: entry.id, date: entry.date, year: stamped.year, term: stamped.term, provenance: .recorded)
        }

        // Only explicit, reviewed evidence-backed events may establish an
        // unstamped legacy period. Never infer it from a draft return.
        if let verification = state.manualVATOriginVerifications.last(where: { $0.invoiceID == invoiceID && $0.journalID == entry.id }) {
            return OriginalVATOrigin(journalID: entry.id, date: entry.date, year: verification.year,
                                     term: verification.term, provenance: .verifiedManual)
        }

        // Settlement objects are mutable and may be mere draft placeholders.
        // Neither their presence nor their status proves which return included
        // this invoice; legacy origin requires controlled manual verification.
        // The date-derived value is a display hint only, not VAT period proof.
        return OriginalVATOrigin(journalID: entry.id, date: entry.date, year: year,
                                 term: (month + 1) / 2, provenance: .derivedFromJournalDate)
    }

    public static func validateVATAssessmentForBooking(_ vat: VATAdjustmentAssessment,
        invoice: SalesDocument, writeOffDate: String, state: LedgerState) throws {
        guard let boundInvoiceID = vat.invoiceID else {
            throw LedgerError("Krever manuell avklaring: MVA-vurderingen mangler binding til fakturaen. En korreksjon kan bare bokføres på grunnlag av en vurdering utstedt for denne fakturaen; en eldre eller håndlaget vurdering må utstedes på nytt eller avklares manuelt.")
        }
        guard boundInvoiceID == invoice.id else {
            throw LedgerError("MVA-vurderingen er utstedt for en annen faktura og kan ikke brukes til denne tapsføringen.")
        }
        // A missing term must not bypass origin verification. The journal
        // stamp is internal bookkeeping evidence, not proof of filing or of
        // externally approved reporting frequency.
        guard let origin = originalVATOrigin(invoiceID: invoice.id, state: state),
              origin.provenance == .recorded || origin.provenance == .verifiedManual else {
            throw LedgerError("Krever manuell avklaring: opprinnelig MVA-termin mangler dokumentert binding til fakturaens bokføring.")
        }
        if origin.provenance == .verifiedManual {
            guard let verification = state.manualVATOriginVerifications.last(where: { $0.invoiceID == invoice.id && $0.journalID == origin.journalID }),
                  verification.reviewedOn <= writeOffDate else {
                throw LedgerError("Krever manuell avklaring: opprinnelig MVA-termin ble ikke verifisert før tapsføringsdatoen.")
            }
            let conflicting = state.vatSettlements.contains { settlement in
                guard let report = settlement.frozenReport,
                      report.sourceJournalIDs.contains(origin.journalID) else { return false }
                return report.period != settlement.period ||
                    report.period.year != origin.year || report.period.term != origin.term
            }
            guard !conflicting else {
                throw LedgerError("Krever manuell avklaring: oppgitt termin er i konflikt med et eksisterende MVA-oppgjør.")
            }
        }
        if let assertedJournal = vat.originalVATJournalID, assertedJournal != origin.journalID {
            throw LedgerError("Krever manuell avklaring: MVA-vurderingen viser til et annet opprinnelig bilag.")
        }
        if let assertedTerm = vat.originalVATTerm, assertedTerm != origin.term {
            throw LedgerError("Krever manuell avklaring: MVA-vurderingens opprinnelige termin samsvarer ikke med den bokførte terminen.")
        }
        // Round 8A (R7-02): a company stamp, when present, must agree
        // with the invoice's own seller snapshot. (The snapshot itself
        // is compared with the ledger's company in writeOff, which
        // owns the state; a stamp that disagrees with the snapshot it
        // was issued from is forged or copied and never trusted.)
        if let stampedCompany = vat.companyOrganizationNumber,
           stampedCompany != invoice.seller.organizationNumber {
            throw LedgerError("MVA-vurderingen er utstedt for et annet foretak enn fakturaens selger og kan ikke brukes til denne tapsføringen.")
        }
        guard hasReviewableEvidence(vat.evidence) else {
            throw LedgerError("MVA-vurderingen mangler dokumentert bevismateriale og kan ikke brukes til korreksjon (FMVA § 4-7-1).")
        }
        guard DateOnly.isValid(vat.assessedOn) else {
            throw LedgerError("MVA-vurderingen har en ugyldig vurderingsdato. Krever manuell avklaring før korreksjon kan bokføres.")
        }
        if let facts = vat.factsEstablishedOn, !DateOnly.isValid(facts) {
            throw LedgerError("Datoen for det faktiske grunnlaget i MVA-vurderingen er ugyldig. Krever manuell avklaring før korreksjon kan bokføres.")
        }
        // Factual chronology (F-10): the correction is reported in
        // the write-off's VAT period, so its grounds must have
        // existed by the write-off date. A later assessment may
        // document facts that genuinely existed earlier, but then
        // the fact date must be documented and valid; without it,
        // the assessment date is the earliest verifiable date.
        let groundsDate = vat.factsEstablishedOn ?? vat.assessedOn
        guard groundsDate <= writeOffDate else {
            throw LedgerError("MVA-korreksjonen kan ikke bokføres \(writeOffDate): grunnlaget for vurderingen forelå først \(groundsDate). Dokumenter datoen de faktiske forholdene oppstod, eller bruk en tapsdato i eller etter perioden grunnlaget gjelder.")
        }
        guard let ground = vat.ground else {
            throw LedgerError("Krever manuell avklaring: MVA-vurderingen mangler oppgitt grunnlag etter FMVA § 4-7-1.")
        }
        switch ground {
        case .unsuccessfulEnforcement:
            guard vat.enforcementDocumented else {
                throw LedgerError("MVA-vurderingen dokumenterer ikke resultatløs tvangsinndrivelse eller inkasso (FMVA § 4-7-1 (1) a).")
            }
        case .sixMonthsThreeReminders:
            // Round 8A (R7-04): eligibility is re-derived AS OF THE
            // WRITE-OFF DATE, not the assessment date.
            let distinct = Array(Set(vat.reminderDates)).sorted()
            guard distinct.count >= 3,
                  distinct.allSatisfy({ DateOnly.isValid($0) && $0 > invoice.dueOn && $0 <= writeOffDate }),
                  vat.collectionActivityDocumented,
                  let sixMonths = addMonths(6, to: invoice.dueOn), writeOffDate >= sixMonths else {
                throw LedgerError("MVA-vurderingens dokumenterte purringer og inkassovirksomhet oppfyller ikke FMVA § 4-7-1 (1) b på tapsdatoen ved ny kontroll.")
            }
            let refs = vat.reminderDocumentRefs ?? []
            guard refs.count == distinct.count,
                  refs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                  vat.normalIntervalsReviewed == true else {
                throw LedgerError("Krever manuell avklaring: grunnlaget i FMVA § 4-7-1 (1) b krever at hver purring kan knyttes til et dokument, og at normale purringsintervaller og inkassovirksomhet er dokumentert vurdert. En datoliste alene er ikke bevis.")
            }
            // Round 9 Architecture (W9A-08 / directive §8.3): event-linked reminders
            guard let eventIDs = vat.collectionReminderEventIDs, !eventIDs.isEmpty else {
                throw LedgerError("Krever manuell avklaring: MVA-vurderingen mangler spesifiserte purringshendelser (collectionReminderEventIDs). Grunnlaget i FMVA § 4-7-1 (1) b krever at purringene er knyttet til konkrete, registrerte purringshendelser.")
            }
            for reminderDate in distinct {
                guard state.collectionReminderEvents.contains(where: {
                    eventIDs.contains($0.id)
                        && $0.invoiceID == invoice.id
                        && $0.companyOrganizationNumber == state.company.organizationNumber
                        && $0.sentOn == reminderDate
                        && $0.recordedOn <= writeOffDate
                        && reminderEventIsVerified($0, in: state)
                }) else {
                    throw LedgerError("Krever manuell avklaring: purringen datert \(reminderDate) er ikke registrert som en bekreftet purringshendelse i regnskapet med etterprøvbart bevis eller attestasjon (i collectionReminderEventIDs for denne fakturaen).")
                }
            }
            guard let review = vat.intervalReview,
                  !review.reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !review.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  DateOnly.isValid(review.reviewedOn),
                  let lastReminder = distinct.last, review.reviewedOn >= lastReminder,
                  review.reviewedOn <= writeOffDate else {
                throw LedgerError("Krever manuell avklaring: vurderingen av normale purringsintervaller må være registrert som en sporbar gjennomgang (hvem som vurderte, når, og på hvilket grunnlag) etter siste purring og før tapsføringen. Et avkrysningsflagg alene er ikke en gjennomgang.")
            }
        case .insolvencyProceedings:
            guard vat.insolvencyDocumented else {
                throw LedgerError("MVA-vurderingen dokumenterer ikke gjeldsforhandling, konkurs, likvidasjon eller avvikling med utilstrekkelig dekning (FMVA § 4-7-1 (1) c).")
            }
        case .clearlyNonRecoverable:
            guard vat.overallAssessmentDocumented else {
                throw LedgerError("MVA-vurderingen dokumenterer ikke en samlet vurdering som helt klart viser manglende betalingsevne (FMVA § 4-7-1 (1) d).")
            }
        }
        if vat.relatedParty {
            if vat.relatedPartyBasis == .unknown {
                throw LedgerError("Krever manuell avklaring: eierforhold for nærstående er uavklart (FMVA § 4-7-2 (2)).")
            }
            guard let origin = originalVATOrigin(invoiceID: invoice.id, state: state) else {
                throw LedgerError("Krever manuell avklaring: den opprinnelige MVA-føringen for fakturaen finnes ikke i regnskapet, så grunnlaget for nærstående-fristen kan ikke verifiseres mot kilden.")
            }
            guard origin.provenance == .recorded || origin.provenance == .verifiedManual else {
                throw LedgerError("Krever manuell avklaring: opprinnelig MVA-termin kan ikke fastslås fra et uregistrert terminutkast eller bokføringsdatoen alene.")
            }
            // Round 9 Architecture (W9A-07 / directive §7.1, §7.2): effective invoicing date
            let effectiveInvoicedDate: String
            if let shouldDate = vat.shouldHaveBeenInvoicedOn {
                guard vat.invoicingBasis == .shouldHaveBeen,
                      DateOnly.isValid(shouldDate),
                      hasReviewableEvidence(vat.shouldHaveBeenInvoicedOnEvidence ?? []),
                      let rev = vat.shouldHaveBeenInvoicedOnReviewer,
                      !rev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw LedgerError("Krever manuell avklaring: datoen for når MVA skulle vært fakturert mangler gyldig dato, etterprøvbart bevis eller navngitt kontrollør.")
                }
                effectiveInvoicedDate = shouldDate
            } else {
                effectiveInvoicedDate = invoice.issuedOn
            }
            guard vat.vatInvoicedDate == effectiveInvoicedDate else {
                throw LedgerError("Krever manuell avklaring: MVA-vurderingens oppgitte dato for beregnet utgående avgift (\(vat.vatInvoicedDate)) samsvarer ikke med fakturaens \(vat.shouldHaveBeenInvoicedOn != nil ? "dokumenterte dato for når den skulle vært fakturert" : "egen utstedelsesdato") (\(effectiveInvoicedDate)). 24-månedersfristen løper fra datoen avgiften ble eller skulle vært fakturert, og det er dokumentets dato — ikke en dato oppgitt ved vurderingen.")
            }
            guard vat.vatPeriodYear == origin.year else {
                throw LedgerError("Krever manuell avklaring: MVA-vurderingens oppgitte MVA-termin (\(vat.vatPeriodYear)) samsvarer ikke med terminen den opprinnelige MVA-føringen i regnskapet tilhører (\(origin.year)). Overgangsregelen følger den dokumenterte opprinnelige terminen, ikke en termin oppgitt ved vurderingen.")
            }
            let periods = vat.extensionPeriods ?? []
            guard periods.allSatisfy({ isValidExtensionPeriod($0) }) else {
                throw LedgerError("Krever manuell avklaring: en forlengelsesperiode for nærstående-fristen mangler gyldige datoer, etterprøvbart bevis eller navngitt kontrollør (FMVA § 4-7-2 (1)).")
            }
            let bookingAnchor = writeOffDate
            let computedExtension = computedExtensionDays(periods: periods, asOf: bookingAnchor, clockStart: effectiveInvoicedDate)
            guard vat.extensionDays == computedExtension else {
                throw LedgerError("Krever manuell avklaring: MVA-vurderingens forlengelse (\(vat.extensionDays) dager) samsvarer ikke med de dokumenterte forlengelsesperiodene (\(computedExtension) dager). Fristen kan bare forlenges av daterte, dokumenterte perioder med gjeldsforhandling, bobehandling eller rekonstruksjon — ikke av en dagstørrelse alene.")
            }
            // Transition rule (LOV-2025-12-22-121 part III) & deadline anchor (OD-2 / W9A-07.4):
            if !origin.isPre2026 {
                guard let deadline = relatedPartyDeadline(vatInvoicedDate: effectiveInvoicedDate,
                        vatPeriodYear: origin.year, extensionDays: computedExtension) else {
                    throw LedgerError("Krever manuell avklaring: fristen for nærstående kan ikke beregnes fra fakturaen og den opprinnelige MVA-føringen.")
                }
                let lossFactDate = vat.factsEstablishedOn ?? vat.assessedOn
                guard lossFactDate <= deadline else {
                    throw LedgerError("Fristen på 24 måneder for nærstående (MVAL § 4-7) utløp \(deadline).")
                }
            }
        }
    }

    /// Round 8A (R7-03): supersession and conflict check for an
    /// identified assessment, run at the booking boundary against the
    /// ledger's authoritative records — the append-only assessment
    /// history and the assessments stored on existing bad-debt cases.
    /// A recorded revision HIGHER than the presented one supersedes
    /// it: the presented assessment is stale evidence and can no
    /// longer authorize a booking, whatever its decision says. A
    /// recorded entry with the SAME revision but a different decision
    /// or different security facts is a conflicting record of the
    /// same assessment and likewise fails closed. Re-consuming the
    /// same revision with identical facts (for example a second
    /// partial write-off under one assessment) is not blocked here;
    /// the amount caps are re-derived from current state instead.
    /// A missing revision on an identified assessment is read as
    /// revision 1, the only revision the evaluators have ever
    /// stamped implicitly.
    public static func assertAssessmentCurrent(assessmentID: UUID, revision: Int?,
        decision: AssessmentDecision, kind: AssessmentKind,
        securedAmountOre: Int64? = nil, eligibleAmountOre: Int64? = nil,
        state: LedgerState) throws {
        let presentedRevision = revision ?? 1
        for entry in state.assessmentHistory where entry.assessmentID == assessmentID && entry.kind == kind {
            if entry.revision > presentedRevision {
                throw LedgerError("Vurderingen er erstattet av en nyere revisjon (\(entry.revision)) som er registrert i regnskapet. Bare den nyeste registrerte revisjonen kan brukes; den eldre revisjonen er kun til revisjonsformål.")
            }
            if entry.revision == presentedRevision,
               entry.decision != decision
                || (securedAmountOre != nil && entry.securedAmountOre != nil && entry.securedAmountOre != securedAmountOre)
                || (eligibleAmountOre != nil && entry.eligibleAmountOre != nil && entry.eligibleAmountOre != eligibleAmountOre) {
                throw LedgerError("Det finnes en motstridende registrering av samme vurderingsrevisjon i regnskapet. Krever manuell avklaring før vurderingen kan brukes.")
            }
        }
        for badCase in state.badDebtCases {
            switch kind {
            case .vatOriginVerification:
                throw LedgerError("Opprinnelsesverifisering kan ikke brukes som tapsvurdering.")
            case .vat:
                guard badCase.vat.id == assessmentID else { continue }
                let recorded = badCase.vat
                if (recorded.revision ?? 1) > presentedRevision {
                    throw LedgerError("Vurderingen er erstattet av en nyere revisjon (\(recorded.revision ?? 1)) registrert på tapssak \(badCase.id.uuidString.prefix(8)). Bare den nyeste registrerte revisjonen kan brukes; den eldre revisjonen er kun til revisjonsformål.")
                }
                if (recorded.revision ?? 1) == presentedRevision,
                   recorded.decision != decision
                    || (securedAmountOre != nil && recorded.securedAmountOre != securedAmountOre)
                    || (eligibleAmountOre != nil && recorded.eligibleAmountOre != eligibleAmountOre) {
                    throw LedgerError("Det finnes en motstridende registrering av samme vurderingsrevisjon på en tapssak. Krever manuell avklaring før vurderingen kan brukes.")
                }
            case .accounting:
                guard badCase.accounting.id == assessmentID else { continue }
                let recorded = badCase.accounting
                if (recorded.revision ?? 1) > presentedRevision {
                    throw LedgerError("Den regnskapsmessige vurderingen er erstattet av en nyere revisjon (\(recorded.revision ?? 1)) registrert på tapssak \(badCase.id.uuidString.prefix(8)). Bare den nyeste registrerte revisjonen kan brukes.")
                }
                if (recorded.revision ?? 1) == presentedRevision, recorded.decision != decision {
                    throw LedgerError("Det finnes en motstridende registrering av samme vurderingsrevisjon på en tapssak. Krever manuell avklaring før vurderingen kan brukes.")
                }
            }
        }
    }

    /// Appends one consumption record to the assessment history
    /// (Round 8A, R7-02/R7-03), unless the same (assessment,
    /// revision, kind) is already recorded — the first record stands.
    static func recordConsumption(in candidate: inout LedgerState, kind: AssessmentKind,
        assessmentID: UUID?, revision: Int?, decision: AssessmentDecision, assessedOn: String,
        recordedOn: String, companyOrganizationNumber: String, invoiceID: UUID, caseID: UUID,
        securedAmountOre: Int64? = nil, eligibleAmountOre: Int64? = nil) {
        guard let assessmentID else { return }
        let revision = revision ?? 1
        guard !candidate.assessmentHistory.contains(where: {
            $0.assessmentID == assessmentID && $0.revision == revision && $0.kind == kind
        }) else { return }
        candidate.assessmentHistory.append(AssessmentHistoryEntry(
            recordedOn: recordedOn, companyOrganizationNumber: companyOrganizationNumber,
            invoiceID: invoiceID, caseID: caseID, kind: kind,
            assessmentID: assessmentID, revision: revision, decision: decision,
            assessedOn: assessedOn, securedAmountOre: securedAmountOre,
            eligibleAmountOre: eligibleAmountOre))
    }

    /// The authoritative security position for one receivable at a
    /// date (Round 8B, D8B-2): the latest security event effective
    /// on or before `effectiveOn`, in recording order for events
    /// sharing an effective date. Nil when no event has been
    /// recorded — absence fabricates no position.
    static func trustedSecurityEvent(invoiceID: UUID, effectiveOn: String, state: LedgerState) -> SecurityEvent? {
        var latest: SecurityEvent?
        for event in state.securityEvents where event.invoiceID == invoiceID && event.effectiveOn <= effectiveOn {
            if latest == nil || event.effectiveOn >= latest!.effectiveOn { latest = event }
        }
        return latest
    }

    /// Round 9 Architecture (§4): whether a recorded security event
    /// is a VERIFIED fact that can carry a VAT correction. Work's
    /// Round 9 audit persisted a full release of a 50 000 øre
    /// security position "documented" only by free-text strings —
    /// recording an event is necessary but not sufficient when the
    /// event itself rests on nothing attributable. An event is
    /// verified when at least one of its evidence entries has the
    /// form of a bilag reference (its existence and content are then
    /// enforced at the repository boundary — see
    /// LocalRepository.validateEvidenceBilagReferences), or when a
    /// named reviewer is recorded on the event. A text-only,
    /// unreviewed event remains lawful, readable history; it simply
    /// cannot move a VAT correction until it is verified by a newer
    /// event that is.
    /// Round 9 Architecture (W9A-08 / OD-4 / directive §8.2): whether a recorded
    /// security event is a VERIFIED fact that can carry a VAT correction.
    /// Satisfied by exactly two routes:
    /// (i) at least one bilag-form evidence item that resolves; or
    /// (ii) reviewer attestation: named reviewer + reviewerRole + non-empty attestationStatement.
    /// A bare reviewer name or arbitrary evidence string no longer verifies.
    static func securityEventIsVerified(_ event: SecurityEvent) -> Bool {
        if event.evidence.contains(where: { evidenceHasBilagForm($0) }) { return true }
        if let rev = event.reviewer, !rev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let role = event.reviewerRole, !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let statement = event.attestationStatement, !statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    /// Round 9 Architecture (W9A-08 / OD-4 / directive §8.2): whether a recorded
    /// collection reminder event is verified. Satisfied by bilag-form evidence
    /// or reviewer attestation (reviewer + role + statement).
    static func reminderEventIsVerified(_ event: CollectionReminderEvent, in state: LedgerState? = nil) -> Bool {
        if event.evidence.contains(where: { evidenceHasBilagForm($0) }) { return true }
        if let rev = event.reviewer, !rev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let role = event.reviewerRole, !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let statement = event.attestationStatement, !statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    /// Whether a string has the FORM of a bilag reference —
    /// "Bilag/<UUID file name>.<allowed extension>", the shape an
    /// imported attachment path always has (the same shape the
    /// repository boundary resolves; see LocalRepository).
    public static func evidenceHasBilagForm(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts[0] == "Bilag", !parts[1].contains("\\") else { return false }
        let name = parts[1] as NSString
        let extensions: Set<String> = ["pdf", "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"]
        return UUID(uuidString: name.deletingPathExtension) != nil
            && extensions.contains(name.pathExtension.lowercased())
    }

    /// Records a security event for one receivable as its own atomic
    /// state change (Round 8B, D8B-2): establishment, a documented
    /// release, a revaluation or a realisation. This is the ONLY way
    /// the trusted security position changes — a later event never
    /// edits an earlier one, and a release without dated, reviewable
    /// evidence is rejected here and again at the repository commit
    /// boundary. The event is bound to the invoice's company exactly
    /// like a booking: an invoice whose seller snapshot disagrees
    /// with the ledger's own company accepts no security facts.
    /// Round 9 Architecture (W9A-08 / directive §8.1): a release or
    /// revaluation requires `priorEventID` continuing the security chain.
    @discardableResult
    public static func recordSecurityEvent(invoiceID: UUID, kind: SecurityEventKind,
        securityType: String? = nil, recoverableAmountOre: Int64, effectiveOn: String,
        recordedOn: String, evidence: [String], note: String = "", reviewer: String? = nil,
        reviewerRole: String? = nil, attestationStatement: String? = nil,
        priorEventID: UUID? = nil,
        state: inout LedgerState) throws -> SecurityEvent {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        guard invoice.seller.organizationNumber == state.company.organizationNumber else {
            throw LedgerError("Krever manuell avklaring: fakturaens selger samsvarer ikke med foretaket i regnskapet. Sikkerhet kan ikke registreres på tvers av foretak.")
        }
        guard DateOnly.isValid(effectiveOn), DateOnly.isValid(recordedOn), effectiveOn <= recordedOn,
              recoverableAmountOre >= 0 else {
            throw LedgerError("Sikkerhetshendelsen har ugyldig dato eller beløp.")
        }
        guard hasReviewableEvidence(evidence) else {
            throw LedgerError("Sikkerhetshendelsen mangler dokumentert bevismateriale. En frigivelse eller verdiforringelse av sikkerhet krever etterprøvbar dokumentasjon med virkningsdato.")
        }
        if kind == .released || kind == .revalued || kind == .realised {
            let existingForInvoice = state.securityEvents.filter { $0.invoiceID == invoiceID }
            if !existingForInvoice.isEmpty {
                guard let pid = priorEventID else {
                    throw LedgerError("En frigivelse, reforhandling eller realisasjon av sikkerhet krever referanse til den gjeldende tidligere sikkerhetsposisjonen (priorEventID).")
                }
                guard let prior = existingForInvoice.first(where: { $0.id == pid }) else {
                    throw LedgerError("Den oppgitte tidligere sikkerhetshendelsen (priorEventID) finnes ikke for denne fakturaen.")
                }
                guard prior.companyOrganizationNumber == state.company.organizationNumber else {
                    throw LedgerError("Den oppgitte tidligere sikkerhetshendelsen gjelder et annet foretak.")
                }
                guard prior.recordedOn <= recordedOn else {
                    throw LedgerError("Den oppgitte tidligere sikkerhetshendelsen er datert etter den nye hendelsen.")
                }
                if let latest = existingForInvoice.last, latest.id != pid {
                    throw LedgerError("Den oppgitte tidligere sikkerhetshendelsen er ikke den nyeste registrerte posisjonen for denne fakturaen.")
                }
            }
        }
        let event = SecurityEvent(recordedOn: recordedOn,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceID, kind: kind, securityType: securityType,
            recoverableAmountOre: recoverableAmountOre, effectiveOn: effectiveOn,
            evidence: evidence, note: note, reviewer: reviewer,
            reviewerRole: reviewerRole, attestationStatement: attestationStatement,
            priorEventID: priorEventID)
        var candidate = state
        candidate.securityEvents.append(event)
        try LedgerEngine.validate(candidate)
        state = candidate
        return event
    }

    /// Records one collection reminder (purring) actually sent for
    /// one receivable, as its own atomic state change (Round 9
    /// Architecture, §4.2; W9A-08 / directive §8.2) — the ledger fact
    /// the FMVA § 4-7-1 (1) b booking boundary now requires behind every
    /// claimed reminder date.
    @discardableResult
    public static func recordCollectionReminder(invoiceID: UUID, sentOn: String,
        recordedOn: String, evidence: [String], note: String = "",
        reviewer: String? = nil, reviewerRole: String? = nil,
        attestationStatement: String? = nil,
        state: inout LedgerState) throws -> CollectionReminderEvent {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        guard invoice.seller.organizationNumber == state.company.organizationNumber else {
            throw LedgerError("Krever manuell avklaring: fakturaens selger samsvarer ikke med foretaket i regnskapet. Purringer kan ikke registreres på tvers av foretak.")
        }
        guard DateOnly.isValid(sentOn), DateOnly.isValid(recordedOn), sentOn <= recordedOn else {
            throw LedgerError("Purringshendelsen har ugyldig dato, eller er registrert før den ble sendt.")
        }
        guard hasReviewableEvidence(evidence) else {
            throw LedgerError("Purringshendelsen mangler dokumentert bevismateriale. En purring som skal bære en MVA-korreksjon må kunne etterprøves (FMVA § 4-7-1 (1) b).")
        }
        let event = CollectionReminderEvent(recordedOn: recordedOn,
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceID, sentOn: sentOn, evidence: evidence, note: note,
            reviewer: reviewer, reviewerRole: reviewerRole,
            attestationStatement: attestationStatement)
        var candidate = state
        candidate.collectionReminderEvents.append(event)
        try LedgerEngine.validate(candidate)
        state = candidate
        return event
    }

    /// Posts a bad-debt write-off. Requires an eligible accounting
    /// assessment. A VAT correction is posted only when the VAT
    /// assessment is independently eligible; otherwise the write-off
    /// proceeds without touching VAT (blocked VAT never blocks the
    /// separately valid accounting action, and never invents one).
    /// Allowance on 1580 is used first, up to its actual balance, so a
    /// loss is never expensed twice.
    @discardableResult
    public static func writeOff(invoiceID: UUID, amountOre: Int64, on date: String,
        accounting: AccountingLossAssessment, incomeTax: IncomeTaxDeductionAssessment,
        vat: VATAdjustmentAssessment, attachmentPaths: [String] = [],
        state: inout LedgerState) throws -> BadDebtCase {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }),
              DateOnly.isValid(date), date >= invoice.issuedOn else {
            throw LedgerError("Velg en utstedt kundefaktura og en gyldig dato.")
        }
        // Round 8A (R7-02): company identity. The invoice's seller is
        // an immutable snapshot of the company that issued it; if the
        // ledger's own company no longer matches it, this state was
        // copied or re-labelled from another company (Work's probe
        // changed name and organization number on a copied state and
        // booked a 125 000 øre write-off under the other company's
        // assessment). No assessment — however well formed — may
        // authorize a booking across that boundary. A legitimate
        // later correction of the company's own organization number
        // also fails closed here and is resolved by manual
        // clarification, never by silently trusting the caller.
        guard invoice.seller.organizationNumber == state.company.organizationNumber else {
            throw LedgerError("Krever manuell avklaring: fakturaens selger (\(invoice.seller.organizationNumber)) samsvarer ikke med foretaket i regnskapet (\(state.company.organizationNumber)). En tapsføring kan ikke bokføres på tvers av foretak.")
        }
        guard accounting.decision == .eligible else {
            throw LedgerError("Regnskapsmessig tapsvurdering er ikke godkjent for denne fordringen.")
        }
        // Round 7 (NEW-02, same booking-boundary principle as the VAT
        // leg): an eligible accounting assessment must also carry the
        // reviewable evidence its decision rests on; a bare decision
        // flag assembled outside the evaluator is not documentation.
        guard hasReviewableEvidence(accounting.evidence) else {
            throw LedgerError("Den regnskapsmessige tapsvurderingen mangler dokumentert bevismateriale og kan ikke brukes til tapsføring.")
        }
        // Round 8A (R7-06): the accounting assessment's date must be a
        // real calendar date. Round 7 checked decision and evidence
        // only; Work's probe booked a full write-off on an eligible
        // assessment dated "not-a-date". An assessment whose date
        // cannot be placed in time cannot be reviewed against the
        // receivable's timeline, so it fails closed — independently
        // of the VAT leg, whose eligibility is never merged with the
        // accounting leg's conditions.
        guard DateOnly.isValid(accounting.assessedOn) else {
            throw LedgerError("Den regnskapsmessige tapsvurderingen har en ugyldig vurderingsdato. Krever manuell avklaring før tapsføring kan bokføres.")
        }
        // Round 8B (D8B-4): the accounting leg gets the same
        // factual-chronology rule the VAT leg has had since Round 6.
        // Work's Round 8A probe booked a 1 August write-off on an
        // accounting assessment dated 1 September with nothing
        // showing the facts existed in August. A retrospective
        // assessment is NOT blanket-prohibited: when a documented
        // fact date (factsEstablishedOn) proves the loss facts
        // existed by the write-off date, the later review may carry
        // the earlier booking. Without a documented fact date, the
        // assessment date is the earliest verifiable date and a
        // booking before it fails closed — independently of the VAT
        // leg, whose grounds are never borrowed here.
        if let facts = accounting.factsEstablishedOn, !DateOnly.isValid(facts) {
            throw LedgerError("Datoen for det faktiske grunnlaget i den regnskapsmessige tapsvurderingen er ugyldig. Krever manuell avklaring før tapsføring kan bokføres.")
        }
        let accountingGroundsDate = accounting.factsEstablishedOn ?? accounting.assessedOn
        guard accountingGroundsDate <= date else {
            throw LedgerError("Tapsføringen kan ikke bokføres \(date): grunnlaget for den regnskapsmessige vurderingen forelå først \(accountingGroundsDate). Dokumenter datoen de faktiske forholdene oppstod, eller bruk en tapsdato i eller etter den datoen.")
        }
        // Round 8A (R7-02/R7-03): an IDENTIFIED accounting assessment
        // is bound and version-checked like the VAT assessment —
        // invoice binding, company stamp and supersession against
        // the recorded history. The accounting decision itself stays
        // independent: none of this borrows a VAT condition.
        if let accountingID = accounting.id {
            guard accounting.invoiceID == invoice.id else {
                throw LedgerError("Den regnskapsmessige tapsvurderingen er ikke bundet til denne fakturaen og kan ikke brukes til tapsføringen.")
            }
            if let stampedCompany = accounting.companyOrganizationNumber,
               stampedCompany != invoice.seller.organizationNumber {
                throw LedgerError("Den regnskapsmessige tapsvurderingen er utstedt for et annet foretak enn fakturaens selger og kan ikke brukes til denne tapsføringen.")
            }
            try assertAssessmentCurrent(assessmentID: accountingID, revision: accounting.revision,
                decision: accounting.decision, kind: .accounting, state: state)
        }
        guard amountOre > 0 else { throw LedgerError("Tapsbeløpet må være større enn 0.") }
        let open = effectiveOutstanding(invoiceID: invoiceID, state: state, through: date)
        guard amountOre <= open else {
            throw LedgerError("Tapsbeløpet overstiger utestående fordring etter tidligere tapsføringer.")
        }
        // Round 6 (R6-01/F-01): timeline integrity. The historical cap
        // above is not enough — Work's probe paid the invoice in full
        // on 1 September and then wrote it off backdated to 1 August,
        // double-closing the receivable (GL 1500 went to −1,000 kr and
        // the state persisted). A write-off reduces the open amount
        // from its own date onward, so it must also fit within the
        // FINAL outstanding after every later recorded event; the open
        // amount is monotonically non-increasing over the timeline, so
        // the final balance is the binding constraint for all later
        // dates. The engine does not replay or silently reclassify
        // later payments — the operation is rejected before mutation.
        let finalOpen = effectiveOutstanding(invoiceID: invoiceID, state: state)
        guard amountOre <= finalOpen else {
            throw LedgerError("Tapsføringen kan ikke dateres før senere bokførte hendelser på fordringen: etter alle registrerte innbetalinger, kreditnotaer og oppgjør er bare \(finalOpen) øre fortsatt utestående. En tilbakedatert tapsføring ville overlukket fordringen.")
        }
        for path in attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        try VATEngine.requireOpen(date: date, state: state)

        var vatPart: Int64 = 0
        var breakdown: [VATBreakdown] = []
        if vat.decision == .eligible {
            if vat.ground == .unsuccessfulEnforcement || vat.ground == .sixMonthsThreeReminders {
                guard !ordinaryDisputeExists(invoiceID: invoiceID, on: date, state: state),
                      !ordinaryDisputeExists(invoiceID: invoiceID, on: DateOnly.today, state: state),
                      !state.badDebtCases.contains(where: { $0.invoiceID == invoiceID && $0.status == .disputed }) else {
                    throw LedgerError("Kravet er bestridt. Ordinær inndrivelse og tilhørende MVA-korreksjon krever manuell avklaring.")
                }
            }
            // Round 9 (P0-C1): before any amount is derived from the
            // assessment, the assessment itself is verified against
            // its issuance (see the registry note at the top of this
            // enum) and its stamped evaluated outstanding is
            // re-derived from the ledger as of the assessment date.
            // Work's Round 8B combined-tamper probe edited the
            // secured and eligible fields consistently, so the
            // Round 8B arithmetic identity below could not see it;
            // and the probe's helper had fed the evaluator the
            // invoice total as "outstanding" after a payment was
            // already recorded — a stamp the ledger contradicts.
            // Both checks run before any mutation, and both fail
            // closed as manual clarification, never as a silent cap.
            try verifyIssuedVATAssessment(vat)
            // Round 9 Architecture (§9.8): the re-derivation runs at
            // the FIRST consumption of an assessment. Work's Round 9
            // full-suite run failed the Round 8B consumption test:
            // a first partial write-off consumed the assessment on
            // the assessment's own date, after which the outstanding
            // "as of the assessment date" legitimately included that
            // consumption — so the second partial write-off under
            // the SAME assessment (the Round 8A design: one
            // assessment may carry several partial write-offs) was
            // rejected for a mismatch the first, validated
            // consumption itself created. Once a consumption of this
            // assessment is recorded in the assessment history, the
            // stamp was already verified against the ledger as it
            // stood then; re-deriving it against a timeline that now
            // contains that consumption would punish the designed
            // flow. First consumption is still fully re-derived.
            let alreadyConsumed = vat.id.map { id in
                state.assessmentHistory.contains { $0.assessmentID == id && $0.kind == .vat }
            } ?? false
            if let stampedOutstanding = vat.evaluatedOutstandingOre, !alreadyConsumed {
                let derivedOutstanding = effectiveOutstanding(invoiceID: invoiceID, state: state, through: vat.assessedOn)
                guard derivedOutstanding == stampedOutstanding else {
                    throw LedgerError("Krever manuell avklaring: MVA-vurderingen ble beregnet fra et utestående beløp (\(stampedOutstanding) øre) som ikke samsvarer med regnskapets utestående på vurderingsdatoen \(vat.assessedOn) (\(derivedOutstanding) øre). Vurderingen må utstedes på nytt mot regnskapets faktiske fordringsbalanse.")
                }
            }
            // Round 8B (D8B-2) let a first booking ESTABLISH the
            // security position from the assessment itself, guarded
            // by the evaluator's stamped arithmetic. Work's Round 9
            // audit showed the establishment is the hole: the
            // evaluator takes `securedAmountOre` as a caller input,
            // so an assessment issued from 0 security with no
            // independent fact established "no security" as a ledger
            // fact at its own first booking and corrected the full
            // VAT. Round 9 Architecture (§4) removes establishment
            // entirely: the security position — INCLUDING a position
            // of zero — must already exist as a recorded, VERIFIED
            // security event before any VAT correction books. The
            // governing event is the latest effective at the
            // write-off date; it must be verified (bilag-form
            // evidence or a named reviewer — see
            // securityEventIsVerified), and the assessment must
            // agree with it exactly. Without such a fact the VAT leg
            // fails closed as "Krever manuell avklaring"; the
            // accounting write-off remains available with an
            // undecided/not-eligible VAT assessment, and the lawful
            // path is to record the security fact first (a
            // documented release, a valuation, or a reviewed
            // statement that no security exists).
            if let evaluatedOutstanding = vat.evaluatedOutstandingOre {
                let impliedSecured = evaluatedOutstanding - vat.eligibleAmountOre
                guard vat.securedAmountOre >= impliedSecured else {
                    throw LedgerError("Krever manuell avklaring: MVA-vurderingens sikkerhetsbeløp er lavere enn det vurderingen selv ble beregnet fra. Sikkerhet kan bare reduseres gjennom en dokumentert sikkerhetshendelse (frigivelse eller ny verdivurdering med bevis og virkningsdato), ikke ved å endre vurderingsobjektet.")
                }
            }
            guard let recordedSecurity = trustedSecurityEvent(invoiceID: invoiceID, effectiveOn: date, state: state) else {
                throw LedgerError("Krever manuell avklaring: det er ikke registrert noen sikkerhetsposisjon for fordringen. En MVA-korreksjon krever at sikkerhetsposisjonen — også en posisjon på 0 øre — er registrert som en dokumentert sikkerhetshendelse før tapsføringen (FMVA § 4-7-1 (2)). Registrer posisjonen med bevis og kontrollør, og utsted vurderingen på nytt mot den.")
            }
            guard securityEventIsVerified(recordedSecurity) else {
                throw LedgerError("Krever manuell avklaring: den registrerte sikkerhetsposisjonen (\(recordedSecurity.recoverableAmountOre) øre per \(recordedSecurity.effectiveOn)) er ikke verifisert. En sikkerhetshendelse kan bare bære en MVA-korreksjon når beviset er en importert bilagsfil eller en navngitt kontrollør er registrert på hendelsen; ren tekst uten kontrollør er en påstand, ikke et faktum.")
            }
            guard vat.securedAmountOre == recordedSecurity.recoverableAmountOre else {
                throw LedgerError("Krever manuell avklaring: MVA-vurderingens sikkerhetsbeløp (\(vat.securedAmountOre) øre) samsvarer ikke med den registrerte sikkerhetsposisjonen (\(recordedSecurity.recoverableAmountOre) øre per \(recordedSecurity.effectiveOn)). Registrer en dokumentert sikkerhetshendelse, eller utsted vurderingen på nytt mot gjeldende sikkerhet.")
            }
            let trustedSecured = recordedSecurity.recoverableAmountOre
            // Round 8A (R7-05): the eligible cap is RE-DERIVED from
            // current facts at booking — never trusted from the
            // mutable assessment object. The evaluator computed
            // `eligibleAmountOre` from the outstanding and the
            // secured amount at assessment time; Work's probe then
            // simply raised the stored field to the full invoice
            // total and the write-off consumed the secured portion
            // too. The binding cap is the smaller of the assessed
            // eligible amount and what the CURRENT outstanding (at
            // the write-off date, net of earlier write-offs) minus
            // the CURRENT secured amount supports. Payments, credit
            // notes or new security recorded after the assessment
            // therefore shrink the cap automatically, and inflating
            // the stored field buys nothing: an amount above the
            // re-derived cap is rejected, not silently capped.
            let rederivedCap = max(0, open - trustedSecured)
            let vatCap = min(vat.eligibleAmountOre, rederivedCap)
            guard amountOre <= vatCap else {
                throw LedgerError("Tapsbeløpet overstiger den usikrede, MVA-berettigede delen av fordringen slik den er på tapsdatoen (utestående fratrukket dokumentert sikkerhet).")
            }
            // Round 8A (R7-03): supersession — a recorded newer
            // revision of this very assessment forbids consuming the
            // older one (see assertAssessmentCurrent).
            if let vatID = vat.id {
                try assertAssessmentCurrent(assessmentID: vatID, revision: vat.revision,
                    decision: vat.decision, kind: .vat,
                    securedAmountOre: vat.securedAmountOre, eligibleAmountOre: vat.eligibleAmountOre,
                    state: state)
            }
            // Round 7 (NEW-02): the supplied assessment object is
            // untrusted, mutable input. Identity, evidence, dates,
            // chronology (the Round 6 F-10 rule, now fail-closed on
            // invalid dates) and the claimed legal ground are all
            // revalidated at the booking boundary before any
            // correction is computed — see validateVATAssessmentForBooking.
            try validateVATAssessmentForBooking(vat, invoice: invoice, writeOffDate: date, state: state)
            let split = vatSplit(amountOre: amountOre, invoice: invoice)
            vatPart = split.total
            breakdown = split.breakdown
        }
        let allowanceAvailable = max(0, -LedgerEngine.bookedBalanceOre(account: "1580", date: date, state: state))
        let allowanceUsed = min(allowanceAvailable, amountOre - vatPart)
        let expense = amountOre - vatPart - allowanceUsed

        var postings: [Posting] = []
        if allowanceUsed > 0 { postings.append(Posting(account: "1580", amountOre: allowanceUsed)) }
        if expense > 0 { postings.append(Posting(account: "7830", amountOre: expense)) }
        if vatPart > 0 { postings.append(Posting(account: "2700", amountOre: vatPart)) }
        postings.append(Posting(account: "1500", amountOre: -amountOre))
        guard try Money.sum(postings.map(\.amountOre)) == 0 else {
            throw LedgerError("Tapsføringen er ikke i balanse.")
        }

        var candidate = state
        var badCase = BadDebtCase(invoiceID: invoiceID, status: .writtenOff, createdOn: date,
            accounting: accounting, incomeTax: incomeTax, vat: vat, attachmentPaths: attachmentPaths)
        let entry = JournalEntry(number: candidate.nextVoucherNumber, date: date,
            memo: "Tapsføring av kundefordring · faktura \(invoice.number)",
            reference: invoice.reference,
            postings: postings, attachmentPaths: attachmentPaths,
            source: .badDebtWriteOff, sourceID: badCase.id, vat: breakdown)
        badCase.writtenOffOre = amountOre
        badCase.allowanceUsedOre = allowanceUsed
        badCase.expenseOre = expense
        badCase.vatCorrectionOre = vatPart
        badCase.vatCorrectionBreakdown = breakdown
        badCase.writeOffJournalID = entry.id
        badCase.writeOffDate = date
        candidate.badDebtCases.append(badCase)
        candidate.journal.append(entry)
        candidate.nextVoucherNumber += 1
        // Round 8A (R7-02/R7-03): record the consumed identified
        // assessments in the append-only history, in the SAME
        // candidate state, so the record commits atomically with the
        // case and journal above (LocalRepository.commit validates
        // and persists one state — the history can never diverge
        // from the ledger it describes). Recording is idempotent per
        // (assessment, revision): a later partial write-off consuming
        // the same revision does not rewrite the first record.
        recordConsumption(in: &candidate, kind: .accounting, assessmentID: accounting.id,
                          revision: accounting.revision, decision: accounting.decision,
                          assessedOn: accounting.assessedOn, recordedOn: date,
                          companyOrganizationNumber: state.company.organizationNumber,
                          invoiceID: invoiceID, caseID: badCase.id)
        if vat.decision == .eligible {
            recordConsumption(in: &candidate, kind: .vat, assessmentID: vat.id,
                              revision: vat.revision, decision: vat.decision,
                              assessedOn: vat.assessedOn, recordedOn: date,
                              companyOrganizationNumber: state.company.organizationNumber,
                              invoiceID: invoiceID, caseID: badCase.id,
                              securedAmountOre: vat.securedAmountOre,
                              eligibleAmountOre: vat.eligibleAmountOre)
        }
        try LedgerEngine.validate(candidate)
        state = candidate
        return badCase
    }

    /// Recovery income accounts (Round 5, R5-04), verified against the
    /// Fiken-derived reference data in the repository (7821/7825 are the
    /// reference plan's dedicated recovery accounts, added to the Core
    /// chart in Round 5 with the same verification procedure as 8060 in
    /// Round 4). The choice encodes the independent income-tax
    /// assessment of the original loss: recovery of a loss that was
    /// tax-deducted is taxable income (7821); recovery of a loss that
    /// was not deducted is not (7825). Skatteetaten: innbetaling på
    /// tidligere fradragsført tap på krav er skattepliktig inntekt i
    /// innbetalingsåret.
    public static let taxableRecoveryAccount = "7821"
    public static let nonTaxableRecoveryAccount = "7825"

    /// Records money recovered after a write-off (Round 5, R5-04 —
    /// replaces the Round 4 proportion-restoration). A recovery is new
    /// income of the recovery period, NOT a reversal of the write-off:
    /// the consumed allowance on 1580 is never recreated (Work's probe
    /// left 1580 at −400 on a fully closed claim), the original loss
    /// expense 7830 is not reversed, the receivable 1500 is not
    /// reinstated and the original sales revenue is not re-recognized.
    /// Only the VAT correction is mirrored, with the opposite sign,
    /// because the recovered amount carries the VAT that was corrected
    /// in the loss period. The original write-off reference is kept on
    /// the case. Classification follows the documented ACTUAL tax
    /// treatment of the loss (Round 7, NEW-03): if it was never
    /// recorded whether the deduction was actually claimed, the
    /// recovery is blocked with "Krever manuell avklaring" instead of
    /// inferring an account from eligibility.
    /// FIX-B (K2-F02 / K2-F13): recovery with idempotency key, expected revision,
    /// company scope and persisted attestation. A retried submit with the same
    /// key and the same payload replays the original journal; the same key with
    /// a different payload is rejected. The declared/ reviewed-by names and
    /// evidence are stored append-only with the journal they belong to.
    /// FIX2-A (K2-F14): the key is the operation ID of ONE business intent
    /// (minted randomly by the UI, never derived from business fields). The
    /// committed-operation registry enforces (company, operation ID) uniqueness:
    /// same ID + same canonical payload → replay marked `replayed: true`; same
    /// ID + different payload → rejected. Two genuinely identical recoveries
    /// carry two different IDs and both book.
    /// FIX2-D (K2-F18): when `bankAccountID` is supplied, Core resolves the
    /// bank from the company's configured accounts, validates it is still
    /// active, and posts the bank's OWN GL mapping — the GL never comes from
    /// a free-standing UI choice. The attestation persists the bank identity
    /// so two banks sharing a GL stay distinguishable on reopen.
    @discardableResult
    public static func recordRecovery(caseID: UUID,
        idempotencyKey: String,
        expectedRevision: Int? = nil,
        companyOrganizationNumber: String = "",
        amountOre: Int64, on date: String,
        bankAccount: String,
        bankAccountID: UUID? = nil,
        declaredBy: String,
        reviewedBy: String,
        attachmentPaths: [String] = [],
        state: inout LedgerState) throws -> BadDebtRecoveryOutcome {
        for path in attachmentPaths {
            try LedgerEngine.validateAttachmentPath(path)
        }
        let trimmedKey = idempotencyKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw LedgerError("Idempotensnøkkel (idempotencyKey) mangler for innbetalingen.")
        }
        let decl = declaredBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let rev = reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decl.isEmpty, !rev.isEmpty, decl.caseInsensitiveCompare(rev) != .orderedSame else {
            throw LedgerError("Inngang på tapsført krav krever to ulike personer (oppgitt av og kontrollert av).")
        }
        guard let index = state.badDebtCases.firstIndex(where: { $0.id == caseID }),
              DateOnly.isValid(date) else {
            throw LedgerError("Tapssaken finnes ikke, eller datoen er ugyldig.")
        }
        if !companyOrganizationNumber.isEmpty,
           companyOrganizationNumber != state.company.organizationNumber {
            throw LedgerError("Krever manuell avklaring: oppgitt foretak (\(companyOrganizationNumber)) samsvarer ikke med regnskapets foretak (\(state.company.organizationNumber)).")
        }
        // FIX2-D (K2-F18): resolve the posted GL from the selected bank's own
        // mapping when a stable bank identity is supplied. A bank removed from
        // the company's configuration (archived) no longer resolves and the
        // recording fails closed.
        var postedBankGL = bankAccount
        if let wantedID = bankAccountID {
            guard let bank = state.company.effectiveBankAccounts.first(where: { $0.id == wantedID }) else {
                throw LedgerError("Den valgte bankkontoen finnes ikke lenger i foretakets bankoppsett (arkivert eller fjernet), og kan ikke brukes på en ny innbetaling.")
            }
            postedBankGL = bank.accountCode
        }
        let companyScope = companyOrganizationNumber.isEmpty ? state.company.organizationNumber : companyOrganizationNumber
        let fingerprint = recoveryPayloadFingerprint(
            caseID: caseID, companyOrganizationNumber: companyScope, amountOre: amountOre,
            date: date, bankAccount: postedBankGL, bankAccountID: bankAccountID,
            declaredBy: decl, reviewedBy: rev, attachmentPaths: attachmentPaths)
        // FIX2-A (K2-F14): registry replay — same operation ID, same payload.
        if let record = state.committedOperations.first(where: {
            $0.operationID == trimmedKey && $0.kind == "badDebtRecovery" && $0.companyOrganizationNumber == companyScope
        }) {
            guard record.payloadFingerprint == fingerprint else {
                throw LedgerError("Operasjons-ID-en er allerede brukt for en annen innbetaling (beløp/dato/konto/bevis stemmer ikke).")
            }
            let existingCase = record.badDebtCaseID.flatMap { id in state.badDebtCases.first(where: { $0.id == id }) }
                ?? state.badDebtCases[index]
            return BadDebtRecoveryOutcome(updatedCase: existingCase, replayed: true, journalID: record.journalID)
        }
        // Legacy idempotent replay (records from before the operation
        // registry): same key + same payload returns the already-booked case.
        if let existing = state.badDebtCases[index].recoveryAttestations.first(where: { $0.idempotencyKey == trimmedKey }) {
            guard existing.amountOre == amountOre, existing.date == date, existing.bankAccount == postedBankGL else {
                throw LedgerError("Idempotensnøkkelen er allerede brukt for en annen innbetaling (beløp/dato/konto stemmer ikke).")
            }
            return BadDebtRecoveryOutcome(updatedCase: state.badDebtCases[index], replayed: true, journalID: existing.journalID)
        }
        if let expectedRevision, expectedRevision != state.revision {
            throw LedgerError("Regnskapet ble endret av en annen operasjon (forventet revisjon \(expectedRevision), faktisk \(state.revision)). Last inn på nytt og prøv igjen.")
        }
        let existing = state.badDebtCases[index]
        guard existing.writtenOffOre > 0, let writeOffDate = existing.writeOffDate, date >= writeOffDate else {
            throw LedgerError("Det er ingen tapsføring å inndrive på denne saken.")
        }
        guard !isWriteOffReversed(existing, in: state) else {
            throw LedgerError("Tapsføringen på denne saken er reversert; innbetaling etter tapsføring kan ikke registreres på en reversert tapsføring.")
        }
        guard amountOre > 0, existing.recoveredOre + amountOre <= existing.writtenOffOre else {
            throw LedgerError("Innbetalingen overstiger det tapsførte beløpet som ikke er inndrevet.")
        }
        guard LedgerEngine.isConfiguredBankAccount(postedBankGL, state: state) else {
            throw LedgerError("Konto \(postedBankGL) er ikke en gyldig bankkonto for foretaket.")
        }
        // Round 7 (NEW-03 / owner decision C-2): the Round 6
        // eligibility presumption is REMOVED. Eligibility is not
        // proof of actual tax treatment — an eligible loss may never
        // have been deducted, and an ineligible assessment does not
        // by itself prove every recovery is tax-exempt. Automatic
        // classification now requires the recorded fact of what was
        // actually claimed in the tax return: claimed → taxable
        // income (7821); not claimed → not taxable (7825). When that
        // fact is missing (unknown, legacy or undecided records),
        // the tax-sensitive posting fails closed with "Krever
        // manuell avklaring" BEFORE any mutation. Money actually
        // received still needs reconciliation in the real world, but
        // that is a separate owner-decided policy — the engine never
        // books it to an unapproved suspense account.
        guard let claimed = existing.incomeTax.deductionActuallyClaimed else {
            throw LedgerError("Krever manuell avklaring: det er ikke dokumentert om tapsfradraget faktisk ble krevd i skattemeldingen. Innbetalingen kan ikke klassifiseres automatisk som skattepliktig (7821) eller ikke-skattepliktig (7825) før den faktiske skattebehandlingen er dokumentert vurdert.")
        }
        let recoveryAccount = claimed ? taxableRecoveryAccount : nonTaxableRecoveryAccount
        guard state.accounts.contains(where: { $0.code == recoveryAccount }) else {
            throw LedgerError("Konto \(recoveryAccount) for innbetaling på avskrevne fordringer finnes ikke i kontoplanen.")
        }
        try VATEngine.requireOpen(date: date, state: state)

        let written = existing.writtenOffOre
        // Round 6 (R6-05/F-03): cumulative VAT restoration. Round 5
        // allocated each recovery independently (correction × amount /
        // written, truncated), so three recoveries of 1.67 + 1.67 +
        // 1.66 kr on a 5 kr claim with 1 kr corrected VAT restored
        // 0.33 + 0.33 + 0.33 = 0.99 kr — one øre was lost. Now each
        // VAT code's restoration is the cumulative attributable share
        // of everything recovered so far, minus what earlier
        // recoveries already restored (read back from this case's own
        // recovery journals, so the state survives reload); the final
        // recovery takes the exact residual, so a fully recovered
        // claim restores the original correction to the øre.
        let recoveredAfter = existing.recoveredOre + amountOre
        var restoredTaxByCode: [VATCode: Int64] = [:]
        var restoredBaseByCode: [VATCode: Int64] = [:]
        for entry in state.journal where entry.source == .badDebtRecovery && entry.sourceID == existing.id {
            for part in entry.vat {
                restoredTaxByCode[part.code, default: 0] += part.taxOre
                restoredBaseByCode[part.code, default: 0] += part.baseOre
            }
        }
        var breakdown: [VATBreakdown] = []
        var vatPart: Int64 = 0
        if existing.vatCorrectionOre > 0 {
            for part in existing.vatCorrectionBreakdown {
                let correctionTax = -part.taxOre
                let correctionBase = -part.baseOre
                guard correctionTax > 0 else { continue }
                let cumTax = recoveredAfter == written ? correctionTax
                    : correctionTax * recoveredAfter / written
                let cumBase = recoveredAfter == written ? correctionBase
                    : correctionBase * recoveredAfter / written
                let stepTax = cumTax - (restoredTaxByCode[part.code] ?? 0)
                let stepBase = cumBase - (restoredBaseByCode[part.code] ?? 0)
                if stepTax != 0 || stepBase != 0 {
                    breakdown.append(VATBreakdown(code: part.code, baseOre: stepBase,
                        taxOre: stepTax, specification: VATSpecification.tapPaKrav))
                }
                vatPart += stepTax
            }
        }
        let incomePart = amountOre - vatPart
        var postings = [Posting(account: postedBankGL, amountOre: amountOre)]
        if incomePart > 0 { postings.append(Posting(account: recoveryAccount, amountOre: -incomePart)) }
        if vatPart > 0 { postings.append(Posting(account: "2700", amountOre: -vatPart)) }
        guard try Money.sum(postings.map(\.amountOre)) == 0 else {
            throw LedgerError("Innbetalingen er ikke i balanse.")
        }

        var candidate = state
        let entry = JournalEntry(number: candidate.nextVoucherNumber, date: date,
            memo: "Innbetaling etter tapsføring · sak \(existing.id.uuidString.prefix(8))",
            reference: "",
            postings: postings, attachmentPaths: attachmentPaths,
            source: .badDebtRecovery, sourceID: existing.id, vat: breakdown)
        candidate.badDebtCases[index].recoveredOre += amountOre
        candidate.badDebtCases[index].recoveryJournalIDs.append(entry.id)
        candidate.badDebtCases[index].recoveryAttestations.append(RecoveryAttestation(
            journalID: entry.id,
            idempotencyKey: trimmedKey,
            amountOre: amountOre,
            date: date,
            bankAccount: postedBankGL,
            bankAccountID: bankAccountID,
            declaredBy: decl,
            reviewedBy: rev,
            evidence: attachmentPaths,
            recordedOn: DateOnly.today
        ))
        for path in attachmentPaths where !candidate.badDebtCases[index].attachmentPaths.contains(path) {
            candidate.badDebtCases[index].attachmentPaths.append(path)
        }
        candidate.badDebtCases[index].status = .recoveredAfterWriteOff
        // FIX2-A (K2-F14): register the committed operation so the same
        // operation ID replays (never re-books) and a different payload
        // under the same ID is rejected.
        candidate.committedOperations.append(CommittedOperationRecord(
            operationID: trimmedKey,
            kind: "badDebtRecovery",
            companyOrganizationNumber: companyScope,
            payloadFingerprint: fingerprint,
            badDebtCaseID: existing.id,
            journalID: entry.id,
            recordedOn: DateOnly.today
        ))
        candidate.journal.append(entry)
        candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return BadDebtRecoveryOutcome(updatedCase: state.badDebtCases[index], replayed: false, journalID: entry.id)
    }

    /// FIX2-A (K2-F14): canonical fingerprint of a recovery payload — every
    /// field that defines the booking, including the resolved GL and the
    /// stable bank identity, in a fixed order.
    static func recoveryPayloadFingerprint(caseID: UUID, companyOrganizationNumber: String,
                                            amountOre: Int64, date: String, bankAccount: String,
                                            bankAccountID: UUID?, declaredBy: String, reviewedBy: String,
                                            attachmentPaths: [String]) -> String {
        [
            "recovery-v1",
            caseID.uuidString,
            companyOrganizationNumber,
            amountOre.description,
            date,
            bankAccount,
            bankAccountID?.uuidString ?? "nil",
            declaredBy,
            reviewedBy,
            attachmentPaths.sorted().joined(separator: "|")
        ].joined(separator: "§")
    }

    // MARK: Validation

    public static func validate(_ state: LedgerState) throws {
        guard Set(state.badDebtCases.map(\.id)).count == state.badDebtCases.count else {
            throw LedgerError("Dupliserte tapssaker.")
        }
        // FIX-B (K2-F02 / K2-F13): recovery attestations are append-only facts
        // of their case — unique idempotency keys, journals that belong to the
        // case's own recovery journals, consistent amounts, and two distinct
        // named persons. A tampered or duplicated attestation invalidates state.
        for case1 in state.badDebtCases {
            let attestations = case1.recoveryAttestations
            guard Set(attestations.map(\.idempotencyKey)).count == attestations.count,
                  Set(attestations.map(\.id)).count == attestations.count else {
                throw LedgerError("Dupliserte attestasjoner for innbetaling etter tapsføring.")
            }
            for att in attestations {
                guard case1.recoveryJournalIDs.contains(att.journalID),
                      att.amountOre > 0,
                      DateOnly.isValid(att.date),
                      !att.declaredBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !att.reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      att.declaredBy.caseInsensitiveCompare(att.reviewedBy) != .orderedSame else {
                    throw LedgerError("En attestasjon for innbetaling etter tapsføring er inkonsistent.")
                }
            }
        }
        // Round 8B (D8B-2): security events are part of the ledger's
        // integrity like the assessment history: unique identities,
        // bound to an invoice that exists in this ledger and to the
        // ledger's own company, real dates and a non-negative
        // recoverable amount. A state whose security facts cannot be
        // placed is invalid at validate/commit/load.
        guard Set(state.securityEvents.map(\.id)).count == state.securityEvents.count else {
            throw LedgerError("Dupliserte sikkerhetshendelser.")
        }
        for event in state.securityEvents {
            guard state.documents.contains(where: { $0.id == event.invoiceID && $0.kind == .invoice }),
                  event.companyOrganizationNumber == state.company.organizationNumber,
                  DateOnly.isValid(event.recordedOn), DateOnly.isValid(event.effectiveOn),
                  event.recoverableAmountOre >= 0 else {
                throw LedgerError("En sikkerhetshendelse er inkonsistent.")
            }
            // Round 9 (P1-C5): chronology is an invariant of the
            // record, not only of the recording API. Round 8B's
            // recordSecurityEvent rejected effectiveOn > recordedOn,
            // but a caller-assembled candidate appended such an
            // event directly and the repository committed and
            // reloaded it (Work's Round 8B probe). The same rule now
            // lives here, in the validation every path runs —
            // engine actions, LocalRepository.commit and load — so
            // no boundary accepts what another rejects. An event
            // whose effect precedes its own recording is the only
            // retrospective form; a genuinely future-dated security
            // arrangement is a different (pending) concept and is
            // NOT modelled by silently accepting this shape. No
            // engine path has ever produced such an event, so no
            // legitimate history is rewritten by rejecting it.
            guard event.effectiveOn <= event.recordedOn else {
                throw LedgerError("En sikkerhetshendelse har virkningsdato etter registreringsdatoen. En sikkerhetshendelse kan ikke ha virkning før den er registrert.")
            }
        }
        // Round 9 Architecture (§4.2): collection-reminder events
        // carry the same structural integrity as security events —
        // unique identities, bound to an invoice in this ledger and
        // to the ledger's own company, real dates, and a reminder is
        // never recorded before it was sent.
        guard Set(state.collectionReminderEvents.map(\.id)).count == state.collectionReminderEvents.count else {
            throw LedgerError("Dupliserte purringshendelser.")
        }
        for event in state.collectionReminderEvents {
            guard state.documents.contains(where: { $0.id == event.invoiceID && $0.kind == .invoice }),
                  event.companyOrganizationNumber == state.company.organizationNumber,
                  DateOnly.isValid(event.recordedOn), DateOnly.isValid(event.sentOn),
                  event.sentOn <= event.recordedOn else {
                throw LedgerError("En purringshendelse er inkonsistent.")
            }
        }
        // Round 8A (R7-02/R7-03): the assessment history is part of
        // the ledger's integrity. Entry ids are unique; two entries
        // may share (assessment, revision) only when they record the
        // same facts (idempotent re-recording across partial
        // bookings) — conflicting records of one revision, or an
        // entry bound to an invoice that does not exist in this
        // ledger (a history copied from a foreign company), make the
        // state invalid at validate/commit/load like any other
        // inconsistency.
        guard Set(state.assessmentHistory.map(\.id)).count == state.assessmentHistory.count else {
            throw LedgerError("Dupliserte oppføringer i vurderingshistorikken.")
        }
        for entry in state.assessmentHistory {
            guard state.documents.contains(where: { $0.id == entry.invoiceID && $0.kind == .invoice }) else {
                throw LedgerError("En oppføring i vurderingshistorikken er bundet til en faktura som ikke finnes i regnskapet.")
            }
            for other in state.assessmentHistory
            where other.id != entry.id && other.assessmentID == entry.assessmentID
                && other.kind == entry.kind && other.revision == entry.revision {
                guard other.decision == entry.decision,
                      other.securedAmountOre == entry.securedAmountOre,
                      other.eligibleAmountOre == entry.eligibleAmountOre else {
                    throw LedgerError("Vurderingshistorikken inneholder motstridende registreringer av samme vurderingsrevisjon.")
                }
            }
        }
        for badCase in state.badDebtCases {
            if badCase.vat.decision == .eligible, let date = badCase.writeOffDate,
               (badCase.vat.ground == .unsuccessfulEnforcement || badCase.vat.ground == .sixMonthsThreeReminders),
               ordinaryDisputeExists(invoiceID: badCase.invoiceID, on: date, state: state) {
                throw LedgerError("En MVA-korreksjon bygger på ordinær inndrivelse mens kravet var bestridt.")
            }
            guard state.documents.contains(where: { $0.id == badCase.invoiceID && $0.kind == .invoice }),
                  badCase.writtenOffOre == badCase.allowanceUsedOre + badCase.expenseOre + badCase.vatCorrectionOre,
                  badCase.recoveredOre <= badCase.writtenOffOre,
                  badCase.vatCorrectionBreakdown.map(\.taxOre).reduce(0, +) == -badCase.vatCorrectionOre else {
                throw LedgerError("En tapssak er inkonsistent.")
            }
            if badCase.writtenOffOre > 0 {
                guard let journalID = badCase.writeOffJournalID,
                      state.journal.contains(where: { $0.id == journalID && $0.source == .badDebtWriteOff && $0.sourceID == badCase.id }) else {
                    throw LedgerError("En tapssak mangler tapsbilag.")
                }
            }
            // Round 9 (P0-C1, validation depth): a persisted case's
            // assessed VAT-eligible amount is bounded by the
            // receivable that actually existed at its write-off
            // date — the outstanding at that date plus everything
            // written off up to it. The booking boundary re-derives
            // this from the live timeline; a hand-assembled case
            // whose stored assessment claims eligibility beyond the
            // receivable that ever existed (Work's combined-tamper
            // shape, persisted directly) is invalid here too, so it
            // is rejected at commit and at load, not only when it
            // arrives through writeOff.
            if badCase.vatCorrectionOre > 0, let writeOffDate = badCase.writeOffDate {
                let writtenOffThrough = Money.safeSum(state.badDebtCases.filter {
                    $0.invoiceID == badCase.invoiceID
                        && ($0.writeOffDate ?? "") <= writeOffDate
                        && !isWriteOffReversed($0, in: state, through: writeOffDate)
                }.map(\.writtenOffOre))
                let receivableAtWriteOff = effectiveOutstanding(invoiceID: badCase.invoiceID, state: state, through: writeOffDate) + writtenOffThrough
                guard badCase.vat.eligibleAmountOre <= receivableAtWriteOff else {
                    throw LedgerError("En tapssaks MVA-vurdering overstiger fordringen slik den var på tapsdatoen.")
                }
            }
            for journalID in badCase.recoveryJournalIDs {
                guard state.journal.contains(where: { $0.id == journalID && $0.source == .badDebtRecovery && $0.sourceID == badCase.id }) else {
                    throw LedgerError("En tapssak mangler innbetalingsbilag.")
                }
            }
            if let revJournalID = badCase.writeOffReversalJournalID {
                // FIX2-K: the history list keeps reversed recoveries; every one
                // of them must actually be reversed before the write-off itself
                // may be reversed.
                let allRecoveriesReversed = badCase.recoveryJournalIDs.allSatisfy { jid in
                    state.journal.contains(where: { $0.id == jid })
                        && state.journal.contains(where: { $0.reversesID == jid })
                }
                guard badCase.writtenOffOre > 0,
                      badCase.recoveredOre == 0,
                      allRecoveriesReversed,
                      let origJournalID = badCase.writeOffJournalID,
                      let origEntry = state.journal.first(where: { $0.id == origJournalID && $0.source == .badDebtWriteOff && $0.sourceID == badCase.id }),
                      let revEntry = state.journal.first(where: { $0.id == revJournalID && $0.source == .badDebtWriteOff && $0.sourceID == badCase.id && $0.reversesID == origJournalID }),
                      let revDate = badCase.writeOffReversedOn, DateOnly.isValid(revDate), revEntry.date == revDate,
                      let writeOffDate = badCase.writeOffDate, revDate >= writeOffDate,
                      let reason = badCase.writeOffReversalReason, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let decl = badCase.writeOffReversalDeclaredBy, let rev = badCase.writeOffReversalReviewedBy,
                      !decl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !rev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      decl.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(rev.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame,
                      hasReviewableEvidence(badCase.writeOffReversalEvidence),
                      revEntry.postings.count == origEntry.postings.count,
                      zip(revEntry.postings, origEntry.postings).allSatisfy({ $0.account == $1.account && $0.amountOre == -$1.amountOre }),
                      revEntry.vat.count == origEntry.vat.count,
                      zip(revEntry.vat, origEntry.vat).allSatisfy({
                          $0.code == $1.code && $0.baseOre == -$1.baseOre && $0.taxOre == -$1.taxOre
                              && $0.specification == $1.specification
                              && $0.specification == VATSpecification.tapPaKrav
                      }) else {
                    throw LedgerError("En reversering av tapsføring på en tapssak er inkonsistent eller mangler tapPåKrav-spesifikasjon.")
                }
            }
        }
    }
}

// MARK: - AG-2 & AG-1 & AG-3: Write-Off Reversal Preserving VAT Specification + Complete K2 Workflow

public struct RelatedPartyCutoffInfo: Codable, Equatable {
    public let isPre2026: Bool
    public let vatInvoicedDate: String
    public let vatPeriodYear: Int
    public let vatPeriodTerm: Int
    public let extensionDays: Int
    public let deadlineDate: String?
    public let daysRemaining: Int?
    public let isApproachingExpiry: Bool
    public let isExpired: Bool
    public let statusNote: String
    public init(isPre2026: Bool, vatInvoicedDate: String, vatPeriodYear: Int, vatPeriodTerm: Int,
                extensionDays: Int, deadlineDate: String?, daysRemaining: Int?,
                isApproachingExpiry: Bool, isExpired: Bool, statusNote: String) {
        self.isPre2026 = isPre2026; self.vatInvoicedDate = vatInvoicedDate
        self.vatPeriodYear = vatPeriodYear; self.vatPeriodTerm = vatPeriodTerm
        self.extensionDays = extensionDays; self.deadlineDate = deadlineDate
        self.daysRemaining = daysRemaining; self.isApproachingExpiry = isApproachingExpiry
        self.isExpired = isExpired; self.statusNote = statusNote
    }
}

public struct BadDebtWorkflowEvaluation: Codable, Equatable {
    public let invoiceID: UUID
    public let evaluatedOn: String
    public let factsEstablishedOn: String
    public let outstandingOre: Int64
    public let securedAmountOre: Int64
    public let requestedAmountOre: Int64
    public let accounting: AccountingLossAssessment
    public let incomeTax: IncomeTaxDeductionAssessment
    public let vat: VATAdjustmentAssessment
    public let relatedPartyCutoff: RelatedPartyCutoffInfo?
    public let missingPrerequisites: [String]
    public let commercialWaiverGuidance7835: String?
    public let dfoPositiveTapPaKravRemarkRequired: Bool
    public let dfoRemarkText: String?
}

public struct BadDebtWriteOffPreview: Codable, Equatable {
    public let evaluation: BadDebtWorkflowEvaluation
    public let allowanceUsedOre: Int64
    public let expenseOre: Int64
    public let vatCorrectionOre: Int64
    public let expectedPostings: [Posting]
    public let expectedVATBreakdowns: [VATBreakdown]
    /// FIX-E (K2-F08): token of the exact payload this preview was computed
    /// from, plus the state revision it saw.
    public let payloadToken: String
    public let stateRevision: Int
    /// FIX2-B (K2-F16): id of the Core-issued preview receipt stored with the
    /// ledger in the same transaction. The commit must present this receipt;
    /// a client can no longer fabricate a valid preview token on its own.
    public let previewReceiptID: UUID?

    public init(evaluation: BadDebtWorkflowEvaluation, allowanceUsedOre: Int64, expenseOre: Int64,
                vatCorrectionOre: Int64, expectedPostings: [Posting], expectedVATBreakdowns: [VATBreakdown],
                payloadToken: String, stateRevision: Int, previewReceiptID: UUID? = nil) {
        self.evaluation = evaluation; self.allowanceUsedOre = allowanceUsedOre
        self.expenseOre = expenseOre; self.vatCorrectionOre = vatCorrectionOre
        self.expectedPostings = expectedPostings; self.expectedVATBreakdowns = expectedVATBreakdowns
        self.payloadToken = payloadToken; self.stateRevision = stateRevision
        self.previewReceiptID = previewReceiptID
    }
}

public struct ResolvedVATOriginResult: Equatable {
    public let provenance: OriginalVATProvenance
    public let vatPeriod: VATPeriod
    public let verificationEventID: UUID?
    public let journalID: UUID
    public let date: String
}

// Explicit K2 evidence-based legacy provenance and collection workflow.
extension BadDebtEngine {
    /// Dedicated append-only reversal for a bad-debt write-off (ROUND2-2 / CLOSURE-01).
    /// Preserves `VATSpecification.tapPaKrav` on negated `VATBreakdown`s, restores the
    /// receivable's open balance as of `date`, and fails closed if any recovery has
    /// occurred on the case or if the write-off has already been reversed.
    @discardableResult
    public static func reverseWriteOff(
        caseID: UUID,
        on date: String,
        reason: String,
        declaredBy: String,
        reviewedBy: String,
        evidencePaths: [String],
        state: inout LedgerState
    ) throws -> BadDebtCase {
        guard let index = state.badDebtCases.firstIndex(where: { $0.id == caseID }) else {
            throw LedgerError("Tapssaken finnes ikke.")
        }
        let existing = state.badDebtCases[index]
        guard let invoice = state.documents.first(where: { $0.id == existing.invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Fakturaen for tapssaken finnes ikke.")
        }
        guard invoice.seller.organizationNumber == state.company.organizationNumber else {
            throw LedgerError("Krever manuell avklaring: fakturaens selger samsvarer ikke med foretaket i regnskapet.")
        }
        guard existing.writtenOffOre > 0,
              let writeOffDate = existing.writeOffDate,
              let origJournalID = existing.writeOffJournalID,
              let origEntry = state.journal.first(where: { $0.id == origJournalID && $0.source == .badDebtWriteOff && $0.sourceID == existing.id }) else {
            throw LedgerError("Det finnes ingen bokført tapsføring å reversere på denne saken.")
        }
        guard DateOnly.isValid(date), date >= writeOffDate else {
            throw LedgerError("Reverseringsdatoen må være gyldig og ikke tidligere enn tapsføringsdatoen (\(writeOffDate)).")
        }
        guard !isWriteOffReversed(existing, in: state), existing.writeOffReversalJournalID == nil else {
            throw LedgerError("Tapsføringen på denne saken er allerede reversert.")
        }
        // FIX2-K: a write-off can only be reversed once every recorded
        // recovery on the case has itself been reversed — the money must be
        // unwound before the write-off is. A recovery journal that is merely
        // present but reversed no longer blocks.
        let hasActiveRecovery = existing.recoveryJournalIDs.contains { jid in
            state.journal.contains(where: { $0.id == jid })
                && !state.journal.contains(where: { $0.reversesID == jid })
        }
        guard existing.recoveredOre == 0, !hasActiveRecovery else {
            throw LedgerError("Kan ikke reversere tapsføring når det fortsatt er registrert innbetaling på det tapsførte kravet (\(existing.recoveredOre) øre). Reverser innbetalingen først.")
        }
        let decl = declaredBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let rev = reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decl.isEmpty, !rev.isEmpty, decl.caseInsensitiveCompare(rev) != .orderedSame,
              !trimmedReason.isEmpty, hasReviewableEvidence(evidencePaths) else {
            throw LedgerError("Reversering av tapsføring krever begrunnelse, etterprøvbart bevis og to ulike personer (registrert av og kontrollert av).")
        }
        for path in evidencePaths { try LedgerEngine.validateAttachmentPath(path) }
        try VATEngine.requireOpen(date: date, state: state)

        let negatedPostings = try origEntry.postings.map {
            Posting(account: $0.account, amountOre: try Money.negate($0.amountOre))
        }
        let negatedVAT = try origEntry.vat.map {
            VATBreakdown(
                code: $0.code,
                baseOre: try Money.negate($0.baseOre),
                taxOre: try Money.negate($0.taxOre),
                specification: $0.specification ?? VATSpecification.tapPaKrav
            )
        }
        var candidate = state
        let revEntry = JournalEntry(
            number: candidate.nextVoucherNumber,
            date: date,
            memo: "Reversering av tapsføring · faktura \(invoice.number) — \(trimmedReason)",
            reference: origEntry.reference,
            postings: negatedPostings,
            attachmentPaths: evidencePaths,
            source: .badDebtWriteOff,
            sourceID: existing.id,
            reversesID: origEntry.id,
            vat: negatedVAT,
            vatPeriod: origEntry.vatPeriod
        )
        candidate.badDebtCases[index].writeOffReversalJournalID = revEntry.id
        candidate.badDebtCases[index].writeOffReversedOn = date
        candidate.badDebtCases[index].writeOffReversalReason = trimmedReason
        candidate.badDebtCases[index].writeOffReversalEvidence = evidencePaths
        candidate.badDebtCases[index].writeOffReversalDeclaredBy = decl
        candidate.badDebtCases[index].writeOffReversalReviewedBy = rev
        candidate.badDebtCases[index].status = .badDebtAssessment
        candidate.journal.append(revEntry)
        candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return candidate.badDebtCases[index]
    }

    /// FIX2-K (Work's gap finding): reverses ONE recorded recovery on a
    /// written-off claim through the dedicated bad-debt path (never the
    /// generic locked reversal entry point). Reversing a recovery restores
    /// the case's recovered total to what it was before that recovery,
    /// mirrors the recovery's VAT restoration with the opposite sign (the
    /// tapPåKrav specification is preserved on the reversing journal), and
    /// re-locks write-off reversal while any recovery is still active.
    /// A reversal of the same recovery journal is single-use; the operation
    /// carries an operation ID + expected revision like every K2 commit
    /// (FIX2-A pattern), and the committed-operation registry replays a
    /// repeated submit instead of booking a second reversing journal.
    @discardableResult
    public static func reverseRecovery(
        caseID: UUID,
        recoveryJournalID: UUID,
        on date: String,
        reason: String,
        declaredBy: String,
        reviewedBy: String,
        evidencePaths: [String],
        idempotencyKey: String? = nil,
        expectedRevision: Int? = nil,
        companyOrganizationNumber: String = "",
        state: inout LedgerState
    ) throws -> BadDebtCase {
        let trimmedKey = (idempotencyKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = state.badDebtCases.firstIndex(where: { $0.id == caseID }) else {
            throw LedgerError("Tapssaken finnes ikke.")
        }
        if !companyOrganizationNumber.isEmpty,
           companyOrganizationNumber != state.company.organizationNumber {
            throw LedgerError("Krever manuell avklaring: oppgitt foretak (\(companyOrganizationNumber)) samsvarer ikke med regnskapets foretak (\(state.company.organizationNumber)).")
        }
        let companyScope = companyOrganizationNumber.isEmpty ? state.company.organizationNumber : companyOrganizationNumber
        let decl = declaredBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let rev = reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = [
            "recovery-reversal-v1", caseID.uuidString, recoveryJournalID.uuidString, companyScope,
            date, trimmedReason, decl, rev, evidencePaths.sorted().joined(separator: "|")
        ].joined(separator: "§")
        if !trimmedKey.isEmpty {
            if let record = state.committedOperations.first(where: {
                $0.operationID == trimmedKey && $0.kind == "badDebtRecoveryReversal" && $0.companyOrganizationNumber == companyScope
            }) {
                guard record.payloadFingerprint == fingerprint else {
                    throw LedgerError("Operasjons-ID-en er allerede brukt for en annen reversering av innbetaling.")
                }
                return state.badDebtCases[index]
            }
        }
        if let expectedRevision, expectedRevision != state.revision {
            throw LedgerError("Regnskapet ble endret av en annen operasjon (forventet revisjon \(expectedRevision), faktisk \(state.revision)). Last inn på nytt og prøv igjen.")
        }
        let existing = state.badDebtCases[index]
        guard let origEntry = state.journal.first(where: {
            $0.id == recoveryJournalID && $0.source == .badDebtRecovery && $0.sourceID == existing.id
        }) else {
            throw LedgerError("Innbetalingen som skal reverseres finnes ikke på denne tapssaken.")
        }
        guard !state.journal.contains(where: { $0.reversesID == recoveryJournalID }) else {
            throw LedgerError("Denne innbetalingen er allerede reversert.")
        }
        guard DateOnly.isValid(date), date >= origEntry.date else {
            throw LedgerError("Reverseringsdatoen må være gyldig og ikke tidligere enn innbetalingsdatoen (\(origEntry.date)).")
        }
        guard !decl.isEmpty, !rev.isEmpty, decl.caseInsensitiveCompare(rev) != .orderedSame,
              !trimmedReason.isEmpty, hasReviewableEvidence(evidencePaths) else {
            throw LedgerError("Reversering av innbetaling krever begrunnelse, etterprøvbart bevis og to ulike personer (registrert av og kontrollert av).")
        }
        for path in evidencePaths { try LedgerEngine.validateAttachmentPath(path) }
        try VATEngine.requireOpen(date: date, state: state)

        // The recovered amount being reversed: the persisted attestation is
        // authoritative; a legacy recovery without one falls back to the
        // journal's own bank posting.
        let amountOre: Int64 = existing.recoveryAttestations.first(where: { $0.journalID == recoveryJournalID })?.amountOre
            ?? origEntry.postings.first?.amountOre ?? 0
        guard amountOre > 0, existing.recoveredOre - amountOre >= 0 else {
            throw LedgerError("Innbetalingen kan ikke reverseres: beløpet stemmer ikke med sakens status.")
        }

        let negatedPostings = try origEntry.postings.map {
            Posting(account: $0.account, amountOre: try Money.negate($0.amountOre))
        }
        let negatedVAT = try origEntry.vat.map {
            VATBreakdown(
                code: $0.code,
                baseOre: try Money.negate($0.baseOre),
                taxOre: try Money.negate($0.taxOre),
                specification: $0.specification ?? VATSpecification.tapPaKrav
            )
        }
        var candidate = state
        let revEntry = JournalEntry(
            number: candidate.nextVoucherNumber,
            date: date,
            memo: "Reversering av innbetaling etter tapsføring · sak \(existing.id.uuidString.prefix(8)) — \(trimmedReason)",
            reference: origEntry.reference,
            postings: negatedPostings,
            attachmentPaths: evidencePaths,
            source: .badDebtRecovery,
            sourceID: existing.id,
            reversesID: origEntry.id,
            vat: negatedVAT,
            vatPeriod: origEntry.vatPeriod
        )
        candidate.badDebtCases[index].recoveredOre -= amountOre
        candidate.badDebtCases[index].status = candidate.badDebtCases[index].recoveredOre > 0
            ? .recoveredAfterWriteOff : .writtenOff
        if !trimmedKey.isEmpty {
            candidate.committedOperations.append(CommittedOperationRecord(
                operationID: trimmedKey,
                kind: "badDebtRecoveryReversal",
                companyOrganizationNumber: companyScope,
                payloadFingerprint: fingerprint,
                badDebtCaseID: existing.id,
                journalID: revEntry.id,
                recordedOn: DateOnly.today
            ))
        }
        candidate.journal.append(revEntry)
        candidate.nextVoucherNumber += 1
        try LedgerEngine.validate(candidate)
        state = candidate
        return state.badDebtCases[index]
    }

    /// Evaluates the K2 bad-debt workflow without mutating ledger state (ROUND2-1 / FIX-4 / CLOSURE-05).
    /// Returns the three independent conclusions (accounting, income tax, MVA), related-party 24-month
    /// cutoff (`avskjæring`) metadata, commercial waiver guidance (`7835` in K1) when applicable, and
    /// any missing prerequisites.
    public static func evaluateWorkflow(
        invoiceID: UUID,
        amountOre: Int64? = nil,
        on date: String,
        factsEstablishedOn: String? = nil,
        ground: BadDebtVATGround,
        enforcementDocumented: Bool = false,
        collectionActivityDocumented: Bool = false,
        insolvencyDocumented: Bool = false,
        remissionOrCompositionDocumented: Bool = false,
        overallAssessmentDocumented: Bool = false,
        isInabilityOrAccordWaiver: Bool = true,
        isCommercialGoodwillWaiver: Bool = false,
        relationship: K2RelationshipAndFactsInput = K2RelationshipAndFactsInput(),
        extensionPeriods: [VATDeadlineExtensionPeriod] = [],
        finallyLostDocumented: Bool = true,
        actuallyClaimedTax: Bool? = nil,
        claimedTaxYear: Int? = nil,
        declaredBy: String,
        reviewedBy: String,
        rationale: String,
        evidencePaths: [String],
        state: LedgerState
    ) throws -> BadDebtWorkflowEvaluation {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        guard invoice.seller.organizationNumber == state.company.organizationNumber else {
            throw LedgerError("Krever manuell avklaring: fakturaens selger samsvarer ikke med foretaket i regnskapet.")
        }
        guard DateOnly.isValid(date), date >= invoice.issuedOn else {
            throw LedgerError("Ugyldig vurderings- eller tapsføringsdato.")
        }
        let factsDate = factsEstablishedOn ?? date
        guard DateOnly.isValid(factsDate) else {
            throw LedgerError("Datoen for konstatert tap (factsEstablishedOn) er ugyldig.")
        }

        let openAtDate = effectiveOutstanding(invoiceID: invoiceID, state: state, through: date)
        let requested = amountOre ?? openAtDate
        let securityPos = trustedSecurityEvent(invoiceID: invoiceID, effectiveOn: date, state: state)
        let securedOre = securityPos?.recoverableAmountOre ?? 0

        let decl = declaredBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let rev = reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRationale = rationale.trimmingCharacters(in: .whitespacesAndNewlines)

        var missing: [String] = []
        if decl.isEmpty || rev.isEmpty || decl.caseInsensitiveCompare(rev) == .orderedSame {
            missing.append("To ulike oppgitte personer (registrert av og kontrollert av) kreves.")
        }
        if trimmedRationale.isEmpty {
            missing.append("Begrunnelse for tapsvurderingen mangler.")
        }
        if !hasReviewableEvidence(evidencePaths) {
            missing.append("Dokumentert bevismateriale (vedlagt bilag) mangler.")
        }
        if factsDate > date {
            missing.append("Datoen for konstatert tap (\(factsDate)) kan ikke være etter vurderings-/bokføringsdatoen (\(date)).")
        }
        if factsDate < invoice.issuedOn {
            missing.append("Datoen for konstatert tap (\(factsDate)) kan ikke være før fakturadatoen (\(invoice.issuedOn)).")
        }

        // Commercial goodwill waiver vs inability/akkord branch of ettergivelse
        if isCommercialGoodwillWaiver || !isInabilityOrAccordWaiver {
            let guidance = "Ettergivelsen gjelder kommersielle hensyn / kulanse (ikke manglende betalingsevne eller akkord). Ettergivelse uten manglende betalingsevne hører hjemme i K1-flyten på konto 7835 uten MVA-korrigering (MVAL § 4-7 gjelder ikke)."
            missing.append(guidance)
            let ineligibleAcc = AccountingLossAssessment(
                decision: .notEligible, evidence: evidencePaths, note: guidance,
                assessedOn: date, id: UUID(), invoiceID: invoice.id, revision: 1,
                companyOrganizationNumber: invoice.seller.organizationNumber, factsEstablishedOn: factsDate
            )
            let ineligibleTax = IncomeTaxDeductionAssessment(
                decision: .notEligible, relatedParty: relationship.relationshipStatus == .related,
                deductionActuallyClaimed: actuallyClaimedTax, deductionTaxYear: claimedTaxYear,
                deductionClaimAttested: actuallyClaimedTax == nil ? nil : true,
                evidence: evidencePaths, note: guidance, assessedOn: date
            )
            let ineligibleVAT = VATAdjustmentAssessment(
                decision: .notEligible, ground: ground, securedAmountOre: securedOre,
                eligibleAmountOre: 0, relatedParty: relationship.relationshipStatus == .related, vatInvoicedDate: invoice.issuedOn,
                vatPeriodYear: Int(invoice.issuedOn.prefix(4)) ?? 2026,
                factsEstablishedOn: factsDate, evidence: evidencePaths, note: guidance,
                assessedOn: date, id: UUID(), invoiceID: invoice.id, revision: 1,
                companyOrganizationNumber: invoice.seller.organizationNumber,
                evaluatedOutstandingOre: openAtDate
            )
            return BadDebtWorkflowEvaluation(
                invoiceID: invoice.id, evaluatedOn: date, factsEstablishedOn: factsDate,
                outstandingOre: openAtDate, securedAmountOre: securedOre, requestedAmountOre: requested,
                accounting: ineligibleAcc, incomeTax: ineligibleTax, vat: ineligibleVAT,
                relatedPartyCutoff: nil, missingPrerequisites: missing,
                commercialWaiverGuidance7835: guidance,
                dfoPositiveTapPaKravRemarkRequired: false, dfoRemarkText: nil
            )
        }

        let origin = originalVATOrigin(invoiceID: invoice.id, state: state)
        let vatYear = origin?.year ?? (Int(invoice.issuedOn.prefix(4)) ?? 2026)
        let vatTerm = origin?.term ?? 1
        let isPre2026 = origin?.isPre2026 ?? (vatYear <= 2025)

        // FIX-A (K2-F01): tri-state relationship — unknown never becomes a
        // silently confirmed unrelated party, and confirmed-unrelated needs
        // its own ownership attestation (never the loss-basis rationale).
        let relEvidence = relationship.relatedPartyEvidence.isEmpty ? evidencePaths : relationship.relatedPartyEvidence
        let relBasis: RelatedPartyBasis
        var relatedBool = false
        switch relationship.relationshipStatus {
        case .related:
            relBasis = .related(evidence: relEvidence)
            relatedBool = true
        case .confirmedUnrelated:
            let basisText = relationship.relatedPartyBasisText.trimmingCharacters(in: .whitespacesAndNewlines)
            if basisText.isEmpty || !hasReviewableEvidence(relEvidence) {
                missing.append("Attestering av 'ikke nærstående' krever egen begrunnelse for eierforholdet og etterprøvbart bevis (FMVA § 4-7-2 (2)). MVA-grenen er stengt inntil forholdet er attestert.")
                relBasis = .unknown
            } else {
                relBasis = .confirmedUnrelated(basisText: basisText, reviewer: rev)
            }
        case .unknown:
            relBasis = .unknown
            missing.append("Nærstående-forholdet er ikke avklart: MVA-grenen er stengt inntil forholdet er attestert (related / bekreftet ikke-nærstående). Regnskapsmessig tapsføring uten MVA er fortsatt mulig.")
        }

        // FIX-C (K2-F03): the 24-month clock starts from the ATTESTED invoicing
        // basis — the actual issue date confirmed as the basis, or an attested
        // should-have-been date. A related claim without an answered basis blocks
        // the VAT branch instead of silently defaulting to issuedOn.
        var shouldHaveInvoicedOn: String? = nil
        var shouldHaveReviewer: String? = nil
        var shouldHaveEvidence: [String] = []
        let clockStart: String
        if relationship.relationshipStatus == .related {
            switch relationship.invoicingBasis {
            case .issued:
                clockStart = invoice.issuedOn
            case .shouldHaveBeen:
                if let attested = relationship.invoicedOnAttested,
                   DateOnly.isValid(attested),
                   attested <= invoice.issuedOn,
                   hasReviewableEvidence(relationship.invoicedOnEvidence),
                   let rev2 = relationship.invoicedOnReviewer,
                   !rev2.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    clockStart = attested
                    shouldHaveInvoicedOn = attested
                    shouldHaveReviewer = rev2
                    shouldHaveEvidence = relationship.invoicedOnEvidence
                } else {
                    missing.append("Datoen MVA skulle vært fakturert (attestert, med bevis og kontrollør, tidligst fakturadatoen) mangler for nærstående-vurderingen (FMVA § 4-7-2). MVA-grenen er stengt.")
                    clockStart = invoice.issuedOn
                }
            case nil:
                missing.append("Faktureringsgrunnlaget for 24-månedersfristen (faktisk fakturadato eller attestert dato MVA skulle vært fakturert) er ikke avklart (FMVA § 4-7-2). MVA-grenen er stengt inntil grunnlaget er valgt.")
                clockStart = invoice.issuedOn
            }
        } else {
            clockStart = invoice.issuedOn
        }

        // Related-party 24-month cutoff (CLOSURE-05, clock from the attested basis)
        var cutoffInfo: RelatedPartyCutoffInfo?
        if relatedBool {
            let extDays = computedExtensionDays(periods: extensionPeriods, asOf: factsDate, clockStart: clockStart)
            if isPre2026 {
                cutoffInfo = RelatedPartyCutoffInfo(
                    isPre2026: true, vatInvoicedDate: clockStart, vatPeriodYear: vatYear,
                    vatPeriodTerm: vatTerm, extensionDays: extDays, deadlineDate: nil,
                    daysRemaining: nil, isApproachingExpiry: false, isExpired: false,
                    statusNote: "Opprinnelig MVA-termin er i \(vatYear) (≤ 2025): overgangsregelen i LOV-2025-12-22-121 del III gjelder, og 24-måneders avskjæringsfrist for nærstående gjelder ikke."
                )
            } else if let deadline = relatedPartyDeadline(vatInvoicedDate: clockStart, vatPeriodYear: vatYear, extensionDays: extDays) {
                let remaining = DateOnly.days(from: factsDate, to: deadline) ?? 0
                let expired = factsDate > deadline
                let approaching = !expired && remaining <= 60
                let note: String
                if expired {
                    // FIX2-G (K2-F21): the verdict is stated ON THE DECLARED
                    // FACTS, never as an unconditional "permanently barred" —
                    // documented gjeldsforhandling / bobehandling /
                    // rekonstruksjon periods can still extend the deadline and
                    // must be declared rather than assumed away.
                    note = "24-måneders avskjæringsfristen for nærstående (FMVA § 4-7-2) er passert per \(deadline) på grunnlag av de oppgitte opplysningene. Har det vært offentlig gjeldsforhandling, bobehandling eller rekonstruksjon, må disse periodene deklareres — de kan forlenge fristen. Regnskapsmessig tapsføring uten MVA er fortsatt åpen."
                    missing.append(note)
                } else if approaching {
                    note = "Advarsel: 24-måneders avskjæringsfrist for nærstående (FMVA § 4-7-2) utløper \(deadline) (\(remaining) dager igjen ved \(factsDate)). Tapet må være endelig konstatert innen fristen."
                } else {
                    note = "Innenfor 24-måneders avskjæringsfrist for nærstående (frist \(deadline), \(remaining) dager igjen)."
                }
                cutoffInfo = RelatedPartyCutoffInfo(
                    isPre2026: false, vatInvoicedDate: clockStart, vatPeriodYear: vatYear,
                    vatPeriodTerm: vatTerm, extensionDays: extDays, deadlineDate: deadline,
                    daysRemaining: remaining, isApproachingExpiry: approaching, isExpired: expired,
                    statusNote: note
                )
            }
        }

        // Ground-specific chronology & prerequisites check at factsEstablishedOn
        let reminderEvents = state.collectionReminderEvents.filter {
            $0.invoiceID == invoice.id
                && $0.companyOrganizationNumber == state.company.organizationNumber
                && $0.sentOn > invoice.dueOn
                && $0.sentOn <= factsDate
                && $0.recordedOn <= date
                && reminderEventIsVerified($0, in: state)
        }.sorted { $0.sentOn < $1.sentOn }
        let reminderDates = Array(Set(reminderEvents.map(\.sentOn))).sorted()
        let reminderRefs = reminderDates.map { "Purring \($0)" }
        let reminderIDs = reminderEvents.map(\.id)

        switch ground {
        case .unsuccessfulEnforcement:
            if !enforcementDocumented {
                missing.append("FMVA § 4-7-1 (1) a: Resultatløs tvangsinndrivelse eller inkasso må være dokumentert.")
            }
        case .sixMonthsThreeReminders:
            if let sixMonths = addMonths(6, to: invoice.dueOn), factsDate < sixMonths {
                missing.append("FMVA § 4-7-1 (1) b: Det har ikke gått minst 6 måneder etter forfall (\(invoice.dueOn) -> tidligst \(sixMonths)) ved konstateringsdatoen \(factsDate).")
            }
            if reminderDates.count < 3 {
                missing.append("FMVA § 4-7-1 (1) b: Minst 3 dokumenterte purringer etter forfall må foreligge innen konstateringsdatoen \(factsDate) (registrert: \(reminderDates.count)).")
            }
        case .insolvencyProceedings:
            if !(insolvencyDocumented || remissionOrCompositionDocumented) {
                missing.append("FMVA § 4-7-1 (1) c: Offentlig gjeldsforhandling, konkurs, akkord eller avvikling med utilstrekkelig dekning må være dokumentert.")
            }
        case .clearlyNonRecoverable:
            if !overallAssessmentDocumented {
                missing.append("FMVA § 4-7-1 (1) d: Samlet vurdering som klart viser manglende betalingsevne må være dokumentert.")
            }
        }

        if ground == .unsuccessfulEnforcement || ground == .sixMonthsThreeReminders {
            if ordinaryDisputeExists(invoiceID: invoice.id, on: date, state: state)
                || ordinaryDisputeExists(invoiceID: invoice.id, on: DateOnly.today, state: state)
                || state.badDebtCases.contains(where: { $0.invoiceID == invoice.id && $0.status == .disputed }) {
                missing.append("Kravet er bestridt: ordinær inndrivelse (FMVA § 4-7-1 a/b) kan ikke danne grunnlag for MVA-korreksjon så lenge tvisten pågår.")
            }
        }

        if invoice.vatTotalOre > 0 {
            if securityPos == nil || (securityPos != nil && !securityEventIsVerified(securityPos!)) {
                missing.append("Verifisert sikkerhetsposisjon (også 0 kr) må være registrert før MVA-korrigering kan bokføres (FMVA § 4-7-1 (2)).")
            }
            if let origin, origin.provenance != .recorded && origin.provenance != .verifiedManual {
                missing.append("Opprinnelig MVA-termin for fakturaen mangler bokføringsstempel eller kontrollert manuell verifisering (VAT-01).")
            }
            let hasR038EligibleOutputCode = invoice.lines.contains {
                $0.vatTotalOre > 0 && ($0.taxCode == .output25 || $0.taxCode == .output15 || $0.taxCode == .output12)
            }
            if !hasR038EligibleOutputCode {
                missing.append("R038-kontroll: Fakturaen har ingen utgående MVA-koder som kan mappes til SAF-T fradragskoder 1/11/12/13 med tapPåKrav.")
            }
        }

        let accountingReady = !decl.isEmpty && !rev.isEmpty && decl.caseInsensitiveCompare(rev) != .orderedSame
            && !trimmedRationale.isEmpty && hasReviewableEvidence(evidencePaths)
            && factsDate <= date && factsDate >= invoice.issuedOn && openAtDate > 0
        var accounting = evaluateAccountingLoss(
            evidence: evidencePaths, note: trimmedRationale, asOf: date,
            invoice: invoice, factsEstablishedOn: factsDate
        )
        if !accountingReady {
            accounting.decision = .notEligible
        }

        var tax = evaluateIncomeTaxDeduction(
            finallyLostDocumented: finallyLostDocumented && accountingReady,
            relatedParty: relatedBool,
            actuallyClaimed: actuallyClaimedTax,
            claimedTaxYear: claimedTaxYear,
            evidence: evidencePaths,
            asOf: date
        )
        tax.deductionClaimAttested = actuallyClaimedTax == nil ? nil : true

        // FIX-D (K2-F04): the reminder-interval / collection-activity review is a
        // separately attested record — three reminders alone never imply it, and
        // the loss rationale is never reused as the interval rationale.
        let intervalReview: ReminderIntervalReview?
        if ground == .sixMonthsThreeReminders {
            let irReviewer = (relationship.intervalReviewReviewer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let irOn = relationship.intervalReviewReviewedOn ?? ""
            let irRationale = (relationship.intervalReviewRationale ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !irReviewer.isEmpty, DateOnly.isValid(irOn), !irRationale.isEmpty {
                intervalReview = ReminderIntervalReview(reviewer: irReviewer, reviewedOn: irOn, rationale: irRationale)
            } else {
                intervalReview = nil
                missing.append("FMVA § 4-7-1 (1) b: vurdering av purringintervaller og innkrevingsaktivitet (kontrollør, dato, begrunnelse) må attesteres separat — antall purringer alene er ikke bevis.")
            }
        } else {
            intervalReview = nil
        }
        var vat = evaluateVATAdjustment(
            invoice: invoice,
            outstandingOre: openAtDate,
            ground: ground,
            reminderDates: reminderDates,
            reminderDocumentRefs: reminderRefs,
            normalIntervalsReviewed: intervalReview != nil,
            intervalReview: intervalReview,
            securityType: securityPos?.securityType,
            enforcementDocumented: enforcementDocumented,
            collectionActivityDocumented: collectionActivityDocumented,
            insolvencyDocumented: insolvencyDocumented || remissionOrCompositionDocumented,
            overallAssessmentDocumented: overallAssessmentDocumented,
            securedAmountOre: securedOre,
            vatInvoicedDate: clockStart,
            vatPeriodYear: vatYear,
            extensionPeriods: extensionPeriods,
            factsEstablishedOn: factsDate,
            shouldHaveBeenInvoicedOn: shouldHaveInvoicedOn,
            shouldHaveBeenInvoicedOnReviewer: shouldHaveReviewer,
            shouldHaveBeenInvoicedOnEvidence: shouldHaveEvidence,
            relatedPartyBasis: relBasis,
            collectionReminderEventIDs: reminderIDs.isEmpty ? nil : reminderIDs,
            evidence: evidencePaths,
            asOf: date
        )
        vat.originalVATTerm = origin?.term
        vat.originalVATJournalID = origin?.journalID
        vat.relationshipAttested = true
        if !missing.isEmpty {
            vat.decision = .notEligible
            vat.eligibleAmountOre = 0
            vat.note = missing.joined(separator: " ")
        }
        registerIssuedVATAssessment(vat)

        return BadDebtWorkflowEvaluation(
            invoiceID: invoice.id,
            evaluatedOn: date,
            factsEstablishedOn: factsDate,
            outstandingOre: openAtDate,
            securedAmountOre: securedOre,
            requestedAmountOre: requested,
            accounting: accounting,
            incomeTax: tax,
            vat: vat,
            relatedPartyCutoff: cutoffInfo,
            missingPrerequisites: missing,
            commercialWaiverGuidance7835: nil,
            dfoPositiveTapPaKravRemarkRequired: true,
            dfoRemarkText: "Positivt beløp gjelder innkommet på tidligere tapsførte fordringer; MVA tilbakeføres."
        )
    }

    /// FIX-E (K2-F08): canonical token binding a preview to the exact payload it
    /// previewed. Commit recomputes this from its own inputs and rejects a
    /// mismatch, so a stale preview can never authorize a different booking.
    /// Evidence paths are deliberately excluded (preview paths are placeholders
    /// for staged uploads while commit paths are the imported ones); evidence
    /// freshness is enforced by commit-time re-validation and by the UI
    /// invalidating the preview whenever the file set changes — only the
    /// evidence COUNT is part of the token.
    /// FIX2-B (K2-F16): this function is the canonical payload FINGERPRINT the
    /// Core-issued preview receipt binds; it is internal so no caller can mint
    /// a "valid token" without running a real preview.
    static func writeOffPayloadToken(
        invoiceID: UUID,
        amountOre: Int64,
        on date: String,
        factsEstablishedOn: String?,
        ground: BadDebtVATGround,
        enforcementDocumented: Bool,
        collectionActivityDocumented: Bool,
        insolvencyDocumented: Bool,
        remissionOrCompositionDocumented: Bool,
        overallAssessmentDocumented: Bool,
        isInabilityOrAccordWaiver: Bool,
        isCommercialGoodwillWaiver: Bool,
        relationship: K2RelationshipAndFactsInput,
        extensionPeriods: [VATDeadlineExtensionPeriod],
        finallyLostDocumented: Bool,
        actuallyClaimedTax: Bool?,
        claimedTaxYear: Int?,
        declaredBy: String,
        reviewedBy: String,
        rationale: String,
        evidenceCount: Int
    ) -> String {
        let rel = [relationship.relationshipStatus.rawValue,
                   relationship.relatedPartyEvidence.count.description,
                   relationship.relatedPartyBasisText,
                   (relationship.invoicingBasis?.rawValue ?? ""),
                   (relationship.invoicedOnAttested ?? ""),
                   relationship.invoicedOnEvidence.count.description,
                   (relationship.invoicedOnReviewer ?? ""),
                   (relationship.intervalReviewReviewer ?? ""),
                   (relationship.intervalReviewReviewedOn ?? ""),
                   (relationship.intervalReviewRationale ?? "")]
        let parts: [String] = [
            invoiceID.uuidString, amountOre.description, date, factsEstablishedOn ?? "",
            ground.rawValue,
            enforcementDocumented.description, collectionActivityDocumented.description,
            insolvencyDocumented.description, remissionOrCompositionDocumented.description,
            overallAssessmentDocumented.description,
            isInabilityOrAccordWaiver.description, isCommercialGoodwillWaiver.description,
            rel.joined(separator: "|"),
            extensionPeriods.map { "\($0.kind.rawValue);\($0.startOn);\($0.endOn ?? "-");\($0.evidence.count);\($0.reviewer)" }.joined(separator: "#"),
            finallyLostDocumented.description,
            actuallyClaimedTax.map { $0.description } ?? "nil",
            claimedTaxYear.map { $0.description } ?? "nil",
            declaredBy, reviewedBy, rationale,
            evidenceCount.description
        ]
        return parts.joined(separator: "§")
    }

    /// Previews the postings and VAT breakdown of a K2 bad-debt write-off (ROUND2-1).
    /// FIX2-B (K2-F16): the preview ISSUES a receipt the Core stores with the
    /// ledger in the same transaction. The receipt binds the company, the
    /// invoice, the canonical payload fingerprint, the ledger revision the
    /// receipt is valid for, and the SHA-256 digests of the evidence content
    /// the preview actually saw (`evidenceDigests` — digest of real bytes,
    /// never an evidence count). A newer preview for the same invoice
    /// supersedes the unconsumed older receipts. The preview still books
    /// nothing; the only mutation is the stored receipt itself. Receipts
    /// persist, so a restart between preview and commit keeps the receipt
    /// usable while the revision and the evidence bytes are unchanged.
    public static func previewWriteOffWorkflow(
        invoiceID: UUID,
        amountOre: Int64,
        on date: String,
        factsEstablishedOn: String? = nil,
        ground: BadDebtVATGround,
        enforcementDocumented: Bool = false,
        collectionActivityDocumented: Bool = false,
        insolvencyDocumented: Bool = false,
        remissionOrCompositionDocumented: Bool = false,
        overallAssessmentDocumented: Bool = false,
        isInabilityOrAccordWaiver: Bool = true,
        isCommercialGoodwillWaiver: Bool = false,
        relationship: K2RelationshipAndFactsInput = K2RelationshipAndFactsInput(),
        extensionPeriods: [VATDeadlineExtensionPeriod] = [],
        finallyLostDocumented: Bool = true,
        actuallyClaimedTax: Bool? = nil,
        claimedTaxYear: Int? = nil,
        declaredBy: String,
        reviewedBy: String,
        rationale: String,
        evidencePaths: [String],
        evidenceDigests: [String] = [],
        state: inout LedgerState
    ) throws -> BadDebtWriteOffPreview {
        let eval = try evaluateWorkflow(
            invoiceID: invoiceID, amountOre: amountOre, on: date,
            factsEstablishedOn: factsEstablishedOn, ground: ground,
            enforcementDocumented: enforcementDocumented,
            collectionActivityDocumented: collectionActivityDocumented,
            insolvencyDocumented: insolvencyDocumented,
            remissionOrCompositionDocumented: remissionOrCompositionDocumented,
            overallAssessmentDocumented: overallAssessmentDocumented,
            isInabilityOrAccordWaiver: isInabilityOrAccordWaiver,
            isCommercialGoodwillWaiver: isCommercialGoodwillWaiver,
            relationship: relationship, extensionPeriods: extensionPeriods,
            finallyLostDocumented: finallyLostDocumented,
            actuallyClaimedTax: actuallyClaimedTax, claimedTaxYear: claimedTaxYear,
            declaredBy: declaredBy, reviewedBy: reviewedBy,
            rationale: rationale, evidencePaths: evidencePaths, state: state
        )
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        var vatPart: Int64 = 0
        var breakdowns: [VATBreakdown] = []
        if eval.vat.decision == .eligible && amountOre <= eval.vat.eligibleAmountOre {
            let split = vatSplit(amountOre: amountOre, invoice: invoice)
            vatPart = split.total
            breakdowns = split.breakdown
        }
        let allowanceAvailable = max(0, -LedgerEngine.bookedBalanceOre(account: "1580", date: date, state: state))
        let allowanceUsed = min(allowanceAvailable, max(0, amountOre - vatPart))
        let expense = max(0, amountOre - vatPart - allowanceUsed)
        var postings: [Posting] = []
        if allowanceUsed > 0 { postings.append(Posting(account: "1580", amountOre: allowanceUsed)) }
        if expense > 0 { postings.append(Posting(account: "7830", amountOre: expense)) }
        if vatPart > 0 { postings.append(Posting(account: "2700", amountOre: vatPart)) }
        if amountOre > 0 { postings.append(Posting(account: "1500", amountOre: -amountOre)) }

        let payloadToken = writeOffPayloadToken(
            invoiceID: invoiceID, amountOre: amountOre, on: date,
            factsEstablishedOn: factsEstablishedOn, ground: ground,
            enforcementDocumented: enforcementDocumented,
            collectionActivityDocumented: collectionActivityDocumented,
            insolvencyDocumented: insolvencyDocumented,
            remissionOrCompositionDocumented: remissionOrCompositionDocumented,
            overallAssessmentDocumented: overallAssessmentDocumented,
            isInabilityOrAccordWaiver: isInabilityOrAccordWaiver,
            isCommercialGoodwillWaiver: isCommercialGoodwillWaiver,
            relationship: relationship, extensionPeriods: extensionPeriods,
            finallyLostDocumented: finallyLostDocumented,
            actuallyClaimedTax: actuallyClaimedTax, claimedTaxYear: claimedTaxYear,
            declaredBy: declaredBy, reviewedBy: reviewedBy, rationale: rationale,
            evidenceCount: evidencePaths.count
        )
        // FIX2-B (K2-F16): issue and store the receipt. The receipt is valid
        // for the revision this preview's own commit will persist
        // (repository bumps revision on every commit), so a commit checks
        // `state.revision == receipt.stateRevision`.
        let receipt = WriteOffPreviewReceipt(
            companyOrganizationNumber: state.company.organizationNumber,
            invoiceID: invoiceID,
            payloadFingerprint: payloadToken,
            stateRevision: state.revision + 1,
            evidenceDigests: evidenceDigests.sorted(),
            issuedOn: DateOnly.today
        )
        for (idx, old) in state.writeOffPreviewReceipts.enumerated() where
                old.invoiceID == invoiceID && old.consumedByJournalID == nil && old.supersededByReceiptID == nil {
            state.writeOffPreviewReceipts[idx].supersededByReceiptID = receipt.id
        }
        state.writeOffPreviewReceipts.append(receipt)
        return BadDebtWriteOffPreview(
            evaluation: eval,
            allowanceUsedOre: allowanceUsed,
            expenseOre: expense,
            vatCorrectionOre: vatPart,
            expectedPostings: postings,
            expectedVATBreakdowns: breakdowns,
            payloadToken: payloadToken,
            stateRevision: receipt.stateRevision,
            previewReceiptID: receipt.id
        )
    }

    /// Commits a K2 bad-debt write-off with idempotency key, revision check, company scope, and full
    /// commit-time re-validation (ROUND2-1). FIX-E (K2-F08): also requires the
    /// preview token — the booking only runs for the exact payload the user
    /// previewed; a stale preview is rejected before any mutation.
    /// FIX2-B (K2-F16): the client-supplied token is REPLACED by the
    /// Core-issued preview receipt: the commit must present a receipt id that
    /// exists in the ledger, is unconsumed, is not superseded, belongs to this
    /// company and this invoice, was issued for the current revision, matches
    /// the recomputed canonical payload fingerprint, and saw exactly the same
    /// evidence content digests the commit presents. The receipt is consumed
    /// by the write-off journal in the same transaction.
    /// FIX2-A (K2-F15): the idempotency key is the operation ID of one
    /// business intent; the committed-operation registry enforces
    /// (company, operation ID) uniqueness with the canonical fingerprint —
    /// a replay returns the already-booked case marked `replayed: true`.
    @discardableResult
    public static func commitWriteOffWorkflow(
        idempotencyKey: String,
        expectedRevision: Int? = nil,
        companyOrganizationNumber: String,
        invoiceID: UUID,
        amountOre: Int64,
        on date: String,
        factsEstablishedOn: String? = nil,
        ground: BadDebtVATGround,
        enforcementDocumented: Bool = false,
        collectionActivityDocumented: Bool = false,
        insolvencyDocumented: Bool = false,
        remissionOrCompositionDocumented: Bool = false,
        overallAssessmentDocumented: Bool = false,
        isInabilityOrAccordWaiver: Bool = true,
        isCommercialGoodwillWaiver: Bool = false,
        relationship: K2RelationshipAndFactsInput = K2RelationshipAndFactsInput(),
        extensionPeriods: [VATDeadlineExtensionPeriod] = [],
        finallyLostDocumented: Bool = true,
        actuallyClaimedTax: Bool? = nil,
        claimedTaxYear: Int? = nil,
        allowAccountingOnlyWhenVATIneligible: Bool = false,
        previewReceiptID: UUID,
        evidenceDigests: [String] = [],
        declaredBy: String,
        reviewedBy: String,
        rationale: String,
        evidencePaths: [String],
        state: inout LedgerState
    ) throws -> BadDebtWriteOffOutcome {
        let trimmedKey = idempotencyKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw LedgerError("Idempotensnøkkel (idempotencyKey) mangler for tapsføringen.")
        }
        guard !companyOrganizationNumber.isEmpty,
              companyOrganizationNumber == state.company.organizationNumber else {
            throw LedgerError("Krever manuell avklaring: oppgitt foretak (\(companyOrganizationNumber)) samsvarer ikke med regnskapets foretak (\(state.company.organizationNumber)).")
        }
        let recomputedToken = writeOffPayloadToken(
            invoiceID: invoiceID, amountOre: amountOre, on: date,
            factsEstablishedOn: factsEstablishedOn, ground: ground,
            enforcementDocumented: enforcementDocumented,
            collectionActivityDocumented: collectionActivityDocumented,
            insolvencyDocumented: insolvencyDocumented,
            remissionOrCompositionDocumented: remissionOrCompositionDocumented,
            overallAssessmentDocumented: overallAssessmentDocumented,
            isInabilityOrAccordWaiver: isInabilityOrAccordWaiver,
            isCommercialGoodwillWaiver: isCommercialGoodwillWaiver,
            relationship: relationship, extensionPeriods: extensionPeriods,
            finallyLostDocumented: finallyLostDocumented,
            actuallyClaimedTax: actuallyClaimedTax, claimedTaxYear: claimedTaxYear,
            declaredBy: declaredBy, reviewedBy: reviewedBy, rationale: rationale,
            evidenceCount: evidencePaths.count
        )
        // FIX2-A (K2-F15): registry replay — the same operation ID with the
        // same canonical payload replays the booked case; a different payload
        // under the same ID is rejected before any mutation.
        if let record = state.committedOperations.first(where: {
            $0.operationID == trimmedKey && $0.kind == "badDebtWriteOff" && $0.companyOrganizationNumber == companyOrganizationNumber
        }) {
            guard record.payloadFingerprint == recomputedToken else {
                throw LedgerError("Operasjons-ID-en er allerede brukt for en annen tapsføring (beløp/dato/grunnlag/bevis stemmer ikke).")
            }
            let existingCase = record.badDebtCaseID.flatMap { id in state.badDebtCases.first(where: { $0.id == id }) }
                ?? state.badDebtCases.first(where: { $0.invoiceID == invoiceID })
                ?? BadDebtCase(id: record.badDebtCaseID ?? UUID(), invoiceID: invoiceID, createdOn: DateOnly.today)
            return BadDebtWriteOffOutcome(updatedCase: existingCase, replayed: true, journalID: record.journalID)
        }
        // Legacy idempotent replay (cases from before the operation registry):
        // same key on a booked case with the same invoice, amount and date.
        if let existingCase = state.badDebtCases.first(where: {
            $0.idempotencyKey == trimmedKey && $0.invoiceID == invoiceID && $0.writtenOffOre == amountOre && $0.writeOffDate == date
        }) {
            return BadDebtWriteOffOutcome(updatedCase: existingCase, replayed: true, journalID: existingCase.writeOffJournalID)
        }
        if let expectedRevision, expectedRevision != state.revision {
            throw LedgerError("Regnskapet ble endret av en annen operasjon (forventet revisjon \(expectedRevision), faktisk \(state.revision)). Last inn på nytt og prøv igjen.")
        }
        // FIX2-B (K2-F16): the commit must present the Core-issued receipt of
        // the preview the user actually saw — and it must still be valid.
        guard let receiptIndex = state.writeOffPreviewReceipts.firstIndex(where: { $0.id == previewReceiptID }) else {
            throw LedgerError("Forhåndsvisningen finnes ikke lenger (kvitteringen mangler). Forhåndsvis tapsføringen på nytt og bekreft før bokføring.")
        }
        let receipt = state.writeOffPreviewReceipts[receiptIndex]
        if let consumed = receipt.consumedByJournalID {
            throw LedgerError("Forhåndsvisningskvitteringen er allerede brukt (bilag \(consumed)). Forhåndsvis tapsføringen på nytt.")
        }
        if let superseded = receipt.supersededByReceiptID {
            throw LedgerError("Forhåndsvisningen er utdatert — en nyere forhåndsvisning (\(superseded.uuidString.prefix(8))) har erstattet den. Forhåndsvis på nytt og bekreft.")
        }
        guard receipt.companyOrganizationNumber == companyOrganizationNumber else {
            throw LedgerError("Forhåndsvisningen tilhører et annet foretak og kan ikke brukes her.")
        }
        guard receipt.invoiceID == invoiceID else {
            throw LedgerError("Forhåndsvisningen tilhører en annen faktura og kan ikke brukes her.")
        }
        // The receipt names the revision its own preview commit persists
        // (repository bumps revision on commit). A commit matches when the
        // state IS at that revision (the preview was persisted; any further
        // committed change moved the revision and invalidates the receipt),
        // or when the state is still one revision behind — a preview and a
        // commit composed into ONE transaction by a direct Core caller.
        guard receipt.stateRevision == state.revision || receipt.stateRevision == state.revision + 1 else {
            throw LedgerError("Regnskapet er endret etter forhåndsvisningen (forventet revisjon \(receipt.stateRevision), faktisk \(state.revision)). Forhåndsvis på nytt og bekreft.")
        }
        guard receipt.payloadFingerprint == recomputedToken else {
            throw LedgerError("Forhåndsvisningen er utdatert (payload stemmer ikke med bokføringen). Forhåndsvis på nytt og bekreft før bokføring.")
        }
        guard receipt.evidenceDigests == evidenceDigests.sorted() else {
            throw LedgerError("Bevisene har endret seg etter forhåndsvisningen (innholdet stemmer ikke). Forhåndsvis på nytt og bekreft før bokføring.")
        }

        let eval = try evaluateWorkflow(
            invoiceID: invoiceID, amountOre: amountOre, on: date,
            factsEstablishedOn: factsEstablishedOn, ground: ground,
            enforcementDocumented: enforcementDocumented,
            collectionActivityDocumented: collectionActivityDocumented,
            insolvencyDocumented: insolvencyDocumented,
            remissionOrCompositionDocumented: remissionOrCompositionDocumented,
            overallAssessmentDocumented: overallAssessmentDocumented,
            isInabilityOrAccordWaiver: isInabilityOrAccordWaiver,
            isCommercialGoodwillWaiver: isCommercialGoodwillWaiver,
            relationship: relationship, extensionPeriods: extensionPeriods,
            finallyLostDocumented: finallyLostDocumented,
            actuallyClaimedTax: actuallyClaimedTax, claimedTaxYear: claimedTaxYear,
            declaredBy: declaredBy, reviewedBy: reviewedBy,
            rationale: rationale, evidencePaths: evidencePaths, state: state
        )
        if let guidance = eval.commercialWaiverGuidance7835 {
            throw LedgerError(guidance)
        }
        guard eval.accounting.decision == .eligible else {
            throw LedgerError(eval.missingPrerequisites.isEmpty
                ? "Regnskapsmessig tapsvurdering er ikke oppfylt."
                : eval.missingPrerequisites.joined(separator: " "))
        }
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        if invoice.vatTotalOre > 0 && eval.vat.decision != .eligible && !allowAccountingOnlyWhenVATIneligible {
            throw LedgerError(eval.missingPrerequisites.isEmpty
                ? eval.vat.note
                : eval.missingPrerequisites.joined(separator: " "))
        }

        var committed = try writeOff(
            invoiceID: invoiceID,
            amountOre: amountOre,
            on: date,
            accounting: eval.accounting,
            incomeTax: eval.incomeTax,
            vat: eval.vat,
            attachmentPaths: evidencePaths,
            state: &state
        )
        if let idx = state.badDebtCases.firstIndex(where: { $0.id == committed.id }) {
            state.badDebtCases[idx].idempotencyKey = trimmedKey
            state.badDebtCases[idx].declaredBy = declaredBy.trimmingCharacters(in: .whitespacesAndNewlines)
            state.badDebtCases[idx].reviewedBy = reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines)
            committed = state.badDebtCases[idx]
        }
        // FIX2-B: consume the receipt with the write-off journal in the same
        // transaction; FIX2-A: register the committed operation.
        if let receiptIdx = state.writeOffPreviewReceipts.firstIndex(where: { $0.id == previewReceiptID }),
           state.writeOffPreviewReceipts[receiptIdx].consumedByJournalID == nil {
            state.writeOffPreviewReceipts[receiptIdx].consumedByJournalID = committed.writeOffJournalID
        }
        state.committedOperations.append(CommittedOperationRecord(
            operationID: trimmedKey,
            kind: "badDebtWriteOff",
            companyOrganizationNumber: companyOrganizationNumber,
            payloadFingerprint: recomputedToken,
            badDebtCaseID: committed.id,
            journalID: committed.writeOffJournalID,
            recordedOn: DateOnly.today
        ))
        return BadDebtWriteOffOutcome(updatedCase: committed, replayed: false, journalID: committed.writeOffJournalID)
    }

    /// Convenience wrapper for recording a manual VAT origin verification (ROUND2-3 / VAT-01).
    @discardableResult
    public static func recordManualVATOriginVerification(
        invoiceID: UUID,
        verifiedPeriod: VATPeriod,
        verifiedInvoicedOn: String? = nil,
        declaredBy: String,
        reviewedBy: String,
        evidence: [String],
        rationale: String,
        recordedOn: String,
        supersedesID: UUID? = nil,
        state: inout LedgerState
    ) throws -> ManualVATOriginVerification {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else {
            throw LedgerError("Velg en utstedt kundefaktura.")
        }
        let event = ManualVATOriginVerification(
            invoiceID: invoiceID,
            journalID: invoice.journalID,
            companyOrganizationNumber: state.company.organizationNumber,
            year: verifiedPeriod.year,
            term: verifiedPeriod.term,
            declaredBy: declaredBy,
            reviewedBy: reviewedBy,
            reviewedOn: recordedOn,
            evidencePaths: evidence,
            rationale: rationale,
            priorEventID: supersedesID
        )
        return try verifyLegacyVATOrigin(event, state: &state)
    }

    /// Resolves the original VAT origin for an invoice, including the active verification event ID when `.verifiedManual`.
    public static func resolveVATOrigin(for invoice: SalesDocument, in state: LedgerState) throws -> ResolvedVATOriginResult {
        guard let origin = originalVATOrigin(invoiceID: invoice.id, state: state) else {
            throw LedgerError("Opprinnelig MVA-føring finnes ikke for fakturaen.")
        }
        let conflicting = state.vatSettlements.contains { settlement in
            guard let report = settlement.frozenReport,
                  report.sourceJournalIDs.contains(origin.journalID) else { return false }
            return report.period != settlement.period ||
                report.period.year != origin.year || report.period.term != origin.term
        }
        guard !conflicting else {
            throw LedgerError("Krever manuell avklaring: oppgitt termin er i konflikt med et eksisterende MVA-oppgjør.")
        }
        let verID = state.manualVATOriginVerifications.last(where: { $0.invoiceID == invoice.id && $0.journalID == origin.journalID })?.id
        return ResolvedVATOriginResult(
            provenance: origin.provenance,
            vatPeriod: VATPeriod(year: origin.year, term: origin.term),
            verificationEventID: verID,
            journalID: origin.journalID,
            date: origin.date
        )
    }
    private static func ordinaryDisputeExists(invoiceID: UUID, on date: String, state: LedgerState) -> Bool {
        state.collectionWorkflowEvents.filter {
            $0.invoiceID == invoiceID && $0.occurredOn <= date && $0.recordedOn <= date &&
                ($0.kind == .dispute || $0.kind == .disputeResolved)
        }.last?.kind == .dispute
    }
    private static func validReviewedEvidence(_ evidence: [String], declaredBy: String, reviewedBy: String, rationale: String) -> Bool {
        let a = declaredBy.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = reviewedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty, a.caseInsensitiveCompare(b) != .orderedSame,
              !rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !evidence.isEmpty else { return false }
        return evidence.allSatisfy { path in
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0] == "Bilag" else { return false }
            let name = String(parts[1]) as NSString
            return UUID(uuidString: name.deletingPathExtension) != nil && ["pdf","png","jpg","jpeg"].contains(name.pathExtension.lowercased())
        }
    }

    public static func validateManualVATOriginAppend(_ event: ManualVATOriginVerification, state: LedgerState) throws {
        guard !state.company.organizationNumber.isEmpty, event.companyOrganizationNumber == state.company.organizationNumber,
              let invoice = state.documents.first(where: { $0.id == event.invoiceID && $0.kind == .invoice }),
              invoice.seller.organizationNumber == state.company.organizationNumber,
              let journal = state.journal.first(where: { $0.id == event.journalID && $0.id == invoice.journalID && $0.source == .invoice && $0.sourceID == invoice.id && !$0.vat.isEmpty }),
              journal.vatPeriod == nil, DateOnly.isValid(event.reviewedOn), event.reviewedOn >= invoice.issuedOn,
              event.reviewedOn <= DateOnly.today, (1900...2100).contains(event.year), (0...6).contains(event.term),
              validReviewedEvidence(event.evidencePaths, declaredBy: event.declaredBy, reviewedBy: event.reviewedBy, rationale: event.rationale),
              !state.manualVATOriginVerifications.contains(where: { $0.id == event.id }) else {
            throw LedgerError("Krever manuell avklaring: kontroller faktura, opprinnelig bilag, termin, to ulike oppgitte personer og dokumentert grunnlag.")
        }
        let prior = state.manualVATOriginVerifications.filter { $0.invoiceID == event.invoiceID }
        guard prior.last?.id == event.priorEventID, prior.last.map({ $0.reviewedOn <= event.reviewedOn }) ?? true else {
            throw LedgerError("Krever manuell avklaring: verifiseringen må videreføre siste vurdering i historikken.")
        }
        // A journal's booking date is not evidence of its original VAT
        // reporting period. Only a frozen report that actually identifies
        // this journal can assert a competing period; an empty draft, a
        // settlement for another journal, and an unverified date hint must
        // never create a conflict. A report whose embedded period disagrees
        // with its settlement is itself untrustworthy and fails closed.
        let conflicting = state.vatSettlements.contains { settlement in
            guard let report = settlement.frozenReport,
                  report.sourceJournalIDs.contains(journal.id) else { return false }
            return report.period != settlement.period ||
                report.period.year != event.year || report.period.term != event.term
        }
        guard !conflicting else { throw LedgerError("Krever manuell avklaring: oppgitt termin er i konflikt med et eksisterende MVA-oppgjør.") }
    }

    @discardableResult public static func verifyLegacyVATOrigin(_ event: ManualVATOriginVerification, state: inout LedgerState) throws -> ManualVATOriginVerification {
        try validateManualVATOriginAppend(event, state: state)
        var candidate = state
        let revision = candidate.manualVATOriginVerifications.filter { $0.invoiceID == event.invoiceID }.count + 1
        candidate.manualVATOriginVerifications.append(event)
        candidate.assessmentHistory.append(AssessmentHistoryEntry(id: event.id, recordedOn: event.reviewedOn,
            companyOrganizationNumber: event.companyOrganizationNumber, invoiceID: event.invoiceID,
            kind: .vatOriginVerification, assessmentID: event.invoiceID, revision: revision,
            decision: .eligible, assessedOn: event.reviewedOn))
        try LedgerEngine.validate(candidate)
        state = candidate
        return event
    }

    public static func validateCollectionWorkflowAppend(_ event: CollectionWorkflowEvent, state: LedgerState) throws {
        guard !state.company.organizationNumber.isEmpty, event.companyOrganizationNumber == state.company.organizationNumber,
              let invoice = state.documents.first(where: { $0.id == event.invoiceID && $0.kind == .invoice }),
              invoice.seller.organizationNumber == state.company.organizationNumber,
              DateOnly.isValid(event.occurredOn), DateOnly.isValid(event.recordedOn), event.occurredOn <= event.recordedOn,
              event.recordedOn <= DateOnly.today, event.occurredOn > invoice.dueOn,
              LedgerEngine.outstanding(invoiceID: invoice.id, state: state) > 0,
              LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: event.occurredOn) > 0,
              !event.channel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              validReviewedEvidence(event.evidencePaths, declaredBy: event.declaredBy, reviewedBy: event.reviewedBy, rationale: event.rationale),
              !state.collectionWorkflowEvents.contains(where: { $0.id == event.id }) else {
            throw LedgerError("Kontroller åpen forfalt faktura, dato, kanal, to oppgitte personer og dokumentasjon.")
        }
        let prior = state.collectionWorkflowEvents.filter { $0.invoiceID == invoice.id }
        guard prior.last.map({ $0.occurredOn <= event.occurredOn && $0.recordedOn <= event.recordedOn }) ?? true else {
            throw LedgerError("Hendelsen kan ikke registreres før en senere registrert hendelse.")
        }
        let disputed = prior.reversed().first(where: { $0.kind == .dispute || $0.kind == .disputeResolved })?.kind == .dispute ||
            state.badDebtCases.contains(where: { $0.invoiceID == invoice.id && $0.status == .disputed })
        if event.kind == .inkassoNotice || event.kind == .collectionCase {
            guard !disputed else { throw LedgerError("Kravet er bestridt og kan ikke gå videre til ordinær inkasso.") }
        }
        if event.kind == .inkassoNotice {
            guard let deadline = event.deadline else { throw LedgerError("Inkassovarsel krever betalingsfrist.") }
            try validateInkassovarsel(written: true, claimDueOn: invoice.dueOn, issuedOn: event.occurredOn, paymentDeadline: deadline)
        } else if event.kind == .collectionCase {
            guard let notice = prior.last(where: { $0.kind == .inkassoNotice }), let deadline = notice.deadline,
                  event.occurredOn >= deadline else { throw LedgerError("Inkassosak krever et tidligere inkassovarsel med utløpt betalingsfrist.") }
        } else if event.kind == .disputeResolved {
            guard disputed else { throw LedgerError("Ingen registrert tvist kan avklares.") }
        } else if event.deadline != nil {
            throw LedgerError("Betalingsfrist brukes bare for inkassovarsel.")
        }
        if event.kind == .reminder && state.collectionReminderEvents.contains(where: { $0.invoiceID == invoice.id && $0.sentOn == event.occurredOn }) {
            throw LedgerError("En purring på denne datoen er allerede registrert.")
        }
    }

    @discardableResult public static func recordCollectionWorkflowEvent(_ event: CollectionWorkflowEvent, state: inout LedgerState) throws -> CollectionWorkflowEvent {
        try validateCollectionWorkflowAppend(event, state: state)
        var candidate=state
        candidate.collectionWorkflowEvents.append(event)
        if event.kind == .reminder {
            candidate.collectionReminderEvents.append(CollectionReminderEvent(id: event.id, recordedOn: event.recordedOn,
                companyOrganizationNumber: event.companyOrganizationNumber, invoiceID: event.invoiceID,
                sentOn: event.occurredOn, evidence: event.evidencePaths, note: event.rationale,
                reviewer: event.reviewedBy, reviewerRole: "Kontrollør", attestationStatement: event.rationale))
        }
        try LedgerEngine.validate(candidate)
        state=candidate
        return event
    }
}
