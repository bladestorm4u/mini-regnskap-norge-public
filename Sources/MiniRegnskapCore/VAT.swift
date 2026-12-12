import Foundation

/// Deliberately limited to domestic ordinary rates. `none` has no filing classification.
public enum VATCode: String, Codable, CaseIterable, Identifiable {
    case none = "none", output25 = "3", output15 = "31", output12 = "33"
    case input25 = "1", input15 = "11", input12 = "13"
    public var id: String { rawValue }
    public var isOutput: Bool { [.output25, .output15, .output12].contains(self) }
    public var isInput: Bool { [.input25, .input15, .input12].contains(self) }
    public var ratePercent: Int {
        switch self { case .none: return 0; case .output25, .input25: return 25; case .output15, .input15: return 15; case .output12, .input12: return 12 }
    }
    public var label: String {
        switch self {
        case .none: return "Uten MVA / ikke klassifisert"
        default: return "\(rawValue) · \(isOutput ? "Utgående" : "Inngående") MVA \(ratePercent) %"
        }
    }
    /// Compact form label; reporting and SAF-T continue to use the original tax code.
    public var selectionLabel: String { self == .none ? "Ingen MVA" : "\(ratePercent) %" }
}

/// Defaults for the supplied chart of accounts. The invoice's documented VAT can always
/// override this suggestion; unclassified and exempt accounts start without VAT.
public enum VATSelectionPolicy {
    public static func isAvailable(on date: String, settings: VATSettings) -> Bool {
        settings.enabled && settings.registered && DateOnly.isValid(settings.registrationDate) &&
            DateOnly.isValid(date) && date >= settings.registrationDate
    }

    public static func defaultCode(for account: String, on date: String, settings: VATSettings) -> VATCode {
        defaultCode(for: Account.defaults.first { $0.code == account }, on: date, settings: settings)
    }

    public static func defaultCode(for account: Account?, on date: String, settings: VATSettings) -> VATCode {
        guard isAvailable(on: date, settings: settings) else { return .none }
        guard let account else { return .none }
        if account.category == .income {
            switch account.code {
            case "3030", "3040": return .output15
            case "3050": return .output12
            case "3000", "3010", "3020": return .output25
            default: return .none
            }
        }
        guard account.category == .expense else { return .none }
        let name = account.name.lowercased()
        if name.contains("uten mva") || name.contains("uten fradrag") || name.contains("avgiftsfri") { return .none }
        if name.contains("middels mva") || name.contains("15 %") { return .input15 }
        if name.contains("lav mva") || name.contains("12 %") { return .input12 }
        if name.contains("høy mva") || name.contains("25 %") { return .input25 }
        // Account families also cover imported/custom subaccounts, rather than a single example code.
        if ["403", "413", "423", "433"].contains(where: account.code.hasPrefix) { return .input15 }
        if account.code.hasPrefix("714") { return .input12 }
        if ["4", "61", "64", "65", "66", "67", "68", "69", "73", "76", "779"].contains(where: account.code.hasPrefix) {
            if ["684", "694", "735", "736"].contains(where: account.code.hasPrefix) { return .none }
            return .input25
        }
        if account.code.hasPrefix("634") || account.code.hasPrefix("755") || account.code == "7700" { return .input25 }
        // Payroll, depreciation, insurance, allowances, finance, tax and other unclassified costs.
        return .none
    }
}
public struct VATSettings: Codable, Equatable {
    public var enabled = false
    public var registered = false
    public var registrationDate = ""
    public var annualReportingAllowed = false
    public init() {}
}
/// Reporting specifications (spesifikasjon) in Skatteetaten's
/// mva-melding information model. A specification splits a VAT code
/// into separately reported lines; amounts with different
/// specifications must never be merged into one row.
public enum VATSpecification {
    /// Bad-debt VAT adjustments (tap på krav): corrections of
    /// previously reported output VAT when a receivable is finally
    /// lost, and their restoration when money is later recovered.
    /// Valid on input codes 1, 11, 12 and 13 per DFØ's guidance; this
    /// app implements it on the input codes it actually supports
    /// (1/11/13 via the 25/15/12 % rates). A POSITIVE amount on a
    /// tapPåKrav line requires an explanatory remark in the official
    /// filing (DFØ).
    public static let tapPaKrav = "tapPåKrav"
    /// Skatteetaten business rule R038 (mva-meldingen): the
    /// `tapPåKrav` specification may only be combined with input-VAT
    /// codes 1, 11, 12 and 13. Of these, this app implements 1, 11
    /// and 13 (input25/input15/input12); every input code it has is
    /// in the allowed set, and no output code is. Round 7 (NEW-01):
    /// enforced at the reporting boundary — an unsupported
    /// combination is never emitted.
    public static func isValid(_ specification: String, for code: VATCode) -> Bool {
        specification != tapPaKrav || code.isInput
    }
}

