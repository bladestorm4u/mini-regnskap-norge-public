import Foundation

public struct BankStatementLine: Codable, Equatable, Identifiable {
    public let id: UUID
    public let date: String
    public let description: String
    /// Positive is money into the bank; negative is money out.
    public let amountOre: Int64
    public let reference: String
    public init(id: UUID = UUID(), date: String, description: String, amountOre: Int64, reference: String = "") {
        self.id = id; self.date = date; self.description = description; self.amountOre = amountOre; self.reference = reference
    }
}

public struct BankMatch: Codable, Equatable, Identifiable {
    public let id: UUID
    public let statementLineID: UUID
    public let journalID: UUID
    public init(id: UUID = UUID(), statementLineID: UUID, journalID: UUID) {
        self.id = id; self.statementLineID = statementLineID; self.journalID = journalID
    }
}

public struct BankStatement: Codable, Equatable, Identifiable {
    public let id: UUID
    public let account: String
    /// Round 9 (P1-B1): the stable identity of the bank this
    /// statement was imported for. Round 8B statements carried only
    /// the GL account code, so two banks sharing one GL code shared
    /// one reconciliation status. New imports stamp the bank id;
    /// the field is optional and decodes as nil for statements
    /// imported before it existed — legacy attribution is a
    /// read-time rule (see `BankReconciliation.belongs`), never a
    /// silent rewrite of the stored statement, and the repository
    /// treats the stored value as immutable once a statement
    /// exists.
    public let bankAccountID: UUID?
    public let fileName: String
    public let importedAt: String
    public let lines: [BankStatementLine]
    public let matches: [BankMatch]
    public let periodStart: String?
    public let periodEnd: String?
    public let openingBalanceOre: Int64?
    public let closingBalanceOre: Int64?
    public let cancellations: [BankMatchCancellation]?
    public init(id: UUID = UUID(), account: String, bankAccountID: UUID? = nil, fileName: String, importedAt: String = DateOnly.today,
                lines: [BankStatementLine], matches: [BankMatch] = [], periodStart: String? = nil, periodEnd: String? = nil,
                openingBalanceOre: Int64? = nil, closingBalanceOre: Int64? = nil, cancellations: [BankMatchCancellation]? = nil) {
        self.id = id; self.account = account; self.bankAccountID = bankAccountID; self.fileName = fileName; self.importedAt = importedAt
        self.lines = lines; self.matches = matches
        self.periodStart = periodStart; self.periodEnd = periodEnd
        self.openingBalanceOre = openingBalanceOre; self.closingBalanceOre = closingBalanceOre
        self.cancellations = cancellations
    }
    public var start: String { periodStart ?? lines.map(\.date).min() ?? "" }
    public var end: String { periodEnd ?? lines.map(\.date).max() ?? "" }
    public var activeMatches: [BankMatch] {
        let cancelled=Set((cancellations ?? []).map(\.matchID))
        return matches.filter{!cancelled.contains($0.id)}
    }
}

public struct BankMatchCancellation: Codable, Equatable, Identifiable {
    public let id: UUID
    public let matchID: UUID
    public let on: String
    public init(id:UUID = UUID(),matchID:UUID,on:String = DateOnly.today){self.id=id;self.matchID=matchID;self.on=on}
}

public struct BankMatchSuggestion: Equatable, Identifiable {
    public let lineID: UUID
    public let journalID: UUID
    public let voucherNumber: Int
    public let date: String
    public let memo: String
    public var id: UUID { lineID }
}