public struct VATBreakdown: Codable, Equatable {
    public let code: VATCode
    public let baseOre: Int64
    /// Signed as in the report: outgoing positive, deductible incoming negative.
    public let taxOre: Int64
    /// Reporting specification (Round 6, R6-04/F-02), e.g.
    /// `VATSpecification.tapPaKrav` on bad-debt corrections and their
    /// recoveries. nil = ordinary line for the code. Optional so
    /// journal entries written before the field existed decode
    /// unchanged; the report additionally derives the specification
    /// from the journal source for those legacy bad-debt entries.
    public let specification: String?
    public init(code: VATCode, baseOre: Int64, taxOre: Int64, specification: String? = nil) {
        self.code = code; self.baseOre = baseOre; self.taxOre = taxOre; self.specification = specification
    }
}
public struct VATPeriod: Codable, Hashable, Identifiable {
    public let year: Int
    /// 0 denotes annual reporting; 1...6 denotes ordinary two-month periods.
    public let term: Int
    public init(year: Int, term: Int) { self.year = year; self.term = term }
    public var id: String { "\(year)-\(term)" }
    public var label: String { term == 0 ? "\(year) · Årstermin" : "\(year) · Termin \(term)" }
    public var startDate: String { String(format: "%04d-%02d-01", year, term == 0 ? 1 : term * 2 - 1) }
    public var endDate: String {
        let month = term == 0 ? 12 : term * 2
        if month == 12 { return String(format: "%04d-12-31", year) }
        return DateOnly.addDays(-1, to: String(format: "%04d-%02d-01", year, month + 1))
    }
    public func contains(_ date: String) -> Bool { date >= startDate && date <= endDate }
    public func overlaps(_ other: VATPeriod) -> Bool { startDate <= other.endDate && other.startDate <= endDate }
}
public struct VATReportLine: Codable, Equatable, Identifiable {
    public let code: VATCode
    /// Input VAT is reported without a base, matching the official data model.
    public let baseOre: Int64?
    public let taxOre: Int64
    /// Reporting specification (Round 6, R6-04/F-02): rows are grouped
    /// by code AND specification, so a bad-debt correction on code 1
    /// is its own `tapPåKrav` line and never merges with ordinary
    /// purchase VAT on the same code. nil = the ordinary line.
    /// Optional so frozen reports written before the field existed
    /// decode unchanged.
    public let specification: String?
    /// Explanatory remark. Required by DFØ's guidance when a
    /// tapPåKrav line carries a positive amount (recovered VAT being
    /// restored); the engine fills it in that case.
    public let remark: String?
    public var id: String { specification.map { "\(code.rawValue)-\($0)" } ?? code.rawValue }
    public init(code: VATCode, baseOre: Int64?, taxOre: Int64, specification: String? = nil, remark: String? = nil) {
        self.code = code; self.baseOre = baseOre; self.taxOre = taxOre
        self.specification = specification; self.remark = remark
    }
}
public struct VATReport: Codable, Equatable {
    public let period: VATPeriod
    public let rows: [VATReportLine]
    public let payableOre: Int64
    public let issues: [String]
    public let sourceJournalIDs: [UUID]
    /// Reporting interpretation used to derive these frozen numbers. nil is
    /// a genuinely unstamped legacy report, never silently migrated.
    public let interpretationVersion: Int?
    public init(period: VATPeriod, rows: [VATReportLine], payableOre: Int64, issues: [String], sourceJournalIDs: [UUID], interpretationVersion: Int? = nil) {
        self.period = period; self.rows = rows; self.payableOre = payableOre; self.issues = issues; self.sourceJournalIDs = sourceJournalIDs
        self.interpretationVersion = interpretationVersion
    }
}
public enum VATStatus: String, Codable, CaseIterable {
    case draft, reviewed, approved, submittedExternal
    public var label: String {
        switch self { case .draft: return "Utkast"; case .reviewed: return "Kontrollert internt"; case .approved: return "Godkjent internt"; case .submittedExternal: return "Innsendt eksternt – kvittering lagret" }
    }
}
public struct VATAuditEvent: Codable, Equatable, Identifiable {
    public let id: UUID
    public let date: String
    public let action: String
    public let note: String
    public let report: VATReport?
    public init(date: String, action: String, note: String = "", report: VATReport? = nil) {
        self.id = UUID(); self.date = date; self.action = action; self.note = note; self.report = report
    }
}
public enum VATMovementKind: String, Codable, CaseIterable, Identifiable {
    case payment, refund, interest, fee
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .payment: return "Betalt MVA"
        case .refund: return "MVA mottatt tilbake"
        case .interest: return "Forsinkelsesrente betalt"
        case .fee: return "Gebyr betalt"
        }
    }
}
public struct VATMovement: Codable, Equatable, Identifiable {
    public let id: UUID
    public let kind: VATMovementKind
    public let date: String
    public let amountOre: Int64
    public let paymentAccount: String
    public let costAccount: String?
    public let reference: String
    public let journalID: UUID
    public let attachmentPaths: [String]
    public init(id: UUID = UUID(), kind: VATMovementKind, date: String, amountOre: Int64, paymentAccount: String,
                costAccount: String? = nil,
                reference: String, journalID: UUID, attachmentPaths: [String]) {
        self.id = id; self.kind = kind; self.date = date; self.amountOre = amountOre
        self.paymentAccount = paymentAccount; self.costAccount = costAccount
        self.reference = reference; self.journalID = journalID; self.attachmentPaths = attachmentPaths
    }
}
/// One VAT component of a source journal, attributed to the GL
/// control account it actually posted to (Round 8B, D8B-5 —
/// settlement contract v2). `amountOre` is the signed GL posting
/// amount on `account` (debit positive), which by the app's posting
/// conventions equals the negation of the component's report
/// `taxOre`. Attribution is per component — journal, account, code,
/// specification, amount — never a bare account total, so an
/// unrelated manual posting on 2700/2710 cannot be swept into a
/// settlement and a component can never be consumed twice.
public struct SettlementComponent: Codable, Equatable {
    public let journalID: UUID
    public let account: String
    public let amountOre: Int64
    public let code: VATCode
    public let specification: String?
    public init(journalID: UUID, account: String, amountOre: Int64, code: VATCode, specification: String? = nil) {
        self.journalID = journalID; self.account = account; self.amountOre = amountOre
        self.code = code; self.specification = specification
    }
}

/// The immutable basis of ONE approval of a VAT settlement (Round
/// 8B, D8B-5). Every approval appends one record — contract version,
/// settlement journal, approval date, frozen payable and the exact
/// attributed components the clearing was computed from — and a
/// reopen never removes it. Validation re-derives the attribution
/// from the live journal and requires it to equal the record, so a
/// tampered source journal or settlement journal fails at
/// validate/commit/load instead of silently re-basing history.
/// Approvals made before contract v2 existed have no record: they
/// are legacy v1 and keep v1 validation semantics under the explicit
/// rule in LedgerEngine.validate (missing version = v1; an unknown
/// version fails closed).
public struct SettlementApprovalRecord: Codable, Equatable {
    public let contractVersion: Int
    public let journalID: UUID?
    public let approvedOn: String
    public let payableOre: Int64
    public let components: [SettlementComponent]
    public init(contractVersion: Int, journalID: UUID?, approvedOn: String, payableOre: Int64, components: [SettlementComponent]) {
        self.contractVersion = contractVersion; self.journalID = journalID
        self.approvedOn = approvedOn; self.payableOre = payableOre; self.components = components
    }
    /// The clearing postings this approval's journal must carry:
    /// for each attributed control account the exact negation of its
    /// attributed period sum, plus 2740 for the frozen payable.
    public func expectedPostings() throws -> [Posting] {
        var control: [String: Int64] = [:]
        for component in components {
            guard ["2700", "2710"].contains(component.account) else {
                throw LedgerError("Krever manuell avklaring: ukjent MVA-kontrollkonto i oppgjørsgrunnlaget.")
            }
            control[component.account] = try Money.sum([control[component.account] ?? 0, component.amountOre])
        }
        var postings: [Posting] = []
        for account in ["2700", "2710"] {
            if let sum = control[account], sum != 0 {
                postings.append(Posting(account: account, amountOre: try Money.negate(sum)))
            }
        }
        if payableOre != 0 {
            postings.append(Posting(account: "2740", amountOre: try Money.negate(payableOre)))
        }
        guard try Money.sum(postings.map(\.amountOre)) == 0 else {
            throw LedgerError("MVA-oppgjørets komponenter er ikke i balanse.")
        }
        return postings
    }
}