public enum BankReconciliation {
    /// Imports common bank CSV exports. Required columns: date and amount; description is optional.
    /// Amounts use the bank's signed value: incoming positive, outgoing negative.
    public static func readCSV(_ data: Data) throws -> [BankStatementLine] {
        guard !data.isEmpty, data.count <= 25 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw LedgerError("CSV-filen er tom, for stor eller kan ikke leses.")
        }
        let rows = parseRows(text)
        guard let header = rows.first else { throw LedgerError("CSV-filen mangler kolonneoverskrift.") }
        let normalized = header.map { normalize($0) }
        guard let dateColumn = normalized.firstIndex(where: { ["dato", "date", "bokforingsdato", "transaksjonsdato"].contains($0) }),
              let amountColumn = normalized.firstIndex(where: { ["belop", "amount", "belopnok", "belopkr", "sum"].contains($0) }) else {
            throw LedgerError("Fant ikke kolonnene Dato og Beløp. Eksporter bankbevegelsene som CSV med overskrifter.")
        }
        let descriptionColumn = normalized.firstIndex(where: { ["beskrivelse", "description", "tekst", "melding", "mottaker"].contains($0) })
        let referenceColumn = normalized.firstIndex(where: { ["referanse", "reference", "kid", "arkivref"].contains($0) })
        let parsed = try rows.dropFirst().filter { !$0.allSatisfy(\.isEmpty) }.enumerated().map { index, row -> BankStatementLine in
            guard row.count > max(dateColumn, amountColumn), let date = parseDate(row[dateColumn]), let amount = parseAmount(row[amountColumn]) else {
                throw LedgerError("Rad \(index + 2) har ugyldig dato eller beløp. Kontroller CSV-filen.")
            }
            let description = descriptionColumn.flatMap { row.indices.contains($0) ? row[$0] : nil } ?? ""
            let reference = referenceColumn.flatMap { row.indices.contains($0) ? row[$0] : nil } ?? ""
            return BankStatementLine(date: date, description: description, amountOre: amount, reference: reference)
        }
        guard !parsed.isEmpty else { throw LedgerError("CSV-filen inneholder ingen bankbevegelser.") }
        return parsed
    }

    public static func suggestions(for line: BankStatementLine, account: String, state: LedgerState) -> [BankMatchSuggestion] {
        let used = Set(state.bankStatements.filter { $0.account == account }.flatMap(\.activeMatches).map(\.journalID))
        return state.journal.compactMap { entry in
            guard !used.contains(entry.id), entry.date == line.date,
                  entry.postings.contains(where: { $0.account == account }),
                  (try? Money.sum(entry.postings.filter { $0.account == account }.map(\.amountOre))) == line.amountOre else { return nil }
            return BankMatchSuggestion(lineID: line.id, journalID: entry.id, voucherNumber: entry.number, date: entry.date, memo: entry.memo)
        }.sorted { $0.voucherNumber > $1.voucherNumber }
    }

    /// Open NOK purchases that can receive this outgoing bank amount. The user still picks the invoice.
    public static func purchasePaymentCandidates(for line: BankStatementLine, state: LedgerState) -> [PurchaseRecord] {
        guard line.amountOre < 0, let amount = try? Money.negate(line.amountOre), amount > 0 else { return [] }
        return state.purchases.filter { purchase in
            guard purchase.foreignDetails == nil, !purchase.isCashPurchase,
                  !PurchaseEngine.isReversed(purchase, in: state), line.date >= purchase.invoiceDate else { return false }
            let additional = state.supplementaryClaims.filter {
                $0.side == .purchase && $0.obligationID == purchase.id && $0.issuedOn <= line.date
            }.map { SupplementaryClaimEngine.outstanding(claimID: $0.id, state: state) }
            let total = try? Money.sum([PurchaseEngine.outstanding(purchaseID: purchase.id, in: state)] + additional)
            return (total ?? 0) >= amount
        }.sorted { $0.dueDate < $1.dueDate }
    }

    public static func validate(_ statement: BankStatement, state: LedgerState) throws {
        guard state.accounts.contains(where: { $0.code == statement.account && $0.payment }) else { throw LedgerError("Velg en bankkonto fra kontoplanen.") }
        guard !statement.lines.isEmpty, Set(statement.lines.map(\.id)).count == statement.lines.count,
              statement.lines.allSatisfy({ DateOnly.isValid($0.date) && $0.amountOre != Int64.min }) else { throw LedgerError("Kontoutskriften er tom eller inneholder ugyldige rader.") }
        guard DateOnly.isValid(statement.start), DateOnly.isValid(statement.end), statement.start <= statement.end,
              statement.lines.allSatisfy({ $0.date >= statement.start && $0.date <= statement.end }) else { throw LedgerError("Banklinjene må ligge innenfor valgt periode.") }
        if statement.openingBalanceOre != nil || statement.closingBalanceOre != nil {
            guard let opening=statement.openingBalanceOre,let closing=statement.closingBalanceOre,
                  try Money.sum([opening] + statement.lines.map(\.amountOre)) == closing else { throw LedgerError("Inngående saldo pluss bankbevegelser må være lik utgående saldo.") }
        }
        let cancellations=statement.cancellations ?? []
        guard Set(statement.matches.map(\.id)).count == statement.matches.count,
              Set(cancellations.map(\.id)).count == cancellations.count,
              Set(cancellations.map(\.matchID)).count == cancellations.count,
              cancellations.allSatisfy({event in DateOnly.isValid(event.on) && statement.matches.contains{$0.id==event.matchID}}) else {throw LedgerError("Avstemmingshistorikken er ugyldig.")}
        let usedElsewhere = Set(state.bankStatements.filter { $0.id != statement.id && $0.account == statement.account }.flatMap(\.activeMatches).map(\.journalID))
        var usedLines = Set<UUID>(), usedJournals = Set<UUID>()
        for match in statement.matches {
            guard let line = statement.lines.first(where: { $0.id == match.statementLineID }),
                  let entry = state.journal.first(where: { $0.id == match.journalID }),
                  entry.date == line.date,
                  entry.postings.contains(where: { $0.account == statement.account }),
                  (try? Money.sum(entry.postings.filter { $0.account == statement.account }.map(\.amountOre))) == line.amountOre else {
                throw LedgerError("En avstemming må være én-til-én og ha samme dato og beløp på bankkontoen.")
            }
        }
        for match in statement.activeMatches {
            guard !usedElsewhere.contains(match.journalID),usedLines.insert(match.statementLineID).inserted,usedJournals.insert(match.journalID).inserted else{throw LedgerError("Banklinjen eller bilaget er allerede koblet.")}
        }
    }

    /// Round 9 Architecture (§7): the reconciliation-capable
    /// configured banks on one GL account code. The short-term
    /// product policy is one reconciliation-capable bank ↔ one
    /// distinct GL account per company: the book balance of a GL
    /// account is an aggregate, so two capable banks sharing it can
    /// never reconcile independently against it.
    public static func capableBanks(on accountCode: String, among banks: [CompanyBankAccount]) -> [CompanyBankAccount] {
        banks.filter { $0.accountCode == accountCode && $0.supportsBankStatementReconciliation }
    }

    /// Resolves the attribution state of a bank statement (W9A-03 / directive §3).
    /// Never inferred from the current configuration.
    public static func attribution(statement: BankStatement, state: LedgerState) -> BankStatementAttribution {
        let banks = state.company.effectiveBankAccounts
        // A duplicate or missing real-world identifier cannot establish which
        // configured bank owns the statement, even when the GL codes differ.
        func identityIsUnambiguous(_ bank: CompanyBankAccount) -> Bool {
            let keys = LedgerEngine.companyBankIdentityKeys(bank)
            guard !keys.isEmpty else { return false }
            return banks.filter { $0.supportsBankStatementReconciliation && !LedgerEngine.companyBankIdentityKeys($0).isDisjoint(with: keys) }.count == 1
        }
        if let id = statement.bankAccountID {
            if let bank = banks.first(where: { $0.id == id }) {
                return bank.accountCode == statement.account && identityIsUnambiguous(bank) ? .stamped(id) : .conflicted
            } else {
                if let assignment = state.bankStatementAssignments.first(where: { $0.statementID == statement.id }),
                   let assignedBank = banks.first(where: { $0.id == assignment.bankAccountID }),
                   assignedBank.accountCode == statement.account && identityIsUnambiguous(assignedBank) {
                    return .assigned(assignment.bankAccountID)
                }
                return .conflicted
            }
        }
        if let assignment = state.bankStatementAssignments.first(where: { $0.statementID == statement.id }) {
            if let assignedBank = banks.first(where: { $0.id == assignment.bankAccountID }),
               assignedBank.accountCode == statement.account && identityIsUnambiguous(assignedBank) {
                return .assigned(assignment.bankAccountID)
            } else {
                return .conflicted
            }
        }
        return .unattributed
    }

    /// Whether a statement's GL account is shared by two or more
    /// reconciliation-capable configured banks — judged both currently
    /// and historically (OD-1 / W9A-04 / directive §4).
    public static func hasSharedGLCode(_ statement: BankStatement, state: LedgerState) -> Bool {
        if capableBanks(on: statement.account, among: state.company.effectiveBankAccounts).count >= 2 {
            return true
        }
        guard !state.bankConfigurationEvents.isEmpty else { return false }

        let targetGL = statement.account
        let stStart = statement.start
        let stEnd = statement.end

        var bankIDs = Set<UUID>()
        for b in capableBanks(on: targetGL, among: state.company.effectiveBankAccounts) {
            bankIDs.insert(b.id)
        }
        for ev in state.bankConfigurationEvents {
            if ev.accountCode == targetGL || ev.previousAccountCode == targetGL {
                bankIDs.insert(ev.bankAccountID)
            }
        }

        var bankIntervals: [UUID: [(start: String, end: String)]] = [:]
        for bid in bankIDs {
            // Process bank configuration events in recorded (array) order.
            // A backdated event must not narrow an earlier window retroactively.
            let evs = state.bankConfigurationEvents.filter { $0.bankAccountID == bid }
            var intervals: [(start: String, end: String)] = []
            var currentStart: String? = nil
            var lastEffectiveDate: String? = nil

            if let first = evs.first {
                if first.kind == .bankRemoved && first.accountCode == targetGL {
                    currentStart = "0000-01-01"
                } else if first.kind == .bankGLChanged && first.previousAccountCode == targetGL {
                    currentStart = "0000-01-01"
                }
            } else {
                if state.company.effectiveBankAccounts.contains(where: { $0.id == bid && $0.accountCode == targetGL && $0.supportsBankStatementReconciliation }) {
                    currentStart = "0000-01-01"
                }
            }

            for ev in evs {
                let date: String
                if let last = lastEffectiveDate {
                    date = max(ev.effectiveDate, last)
                } else {
                    date = ev.effectiveDate
                }
                lastEffectiveDate = date

                if ev.kind == .bankAdded && ev.accountCode == targetGL {
                    if currentStart == nil { currentStart = date }
                } else if ev.kind == .bankRemoved && ev.accountCode == targetGL {
                    if let s = currentStart {
                        intervals.append((start: s, end: date))
                        currentStart = nil
                    }
                } else if ev.kind == .bankGLChanged {
                    if ev.previousAccountCode == targetGL && ev.accountCode != targetGL {
                        if let s = currentStart {
                            intervals.append((start: s, end: date))
                            currentStart = nil
                        }
                    } else if ev.accountCode == targetGL && ev.previousAccountCode != targetGL {
                        if currentStart == nil { currentStart = date }
                    }
                }
            }
            if let s = currentStart {
                intervals.append((start: s, end: "9999-12-31"))
            }
            bankIntervals[bid] = intervals
        }

        let bList = Array(bankIDs)
        for i in bList.indices {
            for j in bList.indices where j > i {
                let id1 = bList[i]
                let id2 = bList[j]
                let int1 = bankIntervals[id1] ?? []
                let int2 = bankIntervals[id2] ?? []
                for p1 in int1 {
                    for p2 in int2 {
                        let overlapStart = max(p1.start, p2.start, stStart)
                        let overlapEnd = min(p1.end, p2.end, stEnd)
                        if overlapStart <= overlapEnd {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }

    public static func isComplete(_ statement: BankStatement, state: LedgerState) -> Bool {
        // Round 9 Architecture (W9A-03 / directive §3): unattributed or conflicted
        // statements never report complete or reconciled.
        let attr = attribution(statement: statement, state: state)
        guard attr != .unattributed && attr != .conflicted else { return false }
        // Round 9 Architecture (§7): on a shared GL account the
        // book balance aggregates several banks' money, so a
        // statement can be fully matched line-by-line and still not
        // be a completed reconciliation of ANY one bank (Work's
        // Round 9 probe: two banks on 1920, each matched its own
        // journal, book balance 300 = both banks together). The
        // ambiguous part is blocked, explicitly: matching stays
        // visible, "Avstemt" is never claimed.
        guard !hasSharedGLCode(statement, state: state) else { return false }
        guard (try? validate(statement, state: state)) != nil, statement.activeMatches.count == statement.lines.count else { return false }
        let matched = Set(statement.activeMatches.map(\.journalID))
        let bookEntries = state.journal.filter { $0.date >= statement.start && $0.date <= statement.end && $0.postings.contains(where: { $0.account == statement.account }) }
        return bookEntries.allSatisfy { matched.contains($0.id) }
    }

    public static func bookBalance(account: String, through date: String, state: LedgerState) throws -> Int64 {
        try Money.sum(state.journal.filter { $0.date <= date }.flatMap(\.postings).filter { $0.account == account }.map(\.amountOre))
    }
    public static func closingDifference(for statement: BankStatement, state: LedgerState) throws -> Int64? {
        guard let closing=statement.closingBalanceOre else{return nil}
        return try Money.sum([bookBalance(account:statement.account,through:statement.end,state:state),Money.negate(closing)])
    }

    /// Round 9 (P1-B1): which bank a statement belongs to. A
    /// statement stamped with a bankAccountID belongs to exactly
    /// that bank. Round 9 attributed a legacy statement without an
    /// id to the ONLY bank on its GL code; Work's Round 9 audit
    /// showed that inference REBINDS when the configuration
    /// changes — the same stored statement (id still nil) belonged
    /// to A when A was alone, to neither when B was added, and to
    /// B when A was removed. Attribution derived from the current
    /// configuration is a guess that moves. Round 9 Architecture
    /// (§7) therefore removes the inference entirely: a legacy
    /// statement belongs to a bank only when a named reviewer has
    /// recorded that attribution as an append-only
    /// BankStatementAssignment. Without a stamp or an assignment
    /// the statement is UNATTRIBUTED — viewable, never lent to any
    /// bank's status, and blocked from matching / "Avstemt" where
    /// attribution matters. Whether a statement IS reconciled stays
    /// a property of the statement and its GL account (isReconciled,
    /// with the shared-GL block); attribution decides whose status
    /// it may describe.
    public static func belongs(_ statement: BankStatement, to bank: CompanyBankAccount,
                               among banks: [CompanyBankAccount],
                               assignments: [BankStatementAssignment] = []) -> Bool {
        if let id = statement.bankAccountID { return id == bank.id }
        if let assignment = assignments.first(where: { $0.statementID == statement.id }) {
            return assignment.bankAccountID == bank.id
        }
        return false
    }

    /// The bank a statement is attributed to in this state, if any:
    /// the stamped bank, or the bank named by a recorded assignment.
    /// Never inferred from the configuration.
    public static func attributedBank(for statement: BankStatement, state: LedgerState) -> CompanyBankAccount? {
        let banks = state.company.effectiveBankAccounts
        if let id = statement.bankAccountID { return banks.first { $0.id == id } }
        if let assignment = state.bankStatementAssignments.first(where: { $0.statementID == statement.id }) {
            return banks.first { $0.id == assignment.bankAccountID }
        }
        return nil
    }

    /// Round 9 Architecture (§7): structural integrity of the
    /// recorded assignments, enforced wherever the ledger is
    /// validated (engine actions, commit, load) — unique
    /// identities, at most one assignment per statement, bound to
    /// this ledger's company and to an existing statement that is
    /// still unattributed, with a real review date, a named
    /// reviewer and a rationale. The assigned bank is deliberately
    /// NOT required to still be configured: removing a bank from
    /// the configuration later must not brick the ledger — the
    /// assignment stays as history and simply attributes nothing
    /// while its bank is absent (see attributedBank). That the
    /// bank existed and matched the GL at RECORDING time is
    /// enforced by assignStatement and by the commit boundary's
    /// appended-entry validation.
    public static func validateAssignments(_ state: LedgerState) throws {
        guard Set(state.bankStatementAssignments.map(\.id)).count == state.bankStatementAssignments.count,
              Set(state.bankStatementAssignments.map(\.statementID)).count == state.bankStatementAssignments.count else {
            throw LedgerError("Dupliserte kontoutskriftstildelinger.")
        }
        for assignment in state.bankStatementAssignments {
            guard assignment.companyOrganizationNumber == state.company.organizationNumber,
                  let statement = state.bankStatements.first(where: { $0.id == assignment.statementID }),
                  statement.bankAccountID == nil,
                  DateOnly.isValid(assignment.reviewedOn),
                  !assignment.reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !assignment.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LedgerError("En kontoutskriftstildeling er inkonsistent.")
            }
        }
    }

    /// Records the manual assignment of one legacy (nil-ID)
    /// statement to one configured bank, as its own atomic state
    /// change (Round 9 Architecture, §7) — the ONLY way a legacy
    /// statement gains an attribution. The bank must be configured
    /// for this company and its GL code must match the statement's
    /// account; reviewer, review date and rationale are required.
    /// The statement itself is never edited, and an assignment is
    /// never edited or removed (LocalRepository.commit enforces the
    /// append-only prefix and re-validates appended assignments).
    @discardableResult
    public static func assignStatement(statementID: UUID, to bankAccountID: UUID,
        reviewedOn: String, reviewer: String, rationale: String, evidence: [String] = [],
        reviewerRole: String? = nil,
        state: inout LedgerState) throws -> BankStatementAssignment {
        guard let statement = state.bankStatements.first(where: { $0.id == statementID }) else {
            throw LedgerError("Kontoutskriften finnes ikke.")
        }
        guard statement.bankAccountID == nil else {
            throw LedgerError("Kontoutskriften har allerede en bankidentitet fra importen og kan ikke tildeles på nytt.")
        }
        guard !state.bankStatementAssignments.contains(where: { $0.statementID == statementID }) else {
            throw LedgerError("Kontoutskriften er allerede tildelt en bank.")
        }
        guard let bank = state.company.effectiveBankAccounts.first(where: { $0.id == bankAccountID }),
              bank.accountCode == statement.account else {
            throw LedgerError("Velg en konfigurert bank for foretaket med samme føringskonto som kontoutskriften.")
        }
        guard DateOnly.isValid(reviewedOn),
              !reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Tildelingen krever gyldig dato, navngitt kontrollør og begrunnelse.")
        }
        // Round 9 Architecture (W9A-09 / directive §8.4 & OD-4): evidence must satisfy
        // resolvable bilag-form evidence OR reviewer attestation (reviewer + role + rationale).
        let hasBilag = evidence.contains(where: { BadDebtEngine.evidenceHasBilagForm($0) })
        let hasRole = (reviewerRole?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        let hasAttestation = !reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                             hasRole &&
                             !rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasBilag || hasAttestation else {
            throw LedgerError("Tildelingen krever etterprøvbart bilagsbevis eller bekreftet attestasjon fra kontrollør.")
        }
        let assignment = BankStatementAssignment(statementID: statementID, bankAccountID: bankAccountID,
            companyOrganizationNumber: state.company.organizationNumber,
            reviewedOn: reviewedOn, reviewer: reviewer, rationale: rationale, evidence: evidence,
            reviewerRole: reviewerRole)
        var candidate = state
        candidate.bankStatementAssignments.append(assignment)
        try LedgerEngine.validate(candidate)
        state = candidate
        return assignment
    }

    /// A completed reconciliation needs both transaction matching and independently entered bank balances.
    public static func isReconciled(_ statement: BankStatement, state: LedgerState) -> Bool {
        let attr = attribution(statement: statement, state: state)
        guard attr != .unattributed && attr != .conflicted else { return false }
        guard statement.end <= DateOnly.today, isComplete(statement,state:state), let opening=statement.openingBalanceOre,let closing=statement.closingBalanceOre else{return false}
        let before=DateOnly.addDays(-1,to:statement.start)
        return (try? bookBalance(account:statement.account,through:before,state:state)) == opening &&
            (try? bookBalance(account:statement.account,through:statement.end,state:state)) == closing
    }

    private static func parseAmount(_ raw: String) -> Int64? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: " ", with: "")
        let negative = value.hasPrefix("-") || (value.hasPrefix("(") && value.hasSuffix(")"))
        value = value.replacingOccurrences(of: "NOK", with: "", options: .caseInsensitive).replacingOccurrences(of: "kr", with: "", options: .caseInsensitive).replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "+", with: "")
        if value.hasPrefix("-") { value.removeFirst() }
        if let comma = value.lastIndex(of: ","), let dot = value.lastIndex(of: ".") {
            value = comma > dot ? value.replacingOccurrences(of: ".", with: "") : value.replacingOccurrences(of: ",", with: "")
        }
        return try? Money.parse((negative ? "-" : "") + value)
    }
    private static func parseDate(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for format in ["yyyy-MM-dd", "dd.MM.yyyy", "dd/MM/yyyy", "yyyyMMdd"] {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = format; f.isLenient = false
            if let date = f.date(from: s), f.string(from: date) == s { let out = DateFormatter(); out.locale = f.locale; out.timeZone = f.timeZone; out.dateFormat = "yyyy-MM-dd"; return out.string(from: date) }
        }
        return nil
    }
    private static func normalize(_ header: String) -> String {
        header.lowercased().replacingOccurrences(of: "ø", with: "o").replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "å", with: "a").folding(options: [.diacriticInsensitive], locale: Locale(identifier: "nb_NO"))
            .filter { $0.isLetter || $0.isNumber }
    }
    private static func parseRows(_ text: String) -> [[String]] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let first = lines.first else { return [] }
        let delimiter: Character = first.filter { $0 == ";" }.count > first.filter { $0 == "," }.count ? ";" : ","
        return lines.map { line in
            var cells: [String] = [], cell = "", quoted = false
            let chars = Array(line); var i = 0
            while i < chars.count {
                let c = chars[i]
                if c == "\"" { if quoted && i + 1 < chars.count && chars[i + 1] == "\"" { cell.append("\""); i += 1 } else { quoted.toggle() } }
                else if c == delimiter && !quoted { cells.append(cell.trimmingCharacters(in: .whitespacesAndNewlines)); cell = "" }
                else { cell.append(c) }
                i += 1
            }
            cells.append(cell.trimmingCharacters(in: .whitespacesAndNewlines)); return cells
        }
    }
}