public struct VATSettlement: Codable, Equatable, Identifiable {
    public let id: UUID
    public let period: VATPeriod
    public internal(set) var status: VATStatus
    public internal(set) var frozenReport: VATReport?
    public internal(set) var journalID: UUID?
    public internal(set) var reviewedOn: String?
    public internal(set) var approvedOn: String?
    public internal(set) var submittedOn: String?
    public internal(set) var externalReference: String
    public internal(set) var receiptPath: String
    public internal(set) var history: [VATAuditEvent]
    public internal(set) var movements: [VATMovement]
    public internal(set) var completedOn: String?
    /// Round 8B (D8B-5): contract version governing the CURRENT
    /// approval (2 = GL-faithful per-component attribution). nil
    /// means no v2 approval is active: either the settlement was
    /// never approved, or its approval predates v2 and is validated
    /// under legacy v1 semantics. The version lives per approval —
    /// the matching SettlementApprovalRecord is the immutable basis —
    /// never as a free-floating flag on a mutable record.
    public internal(set) var settlementContractVersion: Int?
    /// Round 8B (D8B-5): one immutable record per approval, in
    /// approval order; reopening preserves them.
    public internal(set) var approvalRecords: [SettlementApprovalRecord]
    public init(period: VATPeriod) {
        self.id = UUID(); self.period = period; self.status = .draft; self.frozenReport = nil; self.journalID = nil
        self.reviewedOn = nil; self.approvedOn = nil; self.submittedOn = nil
        self.externalReference = ""; self.receiptPath = ""; self.history = []; self.movements = []; self.completedOn = nil
        self.settlementContractVersion = nil; self.approvalRecords = []
    }
    private enum CodingKeys: String, CodingKey {
        case id, period, status, frozenReport, journalID, reviewedOn, approvedOn, submittedOn,
             externalReference, receiptPath, history, movements, completedOn,
             settlementContractVersion, approvalRecords
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); period = try c.decode(VATPeriod.self, forKey: .period)
        status = try c.decode(VATStatus.self, forKey: .status); frozenReport = try c.decodeIfPresent(VATReport.self, forKey: .frozenReport)
        journalID = try c.decodeIfPresent(UUID.self, forKey: .journalID); reviewedOn = try c.decodeIfPresent(String.self, forKey: .reviewedOn)
        approvedOn = try c.decodeIfPresent(String.self, forKey: .approvedOn); submittedOn = try c.decodeIfPresent(String.self, forKey: .submittedOn)
        externalReference = try c.decode(String.self, forKey: .externalReference); receiptPath = try c.decode(String.self, forKey: .receiptPath)
        history = try c.decode([VATAuditEvent].self, forKey: .history)
        movements = try c.decodeIfPresent([VATMovement].self, forKey: .movements) ?? []
        completedOn = try c.decodeIfPresent(String.self, forKey: .completedOn)
        settlementContractVersion = try c.decodeIfPresent(Int.self, forKey: .settlementContractVersion)
        approvalRecords = try c.decodeIfPresent([SettlementApprovalRecord].self, forKey: .approvalRecords) ?? []
    }
}
public enum VATEngine {
    /// Increment only when report interpretation actually changes; retain the
    /// old reportV1 / interpretedBreakdownsV1 code when introducing v2.
    public static let currentInterpretationVersion = 1

    /// An unstamped legacy report remains readable under the preserved v1
    /// semantics at version 1; its absence of a stamp is never rewritten.
    /// Once current interpretation advances, it needs manual re-review too.
    public static func interpretationRequiresReview(frozen: VATReport, activeVersion: Int = currentInterpretationVersion) -> Bool {
        if let stamped = frozen.interpretationVersion { return stamped != activeVersion }
        return activeVersion != 1
    }

    public static func report(period: VATPeriod, state: LedgerState) throws -> VATReport {
        try reportForInterpretation(period: period, state: state, stamp: currentInterpretationVersion)
    }

    /// Never replay a frozen report through whatever future algorithm happens
    /// to be current. Existing unstamped records use the retained legacy v1.
    internal static func reportForFrozen(_ frozen: VATReport, state: LedgerState) throws -> VATReport {
        try reportForInterpretation(period: frozen.period, state: state, stamp: frozen.interpretationVersion)
    }

    private static func reportForInterpretation(period: VATPeriod, state: LedgerState, stamp: Int?) throws -> VATReport {
        guard stamp == nil || stamp == 1 else {
            throw LedgerError("Krever manuell avklaring: ukjent MVA-tolkningsversjon. Historisk rapport kan ikke beregnes på nytt.")
        }
        return try reportV1(period: period, state: state, stamp: stamp)
    }

    private static func reportV1(period: VATPeriod, state: LedgerState, stamp: Int?) throws -> VATReport {
        try validatePeriod(period, settings: state.vatSettings)
        let entries = state.journal.filter { period.contains($0.date) && $0.source != .vatSettlement && $0.source != .vatMovement }
        // Round 6 (R6-04/F-02): group by VAT code AND specification.
        // Round 5 classified the bad-debt correction with the input
        // code of the same rate, but this aggregation then merged it
        // with ordinary purchase VAT on that code — Work's probe
        // showed ordinary input VAT of 100 kr and a 250 kr bad-debt
        // correction collapsing into a single code-1 row of −350 kr.
        // Skatteetaten's information model requires bad-debt
        // adjustments as a separate `tapPåKrav` line. The
        // specification comes from the breakdown itself; for journal
        // entries written before breakdowns carried it, it is derived
        // from the journal source, which always identified bad-debt
        // write-offs and recoveries. Ordinary purchase VAT is never
        // reclassified — only the two bad-debt sources map to
        // tapPåKrav.
        // Round 7 (NEW-01): the derivation is restricted to input
        // codes and passes through a versioned historical
        // interpretation first (see interpretedBreakdowns). Round 6
        // derived the specification for ANY bad-debt breakdown —
        // including legacy Round 4 journals booked on OUTPUT code 3 —
        // producing the forbidden combination code 3 + tapPåKrav
        // (Skatteetaten rule R038). Explicit combinations are
        // validated below and fail closed.
        var interpretationIssues: [String] = []
        var interpretedParts: [UUID: [VATBreakdown]] = [:]
        var unattributed: Set<UUID> = []
        for entry in entries {
            interpretedParts[entry.id] = interpretedBreakdownsV1(for: entry, state: state, issues: &interpretationIssues, unattributed: &unattributed)
        }
        var rows: [VATReportLine] = []
        for code in VATCode.allCases where code != .none {
            var bySpecification: [String: [VATBreakdown]] = [:]
            var ordinary: [VATBreakdown] = []
            for entry in entries {
                for breakdown in (interpretedParts[entry.id] ?? entry.vat) where breakdown.code == code {
                    if let stored = breakdown.specification {
                        guard VATSpecification.isValid(stored, for: breakdown.code) else {
                            throw LedgerError("Bilag #\(entry.number): ugyldig kombinasjon av MVA-kode \(breakdown.code.rawValue) og spesifikasjonen tapPåKrav (Skatteetatens regel R038). Krever manuell avklaring.")
                        }
                    }
                    let specification = breakdown.specification
                        ?? (((entry.source == .badDebtWriteOff || entry.source == .badDebtRecovery) && breakdown.code.isInput)
                            ? VATSpecification.tapPaKrav : nil)
                    if let specification {
                        bySpecification[specification, default: []].append(breakdown)
                    } else {
                        ordinary.append(breakdown)
                    }
                }
            }
            if !ordinary.isEmpty {
                rows.append(VATReportLine(code: code, baseOre: code.isOutput ? try Money.sum(ordinary.map(\.baseOre)) : nil,
                                          taxOre: try Money.sum(ordinary.map(\.taxOre))))
            }
            for specification in bySpecification.keys.sorted() {
                let parts = bySpecification[specification]!
                let tax = try Money.sum(parts.map(\.taxOre))
                // DFØ: a positive amount on a tapPåKrav line (VAT
                // restored by a later recovery) requires an
                // explanatory remark in the filing.
                let remark = specification == VATSpecification.tapPaKrav && tax > 0
                    ? "Positivt beløp gjelder innkommet på tidligere tapsførte fordringer; MVA tilbakeføres."
                    : nil
                rows.append(VATReportLine(code: code, baseOre: code.isOutput ? try Money.sum(parts.map(\.baseOre)) : nil,
                                          taxOre: tax, specification: specification, remark: remark))
            }
        }
        var issues: [String] = interpretationIssues
        let incomeCodes = Set(state.accounts.filter { $0.category == .income }.map(\.code))
        let samePeriodReversals = entries.filter { reversal in entries.contains { $0.id == reversal.reversesID } }
        let cancelledIDs = Set(samePeriodReversals.map(\.id) + samePeriodReversals.compactMap(\.reversesID))
        for entry in entries where entry.date >= state.vatSettings.registrationDate && !cancelledIDs.contains(entry.id) {
            // A later credit retains the original invoice's pre-registration VAT treatment.
            if entry.source == .creditNote, let credit = state.documents.first(where: { $0.id == entry.sourceID }),
               let original = state.documents.first(where: { $0.id == credit.originalInvoiceID }), !original.vatRegistered { continue }
            let income = try Money.negate(Money.sum(entry.postings.filter { incomeCodes.contains($0.account) }.map(\.amountOre)))
            let classified = try Money.sum(entry.vat.filter { $0.code.isOutput }.map(\.baseOre))
            if income != 0 && income != classified {
                issues.append("Bilag #\(entry.number): salgsinntekt mangler støttet MVA-klassifisering. Kontroller og tilbakefør/før på nytt ved behov.")
            }
        }
        return VATReport(period: period, rows: rows, payableOre: try Money.sum(rows.map(\.taxOre)), issues: issues,
                         sourceJournalIDs: entries.map(\.id), interpretationVersion: stamp)
    }

    /// Round 7 (NEW-01): versioned, read-only historical
    /// interpretation of bad-debt journal entries at the reporting
    /// boundary. Three generations of journals exist:
    ///  - R6+: breakdowns carry an explicit specification — used as
    ///    stored (the caller validates the combination).
    ///  - R5: input-code breakdowns without specification — returned
    ///    unchanged; the caller derives the specification from the
    ///    bad-debt journal source, as in Round 6.
    ///  - R4: OUTPUT-code breakdowns without specification. An
    ///    output code can never carry `tapPåKrav` (R038), and an
    ///    output code is never relabelled as input on the strength
    ///    of a specification alone. A projection is rebuilt ONLY
    ///    from the linked bad-debt case's own stored correction
    ///    breakdown — the authoritative record made at booking
    ///    time — when it reconciles with the journal PER COMPONENT:
    ///    the case is linked by journal ID, its breakdowns are input
    ///    codes throughout with no duplicated code, and every
    ///    journal part maps to the case part of the same rate with
    ///    reconciling amounts (Round 8A, R7-01 — for the write-off
    ///    the base and tax of each rate must be identical to the
    ///    case's; for a recovery each component must mirror its case
    ///    component in sign and not exceed it in magnitude, and the
    ///    component count must match, so a component a legacy engine
    ///    rounded to zero and omitted still fails closed). Amounts
    ///    always come from the journal entry, never from the case.
    ///    Round 7 compared only the aggregate tax total: swapping
    ///    the 25 % and 15 % components of a journal kept the total
    ///    and produced an issue-free report with wrong per-code
    ///    amounts (Work Round 7, R7-01).
    /// When no such provenance reconciles, the entry is reported
    /// exactly as booked under its original output code — the
    /// historical record is not rewritten — and the period is
    /// flagged "Krever manuell avklaring", which also blocks
    /// review/filing of the period until a human resolves it.
    /// Source journals, frozen reports and filed returns are never
    /// altered by reporting.
    private static func interpretedBreakdownsV1(for entry: JournalEntry, state: LedgerState,
                                              issues: inout [String], unattributed: inout Set<UUID>) -> [VATBreakdown] {
        guard entry.source == .badDebtWriteOff || entry.source == .badDebtRecovery else { return entry.vat }
        guard !entry.vat.contains(where: { $0.specification != nil }) else { return entry.vat }
        guard entry.vat.contains(where: { $0.code.isOutput }) else { return entry.vat }
        // The provenance link must be unique: two cases claiming the
        // same journal is itself a provenance failure (Round 8A,
        // R7-01 extended matrix), never a "first match wins".
        let linkingCases = state.badDebtCases.filter { badCase in
            entry.source == .badDebtWriteOff
                ? badCase.writeOffJournalID == entry.id
                : badCase.recoveryJournalIDs.contains(entry.id)
        }
        let linked = linkingCases.count == 1 ? linkingCases[0] : nil
        if let linked, !linked.vatCorrectionBreakdown.isEmpty,
           linked.vatCorrectionBreakdown.allSatisfy({ $0.code.isInput }) {
            // Per-component reconciliation (Round 8A, R7-01). Index
            // the case's correction by its input code; a duplicated
            // code on either side is itself a provenance failure.
            var caseByCode: [VATCode: VATBreakdown] = [:]
            var provenanceHolds = true
            for part in linked.vatCorrectionBreakdown {
                if caseByCode[part.code] != nil { provenanceHolds = false; break }
                caseByCode[part.code] = part
            }
            if provenanceHolds, entry.vat.count == linked.vatCorrectionBreakdown.count {
                var journalCodes = Set<VATCode>()
                for part in entry.vat {
                    let mapped = BadDebtEngine.vatCorrectionCode(for: part.code)
                    guard journalCodes.insert(mapped).inserted,
                          let casePart = caseByCode[mapped] else { provenanceHolds = false; break }
                    if entry.source == .badDebtWriteOff {
                        // The write-off journal IS the correction:
                        // each rate's base and tax must equal the
                        // case's stored component exactly — one øre
                        // of drift, or two rates' components swapped,
                        // breaks the projection.
                        guard part.baseOre == casePart.baseOre, part.taxOre == casePart.taxOre else {
                            provenanceHolds = false; break
                        }
                    } else {
                        // A recovery restores part or all of the
                        // correction: each component must mirror its
                        // case component (opposite sign, or zero)
                        // and never exceed it in magnitude.
                        let taxMirrors = casePart.taxOre == 0
                            ? part.taxOre == 0
                            : (part.taxOre == 0 || (part.taxOre < 0) != (casePart.taxOre < 0))
                                && part.taxOre.magnitude <= casePart.taxOre.magnitude
                        let baseMirrors = casePart.baseOre == 0
                            ? part.baseOre == 0
                            : (part.baseOre == 0 || (part.baseOre < 0) != (casePart.baseOre < 0))
                                && part.baseOre.magnitude <= casePart.baseOre.magnitude
                        guard taxMirrors, baseMirrors else { provenanceHolds = false; break }
                    }
                }
                if provenanceHolds {
                    return entry.vat.map { part in
                        VATBreakdown(code: BadDebtEngine.vatCorrectionCode(for: part.code),
                                     baseOre: part.baseOre, taxOre: part.taxOre,
                                     specification: VATSpecification.tapPaKrav)
                    }
                }
            }
        }
        issues.append("Bilag #\(entry.number): historisk tapsføring er bokført med utgående MVA-kode og kan ikke merkes tapPåKrav (Skatteetatens regel R038). Krever manuell avklaring før perioden kan leveres.")
        unattributed.insert(entry.id)
        return entry.vat
    }
    @discardableResult public static func review(period: VATPeriod, today: String = DateOnly.today, state: inout LedgerState) throws -> VATSettlement {
        try canReview(period: period, today: today, state: state)
        let report = try report(period: period, state: state)
        guard report.issues.isEmpty else { throw LedgerError(report.issues.joined(separator: "\n")) }
        var settlement = state.vatSettlements.first { $0.period == period } ?? VATSettlement(period: period)
        guard settlement.status == .draft || settlement.status == .reviewed else { throw LedgerError("Oppgjøret er låst. Et internt godkjent oppgjør må gjenåpnes først.") }
        settlement.status = .reviewed; settlement.frozenReport = report; settlement.reviewedOn = today
        settlement.history.append(VATAuditEvent(date: today, action: "reviewed", report: report))
        upsert(settlement, state: &state); return settlement
    }
    @discardableResult public static func approve(period: VATPeriod, today: String = DateOnly.today, state: inout LedgerState) throws -> VATSettlement {
        try canReview(period: period, today: today, state: state)
        guard var settlement = state.vatSettlements.first(where: { $0.period == period }), settlement.status == .reviewed else {
            throw LedgerError("Kontroller oppgjøret internt før godkjenning.")
        }
        guard let frozen = settlement.frozenReport,
              !interpretationRequiresReview(frozen: frozen) else {
            throw LedgerError("MVA-rapportens tolkningsversjon er endret. Kontroller perioden på nytt før godkjenning.")
        }
        let current = try reportForFrozen(frozen, state: state)
        guard current.issues.isEmpty, current == frozen else { throw LedgerError("Tallene er endret etter kontroll. Kontroller oppgjøret på nytt.") }
        try LedgerEngine.requireCounters(state)
        // Round 8B (D8B-5): approvals are made under settlement
        // contract v2. The clearing is computed from the period's
        // attributed VAT components — the actual 2700/2710 postings
        // of the period's source journals, reconciled per component
        // against the frozen report — never from the report's row
        // classes alone. Contract v1 derived 2700 from output rows
        // and 2710 from input rows; because a bad-debt correction is
        // REPORTED as input (tapPåKrav, R038) but POSTED to 2700,
        // v1 left a dormant D2700/K2710 pair after settlement
        // (Work's R7-07 probe). Attribution failure (manual or
        // imported postings on the control accounts, unprovenanced
        // legacy components, any mismatch) stops the approval with
        // "Krever manuell avklaring" instead of inventing a
        // balancing journal. The approval's immutable basis is
        // recorded on the settlement (SettlementApprovalRecord).
        let components = try attributedComponents(for: current, state: state)
        let basis = SettlementApprovalRecord(contractVersion: 2, journalID: nil,
                                             approvedOn: today, payableOre: current.payableOre,
                                             components: components)
        let postings = try basis.expectedPostings()
        var settlementJournalID: UUID? = nil
        if !postings.isEmpty {
            let entry = JournalEntry(number: state.nextVoucherNumber, date: period.endDate, memo: "MVA-oppgjør \(period.label)", postings: postings, source: .vatSettlement, sourceID: settlement.id)
            settlementJournalID = entry.id; state.journal.append(entry); state.nextVoucherNumber += 1
        }
        settlement.journalID = settlementJournalID
        settlement.settlementContractVersion = 2
        settlement.approvalRecords.append(SettlementApprovalRecord(
            contractVersion: 2, journalID: settlementJournalID,
            approvedOn: today, payableOre: current.payableOre, components: components))
        settlement.status = .approved; settlement.approvedOn = today
        settlement.history.append(VATAuditEvent(date: today, action: "approved", note: "Intern godkjenning. Ikke sendt til Skatteetaten.", report: current))
        upsert(settlement, state: &state); return settlement
    }
    public static func reopenApproved(period: VATPeriod, reason: String, on: String = DateOnly.today, state: inout LedgerState) throws {
        guard DateOnly.isValid(on), !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LedgerError("Oppgi gyldig dato og grunn for gjenåpning.") }
        guard var settlement = state.vatSettlements.first(where: { $0.period == period }), settlement.status == .approved else {
            throw LedgerError("Bare et internt godkjent oppgjør kan gjenåpnes. Innsendte perioder krever en egen korreksjonsprosess som MVP-en ikke støtter.")
        }
        guard on >= (settlement.approvedOn ?? on) else { throw LedgerError("Gjenåpningsdato kan ikke være før godkjenningen.") }
        if let journalID = settlement.journalID, let original = state.journal.first(where: { $0.id == journalID }) {
            // FIX-L (defensive, from Work's Round 8A probe): a VAT settlement must
            // never point at a bad-debt / forgiveness / recovery journal.
            // `LedgerEngine.validate` rejects such a forged state later, but this
            // operation guard fails FIRST, before any mutation — `reversed` drops
            // the VAT specification, so a bad-debt reversal must only ever go
            // through BadDebtEngine's dedicated path. No state change happens
            // when this guard fires.
            guard original.source != .badDebtWriteOff, original.source != .badDebtRecovery,
                  original.source != .debtForgiveness, original.source != .debtForgivenessReversal,
                  original.source != .nonCashSettlement, original.source != .nonCashSettlementReversal else {
                throw LedgerError("MVA-oppgjøret peker på et tapsførings-/innkreving-/ettergivelsesbilag. Det må tilbakeføres gjennom sin egen korreksjonsprosess, ikke gjenåpning av MVA-oppgjøret.")
            }
            try LedgerEngine.requireCounters(state)
            let reversal = try LedgerEngine.reversed(original, number: state.nextVoucherNumber, on: period.endDate, reason: reason, source: .vatSettlement)
            state.journal.append(reversal); state.nextVoucherNumber += 1
        }
        settlement.journalID = nil
        // Round 8B (D8B-5): the reopened approval's immutable record
        // stays in approvalRecords (it is the basis the reversal is
        // validated against); only the ACTIVE contract version is
        // cleared. A later re-approval appends its own v2 record.
        settlement.settlementContractVersion = nil
        settlement.history.append(VATAuditEvent(date: on, action: "reopened", note: reason))
        settlement.status = .draft; settlement.frozenReport = nil; settlement.reviewedOn = nil; settlement.approvedOn = nil
        upsert(settlement, state: &state)
    }
    public static func markSubmitted(period: VATPeriod, on: String, externalReference: String, receiptPath: String, state: inout LedgerState) throws {
        guard var settlement = state.vatSettlements.first(where: { $0.period == period }), settlement.status == .approved else { throw LedgerError("Godkjenn oppgjøret internt først.") }
        // Round 8B (D8B-5): direct-boundary guard — a settlement
        // whose frozen basis no longer verifies (open issue, changed
        // numbers, altered attribution or journal) cannot progress
        // to submitted, even in memory (Work Round 8A frozen path).
        try requireApprovalIntegrity(settlement, state: state)
        guard DateOnly.isValid(on), on >= (settlement.approvedOn ?? on), !externalReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Oppgi gyldig innsendingsdato og referanse fra Skatteetaten.")
        }
        try LedgerEngine.validateAttachmentPath(receiptPath)
        guard !receiptPath.isEmpty else { throw LedgerError("Lagre kvitteringen før du markerer eksternt innsendt.") }
        settlement.status = .submittedExternal; settlement.submittedOn = on; settlement.externalReference = externalReference; settlement.receiptPath = receiptPath
        settlement.history.append(VATAuditEvent(date: on, action: "submittedExternal", note: externalReference))
        upsert(settlement, state: &state)
    }
    public static func remainingOre(for settlement: VATSettlement) throws -> Int64 {
        let principal = try Money.sum(settlement.movements.filter { $0.kind == .payment || $0.kind == .refund }.map(\.amountOre))
        guard let payable = settlement.frozenReport?.payableOre, payable != Int64.min else { throw LedgerError("MVA-oppgjøret mangler gyldige godkjente tall.") }
        return try Money.sum([abs(payable), -principal])
    }
    @discardableResult public static func registerMovement(period: VATPeriod, kind: VATMovementKind, on: String,
                                                            amountOre: Int64, paymentAccount: String, costAccount: String? = nil, reference: String,
                                                            attachmentPaths: [String] = [], state: inout LedgerState) throws -> VATMovement {
        guard var settlement = state.vatSettlements.first(where: { $0.period == period }), settlement.status == .submittedExternal,
              settlement.completedOn == nil, let payable = settlement.frozenReport?.payableOre else {
            throw LedgerError("Registrer først manuell levering. Et fullført oppgjør må åpnes igjen før nye bevegelser.")
        }
        // Round 8B (D8B-5): same direct-boundary integrity guard as
        // markSubmitted — no payment/refund movement is created on
        // an approval whose basis no longer verifies.
        try requireApprovalIntegrity(settlement, state: state)
        guard DateOnly.isValid(on), on >= (settlement.submittedOn ?? ""), on > period.endDate,
              on <= DateOnly.today else { throw LedgerError("Datoen må være etter levering og ikke ligge i fremtiden.") }
        try requireOpen(date: on, state: state)
        guard amountOre > 0, !reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Oppgi et positivt beløp og en bank- eller skattereferanse.")
        }
        guard state.accounts.contains(where: { $0.code == paymentAccount && $0.category == .asset && $0.payment }) else {
            throw LedgerError("Velg kontoen pengene faktisk gikk fra eller kom inn på.")
        }
        let selectedCost = (kind == .interest || kind == .fee) ? (costAccount ?? (kind == .interest ? "8150" : "7790")) : nil
        if let selectedCost {
            guard state.accounts.contains(where: { $0.code == selectedCost && $0.category == .expense }) else {
                throw LedgerError("Velg en gyldig kostnadskonto for rente eller gebyr.")
            }
        }
        for path in attachmentPaths { try LedgerEngine.validateAttachmentPath(path) }
        if kind == .payment || kind == .refund {
            guard (kind == .payment && payable > 0) || (kind == .refund && payable < 0),
                  amountOre <= (try remainingOre(for: settlement)) else {
                throw LedgerError("Velg riktig retning og et beløp som ikke overstiger utestående MVA.")
            }
        }
        try LedgerEngine.requireCounters(state)
        let postings = postings(kind: kind, amountOre: amountOre, account: paymentAccount, costAccount: selectedCost)
        let movement = VATMovement(kind: kind, date: on, amountOre: amountOre, paymentAccount: paymentAccount,
                                   costAccount: selectedCost, reference: reference.trimmingCharacters(in: .whitespacesAndNewlines),
                                   journalID: UUID(), attachmentPaths: attachmentPaths)
        let entry = JournalEntry(id: movement.journalID, number: state.nextVoucherNumber, date: on,
                                 memo: "\(kind.label) · \(period.label)", reference: movement.reference, postings: postings,
                                 attachmentPaths: attachmentPaths, source: .vatMovement, sourceID: movement.id)
        settlement.movements.append(movement)
        settlement.history.append(VATAuditEvent(date: on, action: kind.rawValue, note: "\(Money.format(amountOre)) · bilag #\(entry.number) · \(movement.reference)"))
        state.journal.append(entry); state.nextVoucherNumber += 1
        upsert(settlement, state: &state)
        return movement
    }
    public static func markComplete(period: VATPeriod, on: String, state: inout LedgerState) throws {
        guard var settlement = state.vatSettlements.first(where: { $0.period == period }), settlement.status == .submittedExternal,
              settlement.completedOn == nil, DateOnly.isValid(on), on >= (settlement.submittedOn ?? ""), on <= DateOnly.today,
              try remainingOre(for: settlement) == 0 else {
            throw LedgerError("Oppgjøret kan fullføres først når levering er registrert og MVA-saldoen er null.")
        }
        // Round 8B (D8B-5): direct-boundary integrity guard.
        try requireApprovalIntegrity(settlement, state: state)
        settlement.completedOn = on
        settlement.history.append(VATAuditEvent(date: on, action: "completed", note: "Brukeren bekreftet at oppgjøret er avstemt."))
        upsert(settlement, state: &state)
    }
    public static func reopenFollowUp(period: VATPeriod, on: String, reason: String, state: inout LedgerState) throws {
        guard var settlement = state.vatSettlements.first(where: { $0.period == period }),
              let completed = settlement.completedOn, DateOnly.isValid(on), on >= completed, on <= DateOnly.today,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Oppgi dato og grunn for å åpne MVA-oppfølgingen igjen.")
        }
        settlement.completedOn = nil
        settlement.history.append(VATAuditEvent(date: on, action: "followUpReopened", note: reason.trimmingCharacters(in: .whitespacesAndNewlines)))
        upsert(settlement, state: &state)
    }
    internal static func postings(kind: VATMovementKind, amountOre: Int64, account: String, costAccount: String? = nil) -> [Posting] {
        switch kind {
        case .payment: return [Posting(account: "2740", amountOre: amountOre), Posting(account: account, amountOre: -amountOre)]
        case .refund: return [Posting(account: account, amountOre: amountOre), Posting(account: "2740", amountOre: -amountOre)]
        case .interest: return [Posting(account: costAccount ?? "8150", amountOre: amountOre), Posting(account: account, amountOre: -amountOre)]
        case .fee: return [Posting(account: costAccount ?? "7790", amountOre: amountOre), Posting(account: account, amountOre: -amountOre)]
        }
    }
    public static func requireOpen(date: String, state: LedgerState) throws {
        if let locked = state.vatSettlements.first(where: { ($0.status == .approved || $0.status == .submittedExternal) && $0.period.contains(date) }) {
            throw LedgerError("\(locked.period.label) er \(locked.status.label.lowercased()). Perioden er låst for nye føringer.")
        }
    }
    internal static func settlementPostings(for report: VATReport) throws -> [Posting] {
        let outgoing = try Money.sum(report.rows.filter { $0.code.isOutput }.map(\.taxOre))
        let incoming = try Money.sum(report.rows.filter { $0.code.isInput }.map(\.taxOre))
        return [Posting(account: "2700", amountOre: outgoing), Posting(account: "2710", amountOre: incoming),
                Posting(account: "2740", amountOre: try Money.negate(report.payableOre))].filter { $0.amountOre != 0 }
    }

    /// Round 8B (D8B-5): per-component attribution of a period's VAT
    /// to the GL control accounts, the heart of settlement contract
    /// v2. For every journal entry of the period (the same source
    /// set the report uses), each interpreted VAT component is bound
    /// to the control account its journal actually posted to:
    /// output codes to 2700, ordinary input codes to 2710, and
    /// bad-debt write-off/recovery components to 2700 — the existing
    /// Core journal contract (R5-02) posts the correction there
    /// while it is REPORTED under its input code with the tapPåKrav
    /// specification (R038). The entry's real postings on 2700/2710
    /// must equal the attributed sums EXACTLY; a manual, imported or
    /// opening posting on a control account, a legacy component the
    /// historical interpretation cannot prove, or any one-øre drift
    /// stops the settlement with "Krever manuell avklaring" — the
    /// engine never sweeps an unattributed balance into a return
    /// and never invents a balancing posting. Finally the
    /// attributed total must reconcile with the report's payable,
    /// so per-account clearing to zero is proven for the period's
    /// attributed set (not for the whole account balance, which may
    /// legitimately hold other periods' or unattributed items).
    internal static func attributedComponents(for report: VATReport, state: LedgerState) throws -> [SettlementComponent] {
        guard report.interpretationVersion == nil || report.interpretationVersion == 1 else {
            throw LedgerError("Krever manuell avklaring: ukjent historisk MVA-tolkningsversjon.")
        }
        let period = report.period
        let entries = state.journal.filter { period.contains($0.date) && $0.source != .vatSettlement && $0.source != .vatMovement }
        var components: [SettlementComponent] = []
        for entry in entries {
            var issues: [String] = []
            var unattributed: Set<UUID> = []
            let parts = interpretedBreakdownsV1(for: entry, state: state, issues: &issues, unattributed: &unattributed)
            guard !unattributed.contains(entry.id) else {
                throw LedgerError("Krever manuell avklaring: bilag #\(entry.number) er en historisk tapsføring uten etterprøvbar komponentkobling, og kan ikke tilskrives oppgjøret automatisk.")
            }
            let isBadDebt = entry.source == .badDebtWriteOff || entry.source == .badDebtRecovery
            var expected: [String: Int64] = [:]
            for part in parts where part.code != .none {
                if let stored = part.specification,
                   !VATSpecification.isValid(stored, for: part.code) {
                    throw LedgerError("Krever manuell avklaring: bilag #\(entry.number) har en MVA-komponent som bryter Skatteetatens regel R038.")
                }
                let specification = part.specification
                    ?? ((isBadDebt && part.code.isInput) ? VATSpecification.tapPaKrav : nil)
                let account = isBadDebt ? "2700" : (part.code.isOutput ? "2700" : "2710")
                let amount = try Money.negate(part.taxOre)
                components.append(SettlementComponent(journalID: entry.id, account: account,
                                                      amountOre: amount, code: part.code,
                                                      specification: specification))
                expected[account] = try Money.sum([expected[account] ?? 0, amount])
            }
            for account in ["2700", "2710"] {
                let actual = try Money.sum(entry.postings.filter { $0.account == account }.map(\.amountOre))
                guard actual == (expected[account] ?? 0) else {
                    throw LedgerError("Krever manuell avklaring: bilag #\(entry.number) har føringer på MVA-konto \(account) som ikke samsvarer nøyaktig med bilagets egne MVA-komponenter. Oppgjøret kan ikke cleares før føringen er klassifisert.")
                }
            }
        }
        let attributedTotal = try Money.sum(components.map(\.amountOre))
        guard attributedTotal == (try Money.negate(report.payableOre)) else {
            throw LedgerError("Krever manuell avklaring: de tilskrevne MVA-komponentene samsvarer ikke med periodens rapporterte tall.")
        }
        return components
    }

    /// Round 8B (D8B-5): direct-operation integrity guard. Work's
    /// Round 8A frozen-path probe drove `markSubmitted` and a refund
    /// movement on a settlement whose report carried an open issue:
    /// the direct engine methods trusted the stored status, and only
    /// the repository's commit-time validation refused the state.
    /// Submission, movements and completion therefore re-verify the
    /// approval at their own boundary — frozen report present and
    /// issue-free, current report identical to the frozen one, and
    /// (under contract v2) the live attribution identical to the
    /// approval's immutable record with the settlement journal
    /// carrying exactly the record's postings — before any state
    /// transition or movement is made in memory.
    internal static func requireApprovalIntegrity(_ settlement: VATSettlement, state: LedgerState) throws {
        guard let frozen = settlement.frozenReport, frozen.issues.isEmpty else {
            throw LedgerError("MVA-oppgjørets godkjente tall er ugyldige eller har åpne kontrollpunkter. Kontroller perioden på nytt før oppgjøret kan gå videre.")
        }
        // An approved return has not yet been submitted and must be reviewed
        // under the current interpretation. A submitted return is immutable;
        // its later payment must instead be checked against the original,
        // supported frozen interpretation and its approval record below.
        guard settlement.status == .submittedExternal || !interpretationRequiresReview(frozen: frozen) else {
            throw LedgerError("MVA-rapportens tolkningsversjon er endret. Gjenåpne og kontroller perioden på nytt.")
        }
        if settlement.status == .submittedExternal && interpretationRequiresReview(frozen: frozen) {
            guard let submitted = settlement.submittedOn, DateOnly.isValid(submitted),
                  let approved = settlement.approvedOn, DateOnly.isValid(approved), submitted >= approved,
                  !settlement.externalReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !settlement.receiptPath.isEmpty,
                  settlement.history.contains(where: { $0.action == "submittedExternal" && $0.date == submitted && $0.note == settlement.externalReference }) else {
                throw LedgerError("Krever manuell avklaring: dokumentert innsendingshistorikk mangler for det eldre MVA-oppgjøret.")
            }
            try LedgerEngine.validateAttachmentPath(settlement.receiptPath)
        }
        let current = try reportForFrozen(frozen, state: state)
        guard current == frozen else {
            throw LedgerError("Tallene i perioden er endret etter godkjenning. Kontroller perioden på nytt før oppgjøret kan gå videre.")
        }
        // Round 9 Architecture (§5): a settlement carrying approval
        // records but NO contract version is internally inconsistent
        // — approval records are created only by the v2 approval
        // path, and the lawful reopen transition RETAINS them
        // together with the draft status (a reopened settlement is
        // never marked submitted in this state). Work's Round 9
        // probe tampered a v2 settlement to version = nil with the
        // records EMPTIED and progressed markSubmitted in memory;
        // the commit boundary refused the history deletion, but the
        // in-memory path trusted it. The partial tamper (version
        // cleared, records kept) is detectable right here and fails
        // closed. The full dual-field tamper (version AND records
        // cleared) is indistinguishable from a genuine legacy v1
        // settlement in memory — that limit stands, and the commit
        // boundary's append-only guard on approvalRecords remains
        // the control that prevents it from ever persisting.
        if settlement.settlementContractVersion == nil, !settlement.approvalRecords.isEmpty {
            throw LedgerError("Krever manuell avklaring: MVA-oppgjøret har godkjenningshistorikk, men ingen kontraktsversjon. Et oppgjør kan ikke behandles etter den eldre kontraktsformen samtidig som det bærer en versjonert godkjenningslinje.")
        }
        if let version = settlement.settlementContractVersion {
            guard version == 2 else {
                throw LedgerError("Krever manuell avklaring: ukjent oppgjørskontraktversjon (\(version)).")
            }
            guard let record = settlement.approvalRecords.last(where: { $0.contractVersion == 2 && $0.journalID == settlement.journalID }),
                  record.payableOre == frozen.payableOre else {
                throw LedgerError("Krever manuell avklaring: det godkjente MVA-oppgjøret mangler sitt versjonerte godkjenningsgrunnlag.")
            }
            let rederived = try attributedComponents(for: frozen, state: state)
            guard rederived == record.components else {
                throw LedgerError("Krever manuell avklaring: MVA-oppgjørets tilskrivningsgrunnlag er endret etter godkjenning.")
            }
            if let journalID = settlement.journalID {
                guard let entry = state.journal.first(where: { $0.id == journalID }),
                      entry.postings == (try record.expectedPostings()) else {
                    throw LedgerError("Krever manuell avklaring: oppgjørsbilaget samsvarer ikke med godkjenningsgrunnlaget.")
                }
            }
        } else if let journalID = settlement.journalID {
            guard let entry = state.journal.first(where: { $0.id == journalID }),
                  entry.postings == (try settlementPostings(for: frozen)) else {
                throw LedgerError("Krever manuell avklaring: oppgjørsbilaget samsvarer ikke med godkjenningsgrunnlaget.")
            }
        }
    }
    internal static func validatePeriod(_ period: VATPeriod, settings: VATSettings) throws {
        guard (2000...2199).contains(period.year), (0...6).contains(period.term) else { throw LedgerError("Ugyldig MVA-periode.") }
        guard settings.enabled, settings.registered, DateOnly.isValid(settings.registrationDate) else { throw LedgerError("Aktiver MVA-ready og bekreft registrering med virkningsdato i innstillingene.") }
        guard period.term != 0 || settings.annualReportingAllowed else { throw LedgerError("Årstermin krever at tillatelse er bekreftet i innstillingene.") }
        guard period.endDate >= settings.registrationDate else { throw LedgerError("Perioden ligger før bekreftet MVA-registrering.") }
    }
    private static func canReview(period: VATPeriod, today: String, state: LedgerState) throws {
        try validatePeriod(period, settings: state.vatSettings)
        guard DateOnly.isValid(today), today > period.endDate else { throw LedgerError("Perioden må være avsluttet før intern kontroll og godkjenning.") }
        if state.vatSettlements.contains(where: { $0.period != period && $0.period.overlaps(period) && $0.status != .draft }) {
            throw LedgerError("Perioden overlapper et annet kontrollert eller låst MVA-oppgjør. Velg én rapporteringsfrekvens.")
        }
    }
    private static func upsert(_ settlement: VATSettlement, state: inout LedgerState) {
        if let index = state.vatSettlements.firstIndex(where: { $0.id == settlement.id }) { state.vatSettlements[index] = settlement }
        else { state.vatSettlements.append(settlement) }
    }
}
