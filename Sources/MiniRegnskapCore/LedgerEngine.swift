import Foundation

public enum LedgerEngine {
    public static func installMissingDefaultAccounts(in state: inout LedgerState) {
        let existing = Set(state.accounts.map(\.code))
        state.accounts.append(contentsOf: Account.defaults.filter { !existing.contains($0.code) })
        for index in state.accounts.indices {
            if let standard = Account.defaults.first(where: { $0.code == state.accounts[index].code }),
               state.accounts[index].businessForm == nil {
                state.accounts[index].businessForm = standard.businessForm
            }
        }
    }

    public static func organizationNumberIsValid(_ value: String) -> Bool {
        let text = value.filter { !$0.isWhitespace }
        guard text.count == 9, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let digits = text.compactMap(\.wholeNumberValue), weights = [3, 2, 7, 6, 5, 4, 3, 2]
        let remainder = zip(digits.prefix(8), weights).reduce(0) { $0 + $1.0 * $1.1 } % 11
        let check = remainder == 0 ? 0 : 11 - remainder
        return check != 10 && check == digits[8]
    }
    public static func bankAccountIsValid(_ value: String) -> Bool {
        let text = value.filter { !$0.isWhitespace && $0 != "." }
        guard text.count == 11, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let d = text.compactMap(\.wholeNumberValue), w = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2]
        let r = zip(d.prefix(10), w).reduce(0) { $0 + $1.0 * $1.1 } % 11
        let c = r == 0 ? 0 : 11 - r
        return c != 10 && c == d[10]
    }
    /// A bank identifier is shared across bank aliases; service identifiers are
    /// scoped to their provider. Never infer a missing identifier.
    /// ISO 13616 check before treating an IBAN as a verified identifier.
    public static func ibanIsValid(_ raw: String) -> Bool {
        let value = raw.filter { !$0.isWhitespace }.uppercased()
        let chars = Array(value.utf8)
        guard (15...34).contains(chars.count), chars[0...1].allSatisfy({ (65...90).contains($0) }),
              chars[2...3].allSatisfy({ (48...57).contains($0) }),
              chars.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }) else { return false }
        var remainder = 0
        for char in Array(chars.dropFirst(4)) + Array(chars.prefix(4)) {
            if (48...57).contains(char) { remainder = (remainder * 10 + Int(char - 48)) % 97 }
            else { remainder = (remainder * 100 + Int(char - 65) + 10) % 97 }
        }
        return remainder == 1
    }

    public static func companyBankIdentityKeys(_ bank: CompanyBankAccount) -> Set<String> {
        let raw = bank.accountNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let iban = (bank.iban ?? "").filter { !$0.isWhitespace }.uppercased()
        let category = bank.type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if CompanyBankAccount.isBankCategory(category) {
            var keys = Set<String>()
            let normalized = raw.filter { $0.isASCII && $0.isNumber }
            if (category != "utenlandsk" && normalized.count == 11) || bankAccountIsValid(normalized) {
                keys.insert("bank:" + normalized)
            }
            if ibanIsValid(iban) {
                keys.insert("bank-iban:" + iban)
                // Norwegian IBAN contains the domestic 11-digit account number.
                if iban.hasPrefix("NO"), iban.count == 15 {
                    let domestic = String(iban.suffix(11))
                    if domestic.allSatisfy({ $0.isASCII && $0.isNumber }) { keys.insert("bank:" + domestic) }
                }
            }
            return keys
        }
        let provider = bank.provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !raw.isEmpty else { return [] }
        let serviceCategories: Set<String> = ["wallet", "paymentservice", "betalingstjeneste"]
        if serviceCategories.contains(category) && provider.isEmpty { return [] }
        let namespace = provider.isEmpty ? category : provider
        return ["service:" + namespace + ":" + raw.lowercased()]
    }

    private static func bankIdentityViolations(_ banks: [CompanyBankAccount]) -> Set<String> {
        var violations = Set<String>()
        for i in banks.indices {
            let a = banks[i]
            let suppliedIBAN = (a.iban ?? "").filter { !$0.isWhitespace }
            if !suppliedIBAN.isEmpty && !ibanIsValid(suppliedIBAN) { violations.insert("invalid-iban:" + a.id.uuidString) }
            let keys = companyBankIdentityKeys(a)
            guard !keys.isEmpty else {
                violations.insert("missing:" + a.id.uuidString)
                continue
            }
            for j in banks.indices where j > i {
                for key in keys.intersection(companyBankIdentityKeys(banks[j])) {
                    violations.insert("duplicate:" + [a.id.uuidString, banks[j].id.uuidString].sorted().joined(separator: "|") + ":" + key)
                }
            }
        }
        return violations
    }

    public static func validateCompanyBankAccounts(_ bankAccounts: [CompanyBankAccount]) throws {
        guard bankIdentityViolations(bankAccounts).isEmpty else {
            throw LedgerError("Kontoinformasjon mangler, eller kontoen er allerede registrert. Kontroller bankkonto og leverandør.")
        }
    }

    /// Historical conflicts can be read and corrected, but cannot be introduced
    /// or made worse by any new repository transaction.
    public static func validateCompanyBankIdentityTransition(previous: [CompanyBankAccount], candidate: [CompanyBankAccount]) throws {
        let ids = candidate.map(\.id)
        guard Set(ids).count == ids.count else { throw LedgerError("Konto-ID er registrert mer enn én gang.") }
        guard bankIdentityViolations(candidate).subtracting(bankIdentityViolations(previous)).isEmpty else {
            throw LedgerError("Kontoinformasjon mangler, eller kontoen er allerede registrert. Kontroller bankkonto og leverandør.")
        }
    }

    /// Allocate an unused bank subaccount without changing any existing account.
    public static func nextAvailableBankAccountCode(in state: LedgerState, reserved: Set<String> = []) throws -> String {
        let used = Set(state.accounts.map(\.code)).union(state.company.effectiveBankAccounts.map(\.accountCode)).union(reserved)
        for n in 1...99999 {
            let code = "1920:\(n)"
            if !used.contains(code) { return code }
        }
        throw LedgerError("Fant ingen ledig underkonto for den nye bankkontoen.")
    }
    public static func saveCompany(_ company: Company, state: inout LedgerState) throws {
        if !company.organizationNumber.isEmpty && !organizationNumberIsValid(company.organizationNumber) { throw LedgerError("Organisasjonsnummeret må ha ni sifre og gyldig kontrollsiffer.") }
        var updated = company
        if !updated.bankAccounts.isEmpty {
            for b in updated.bankAccounts {
                if !b.accountNumber.isEmpty && CompanyBankAccount.isBankCategory(b.type) && b.type != "utenlandsk" && !bankAccountIsValid(b.accountNumber) {
                    throw LedgerError("Bankkontonummeret må ha elleve sifre og gyldig kontrollsiffer.")
                }
            }
            try validateCompanyBankIdentityTransition(previous: state.company.bankAccounts, candidate: updated.bankAccounts)
            if let def = updated.bankAccounts.first(where: { $0.isDefault }) ?? updated.bankAccounts.first {
                updated.bankAccount = def.accountNumber
            }
        } else if !updated.bankAccount.isEmpty && !bankAccountIsValid(updated.bankAccount) {
            throw LedgerError("Bankkontonummeret må ha elleve sifre og gyldig kontrollsiffer.")
        }
        state.company = updated
    }
    public static func ensureCompanyPaymentAccounts(_ bankAccounts: [CompanyBankAccount], state: inout LedgerState) throws {
        for bank in bankAccounts {
            if let index = state.accounts.firstIndex(where: { $0.code == bank.accountCode }) {
                guard state.accounts[index].category == .asset else {
                    throw LedgerError("Konto \(bank.accountCode) finnes allerede som en annen kontotype. Velg en betalingskonto eller en ny underkonto.")
                }
                state.accounts[index].payment = true
                if !bank.name.isEmpty && (state.accounts[index].name.isEmpty || state.accounts[index].name == "Betalingskonto") {
                    state.accounts[index].name = bank.name
                }
            } else {
                try addAccount(Account(code: bank.accountCode,
                                       name: bank.name.isEmpty ? "Betalingskonto" : bank.name,
                                       category: .asset, payment: true), state: &state)
            }
        }
    }
    public static func saveCustomer(_ customer: Customer, state: inout LedgerState) throws {
        guard !customer.name.trimmed.isEmpty else { throw LedgerError("Kunden må ha et navn.") }
        if !customer.organizationNumber.isEmpty && !organizationNumberIsValid(customer.organizationNumber) { throw LedgerError("Kundens organisasjonsnummer er ugyldig.") }
        if let index = state.customers.firstIndex(where: { $0.id == customer.id }) { state.customers[index] = customer }
        else { state.customers.append(customer) }
    }
    public static func saveSupplier(_ supplier: Supplier, state: inout LedgerState) throws {
        guard !supplier.name.trimmed.isEmpty else { throw LedgerError("Leverandøren må ha et navn.") }
        let org = supplier.organizationNumber.filter { !$0.isWhitespace }
        if org.count == 9, org.allSatisfy({ $0.isASCII && $0.isNumber }), !organizationNumberIsValid(org) {
            throw LedgerError("Leverandørens norske organisasjonsnummer er ugyldig.")
        }
        if let index = state.suppliers.firstIndex(where: { $0.id == supplier.id }) { state.suppliers[index] = supplier }
        else { state.suppliers.append(supplier) }
    }
    public static func deleteCustomer(id: UUID, state: inout LedgerState) throws {
        guard !state.drafts.contains(where: { $0.customerID == id }) else { throw LedgerError("Kunden brukes i et fakturautkast.") }
        state.customers.removeAll { $0.id == id }
    }
    public static func addAccount(_ account: Account, state: inout LedgerState) throws {
        guard validAccount(account), !state.accounts.contains(where: { $0.code == account.code }) else { throw LedgerError("Bruk et nytt kontonummer med fire eller fem sifre og et kontonavn. Betalingskonto må være en eiendelskonto.") }
        state.accounts.append(account)
    }
    public static func saveDraft(_ draft: InvoiceDraft, state: inout LedgerState) throws {
        guard (1...3).contains(draft.pdfTemplate),["no","en"].contains(draft.pdfLanguage) else{throw LedgerError("Ugyldig fakturamal eller språk.")}
        try validatePaymentQRCode(draft.paymentQRCodePath, attachments: draft.attachmentPaths)
        guard !state.documents.contains(where: { $0.id == draft.id }) else { throw LedgerError("En utstedt faktura kan ikke endres.") }
        if let id = draft.customerID, !state.customers.contains(where: { $0.id == id }) { throw LedgerError("Kunden finnes ikke.") }
        var stored = draft
        if let index = state.drafts.firstIndex(where: { $0.id == draft.id }) {
            stored.createdAt = state.drafts[index].createdAt
            state.drafts[index] = stored
        } else {
            stored.createdAt = ISO8601DateFormatter().string(from: Date())
            state.drafts.append(stored)
        }
    }
    public static func deleteDraft(id: UUID, state: inout LedgerState) throws {
        guard !state.documents.contains(where: { $0.id == id }) else { throw LedgerError("En utstedt faktura kan ikke slettes.") }
        state.drafts.removeAll { $0.id == id }
    }
    @discardableResult public static func issueInvoice(draftID: UUID, on: String = DateOnly.today, state: inout LedgerState) throws -> SalesDocument {
        guard let draft = state.drafts.first(where: { $0.id == draftID }), let buyer = state.customers.first(where: { $0.id == draft.customerID }) else { throw LedgerError("Lagre utkastet med en kunde først.") }
        try requireDate(on, state: state)
        try validateSeller(state.company)
        let buyerHasAddress = !buyer.address.trimmed.isEmpty && !buyer.postalCode.trimmed.isEmpty && !buyer.city.trimmed.isEmpty
        let buyerHasOrganizationNumber = !buyer.organizationNumber.trimmed.isEmpty
        guard !buyer.name.trimmed.isEmpty && (buyerHasAddress || buyerHasOrganizationNumber) else {
            throw LedgerError("Fyll ut kundens navn og enten fullstendig adresse eller organisasjonsnummer.")
        }
        guard DateOnly.isValid(draft.invoiceDate), draft.invoiceDate == on,
              DateOnly.isValid(draft.dueDate), draft.dueDate >= draft.invoiceDate else {
            throw LedgerError("Kontroller fakturadato og forfallsdato. Forfallsdatoen kan ikke være før fakturadatoen.")
        }
        guard !draft.lines.isEmpty, Set(draft.lines.map(\.id)).count == draft.lines.count else { throw LedgerError("Fakturaen må ha unike linjer.") }
        for line in draft.lines {
            try validateLine(line, state: state)
            try requireTax(line.taxCode, on: on, output: true, state: state)
            guard line.settledTotalOre == nil && line.settledTaxOre == nil else { throw LedgerError("Utkastet inneholder låste kreditbeløp.") }
        }
        let net = try Money.sum(draft.lines.map(\.netTotalOre)), tax = try Money.sum(draft.lines.map(\.vatTotalOre))
        guard try Money.sum([net, tax]) > 0 else { throw LedgerError("Fakturabeløpet må være større enn null.") }
        try requireCounters(state)
        let vatRegistered = state.vatSettings.enabled && state.vatSettings.registered && on >= state.vatSettings.registrationDate
        let hasOutputVAT = vatRegistered && draft.lines.contains(where: { $0.taxCode != .none })
        let stampedPeriod: VATPeriod?
        if hasOutputVAT {
            let year = Int(on.prefix(4)) ?? 0
            let month = Int(on.split(separator: "-").dropFirst().first ?? "") ?? 1
            let term = state.vatSettings.annualReportingAllowed ? 0 : (month + 1) / 2
            stampedPeriod = VATPeriod(year: year, term: term)
        } else {
            stampedPeriod = nil
        }
        let journalID = UUID()
        let document = SalesDocument(id: draft.id, number: state.nextDocumentNumber, kind: .invoice, issuedOn: on, dueOn: draft.dueDate,
                                     deliveryDate: draft.invoiceDate, deliveryPlace: draft.deliveryPlace, seller: state.company, buyer: buyer,
                                     lines: draft.lines, vatRegistered: vatRegistered,
                                     reference: draft.reference, note: draft.note, journalID: journalID, attachmentPaths: draft.attachmentPaths,pdfTemplate:draft.pdfTemplate,pdfLanguage:draft.pdfLanguage,paymentQRCodePath:draft.paymentQRCodePath,createdAt:draft.createdAt)
        let entry = try documentEntry(document, number: state.nextVoucherNumber, id: journalID, vatPeriod: stampedPeriod)
        state.documents.append(document); state.journal.append(entry); state.drafts.removeAll { $0.id == draft.id }
        DocumentInboxEngine.complete(.sale, draftID: draft.id, in: &state)
        state.nextDocumentNumber += 1; state.nextVoucherNumber += 1
        return document
    }
    public static func creditedQuantity(lineID: UUID, invoiceID: UUID, state: LedgerState) -> Decimal {
        state.documents.filter { $0.originalInvoiceID == invoiceID }.flatMap(\.lines).filter { $0.id == lineID }.reduce(Decimal(0)) { $0 + $1.quantity }
    }
    @discardableResult public static func creditInvoice(invoiceID: UUID, quantities: [UUID: Decimal], on: String, reason: String, state: inout LedgerState) throws -> SalesDocument {
        guard let original = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else { throw LedgerError("Originalfakturaen finnes ikke.") }
        try requireDate(on, state: state)
        guard on >= original.issuedOn, !reason.trimmed.isEmpty, !quantities.isEmpty else { throw LedgerError("Oppgi kreditgrunn, linjer og dato som ikke er før originalfakturaen.") }
        guard !state.supplementaryClaims.contains(where: {
            $0.side == .sale && $0.obligationID == invoiceID && $0.kind == .lateInterest &&
            !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") >= on
        }) else { throw LedgerError("Tilbakefør først rentekrav som bygger på saldoen på denne datoen.") }
        guard quantities.keys.allSatisfy({ id in original.lines.contains { $0.id == id } }) else { throw LedgerError("Kreditnotaen inneholder en ukjent fakturalinje.") }
        var lines: [InvoiceLine] = []
        for source in original.lines {
            guard let quantity = quantities[source.id], quantity != 0 else { continue }
            let previous = creditedQuantity(lineID: source.id, invoiceID: invoiceID, state: state)
            guard !quantity.isNaN, quantity > 0, previous + quantity <= source.quantity else { throw LedgerError("Kreditert antall kan ikke overstige gjenstående antall på originalfakturaen.") }
            let oldNet = try Money.lineTotal(quantity: previous, unitPriceOre: source.unitPriceOre, discountBasisPoints: source.discountBasisPoints)
            let newNet = try Money.lineTotal(quantity: previous + quantity, unitPriceOre: source.unitPriceOre, discountBasisPoints: source.discountBasisPoints)
            let oldTax = try Money.tax(onNet: oldNet, percent: source.taxCode.ratePercent)
            let newTax = try Money.tax(onNet: newNet, percent: source.taxCode.ratePercent)
            var line = source; line.quantity = quantity; line.settledTotalOre = newNet - oldNet; line.settledTaxOre = newTax - oldTax
            lines.append(line)
        }
        guard !lines.isEmpty else { throw LedgerError("Velg minst én linje med positivt antall.") }
        let total = try Money.sum(lines.map(\.grossTotalOre))
        let previousTotal = try Money.sum(state.documents.filter { $0.originalInvoiceID == invoiceID }.map(\.totalOre))
        guard total > 0, try Money.sum([previousTotal, total]) <= original.totalOre else { throw LedgerError("Kreditbeløpet må være positivt og innenfor originalfakturaen.") }
        try requireCounters(state)
        let journalID = UUID()
        let document = SalesDocument(number: state.nextDocumentNumber, kind: .creditNote, issuedOn: on, dueOn: on,
                                     deliveryDate: original.deliveryDate, deliveryPlace: original.deliveryPlace, seller: original.seller, buyer: original.buyer,
                                     lines: lines, originalInvoiceID: original.id, originalInvoiceNumber: original.number, vatRegistered: original.vatRegistered,
                                     reason: reason, reference: original.reference, note: original.note, journalID: journalID)
        let entry = try documentEntry(document, number: state.nextVoucherNumber, id: journalID)
        state.documents.append(document); state.journal.append(entry); state.nextDocumentNumber += 1; state.nextVoucherNumber += 1
        return document
    }
    /// Authoritative, date-aware receivable balance for one invoice
    /// (Round 5, R5-03). This is the single contract every consumer —
    /// ordinary payments, allocations, supplementary-claim interest,
    /// reskontro and BadDebtEngine — must use: issued total minus
    /// credit notes, payments, non-cash settlements, allocations and
    /// bad-debt write-offs, each counted only when effective on or
    /// before `through`. A write-off therefore reduces the settleable
    /// balance from its write-off date onward (money received later is
    /// a bad-debt recovery, never an ordinary payment), while a
    /// historical query dated before the write-off still shows the
    /// full amount then outstanding.
    public static func outstanding(invoiceID: UUID, state: LedgerState, through: String? = nil) -> Int64 {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }), through == nil || invoice.issuedOn <= through! else { return 0 }
        let credits = state.documents.filter { $0.originalInvoiceID == invoiceID && (through == nil || $0.issuedOn <= through!) }.map(\.totalOre)
        let payments = state.payments.filter {
            $0.invoiceID == invoiceID && (through == nil || $0.date <= through!) &&
                !isPaymentReversed($0, in: state, through: through)
        }.map(\.amountOre)
        let writeOffs = state.badDebtCases.filter {
            $0.invoiceID == invoiceID
                && (through == nil || ($0.writeOffDate ?? "") <= through!)
                && !BadDebtEngine.isWriteOffReversed($0, in: state, through: through)
        }.map(\.writtenOffOre)
        let settlements = NonCashSettlementEngine.activeForInvoice(invoiceID, in: state, through: through).map(\.amountOre)
        let forgiveness = ForgivenessEngine.activeForInvoice(invoiceID, in: state, through: through).map(\.amountOre)
        let unlinkedIDs = Set(state.openItemAllocationUnlinks.filter { through == nil || $0.effectiveDate <= through! }.map(\.allocationID))
        let allocations = state.openItemAllocations.filter { alloc in
            guard alloc.openItemKind == .invoice, alloc.openItemID == invoiceID,
                  !unlinkedIDs.contains(alloc.id), (through == nil || alloc.effectiveDate <= through!) else { return false }
            guard let entry = state.journal.first(where: { $0.id == alloc.source.journalID }),
                  entry.postings.indices.contains(alloc.source.postingIndex) else { return false }
            let posting = entry.postings[alloc.source.postingIndex]
            return posting.account == "1500" && posting.amountOre < 0
        }.map(\.amountOre)
        return (try? Money.sum([invoice.totalOre, -Money.sum(credits), -Money.sum(payments), -Money.sum(settlements), -Money.sum(allocations), -Money.sum(writeOffs), -Money.sum(forgiveness)])) ?? 0
    }

    public static func isPaymentReversed(_ payment: Payment, in state: LedgerState, through: String? = nil) -> Bool {
        state.journal.contains {
            $0.source == .paymentReversal && $0.sourceID == payment.id && $0.reversesID == payment.journalID &&
                (through == nil || $0.date <= through!)
        }
    }

    /// An accounting undo, on the payment's original date; it does not initiate a bank transfer.
    @discardableResult public static func reversePayment(paymentID: UUID, reason: String,
        state: inout LedgerState) throws -> JournalEntry {
        guard let payment = state.payments.first(where: { $0.id == paymentID }),
              !isPaymentReversed(payment, in: state),
              let original = state.journal.first(where: { $0.id == payment.journalID && $0.source == .payment }),
              !reason.trimmed.isEmpty else { throw LedgerError("Betalingen kan ikke angres. Kontroller at den ikke allerede er angret.") }
        guard payment.amountOre == 0 || !state.supplementaryClaims.contains(where: {
            $0.side == .sale && $0.obligationID == payment.invoiceID && $0.kind == .lateInterest &&
            !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") > payment.date
        }) else { throw LedgerError("Tilbakefør først rentekrav som bygger på denne betalingen.") }
        try requireDate(payment.date, state: state)
        try requireCounters(state)
        var candidate = state
        let reversal = try reversed(original, number: candidate.nextVoucherNumber, on: payment.date,
                                    reason: reason.trimmed, source: .paymentReversal)
        candidate.journal.append(reversal)
        candidate.nextVoucherNumber += 1
        try validate(candidate)
        state = candidate
        return reversal
    }

    /// Corrections preserve the issued invoice, fully credit it, and create an editable replacement.
    /// Existing credits or active payments must be handled explicitly before this complete correction.
    @discardableResult public static func prepareInvoiceCorrection(invoiceID: UUID, on date: String,
        reason: String, state: inout LedgerState) throws -> InvoiceDraft {
        guard let original = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }),
              !state.documents.contains(where: { $0.originalInvoiceID == invoiceID }),
              state.payments.filter({ $0.invoiceID == invoiceID }).allSatisfy({ isPaymentReversed($0, in: state) }) else {
            throw LedgerError("Angre aktive betalinger først. En delvis kreditert faktura må korrigeres med kreditnota.")
        }
        try requireDate(original.issuedOn, state: state)
        var candidate = state
        _ = try creditInvoice(invoiceID: invoiceID, quantities: Dictionary(uniqueKeysWithValues: original.lines.map { ($0.id, $0.quantity) }),
                              on: date, reason: reason, state: &candidate)
        var draft = InvoiceDraft()
        draft.customerID = original.buyer.id
        draft.invoiceDate = date
        draft.deliveryDate = original.deliveryDate
        draft.deliveryPlace = original.deliveryPlace
        draft.dueDate = DateOnly.addDays(14, to: date)
        draft.reference = original.reference
        draft.note = original.note
        draft.pdfTemplate=original.pdfTemplate;draft.pdfLanguage=original.pdfLanguage
        draft.attachmentPaths = original.attachmentPaths
        draft.lines = original.lines.map { originalLine in
            var line = originalLine; line.id = UUID(); return line
        }
        try saveDraft(draft, state: &candidate)
        try validate(candidate)
        guard let savedDraft = candidate.drafts.first(where: { $0.id == draft.id }) else {
            throw LedgerError("Kunne ikke finne det lagrede fakturautkastet.")
        }
        state = candidate
        return savedDraft
    }

    private static func validateActivePayments(for invoice: SalesDocument, state: LedgerState) throws {
        var events: [(date: String, number: Int, amount: Int64, payment: Bool)] = []
        for credit in state.documents where credit.originalInvoiceID == invoice.id {
            guard let entry = state.journal.first(where: { $0.id == credit.journalID }) else { continue }
            events.append((credit.issuedOn, entry.number, credit.totalOre, false))
        }
        for payment in state.payments where payment.invoiceID == invoice.id && payment.amountOre != 0 && !isPaymentReversed(payment, in: state) {
            guard let entry = state.journal.first(where: { $0.id == payment.journalID }) else { continue }
            events.append((payment.date, entry.number, payment.amountOre, true))
        }
        // Round 6 (R6-01/F-01): bad-debt write-offs are timeline
        // settlement events too. Round 5 did not include them here, so
        // a state whose write-off over-closed the receivable (a later
        // payment plus a backdated write-off) passed validation and
        // persisted through LocalRepository.commit. A write-off is
        // replayed in date/voucher order below with the same balance
        // guard as a payment: it may never exceed the balance open at
        // its point in the timeline.
        var writeOffEvents: [(date: String, number: Int, amount: Int64)] = []
        for badCase in state.badDebtCases where badCase.invoiceID == invoice.id && badCase.writtenOffOre > 0 {
            guard let journalID = badCase.writeOffJournalID,
                  let entry = state.journal.first(where: { $0.id == journalID }) else { continue }
            writeOffEvents.append((badCase.writeOffDate ?? entry.date, entry.number, badCase.writtenOffOre))
            if let revJournalID = badCase.writeOffReversalJournalID,
               let revEntry = state.journal.first(where: { $0.id == revJournalID && $0.source == .badDebtWriteOff && $0.sourceID == badCase.id && $0.reversesID == journalID }) {
                writeOffEvents.append((badCase.writeOffReversedOn ?? revEntry.date, revEntry.number, -badCase.writtenOffOre))
            }
        }
        for settlement in state.nonCashSettlements where settlement.invoiceID == invoice.id {
            guard let original = state.journal.first(where: { $0.id == settlement.journalID }) else { continue }
            events.append((settlement.date, original.number, settlement.amountOre, true))
            if let reversal = state.journal.first(where: { $0.source == .nonCashSettlementReversal && $0.reversesID == settlement.journalID }) {
                events.append((reversal.date, reversal.number, -settlement.amountOre, false))
            }
        }
        for waiver in state.debtForgiveness where waiver.invoiceID == invoice.id {
            guard let original = state.journal.first(where: { $0.id == waiver.journalID }) else { continue }
            events.append((waiver.date, original.number, waiver.amountOre, true))
            if let reversal = state.journal.first(where: { $0.source == .debtForgivenessReversal && $0.reversesID == waiver.journalID }) {
                events.append((reversal.date, reversal.number, -waiver.amountOre, false))
            }
        }
        events.sort { $0.date == $1.date ? $0.number < $1.number : $0.date < $1.date }
        var balance = invoice.totalOre
        for event in events {
            if event.payment {
                guard event.amount > 0 ? balance >= event.amount : (balance < 0 && event.amount >= balance) else {
                    throw LedgerError("Angre den tilhørende tilbakebetalingen først. Betalinger og refusjoner må fortsatt stemme med fakturasaldoen.")
                }
            }
            balance = try Money.sum([balance, try Money.negate(event.amount)])
        }
        // Replay *all* principal reductions together. Previously only the
        // write-off was checked against the combined balance; a later
        // payment, waiver or offset could silently over-close the receivable.
        // LINK_EXISTING has no journal of its own and must also participate.
        // Existing credit notes may create a refundable credit balance, so a
        // credit is not itself rejected merely because the balance goes below
        // zero. Payments/refunds still follow the existing signed-balance rule.
        let allocations = state.openItemAllocations.filter { $0.openItemKind == .invoice && $0.openItemID == invoice.id }
        if !writeOffEvents.isEmpty || !allocations.isEmpty {
            var combined: [(date: String, number: Int, amount: Int64, payment: Bool, writeOff: Bool)] =
                events.map { (date: $0.date, number: $0.number, amount: $0.amount, payment: $0.payment, writeOff: false) }
            combined.append(contentsOf: writeOffEvents.map { (date: $0.date, number: $0.number, amount: $0.amount, payment: false, writeOff: true) })
            combined.sort { $0.date == $1.date ? $0.number < $1.number : $0.date < $1.date }
            var unlinks: [UUID: OpenItemAllocationUnlink] = [:]
            for unlink in state.openItemAllocationUnlinks {
                guard unlinks[unlink.allocationID] == nil else { throw LedgerError("Duplisert fjerning av fordeling.") }
                unlinks[unlink.allocationID] = unlink
            }
            let days = Set(combined.map(\.date) + allocations.map(\.effectiveDate) + allocations.compactMap { unlinks[$0.id]?.effectiveDate }).sorted()
            var running = invoice.totalOre
            for day in days {
                // Legacy unsequenced unlinks of earlier-day allocations apply at start of day.
                for alloc in allocations where alloc.effectiveDate < day && unlinks[alloc.id]?.effectiveDate == day && unlinks[alloc.id]?.settlementSequence == nil {
                    running = try Money.sum([running, alloc.amountOre])
                }
                // Legacy unsequenced allocations active on `day` apply before journal-backed events.
                for alloc in allocations where alloc.effectiveDate == day && unlinks[alloc.id]?.effectiveDate != day && alloc.settlementSequence == nil {
                    guard running >= alloc.amountOre else { throw LedgerError("Fordeling og andre oppgjør overstiger fordringens saldo.") }
                    running = try Money.sum([running, try Money.negate(alloc.amountOre)])
                }
                // Conservative check for legacy unsequenced same-day link+unlink when other reducing events occur on the same day.
                let legacySameDayLinkUnlinks = allocations.filter {
                    $0.effectiveDate == day && unlinks[$0.id]?.effectiveDate == day && ($0.settlementSequence == nil || unlinks[$0.id]?.settlementSequence == nil)
                }
                let dayEvents = combined.filter { $0.date == day }
                if !legacySameDayLinkUnlinks.isEmpty {
                    let positiveReductions = Money.safeSum(dayEvents.filter { $0.amount > 0 }.map(\.amount))
                    let unseqTotal = Money.safeSum(legacySameDayLinkUnlinks.map(\.amountOre))
                    if positiveReductions > 0 && running < Money.safeSum([positiveReductions, unseqTotal]) {
                        throw LedgerError("Krever manuell avklaring: tvetydig rekkefølge mellom usekvensert fordeling/avkobling og annet oppgjør på samme dato (\(day)).")
                    }
                }
                // Replay journal-backed events and sequenced allocations/unlinks in deterministic (voucherAnchor, subSequence) order (ROUND2-5 / CLOSURE-02).
                enum StepKind { case journal(payment: Bool, writeOff: Bool), allocation, unlink }
                var steps: [(anchor: Int, subSeq: Int, amount: Int64, kind: StepKind)] = dayEvents.map {
                    (anchor: $0.number, subSeq: 0, amount: $0.amount, kind: .journal(payment: $0.payment, writeOff: $0.writeOff))
                }
                for alloc in allocations where alloc.effectiveDate == day && alloc.settlementSequence != nil {
                    if unlinks[alloc.id]?.effectiveDate == day && unlinks[alloc.id]?.settlementSequence == nil {
                        continue
                    }
                    steps.append((anchor: alloc.anchoredVoucherNumber ?? Int.max, subSeq: alloc.settlementSequence!, amount: alloc.amountOre, kind: .allocation))
                }
                for alloc in allocations {
                    if let unlink = unlinks[alloc.id], unlink.effectiveDate == day, let seq = unlink.settlementSequence {
                        if alloc.effectiveDate == day && alloc.settlementSequence == nil {
                            continue
                        }
                        steps.append((anchor: unlink.anchoredVoucherNumber ?? Int.max, subSeq: seq, amount: -alloc.amountOre, kind: .unlink))
                    }
                }
                steps.sort { $0.anchor == $1.anchor ? $0.subSeq < $1.subSeq : $0.anchor < $1.anchor }
                for step in steps {
                    switch step.kind {
                    case .allocation:
                        guard running >= step.amount else {
                            throw LedgerError("Fordeling og andre oppgjør overstiger fordringens saldo.")
                        }
                    case .unlink:
                        break
                    case .journal(let isPayment, let isWriteOff):
                        if isWriteOff {
                            if step.amount > 0 {
                                guard running >= step.amount else {
                                    throw LedgerError("Tapsføring og andre oppgjør overstiger fordringens saldo.")
                                }
                            }
                        } else if isPayment {
                            guard step.amount > 0 ? running >= step.amount : (running < 0 && step.amount >= running) else {
                                throw LedgerError("Betaling, ettergivelse eller annet oppgjør overstiger fordringens saldo.")
                            }
                        }
                    }
                    running = try Money.sum([running, try Money.negate(step.amount)])
                }
            }
        }
    }
    @discardableResult public static func recordPayment(invoiceID: UUID, on: String, amountOre: Int64, account: String,
        reference: String = "", claimAllocations: [ClaimAllocation] = [], state: inout LedgerState) throws -> Payment {
        guard let invoice = state.documents.first(where: { $0.id == invoiceID && $0.kind == .invoice }) else { throw LedgerError("Velg en originalfaktura.") }
        try requireDate(on, state: state); try requirePaymentAccount(account, state: state)
        guard on >= invoice.issuedOn, amountOre != Int64.min else { throw LedgerError("Oppgi et betalingsbeløp og en dato som ikke er før fakturaen.") }
        let claimOre = try SupplementaryClaimEngine.validatedAllocationTotal(claimAllocations,
            side: .sale, obligationID: invoiceID, on: on, state: state)
        guard amountOre == 0 || !state.supplementaryClaims.contains(where: {
            $0.side == .sale && $0.obligationID == invoiceID && $0.kind == .lateInterest &&
            !SupplementaryClaimEngine.isReversed($0, state: state) && ($0.interestThrough ?? "") > on
        }) else { throw LedgerError("Tilbakefør først rentekrav som bygger på saldoen på denne datoen.") }
        guard amountOre != 0 || claimOre > 0, amountOre >= 0 || claimOre == 0 else {
            throw LedgerError("Fordel innbetalingen på hovedstol og tilleggskrav.")
        }
        let balance = outstanding(invoiceID: invoiceID, state: state)
        guard amountOre == 0 || (amountOre > 0 ? (balance > 0 && amountOre <= balance) : (balance < 0 && amountOre >= balance)) else { throw LedgerError("Betalingen må være innenfor utestående beløp. Refusjon krever et tilgodebeløp etter kreditnota.") }
        // No backdated refund may precede the credit or payment that created the credit balance.
        let datedBalance = outstanding(invoiceID: invoiceID, state: state, through: on)
        guard amountOre == 0 || (amountOre > 0 ? (datedBalance >= amountOre) : (datedBalance <= amountOre)) else { throw LedgerError("På valgt dato er det ikke grunnlag for dette betalingsbeløpet.") }
        try requireCounters(state)
        let id = UUID(), journalID = UUID()
        let payment = Payment(id: id, invoiceID: invoiceID, date: on, amountOre: amountOre, account: account,
                              reference: reference, journalID: journalID, claimAllocations: claimAllocations)
        let bankAmount = try Money.sum([amountOre, claimOre])
        let entry = JournalEntry(id: journalID, number: state.nextVoucherNumber, date: on, memo: "\(bankAmount > 0 ? "Betaling" : "Refusjon") faktura \(invoice.number)", reference: reference,
                                 postings: [Posting(account: account, amountOre: bankAmount), Posting(account: "1500", amountOre: -bankAmount)], source: .payment, sourceID: id)
        state.payments.append(payment); state.journal.append(entry); state.nextVoucherNumber += 1; return payment
    }

    @discardableResult public static func attributePosting(
        source: PostingReference,
        counterpartyID: UUID,
        sourceReference: String = "",
        eventType: String = "receipt",
        provenance: String = "userVerified",
        evidencePaths: [String],
        verified: Bool = true,
        state: inout LedgerState
    ) throws -> PostingAttribution {
        guard let entry = state.journal.first(where: { $0.id == source.journalID }),
              entry.postings.indices.contains(source.postingIndex),
              !state.journal.contains(where: { $0.reversesID == entry.id }),
              !evidencePaths.isEmpty else {
            throw LedgerError("Kildeposteringen eller bilagsdokumentasjonen er ugyldig.")
        }
        for path in evidencePaths { try validateAttachmentPath(path) }
        let posting = entry.postings[source.postingIndex]
        guard ["1500", "2400"].contains(posting.account) else {
            throw LedgerError("Posteringen tilhører ikke riktig reskontrokonto.")
        }
        if posting.account == "1500" {
            guard state.customers.contains(where: { $0.id == counterpartyID }) else {
                throw LedgerError("Kunden finnes ikke.")
            }
        } else {
            guard state.suppliers.contains(where: { $0.id == counterpartyID }) else {
                throw LedgerError("Leverandøren finnes ikke.")
            }
        }
        if let existing = state.postingAttributions.first(where: {
            $0.source == source && $0.counterpartyID == counterpartyID && $0.verified == verified
        }) {
            return existing
        }
        guard !state.postingAttributions.contains(where: { $0.source == source && $0.verified && $0.counterpartyID != counterpartyID }) else {
            throw LedgerError("Kildeposteringen er allerede tilknyttet en annen motpart.")
        }
        guard !state.openItemAllocations.contains(where: { $0.source == source && $0.counterpartyID != counterpartyID }) else {
            throw LedgerError("Kildeposteringen har allerede en fordeling til en annen motpart.")
        }
        let attribution = PostingAttribution(
            companyOrganizationNumber: state.company.organizationNumber,
            source: source,
            counterpartyID: counterpartyID,
            sourceReference: sourceReference.isEmpty ? entry.reference : sourceReference,
            eventType: eventType,
            provenance: provenance,
            evidencePaths: evidencePaths,
            verified: verified
        )
        var candidate = state
        candidate.postingAttributions.append(attribution)
        try validate(candidate)
        state = candidate
        return attribution
    }

    @discardableResult public static func allocateExistingPosting(
        id: UUID = UUID(),
        idempotencyKey: UUID,
        targetKind: AllocationOpenItemKind,
        targetID: UUID,
        source: PostingReference,
        amountOre: Int64,
        effectiveDate: String,
        evidencePaths: [String] = [],
        state: inout LedgerState
    ) throws -> OpenItemAllocation {
        if let existing = state.openItemAllocations.first(where: { $0.idempotencyKey == idempotencyKey }) {
            guard existing.openItemKind == targetKind,
                  existing.openItemID == targetID,
                  existing.source == source,
                  existing.amountOre == amountOre,
                  existing.effectiveDate == effectiveDate else {
                throw LedgerError("Idempotensnøkkelen er allerede brukt for en annen fordeling.")
            }
            return existing
        }
        guard amountOre > 0 else {
            throw LedgerError("Allokeringsbeløpet må være større enn 0.")
        }
        guard DateOnly.isValid(effectiveDate) else {
            throw LedgerError("Ugyldig dato.")
        }
        try VATEngine.requireOpen(date: effectiveDate, state: state)

        let assessment = try AllocationEligibilityValidator.assess(
            source: source,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: targetKind,
            targetID: targetID,
            effectiveDate: effectiveDate,
            state: state
        )
        guard assessment.status == .eligible, let availableOre = assessment.availableOre else {
            throw LedgerError("Kildeposteringen kan ikke allokeres. Krever manuell avklaring.")
        }
        guard amountOre <= availableOre else {
            throw LedgerError("Allokeringsbeløpet overstiger tilgjengelig beløp på kildeposteringen.")
        }

        let counterpartyID: UUID
        let targetOutstandingOre: Int64
        switch targetKind {
        case .invoice:
            guard let invoice = state.documents.first(where: { $0.id == targetID && $0.kind == .invoice }) else {
                throw LedgerError("Fakturaen finnes ikke.")
            }
            counterpartyID = invoice.buyer.id
            targetOutstandingOre = outstanding(invoiceID: targetID, state: state, through: effectiveDate)
        case .purchase:
            guard let purchase = state.purchases.first(where: { $0.id == targetID }) else {
                throw LedgerError("Kjøpet finnes ikke.")
            }
            guard let supplier = state.suppliers.first(where: {
                !purchase.supplierOrganizationNumber.isEmpty &&
                $0.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber)
            }) ?? state.suppliers.first(where: { $0.name == purchase.supplierName }) else {
                throw LedgerError("Leverandøren finnes ikke.")
            }
            counterpartyID = supplier.id
            targetOutstandingOre = PurchaseEngine.outstanding(purchaseID: targetID, in: state, through: effectiveDate)
        case .saleClaim, .purchaseClaim:
            throw LedgerError("Fordeling til tilleggskrav støttes ikke.")
        }

        guard amountOre <= targetOutstandingOre else {
            throw LedgerError("Allokeringsbeløpet overstiger gjenstående beløp på bilaget.")
        }

        let effectiveEvidence: [String]
        if !evidencePaths.isEmpty {
            effectiveEvidence = evidencePaths
        } else if let attr = state.postingAttributions.first(where: { $0.source == source && $0.verified }) {
            effectiveEvidence = attr.evidencePaths
        } else {
            effectiveEvidence = []
        }
        guard !effectiveEvidence.isEmpty else {
            throw LedgerError("Allokeringen krever bilagsdokumentasjon.")
        }
        for path in effectiveEvidence { try validateAttachmentPath(path) }

        let seq = max(1, state.nextSettlementSequence)
        let anchor = max(0, state.nextVoucherNumber - 1)
        let allocation = OpenItemAllocation(
            id: id,
            idempotencyKey: idempotencyKey,
            companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: targetKind,
            openItemID: targetID,
            source: source,
            amountOre: amountOre,
            effectiveDate: effectiveDate,
            counterpartyID: counterpartyID,
            evidencePaths: effectiveEvidence,
            settlementSequence: seq,
            anchoredVoucherNumber: anchor
        )

        // FIX3-B (OD-FIX3-01): Date-sliced capacity evaluation across the whole timeline.
        let timelineEval = DateSlicedAllocationCapacityEvaluator.evaluate(
            candidate: allocation,
            state: state
        )
        guard timelineEval.isValid, timelineEval.conflict == nil else {
            throw LedgerError(timelineEval.conflict!.reason)
        }

        var candidate = state
        candidate.nextSettlementSequence = seq + 1
        candidate.openItemAllocations.append(allocation)
        try validate(candidate)
        state = candidate
        return allocation
    }

    @discardableResult public static func unlinkAllocation(
        id: UUID = UUID(),
        allocationID: UUID,
        effectiveDate: String,
        reason: String,
        evidencePaths: [String] = [],
        state: inout LedgerState
    ) throws -> OpenItemAllocationUnlink {
        guard let allocation = state.openItemAllocations.first(where: { $0.id == allocationID }) else {
            throw LedgerError("Fordelingen ble ikke funnet.")
        }
        guard !state.openItemAllocationUnlinks.contains(where: { $0.allocationID == allocationID }) else {
            throw LedgerError("Fordelingen er allerede koblet fra.")
        }
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LedgerError("Begrunnelse for å fjerne fordelingen er påkrevd.")
        }
        guard DateOnly.isValid(effectiveDate) else {
            throw LedgerError("Ugyldig dato.")
        }
        guard effectiveDate >= allocation.effectiveDate else {
            throw LedgerError("Avkoblingsdato kan ikke være tidligere enn fordelingsdatoen.")
        }
        try VATEngine.requireOpen(date: effectiveDate, state: state)
        for path in evidencePaths { try validateAttachmentPath(path) }

        let seq = max(1, state.nextSettlementSequence)
        let anchor = max(0, state.nextVoucherNumber - 1)
        let unlink = OpenItemAllocationUnlink(
            id: id,
            allocationID: allocationID,
            effectiveDate: effectiveDate,
            reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
            evidencePaths: evidencePaths,
            companyOrganizationNumber: state.company.organizationNumber,
            settlementSequence: seq,
            anchoredVoucherNumber: anchor
        )

        var candidate = state
        candidate.nextSettlementSequence = seq + 1
        candidate.openItemAllocationUnlinks.append(unlink)
        try validate(candidate)
        state = candidate
        return unlink
    }
    @discardableResult public static func postManual(_ input: ManualInput, state: inout LedgerState) throws -> JournalEntry {
        try requireDate(input.date, state: state); try requirePaymentAccount(input.paymentAccount, state: state)
        guard input.amountOre > 0, !input.memo.trimmed.isEmpty else { throw LedgerError("Oppgi beskrivelse og et positivt bruttobeløp.") }
        for path in input.attachmentPaths { try validateAttachmentPath(path) }
        var postings: [Posting] = [], vat: [VATBreakdown] = []
        let gross = input.amountOre
        switch input.kind {
        case .income, .expense:
            let output = input.kind == .income
            guard state.accounts.contains(where: { $0.code == input.account && $0.category == (output ? .income : .expense) }) else { throw LedgerError("Velg en regnskapskonto som passer til inntekt eller kostnad.") }
            try requireTax(input.taxCode, on: input.date, output: output, state: state)
            let net = try Money.net(fromGross: gross, percent: input.taxCode.ratePercent), tax = gross - net
            let sign: Int64 = output ? -1 : 1
            postings = [Posting(account: input.account, amountOre: net * sign), Posting(account: input.paymentAccount, amountOre: -gross * sign)]
            if input.taxCode != .none {
                postings.append(Posting(account: output ? "2700" : "2710", amountOre: tax * sign))
                vat = [VATBreakdown(code: input.taxCode, baseOre: net, taxOre: output ? tax : -tax)]
            }
        case .privateWithdrawal:
            guard input.taxCode == .none else { throw LedgerError("Privatuttak støtter ikke MVA i MVP-en.") }
            postings = [Posting(account: "2060", amountOre: gross), Posting(account: input.paymentAccount, amountOre: -gross)]
        case .privateDeposit:
            guard input.taxCode == .none else { throw LedgerError("Privatinnskudd støtter ikke MVA i MVP-en.") }
            postings = [Posting(account: input.paymentAccount, amountOre: gross), Posting(account: "2055", amountOre: -gross)]
        case .transfer:
            guard input.taxCode == .none, input.account != input.paymentAccount else { throw LedgerError("Overføring krever to forskjellige betalingskontoer uten MVA.") }
            try requirePaymentAccount(input.account, state: state)
            postings = [Posting(account: input.account, amountOre: gross), Posting(account: input.paymentAccount, amountOre: -gross)]
        }
        try requireCounters(state)
        let entry = JournalEntry(number: state.nextVoucherNumber, date: input.date, memo: input.memo, reference: input.reference,
                                 postings: postings, attachmentPaths: input.attachmentPaths, vat: vat)
        try validateEntry(entry, accounts: Set(state.accounts.map(\.code)))
        state.journal.append(entry); state.nextVoucherNumber += 1; return entry
    }
    @discardableResult public static func postFreeEntry(
        date: String,
        memo: String,
        reference: String = "",
        postings: [Posting],
        attachmentPaths: [String] = [],
        vat: [VATBreakdown] = [],
        state: inout LedgerState
    ) throws -> JournalEntry {
        try requireDate(date, state: state)
        guard !memo.trimmed.isEmpty else { throw LedgerError("Bilaget må ha en beskrivelse.") }
        guard postings.count >= 2 else { throw LedgerError("Et bilag må inneholde minst to posteringslinjer.") }
        let knownAccounts = Set(state.accounts.map(\.code))
        for posting in postings {
            guard knownAccounts.contains(posting.account) else {
                throw LedgerError("Konto \(posting.account) finnes ikke i kontoplanen.")
            }
            guard posting.amountOre != Int64.min else {
                throw LedgerError("Ugyldig beløp i posteringen.")
            }
        }
        for path in attachmentPaths { try validateAttachmentPath(path) }
        var effectiveVAT = vat
        if effectiveVAT.isEmpty && state.vatSettings.registered {
            effectiveVAT = autoDeriveVATBreakdown(from: postings)
        }
        for row in effectiveVAT {
            guard row.code != .none, row.taxOre != Int64.min, row.baseOre != Int64.min else {
                throw LedgerError("Ugyldig MVA-detalj i bilag.")
            }
        }
        try requireCounters(state)
        let entry = JournalEntry(
            id: UUID(),
            number: state.nextVoucherNumber,
            date: date,
            memo: memo,
            reference: reference,
            postings: postings,
            attachmentPaths: attachmentPaths,
            source: .manual,
            sourceID: nil,
            reversesID: nil,
            vat: effectiveVAT
        )
        try validateEntry(entry, accounts: knownAccounts)
        state.journal.append(entry)
        state.nextVoucherNumber += 1
        return entry
    }
    // MARK: - Guided template validation (F-05/F-06/F-07 trusted boundary)

    /// Cash accounts in the standard chart. Cash is a payment means, never a
    /// business bank account, regardless of the `payment` flag.
    public static let cashAccountCodes: Set<String> = ["1900", "1901", "1905"]

    /// Accounts that identify as skattetrekk (payroll withholding)
    /// accounts in the standard chart (Round 3 / R3-04). From 1 January
    /// 2026 the separate skattetrekkskonto is no longer required and
    /// forskuddstrekk is paid directly to Skatteetaten, so a historical
    /// withholding account must never be silently treated as the
    /// company's operating bank.
    public static let skattetrekkAccountCodes: Set<String> = ["1930", "1950"]

    /// True when the chart account is identified as a skattetrekk
    /// account, by its standard code or by a chart name that says so.
    public static func isSkattetrekkAccount(_ account: String, state: LedgerState) -> Bool {
        if skattetrekkAccountCodes.contains(account) { return true }
        guard let chartAccount = state.accounts.first(where: { $0.code == account }) else { return false }
        return chartAccount.name.lowercased().contains("skattetrekk")
    }

    /// Authoritative bank check used at the trusted posting boundary.
    /// A guided template may use an account as its bank leg only when the
    /// account is not cash and the company has configured it as one of its
    /// bank accounts. When the company has configured no bank accounts at
    /// all, the chart's payment classification is the fallback (cash is
    /// still always rejected) — except for skattetrekk accounts, which
    /// are eligible only through explicit company configuration, never
    /// through the silent fallback (Round 3 / R3-04).
    public static func isConfiguredBankAccount(_ account: String, state: LedgerState) -> Bool {
        if cashAccountCodes.contains(account) { return false }
        let configured = state.company.effectiveBankAccounts
        if !configured.isEmpty {
            return configured.contains { $0.accountCode == account }
        }
        if isSkattetrekkAccount(account, state: state) { return false }
        guard let chartAccount = state.accounts.first(where: { $0.code == account }) else { return false }
        return chartAccount.payment
    }

    /// Context supplied by the WebApp only for template-guided free postings.
    /// Manual free postings never carry this context and are not affected.
    public struct GuidedFreeEntryContext: Equatable {
        public enum Kind: String, Equatable { case bank, inventory, depreciation }
        public var kind: Kind
        public var templateID: String
        public var bankAccount: String?
        public var assetAccount: String?
        public var changeAccount: String?
        public var countedOre: Int64?
        /// Organization number claimed by the caller, when supplied. When
        /// present it must match the active company (see validateGuidedFreeEntry).
        public var orgNumber: String?
        public init(kind: Kind, templateID: String, bankAccount: String? = nil,
                    assetAccount: String? = nil, changeAccount: String? = nil, countedOre: Int64? = nil,
                    orgNumber: String? = nil) {
            self.kind = kind
            self.templateID = templateID
            self.bankAccount = bankAccount
            self.assetAccount = assetAccount
            self.changeAccount = changeAccount
            self.countedOre = countedOre
            self.orgNumber = orgNumber
        }
    }

    /// Authoritative specification for one guided Fri postering template
    /// (M-02). This table mirrors the template registry in
    /// `WebApp/src/bookkeepingTemplates.js` — template IDs, company types,
    /// primary accounts and their documented fallbacks — and a JavaScript
    /// regression test keeps the two in sync. The trusted layer never
    /// accepts a template, account pair or posting direction that is not
    /// listed here; caller-supplied accounts are validated against the
    /// table, never trusted on their own.
    public struct GuidedTemplateSpec: Equatable {
        public enum BankSide: Equatable { case debit, credit, both }
        public var kind: GuidedFreeEntryContext.Kind
        public var companyForms: Set<BusinessForm>
        /// Bank templates: which side of the journal the bank leg is on.
        public var bankSide: BankSide?
        /// Bank templates: permitted counter accounts (primary + fallbacks).
        public var counterAccounts: Set<String>
        /// Inventory/depreciation templates: permitted asset accounts.
        public var assetAccounts: Set<String>
        /// Inventory templates: permitted change accounts.
        /// Depreciation templates: permitted expense accounts.
        public var changeAccounts: Set<String>
        public init(kind: GuidedFreeEntryContext.Kind, companyForms: Set<BusinessForm>, bankSide: BankSide? = nil,
                    counterAccounts: Set<String> = [], assetAccounts: Set<String> = [], changeAccounts: Set<String> = []) {
            self.kind = kind
            self.companyForms = companyForms
            self.bankSide = bankSide
            self.counterAccounts = counterAccounts
            self.assetAccounts = assetAccounts
            self.changeAccounts = changeAccounts
        }
    }

    public static let guidedTemplateSpecs: [String: GuidedTemplateSpec] = [
        // ENK owner templates.
        "enk-privatuttak": .init(kind: .bank, companyForms: [.enk], bankSide: .credit, counterAccounts: ["2060"]),
        "enk-innskudd-eier": .init(kind: .bank, companyForms: [.enk], bankSide: .debit, counterAccounts: ["2055", "2050"]),
        "enk-forskuddsskatt": .init(kind: .bank, companyForms: [.enk], bankSide: .credit, counterAccounts: ["2070"]),
        "enk-privat-kjop-firmakort": .init(kind: .bank, companyForms: [.enk], bankSide: .credit, counterAccounts: ["2060"]),
        "enk-privat-tilbakebetaling": .init(kind: .bank, companyForms: [.enk], bankSide: .debit, counterAccounts: ["2055", "2060"]),
        // AS owner templates.
        "as-forskuddsskatt": .init(kind: .bank, companyForms: [.asCompany], bankSide: .credit, counterAccounts: ["2540"]),
        "as-laan-fra-eier": .init(kind: .bank, companyForms: [.asCompany], bankSide: .debit, counterAccounts: ["2915"]),
        "as-tilbakebetaling-eierlaan": .init(kind: .bank, companyForms: [.asCompany], bankSide: .credit, counterAccounts: ["2915"]),
        "as-privat-firmakort-aksjonaer": .init(kind: .bank, companyForms: [.asCompany], bankSide: .credit, counterAccounts: ["1574", "1570"]),
        "as-aksjonaer-tilbakebetaling": .init(kind: .bank, companyForms: [.asCompany], bankSide: .debit, counterAccounts: ["1574", "1570"]),
        // Bank templates for both company forms.
        "bank-uttak-kontanter": .init(kind: .bank, companyForms: [.enk, .asCompany], bankSide: .credit, counterAccounts: ["1901", "1900", "1905"]),
        "bank-innskudd-kontanter": .init(kind: .bank, companyForms: [.enk, .asCompany], bankSide: .debit, counterAccounts: ["1901", "1900", "1905"]),
        "bank-overforing-egne-kontoer": .init(kind: .bank, companyForms: [.enk, .asCompany], bankSide: .both, counterAccounts: []),
        "bank-gebyr": .init(kind: .bank, companyForms: [.enk, .asCompany], bankSide: .credit, counterAccounts: ["7770"]),
        "bank-renteinntekt": .init(kind: .bank, companyForms: [.enk, .asCompany], bankSide: .debit, counterAccounts: ["8051", "8050"]),
        "bank-rentekostnad-laan": .init(kind: .bank, companyForms: [.enk, .asCompany], bankSide: .credit, counterAccounts: ["8151", "8150"]),
        // Inventory templates: asset account + change account pairs.
        "inventory-resale": .init(kind: .inventory, companyForms: [.enk, .asCompany], assetAccounts: ["1461", "1460"], changeAccounts: ["4390", "4300"]),
        "inventory-raw-materials": .init(kind: .inventory, companyForms: [.enk, .asCompany], assetAccounts: ["1401", "1400"], changeAccounts: ["4090", "4000"]),
        // Depreciation templates: asset account + expense account pairs.
        "depreciation-inventar": .init(kind: .depreciation, companyForms: [.enk, .asCompany], assetAccounts: ["1250"], changeAccounts: ["6017"]),
        "depreciation-machinery": .init(kind: .depreciation, companyForms: [.enk, .asCompany], assetAccounts: ["1200"], changeAccounts: ["6010"]),
    ]

    /// Returns the authoritative specification for a guided template, or nil
    /// when the template is not approved for guided posting, or not approved
    /// for the requested kind (M-01/M-02).
    public static func guidedTemplateSpec(kind: GuidedFreeEntryContext.Kind, templateID: String) -> GuidedTemplateSpec? {
        guard let spec = guidedTemplateSpecs[templateID], spec.kind == kind else { return nil }
        return spec
    }

    /// Booked balance of one account as of a date, from the authoritative
    /// ledger state — the same saldobalanse oracle the bridge exposes to the
    /// WebApp through `getAccountBalance`.
    public static func bookedBalanceOre(account: String, date: String, state: LedgerState) -> Int64 {
        let year = Int(date.prefix(4)) ?? Calendar.current.component(.year, from: Date())
        let saldo = ReportingEngine.generateSaldobalanse(state: state, year: year, cutoffDate: date, includeEmptyAccounts: true)
        return saldo.rows.first(where: { $0.accountCode == account })?.utgaendeBalanseOre ?? 0
    }

    private static func postingsMatch(_ actual: [Posting], _ expected: [Posting]) -> Bool {
        guard actual.count == expected.count else { return false }
        var remaining = actual
        for posting in expected {
            guard let index = remaining.firstIndex(of: posting) else { return false }
            remaining.remove(at: index)
        }
        return remaining.isEmpty
    }

    /// Revalidates a template-guided free posting against the authoritative
    /// ledger state inside the repository commit, so a stale React preview,
    /// a raced balance response or a hand-crafted bridge request cannot post
    /// amounts the current ledger does not support. Throws `LedgerError`
    /// before any state is mutated when the guided data does not hold.
    public static func validateGuidedFreeEntry(_ guided: GuidedFreeEntryContext, date: String, postings: [Posting], state: LedgerState) throws {
        // M-02: the template must be on the authoritative whitelist, the kind
        // must match the template, and the template must be approved for the
        // active company's business form. Caller-supplied accounts are
        // validated against that specification, never trusted on their own.
        guard let spec = guidedTemplateSpec(kind: guided.kind, templateID: guided.templateID) else {
            throw LedgerError("Malen «\(guided.templateID)» er ikke godkjent for guidet bokføring av denne typen.")
        }
        guard spec.companyForms.contains(state.company.selectedBusinessForm) else {
            throw LedgerError("Malen «\(guided.templateID)» kan ikke brukes for denne selskapsformen.")
        }
        // Company identity: when the request carries an organization number
        // it must be the active company's number (digits compared, so
        // spacing/grouping differences do not matter).
        if let claimedRaw = guided.orgNumber, !claimedRaw.trimmingCharacters(in: .whitespaces).isEmpty {
            let claimed = claimedRaw.filter { $0.isNumber }
            let actual = state.company.organizationNumber.filter { $0.isNumber }
            guard !claimed.isEmpty, claimed == actual else {
                throw LedgerError("Organisasjonsnummeret i malen samsvarer ikke med det aktive foretaket.")
            }
        }
        switch guided.kind {
        case .bank:
            try validateGuidedBank(guided, spec: spec, date: date, postings: postings, state: state)
        case .inventory:
            guard let asset = guided.assetAccount, let change = guided.changeAccount, let counted = guided.countedOre else {
                throw LedgerError("Malen mangler lagerkonto, endringskonto eller telt verdi.")
            }
            guard spec.assetAccounts.contains(asset), spec.changeAccounts.contains(change) else {
                throw LedgerError("Kontoene \(asset)/\(change) er ikke et godkjent kontopar for malen «\(guided.templateID)».")
            }
            try validateInventoryModel(templateID: guided.templateID, asset: asset, change: change, date: date, state: state)
            let booked = bookedBalanceOre(account: asset, date: date, state: state)
            let diff = counted - booked
            guard diff != 0 else {
                throw LedgerError("Ingen beholdningsendring å bokføre (differanse er 0 kr).")
            }
            let expected = diff > 0
                ? [Posting(account: asset, amountOre: diff), Posting(account: change, amountOre: -diff)]
                : [Posting(account: change, amountOre: -diff), Posting(account: asset, amountOre: diff)]
            guard postingsMatch(postings, expected) else {
                throw LedgerError("Beholdningsjusteringen samsvarer ikke med bokført saldo per \(date). Hent saldo på nytt og prøv igjen.")
            }
        case .depreciation:
            guard let asset = guided.assetAccount, let expense = guided.changeAccount else {
                throw LedgerError("Malen mangler driftsmiddelkonto eller avskrivningskonto.")
            }
            guard spec.assetAccounts.contains(asset), spec.changeAccounts.contains(expense) else {
                throw LedgerError("Kontoene \(asset)/\(expense) er ikke et godkjent kontopar for malen «\(guided.templateID)».")
            }
            // A bank or cash account can never be the depreciated asset,
            // even when it carries a positive balance (M-02).
            guard !cashAccountCodes.contains(asset), !isConfiguredBankAccount(asset, state: state) else {
                throw LedgerError("Konto \(asset) er en bank- eller kontantkonto og kan ikke avskrives.")
            }
            let amount = postings.filter { $0.account == expense }.reduce(Int64(0)) { $0 + $1.amountOre }
            guard amount > 0 else {
                throw LedgerError("Avskrivningsbeløpet må være større enn 0 kr.")
            }
            let booked = bookedBalanceOre(account: asset, date: date, state: state)
            guard booked > 0 else {
                throw LedgerError("Eiendelen er allerede fullt avskrevet (bokført restverdi er 0 kr).")
            }
            guard amount <= booked else {
                throw LedgerError("Avskrivningsbeløpet kan ikke overstige bokført restverdi per \(date).")
            }
            let expected = [Posting(account: expense, amountOre: amount), Posting(account: asset, amountOre: -amount)]
            guard postingsMatch(postings, expected) else {
                throw LedgerError("Avskrivningen samsvarer ikke med driftsmiddel- og avskrivningskontoen i malen.")
            }
        }
    }

    /// Bank-kind guided validation (M-02): the bank account must be one of
    /// the company's configured bank accounts, the postings must be exactly
    /// the template's bank leg plus one approved counter leg (or, for a
    /// transfer between own accounts, two different configured bank
    /// accounts), and the bank leg must sit on the side the template
    /// specifies, for the same amount as the counter leg.
    private static func validateGuidedBank(_ guided: GuidedFreeEntryContext, spec: GuidedTemplateSpec, date: String, postings: [Posting], state: LedgerState) throws {
        guard let bank = guided.bankAccount, !bank.isEmpty else {
            throw LedgerError("Malen mangler bankkonto.")
        }
        guard isConfiguredBankAccount(bank, state: state) else {
            throw LedgerError("Konto \(bank) er ikke en gyldig bankkonto for foretaket. Kontantkontoer kan ikke brukes som bank i en mal.")
        }
        guard let side = spec.bankSide else {
            throw LedgerError("Malen «\(guided.templateID)» har ingen godkjent bankside.")
        }
        if side == .both {
            // Transfer between the company's own bank accounts: exactly two
            // postings on two different configured bank accounts moving the
            // same amount in opposite directions.
            let accounts = postings.map(\.account)
            guard postings.count == 2, accounts.contains(bank), Set(accounts).count == 2,
                  accounts.allSatisfy({ isConfiguredBankAccount($0, state: state) }),
                  postings[0].amountOre != 0, postings[0].amountOre == -postings[1].amountOre else {
                throw LedgerError("Overføringen må skje mellom to ulike bankkontoer for foretaket, med samme beløp i begge retninger.")
            }
            return
        }
        guard postings.count == 2,
              let bankPosting = postings.first(where: { $0.account == bank }),
              let counterPosting = postings.first(where: { $0.account != bank }) else {
            throw LedgerError("Malen må ha nøyaktig én bankpostering og én motpostering.")
        }
        guard spec.counterAccounts.contains(counterPosting.account) else {
            throw LedgerError("Motkontoen \(counterPosting.account) er ikke godkjent for malen «\(guided.templateID)».")
        }
        guard bankPosting.amountOre != 0, counterPosting.amountOre == -bankPosting.amountOre,
              (bankPosting.amountOre > 0) == (side == .debit) else {
            throw LedgerError("Posteringen har feil retning eller beløp for malen «\(guided.templateID)».")
        }
        try validateRepaymentBalance(templateID: guided.templateID, counter: counterPosting, date: date, state: state)
    }

    /// Balance cap for repayment templates (R4-A.4). A guided repayment
    /// may only settle a balance that actually exists on the counter
    /// account at the posting date, computed from the authoritative
    /// ledger inside the commit — Work's Round 3 probes showed both AS
    /// repayment templates accepting 100 kr against a zero balance,
    /// silently manufacturing a receivable or a liability. Partial
    /// repayments up to the eligible balance remain allowed; the balance
    /// is date-specific, so backdated and repeated repayments are capped
    /// by what was outstanding at that date. Saldobalanse balances are
    /// debit-positive: a liability (2915) therefore shows as a negative
    /// balance, a receivable (1574/1570/2060) as a positive one.
    private static func validateRepaymentBalance(templateID: String, counter: Posting, date: String, state: LedgerState) throws {
        switch templateID {
        case "as-tilbakebetaling-eierlaan":
            // Counter leg debits the owner-loan liability: the eligible
            // amount is the outstanding credit balance at the date.
            let eligible = -bookedBalanceOre(account: counter.account, date: date, state: state)
            guard eligible > 0 else {
                throw LedgerError("Konto \(counter.account) har ingen utestående eiergjeld per \(date). Tilbakebetaling forutsetter en reell gjeld; et nytt lån eller utlegg må bokføres med riktig mal.")
            }
            guard counter.amountOre <= eligible else {
                throw LedgerError("Tilbakebetalingen overstiger utestående eiergjeld per \(date).")
            }
        case "as-aksjonaer-tilbakebetaling":
            // Counter leg credits the shareholder receivable: the eligible
            // amount is the outstanding debit balance at the date.
            let eligible = bookedBalanceOre(account: counter.account, date: date, state: state)
            guard eligible > 0 else {
                throw LedgerError("Konto \(counter.account) har ingen utestående fordring på aksjonæren per \(date). Tilbakebetaling forutsetter en reell fordring.")
            }
            guard -counter.amountOre <= eligible else {
                throw LedgerError("Tilbakebetalingen overstiger utestående fordring per \(date).")
            }
        case "enk-privat-tilbakebetaling":
            // Only the 2060 variant settles a balance (the owner's prior
            // withdrawals, a debit balance). The 2055 variant records a
            // contribution settlement against equity and has no balance
            // to cap against.
            guard counter.account == "2060" else { return }
            let eligible = bookedBalanceOre(account: counter.account, date: date, state: state)
            guard eligible > 0 else {
                throw LedgerError("Konto 2060 har ingen utestående privatuttak per \(date) å gjøre opp.")
            }
            guard -counter.amountOre <= eligible else {
                throw LedgerError("Tilbakebetalingen overstiger utestående privatuttak per \(date).")
            }
        default:
            return
        }
    }

    /// Inventory model consistency (R4-A.5). The two supported models
    /// for one inventory flow are mutually exclusive:
    /// - Capitalized (beholdningsmodellen): purchases are debited to the
    ///   stock account; counted differences go to the consumption/change
    ///   account (4390 resale, 4090 raw materials).
    /// - Direct expense: purchases are debited to the purchase expense
    ///   account (4300 resale, 4000 raw materials); counted differences
    ///   adjust that same expense account.
    /// The model is derived from the ledger's own evidence up to the
    /// posting date — never from the caller's claim. Mixing the models
    /// for the same flow is rejected with an explicit error; historical
    /// entries are never converted. When the ledger shows no purchase
    /// evidence either way (for example stock that only exists as an
    /// opening balance), both change accounts remain available.
    private static func validateInventoryModel(templateID: String, asset: String, change: String, date: String, state: LedgerState) throws {
        let purchaseExpense: String, consumption: String
        switch templateID {
        case "inventory-resale": purchaseExpense = "4300"; consumption = "4390"
        case "inventory-raw-materials": purchaseExpense = "4000"; consumption = "4090"
        default: return
        }
        var capitalized = false, directExpense = false
        for entry in state.journal where entry.date <= date {
            let hasPaymentCredit = entry.postings.contains { $0.amountOre < 0 && ($0.account.hasPrefix("19") || $0.account == "2400") }
            guard hasPaymentCredit else { continue }
            if entry.postings.contains(where: { $0.account == asset && $0.amountOre > 0 }) { capitalized = true }
            if entry.postings.contains(where: { $0.account == purchaseExpense && $0.amountOre > 0 }) { directExpense = true }
        }
        if capitalized && directExpense {
            throw LedgerError("Hovedboken blander allerede kapitaliserte varekjøp og direkte kostnadsførte kjøp for konto \(asset). Avklar lagermodellen før videre justeringer; ingen av modellene kan bekreftes automatisk.")
        }
        if change == purchaseExpense, capitalized {
            throw LedgerError("Lagermodellen er kapitalisering (varekjøp føres på \(asset)); beholdningsendringen må føres på \(consumption), ikke på kjøpskontoen \(purchaseExpense). Blandede lagermodeller avvises.")
        }
        if change == consumption, directExpense {
            throw LedgerError("Lagermodellen er direkte kostnadsføring (varekjøp føres på \(purchaseExpense)); beholdningsendringen må føres på \(purchaseExpense), ikke på \(consumption). Blandede lagermodeller avvises.")
        }
    }

    public static func autoDeriveVATBreakdown(from postings: [Posting]) -> [VATBreakdown] {
        var result: [VATBreakdown] = []
        let expenseOre = postings.filter { $0.account.hasPrefix("6") || $0.account.hasPrefix("7") || $0.account.hasPrefix("4") }
            .map(\.amountOre).reduce(Int64(0), +)
        let revenueOre = postings.filter { $0.account.hasPrefix("3") }
            .map { -$0.amountOre }.reduce(Int64(0), +)
        let defaultBaseOre = max(expenseOre, revenueOre)

        for p in postings {
            let amount = abs(p.amountOre)
            guard amount > 0 else { continue }
            switch p.account {
            case "2700", "2752":
                let base = defaultBaseOre > 0 ? defaultBaseOre : amount * 4
                result.append(VATBreakdown(code: .output25, baseOre: base, taxOre: amount))
            case "2703":
                let base = defaultBaseOre > 0 ? defaultBaseOre : (amount * 100) / 15
                result.append(VATBreakdown(code: .output15, baseOre: base, taxOre: amount))
            case "2702":
                let base = defaultBaseOre > 0 ? defaultBaseOre : (amount * 100) / 12
                result.append(VATBreakdown(code: .output12, baseOre: base, taxOre: amount))
            case "2710", "2711", "2712":
                let base = defaultBaseOre > 0 ? defaultBaseOre : amount * 4
                result.append(VATBreakdown(code: .input25, baseOre: base, taxOre: -amount))
            case "2713":
                let base = defaultBaseOre > 0 ? defaultBaseOre : (amount * 100) / 15
                result.append(VATBreakdown(code: .input15, baseOre: base, taxOre: -amount))
            case "2714":
                let base = defaultBaseOre > 0 ? defaultBaseOre : (amount * 100) / 12
                result.append(VATBreakdown(code: .input12, baseOre: base, taxOre: -amount))
            default:
                break
            }
        }
        return result
    }
    @discardableResult
    public static func settleMigratedOpenItem(
        itemID: UUID,
        on date: String,
        amountOre: Int64,
        paymentAccount: String,
        reference: String = "",
        state: inout LedgerState
    ) throws -> JournalEntry {
        try requireDate(date, state: state)
        try requirePaymentAccount(paymentAccount, state: state)
        guard amountOre > 0 else { throw LedgerError("Beløpet må være større enn 0.") }
        guard let index = state.migratedOpenItems.firstIndex(where: { $0.id == itemID }) else {
            throw LedgerError("Fant ikke den åpne posten.")
        }
        var item = state.migratedOpenItems[index]
        guard !item.settled else { throw LedgerError("Denne posten er allerede oppgjort.") }
        guard amountOre <= item.remainingAmountOre else {
            throw LedgerError("Beløpet kan ikke overstige restbeløpet (\(Money.format(item.remainingAmountOre))).")
        }
        let memoText: String
        let postings: [Posting]
        if item.type == .receivable {
            memoText = "Innbetaling fra \(item.partyName) – Faktura \(item.invoiceNumber.isEmpty ? "#" : item.invoiceNumber)"
            postings = [
                Posting(account: paymentAccount, amountOre: amountOre),
                Posting(account: "1500", amountOre: -amountOre)
            ]
        } else {
            memoText = "Betaling til \(item.partyName) – Faktura \(item.invoiceNumber.isEmpty ? "#" : item.invoiceNumber)"
            postings = [
                Posting(account: "2400", amountOre: amountOre),
                Posting(account: paymentAccount, amountOre: -amountOre)
            ]
        }
        let entry = JournalEntry(
            id: UUID(),
            number: state.nextVoucherNumber,
            date: date,
            memo: memoText,
            reference: reference.isEmpty ? item.invoiceNumber : reference,
            postings: postings,
            attachmentPaths: [],
            source: item.type == .receivable ? .payment : .purchasePayment,
            sourceID: item.id,
            reversesID: nil,
            vat: []
        )
        try validateEntry(entry, accounts: Set(state.accounts.map(\.code)))
        state.journal.append(entry)
        state.nextVoucherNumber += 1
        item.remainingAmountOre -= amountOre
        if item.remainingAmountOre <= 0 {
            item.settled = true
            item.settlementJournalID = entry.id
        }
        state.migratedOpenItems[index] = item
        return entry
    }
    @discardableResult public static func postExternalSale(_ input: ExternalSaleInput, state: inout LedgerState) throws -> JournalEntry {
        guard !input.platform.trimmed.isEmpty, DateOnly.isValid(input.periodStart), DateOnly.isValid(input.periodEnd),
              input.periodStart <= input.periodEnd, !input.lines.isEmpty else {
            throw LedgerError("Oppgi plattform, gyldig rapportperiode og minst én salgs- eller returlinje.")
        }
        try requireDate(input.periodEnd, state: state)
        guard state.accounts.contains(where: { $0.code == input.settlementAccount && $0.category == .asset && ($0.payment || $0.code == "1570") }) else {
            throw LedgerError("Velg bank/kasse eller oppgjørskonto 1570 for innbetalingene fra plattformen.")
        }
        guard input.feeAmountOre >= 0 else { throw LedgerError("Plattformgebyret kan ikke være negativt.") }
        if input.feeAmountOre > 0 {
            guard state.accounts.contains(where: { $0.code == input.feeAccount && $0.category == .expense }) else {
                throw LedgerError("Velg en kostnadskonto for plattformgebyret.")
            }
        }
        for path in input.attachmentPaths { try validateAttachmentPath(path) }

        var postings: [Posting] = []
        var vat: [VATBreakdown] = []
        var signedGross: [Int64] = []
        for line in input.lines {
            guard !line.description.trimmed.isEmpty, line.grossOre > 0,
                  state.accounts.contains(where: { $0.code == line.revenueAccount && $0.category == .income && $0.code.hasPrefix("3") }) else {
                throw LedgerError("Hver salgslinje må ha beskrivelse, positivt bruttobeløp og en salgskonto i klasse 3.")
            }
            try requireTax(line.taxCode, on: input.periodEnd, output: true, state: state)
            let net = try Money.net(fromGross: line.grossOre, percent: line.taxCode.ratePercent)
            let tax = line.grossOre - net
            let isCredit = line.isRefund
            let revenueAmount = isCredit ? net : try Money.negate(net)
            postings.append(Posting(account: line.revenueAccount, amountOre: revenueAmount))
            signedGross.append(isCredit ? try Money.negate(line.grossOre) : line.grossOre)
            if line.taxCode != .none {
                postings.append(Posting(account: "2700", amountOre: isCredit ? tax : try Money.negate(tax)))
                vat.append(VATBreakdown(code: line.taxCode, baseOre: isCredit ? try Money.negate(net) : net,
                                        taxOre: isCredit ? try Money.negate(tax) : tax))
            }
        }
        let grossAfterRefunds = try Money.sum(signedGross)
        let netSettlement = try Money.sum([grossAfterRefunds, try Money.negate(input.feeAmountOre)])
        postings.append(Posting(account: input.settlementAccount, amountOre: netSettlement))
        if input.feeAmountOre > 0 { postings.append(Posting(account: input.feeAccount, amountOre: input.feeAmountOre)) }

        try requireCounters(state)
        let memo = "Salg fra \(input.platform.trimmed) · \(input.periodStart)–\(input.periodEnd)"
        let entry = JournalEntry(number: state.nextVoucherNumber, date: input.periodEnd, memo: memo,
                                 reference: input.reference.trimmed, postings: postings, attachmentPaths: input.attachmentPaths,
                                 source: .externalSale, vat: vat)
        try validateEntry(entry, accounts: Set(state.accounts.map(\.code)))
        state.journal.append(entry); state.nextVoucherNumber += 1; return entry
    }
    @discardableResult public static func reverseEntry(id: UUID, on: String, reason: String, state: inout LedgerState) throws -> JournalEntry {
        guard let original = state.journal.first(where: { $0.id == id }), [.manual, .externalSale].contains(original.source) else { throw LedgerError("Bare manuelle bilag og eksterne salgsoppgjør kan tilbakeføres her. Bruk kreditnota for fakturaer.") }
        try requireDate(on, state: state)
        guard on >= original.date, !reason.trimmed.isEmpty, !state.journal.contains(where: { $0.reversesID == id }) else { throw LedgerError("Oppgi grunn og dato etter originalbilaget. Bilaget kan bare tilbakeføres én gang.") }
        let unlinkedIDs = Set(state.openItemAllocationUnlinks.map(\.allocationID))
        guard !state.openItemAllocations.contains(where: { $0.source.journalID == id && !unlinkedIDs.contains($0.id) }) else {
            throw LedgerError("Bilaget har aktive allokeringer. Fjern koblingene (unlink) før bilaget kan tilbakeføres.")
        }
        // Reversing into a later period would hide an unresolved original-period classification.
        if state.vatSettlements.contains(where: { ($0.status == .approved || $0.status == .submittedExternal) && $0.period.contains(original.date) }) {
            throw LedgerError("Originalbilaget tilhører en låst MVA-periode. Korreksjon av låst periode støttes ikke i MVP-en.")
        }
        try requireCounters(state)
        let entry = try reversed(original, number: state.nextVoucherNumber, on: on, reason: reason, source: .reversal)
        state.journal.append(entry); state.nextVoucherNumber += 1; return entry
    }
    internal static func reversed(_ original: JournalEntry, number: Int, on: String, reason: String, source: JournalSource) throws -> JournalEntry {
        JournalEntry(number: number, date: on, memo: "Tilbakeføring #\(original.number): \(reason)", reference: original.reference,
                     postings: try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) },
                     source: source, sourceID: original.sourceID, reversesID: original.id,
                     vat: try original.vat.map { VATBreakdown(code: $0.code, baseOre: try Money.negate($0.baseOre), taxOre: try Money.negate($0.taxOre)) })
    }
    internal static func validateAttachmentPath(_ path: String) throws {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"), !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { throw LedgerError("Bilagsreferansen må være en trygg relativ filsti i den lokale bilagsmappen.") }
    }
    private static func requireDate(_ date: String, state: LedgerState) throws {
        guard DateOnly.isValid(date) else { throw LedgerError("Ugyldig dato. Bruk ÅÅÅÅ-MM-DD.") }
        try VATEngine.requireOpen(date: date, state: state)
    }
    internal static func requireCounters(_ state: LedgerState) throws {
        guard state.nextDocumentNumber > 0, state.nextDocumentNumber < Int.max, state.nextVoucherNumber > 0, state.nextVoucherNumber < Int.max else { throw LedgerError("Nummerserien er ugyldig eller full.") }
    }
    private static func requirePaymentAccount(_ code: String, state: LedgerState) throws {
        guard state.accounts.contains(where: { $0.code == code && $0.payment && $0.category == .asset }) else { throw LedgerError("Velg en betalingskonto fra kontoplanen.") }
    }
    private static func requireTax(_ code: VATCode, on: String, output: Bool, state: LedgerState) throws {
        guard code != .none else { return }
        guard output ? code.isOutput : code.isInput else { throw LedgerError("MVA-koden passer ikke til denne føringen.") }
        guard state.vatSettings.enabled, state.vatSettings.registered, DateOnly.isValid(state.vatSettings.registrationDate), on >= state.vatSettings.registrationDate else {
            throw LedgerError("MVA er av eller datoen er før bekreftet MVA-registrering.")
        }
    }
    private static func validateSeller(_ company: Company) throws {
        guard !company.name.trimmed.isEmpty, organizationNumberIsValid(company.organizationNumber), !company.address.trimmed.isEmpty,
              !company.postalCode.trimmed.isEmpty, !company.city.trimmed.isEmpty else { throw LedgerError("Fyll ut firmaets navn, gyldig organisasjonsnummer og fullstendige adresse før utstedelse.") }
        guard bankAccountIsValid(company.bankAccount) else { throw LedgerError("Fyll ut et gyldig norsk bankkontonummer før utstedelse.") }
    }
    private static func validateLine(_ line: InvoiceLine, state: LedgerState) throws {
        guard !line.description.trimmed.isEmpty, !line.unit.trimmed.isEmpty, !line.quantity.isNaN, line.quantity > 0, line.unitPriceOre >= 0,
              state.accounts.contains(where: { $0.code == line.revenueAccount && $0.category == .income }), line.taxCode == .none || line.taxCode.isOutput else { throw LedgerError("Kontroller fakturalinjens beskrivelse, antall, enhet, pris, salgskonto og MVA-kode.") }
        _ = try Money.lineTotal(quantity: line.quantity, unitPriceOre: line.unitPriceOre, discountBasisPoints: line.discountBasisPoints)
        _ = try Money.sum([line.netTotalOre, line.vatTotalOre])
    }
    private static func documentEntry(_ document: SalesDocument, number: Int, id: UUID, vatPeriod: VATPeriod? = nil) throws -> JournalEntry {
        let sign: Int64 = document.kind == .invoice ? 1 : -1
        var postings = [Posting(account: "1500", amountOre: document.totalOre * sign)]
        var vat: [VATBreakdown] = []
        for line in document.lines {
            if line.netTotalOre != 0 { postings.append(Posting(account: line.revenueAccount, amountOre: -line.netTotalOre * sign)) }
            if line.taxCode != .none {
                if line.vatTotalOre != 0 { postings.append(Posting(account: "2700", amountOre: -line.vatTotalOre * sign)) }
                vat.append(VATBreakdown(code: line.taxCode, baseOre: line.netTotalOre * sign, taxOre: line.vatTotalOre * sign))
            }
        }
        guard try Money.sum(postings.map(\.amountOre)) == 0 else { throw LedgerError("Fakturaens posteringer er ikke i balanse.") }
        let effectiveVatPeriod = (document.kind == .invoice && !vat.isEmpty) ? vatPeriod : nil
        return JournalEntry(id: id, number: number, date: document.issuedOn, memo: "\(document.kind == .invoice ? "Faktura" : "Kreditnota") \(document.number) – \(document.buyer.name)",
                            reference: document.reference, postings: postings, source: document.kind == .invoice ? .invoice : .creditNote, sourceID: document.id, vat: vat, vatPeriod: effectiveVatPeriod)
    }
    private static func validAccount(_ account: Account) -> Bool {
        let parts = account.code.split(separator: ":", omittingEmptySubsequences: false)
        let validCode: Bool
        if parts.count == 1 {
            validCode = (account.code.count == 4 || account.code.count == 5) &&
                account.code.allSatisfy { $0.isASCII && $0.isNumber }
        } else if parts.count == 2 {
            // SAF-T exports may distinguish bank, payment and other subaccounts
            // with a numeric suffix. Preserve their source IDs rather than
            // merging balances into the parent account.
            validCode = parts[0].count == 4 && (1...5).contains(parts[1].count) &&
                parts.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isNumber } }
        } else {
            validCode = false
        }
        return validCode && !account.name.trimmed.isEmpty && (!account.payment || account.category == .asset)
    }
    private static func validateEntry(_ entry: JournalEntry, accounts: Set<String>) throws {
        guard entry.number > 0, DateOnly.isValid(entry.date), !entry.memo.trimmed.isEmpty, entry.postings.count >= 2,
              entry.postings.allSatisfy({ accounts.contains($0.account) && $0.amountOre != Int64.min }), try Money.sum(entry.postings.map(\.amountOre)) == 0 else { throw LedgerError("Et bilag er ugyldig eller ikke i balanse.") }
        for path in entry.attachmentPaths { try validateAttachmentPath(path) }
        for row in entry.vat {
            guard row.code != .none, row.taxOre != Int64.min, row.baseOre != Int64.min else { throw LedgerError("Ugyldig MVA-detalj i bilag.") }
        }
    }
    private static func validatePaymentQRCode(_ path: String?, attachments: [String]) throws {
        guard let path else { return }
        try validateAttachmentPath(path)
        guard attachments.contains(path), ["png", "jpg", "jpeg"].contains((path as NSString).pathExtension.lowercased()) else {
            throw LedgerError("QR-bildet må være et lagret PNG- eller JPEG-vedlegg til fakturaen.")
        }
    }
    public static func validate(_ state: LedgerState) throws {
        guard state.schemaVersion == 1, state.revision >= 0 else { throw LedgerError("Dataformatet eller revisjonen støttes ikke.") }
        guard Set(state.openItemAllocations.map(\.id)).count == state.openItemAllocations.count,
              Set(state.openItemAllocations.map(\.idempotencyKey)).count == state.openItemAllocations.count,
              Set(state.openItemAllocationUnlinks.map(\.id)).count == state.openItemAllocationUnlinks.count,
              Set(state.postingAttributions.map(\.id)).count == state.postingAttributions.count else {
            throw LedgerError("Fordelinger, avkoblinger eller kildeattribusjoner inneholder dupliserte ID-er.")
        }
        let allocationMap = Dictionary(uniqueKeysWithValues: state.openItemAllocations.map { ($0.id, $0) })
        var unlinkedAllocationIDs = Set<UUID>()
        for unlink in state.openItemAllocationUnlinks {
            guard DateOnly.isValid(unlink.effectiveDate),
                  !unlink.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let allocation = allocationMap[unlink.allocationID] else {
                throw LedgerError("Ugyldig avkobling av fordeling.")
            }
            guard !unlinkedAllocationIDs.contains(unlink.allocationID) else {
                throw LedgerError("Fordelingen er allerede koblet fra.")
            }
            unlinkedAllocationIDs.insert(unlink.allocationID)
            guard unlink.effectiveDate >= allocation.effectiveDate else {
                throw LedgerError("Avkoblingsdato kan ikke være tidligere enn fordelingsdato.")
            }
            if let unlinkCompany = unlink.companyOrganizationNumber, unlinkCompany != state.company.organizationNumber {
                throw LedgerError("Avkoblingen tilhører et annet foretak.")
            }
            if let unlinkSeq = unlink.settlementSequence, let allocSeq = allocation.settlementSequence {
                guard unlinkSeq > allocSeq else {
                    throw LedgerError("Avkoblingens oppgjørssekvens må være høyere enn fordelingens sekvens.")
                }
            }
            if let unlinkAnchor = unlink.anchoredVoucherNumber, let allocAnchor = allocation.anchoredVoucherNumber {
                guard unlinkAnchor >= allocAnchor else {
                    throw LedgerError("Avkoblingens bilagsankring kan ikke ligge før fordelingens bilagsankring.")
                }
            }
            // FIX-H (K1-F05): historical validation only. `validate` runs on load
            // and after every commit, so requiring the period of an ALREADY
            // RECORDED unlink to still be open made it impossible to approve any
            // period containing allocation events (the approval's own commit was
            // rejected here). New events are still blocked in locked periods by
            // the command layer (unlinkAllocation / allocateExistingPosting).
            for path in unlink.evidencePaths { try validateAttachmentPath(path) }
        }

        for attr in state.postingAttributions {
            guard attr.companyOrganizationNumber == state.company.organizationNumber,
                  let entry = state.journal.first(where: { $0.id == attr.source.journalID }),
                  entry.postings.indices.contains(attr.source.postingIndex),
                  !attr.evidencePaths.isEmpty else {
                throw LedgerError("Ugyldig kildeposteringsattribusjon.")
            }
            if state.journal.contains(where: { $0.reversesID == entry.id }) {
                let hasActiveAllocations = state.openItemAllocations.contains(where: {
                    $0.source == attr.source && !unlinkedAllocationIDs.contains($0.id)
                })
                guard !hasActiveAllocations else {
                    throw LedgerError("Tilbakeført kildepostering har aktive fordelinger.")
                }
            }
            let posting = entry.postings[attr.source.postingIndex]
            guard ["1500", "2400"].contains(posting.account) else {
                throw LedgerError("Attribusjonen gjelder ikke en reskontrokonto.")
            }
            for path in attr.evidencePaths { try validateAttachmentPath(path) }
            if posting.account == "1500" {
                guard state.customers.contains(where: { $0.id == attr.counterpartyID }) else {
                    throw LedgerError("Kunden for kildeposteringen finnes ikke.")
                }
            } else {
                guard state.suppliers.contains(where: { $0.id == attr.counterpartyID }) else {
                    throw LedgerError("Leverandøren for kildeposteringen finnes ikke.")
                }
            }
        }

        for alloc in state.openItemAllocations {
            guard alloc.version == 1,
                  alloc.companyOrganizationNumber == state.company.organizationNumber,
                  alloc.amountOre > 0,
                  DateOnly.isValid(alloc.effectiveDate),
                  !alloc.evidencePaths.isEmpty else {
                throw LedgerError("Ugyldig fordeling.")
            }
            // FIX-H (K1-F05): see the unlink loop above — `validate` is historical
            // validation; a locked period containing an allocation stays valid.
            // New allocations in a locked period are rejected by
            // allocateExistingPosting itself.
            for path in alloc.evidencePaths { try validateAttachmentPath(path) }
            guard let entry = state.journal.first(where: { $0.id == alloc.source.journalID }),
                  entry.postings.indices.contains(alloc.source.postingIndex),
                  entry.date <= alloc.effectiveDate else {
                throw LedgerError("Kildeposteringen for fordelingen finnes ikke eller er feildatert.")
            }
            if state.journal.contains(where: { $0.reversesID == entry.id }) {
                guard unlinkedAllocationIDs.contains(alloc.id) else {
                    throw LedgerError("Kildeposteringen for en aktiv fordeling er tilbakeført.")
                }
            }
            if let attr = state.postingAttributions.first(where: { $0.source == alloc.source && $0.verified }) {
                guard attr.counterpartyID == alloc.counterpartyID else {
                    throw LedgerError("Kildeposteringsattribusjonen stemmer ikke med fordelingsmotparten.")
                }
            }
            let posting = entry.postings[alloc.source.postingIndex]
            switch alloc.openItemKind {
            case .invoice:
                guard posting.account == "1500", posting.amountOre < 0,
                      let doc = state.documents.first(where: { $0.id == alloc.openItemID && $0.kind == .invoice }),
                      doc.issuedOn <= alloc.effectiveDate,
                      doc.buyer.id == alloc.counterpartyID else {
                    throw LedgerError("Ugyldig kundefordelingsmål eller motpart.")
                }
            case .purchase:
                guard posting.account == "2400", posting.amountOre > 0,
                      let purchase = state.purchases.first(where: { $0.id == alloc.openItemID }),
                      purchase.invoiceDate <= alloc.effectiveDate,
                      !PurchaseEngine.isReversed(purchase, in: state) else {
                    throw LedgerError("Ugyldig leverandørfordelingsmål.")
                }
                let supplierMatches = state.suppliers.contains(where: {
                    $0.id == alloc.counterpartyID && (!purchase.supplierOrganizationNumber.isEmpty && $0.organizationNumber.filter(\.isNumber) == purchase.supplierOrganizationNumber.filter(\.isNumber))
                }) || state.suppliers.first(where: { $0.id == alloc.counterpartyID })?.name == purchase.supplierName
                guard supplierMatches else {
                    throw LedgerError("Leverandøren stemmer ikke med kjøpet.")
                }
            case .saleClaim, .purchaseClaim:
                throw LedgerError("Fordeling til tilleggskrav støttes ikke.")
            }
        }

        var sourceAllocationSums: [PostingReference: Int64] = [:]
        for alloc in state.openItemAllocations where !unlinkedAllocationIDs.contains(alloc.id) {
            sourceAllocationSums[alloc.source, default: 0] = Money.safeSum([sourceAllocationSums[alloc.source, default: 0], alloc.amountOre])
        }
        for (sourceRef, totalAllocated) in sourceAllocationSums {
            guard let entry = state.journal.first(where: { $0.id == sourceRef.journalID }),
                  entry.postings.indices.contains(sourceRef.postingIndex) else {
                throw LedgerError("Kildeposteringen for fordelingen finnes ikke.")
            }
            let posting = entry.postings[sourceRef.postingIndex]
            let magnitude = posting.amountOre < 0 ? -posting.amountOre : posting.amountOre
            var legacyConsumed = false
            switch entry.source {
            case .payment: legacyConsumed = state.payments.contains { $0.journalID == entry.id }
            case .purchasePayment: legacyConsumed = state.purchasePayments.contains { $0.journalID == entry.id }
            case .creditNote: legacyConsumed = state.documents.contains { $0.journalID == entry.id && $0.kind == .creditNote }
            case .nonCashSettlement: legacyConsumed = state.nonCashSettlements.contains { $0.journalID == entry.id }
            default: legacyConsumed = false
            }
            guard !legacyConsumed else {
                throw LedgerError("Kildeposteringen er allerede forbrukt av historiske betalinger eller motregninger.")
            }
            guard totalAllocated <= magnitude else {
                throw LedgerError("Summen av fordelinger overstiger kildeposteringens beløp.")
            }
        }
        guard DateOnly.isValid(state.reminderSettings.startOn),
              !state.reminderSettings.paysEmployerContribution || state.reminderSettings.filesAMelding,
              Set(state.reminderEvents.map(\.id)).count == state.reminderEvents.count,
              state.reminderEvents.allSatisfy({ !$0.deadlineID.isEmpty && $0.deadlineID.count <= 80 && DateOnly.isValid($0.recordedOn) }) else {
            throw LedgerError("Påminnelsesoppsettet eller fristloggen er ugyldig.")
        }
        try requireCounters(state)
        guard Set(state.accounts.map(\.code)).count == state.accounts.count, state.accounts.allSatisfy(validAccount),
              ["1500", "1920", "2055", "2060", "2700", "2710", "2740"].allSatisfy({ code in state.accounts.contains { $0.code == code } }) else { throw LedgerError("Kontoplanen mangler nødvendige kontoer eller inneholder ugyldige kontoer.") }
        guard Set(state.favoritePurchaseAccounts).count == state.favoritePurchaseAccounts.count,
              Set(state.favoriteSalesAccounts).count == state.favoriteSalesAccounts.count,
              state.favoritePurchaseAccounts.allSatisfy({ code in state.accounts.contains { $0.code == code && $0.category == .expense } }),
              state.favoriteSalesAccounts.allSatisfy({ code in state.accounts.contains { $0.code == code && $0.category == .income && $0.code.hasPrefix("3") } }) else {
            throw LedgerError("Favorittkontoene må være gyldige kjøps- eller salgskontoer.")
        }
        for (path, name) in state.attachmentOriginalNames {
            try validateAttachmentPath(path)
            let fileName = (path as NSString).lastPathComponent
            guard path.hasPrefix("Bilag/"), UUID(uuidString: (fileName as NSString).deletingPathExtension) != nil,
                  !name.isEmpty, name == (name as NSString).lastPathComponent,
                  !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw LedgerError("Et lagret opprinnelig bilagsnavn er ugyldig.")
            }
        }
        guard Set(state.customers.map(\.id)).count == state.customers.count, Set(state.drafts.map(\.id)).count == state.drafts.count,
              Set(state.documents.map(\.id)).count == state.documents.count, Set(state.journal.map(\.id)).count == state.journal.count,
              Set(state.payments.map(\.id)).count == state.payments.count else { throw LedgerError("Dataene inneholder dupliserte ID-er.") }
        let numbers = state.documents.map(\.number).sorted(), voucherNumbers = state.journal.map(\.number).sorted()
        guard state.nextDocumentNumber == state.documents.count + 1, state.nextVoucherNumber == state.journal.count + 1, numbers.enumerated().allSatisfy({ $0.element == $0.offset + 1 }), voucherNumbers.enumerated().allSatisfy({ $0.element == $0.offset + 1 }) else { throw LedgerError("Nummerserien har hull, duplikater eller feil neste nummer.") }
        for entry in state.journal { try validateEntry(entry, accounts: Set(state.accounts.map(\.code))) }
        // Bound cumulative movement as well as each entry so account and dashboard totals cannot overflow øre.
        _ = try Money.sum(state.journal.flatMap(\.postings).filter { $0.amountOre > 0 }.map(\.amountOre))
        for draft in state.drafts { try validatePaymentQRCode(draft.paymentQRCodePath, attachments: draft.attachmentPaths) }
        for document in state.documents {
            try validatePaymentQRCode(document.paymentQRCodePath, attachments: document.attachmentPaths)
            guard (1...3).contains(document.pdfTemplate),["no","en"].contains(document.pdfLanguage) else{throw LedgerError("Ugyldig fakturamal eller språk.")}
            guard DateOnly.isValid(document.issuedOn), DateOnly.isValid(document.dueOn), DateOnly.isValid(document.deliveryDate), !document.lines.isEmpty,
                  Set(document.lines.map(\.id)).count == document.lines.count else { throw LedgerError("Et salgsdokument er ugyldig.") }
            for line in document.lines { try validateLine(line, state: state) }
            guard document.totalOre > 0, let entry = state.journal.first(where: { $0.id == document.journalID }) else { throw LedgerError("Salgsdokumentet mangler gyldig bokføring.") }
            let expected = try documentEntry(document, number: entry.number, id: entry.id, vatPeriod: entry.vatPeriod)
            guard entry == expected else { throw LedgerError("Salgsdokumentet samsvarer ikke med det låste bilaget.") }
            if document.kind == .invoice {
                guard document.originalInvoiceID == nil, document.originalInvoiceNumber == nil, document.lines.allSatisfy({ $0.settledTotalOre == nil && $0.settledTaxOre == nil }) else { throw LedgerError("Originalfakturaen inneholder ugyldige kreditopplysninger.") }
            } else {
                guard let original = state.documents.first(where: { $0.id == document.originalInvoiceID && $0.kind == .invoice }), document.originalInvoiceNumber == original.number,
                      document.seller == original.seller, document.buyer == original.buyer, document.vatRegistered == original.vatRegistered, document.issuedOn >= original.issuedOn else { throw LedgerError("Kreditnotaens originalreferanse er ugyldig.") }
                for line in document.lines {
                    guard let originalLine = original.lines.first(where: { $0.id == line.id }), line.unitPriceOre == originalLine.unitPriceOre, line.discountBasisPoints == originalLine.discountBasisPoints, line.description == originalLine.description,
                          line.revenueAccount == originalLine.revenueAccount, line.taxCode == originalLine.taxCode, line.unit == originalLine.unit else { throw LedgerError("Kreditnotaen må beholde originalfakturaens linjeopplysninger.") }
                    let prior = state.documents.filter { $0.originalInvoiceID == original.id && $0.number < document.number }.flatMap(\.lines).filter { $0.id == line.id }.reduce(Decimal(0)) { $0 + $1.quantity }
                    let old = try Money.lineTotal(quantity: prior, unitPriceOre: line.unitPriceOre, discountBasisPoints: line.discountBasisPoints)
                    let new = try Money.lineTotal(quantity: prior + line.quantity, unitPriceOre: line.unitPriceOre, discountBasisPoints: line.discountBasisPoints)
                    guard prior + line.quantity <= originalLine.quantity, line.settledTotalOre == new - old,
                          line.settledTaxOre == (try Money.tax(onNet: new, percent: line.taxCode.ratePercent) - Money.tax(onNet: old, percent: line.taxCode.ratePercent)) else { throw LedgerError("Kreditnotaens antall eller avrundede beløp er ugyldig.") }
                }
                guard try Money.sum(state.documents.filter { $0.originalInvoiceID == original.id }.map(\.totalOre)) <= original.totalOre else { throw LedgerError("Samlet kredit overstiger originalfakturaen.") }
            }
        }
        for payment in state.payments {
            let bankAmount = try Money.sum([payment.amountOre] + payment.claimAllocations.map(\.amountOre))
            let counterAmount = try Money.negate(bankAmount)
            guard let invoice = state.documents.first(where: { $0.id == payment.invoiceID && $0.kind == .invoice }),
                  (payment.amountOre != 0 || !payment.claimAllocations.isEmpty), payment.amountOre != Int64.min,
                  payment.amountOre >= 0 || payment.claimAllocations.isEmpty,
                  payment.date >= invoice.issuedOn, let entry = state.journal.first(where: { $0.id == payment.journalID }), entry.source == .payment, entry.sourceID == payment.id,
                  entry.date == payment.date, entry.postings == [Posting(account: payment.account, amountOre: bankAmount), Posting(account: "1500", amountOre: counterAmount)], entry.vat.isEmpty else { throw LedgerError("En betalingsreferanse er ugyldig.") }
            try requirePaymentAccount(payment.account, state: state)
            guard Set(payment.claimAllocations.map(\.claimID)).count == payment.claimAllocations.count,
                  payment.claimAllocations.allSatisfy({ allocation in
                    allocation.amountOre > 0 && state.supplementaryClaims.contains(where: {
                        $0.id == allocation.claimID && $0.side == .sale &&
                        $0.obligationID == invoice.id && $0.issuedOn <= payment.date
                    })
                  }) else {
                throw LedgerError("Fordelingen av kundebetalingen er ugyldig.")
            }
        }
        try SupplementaryClaimEngine.validate(state)
        try BadDebtEngine.validate(state)
        try ForgivenessEngine.validate(state)
        try FXRevaluationEngine.validate(state)
        try NonCashSettlementEngine.validate(state)
        for invoice in state.documents where invoice.kind == .invoice { try validateActivePayments(for: invoice, state: state) }
        let allSettlementSequences = state.openItemAllocations.compactMap(\.settlementSequence)
            + state.openItemAllocationUnlinks.compactMap(\.settlementSequence)
        guard Set(allSettlementSequences).count == allSettlementSequences.count,
              allSettlementSequences.allSatisfy({ $0 >= 1 && $0 < state.nextSettlementSequence }),
              state.nextSettlementSequence >= 1 else {
            throw LedgerError("Oppgjørssekvensen (settlementSequence) har duplikater, ugyldig verdi eller feil neste sekvensnummer.")
        }
        try PurchaseEngine.validate(state)
        try DocumentInboxEngine.validate(state)
        try EditingSessionEngine.validate(in: state)
        guard Set(state.bankStatements.map(\.id)).count == state.bankStatements.count else { throw LedgerError("Duplisert kontoutskrift.") }
        for statement in state.bankStatements { try BankReconciliation.validate(statement, state: state) }
        try BankReconciliation.validateAssignments(state)
        for entry in state.journal {
            switch entry.source {
            case .invoice, .creditNote: guard state.documents.contains(where: { $0.journalID == entry.id }) else { throw LedgerError("Fakturabilag mangler dokument.") }
            case .payment: guard state.payments.contains(where: { $0.journalID == entry.id }) else { throw LedgerError("Betalingsbilag mangler betaling.") }
            case .paymentReversal:
                guard let payment = state.payments.first(where: { $0.id == entry.sourceID }),
                      let original = state.journal.first(where: { $0.id == payment.journalID && $0.source == .payment }),
                      original.number < entry.number, entry.date == payment.date, entry.reversesID == original.id,
                      entry.reference == original.reference, entry.vat.isEmpty, entry.attachmentPaths.isEmpty,
                      state.journal.filter({ $0.reversesID == original.id }).count == 1,
                      entry.memo.hasPrefix("Tilbakeføring #\(original.number): "),
                      entry.memo != "Tilbakeføring #\(original.number): ",
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }) else {
                    throw LedgerError("Tilbakeføringen av kundebetalingen samsvarer ikke med originalbilaget.")
                }
            case .purchase: guard state.purchases.contains(where: { $0.journalID == entry.id }) else { throw LedgerError("Kjøpsbilag mangler kjøpsdokument.") }
            case .purchasePayment: guard state.purchasePayments.contains(where: { $0.journalID == entry.id }) else { throw LedgerError("Kjøpsbetaling mangler referanse.") }
            case .purchasePaymentReversal:
                guard state.purchasePaymentReversals.contains(where: { $0.journalID == entry.id && $0.paymentID == entry.sourceID }) else {
                    throw LedgerError("Tilbakeføring av kjøpsbetaling mangler referanse.")
                }
            case .supplementaryClaim:
                guard state.supplementaryClaims.contains(where: { $0.journalID == entry.id && $0.id == entry.sourceID }) else {
                    throw LedgerError("Tilleggskrav mangler referanse.")
                }
            case .supplementaryClaimReversal:
                guard let original = state.journal.first(where: { $0.id == entry.reversesID && $0.source == .supplementaryClaim }),
                      original.sourceID == entry.sourceID, original.number < entry.number, entry.date >= original.date,
                      state.journal.filter({ $0.reversesID == original.id }).count == 1,
                      entry.memo.hasPrefix("Tilbakeføring #\(original.number): "),
                      entry.memo != "Tilbakeføring #\(original.number): ",
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }),
                      entry.vat.isEmpty else { throw LedgerError("Tilbakeføringen av tilleggskravet er ugyldig.") }
            case .debtForgiveness:
                guard state.debtForgiveness.contains(where: { $0.id == entry.sourceID && $0.journalID == entry.id }) else {
                    throw LedgerError("Ettergivelsesbilaget mangler referanse.")
                }
            case .debtForgivenessReversal:
                guard let original = state.journal.first(where: { $0.id == entry.reversesID && $0.source == .debtForgiveness }),
                      original.sourceID == entry.sourceID, original.number < entry.number, entry.date >= original.date,
                      state.journal.filter({ $0.reversesID == original.id }).count == 1,
                      entry.memo.hasPrefix("Tilbakeføring #\(original.number): "),
                      entry.memo != "Tilbakeføring #\(original.number): ",
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }),
                      entry.vat.isEmpty else { throw LedgerError("Tilbakeføringen av ettergivelsen er ugyldig.") }
            case .nonCashSettlement:
                guard state.nonCashSettlements.contains(where: { $0.id == entry.sourceID && $0.journalID == entry.id }) else {
                    throw LedgerError("Oppgjørsbilaget mangler referanse.")
                }
            case .nonCashSettlementReversal:
                guard let original = state.journal.first(where: { $0.id == entry.reversesID && $0.source == .nonCashSettlement }),
                      original.sourceID == entry.sourceID, original.number < entry.number, entry.date >= original.date,
                      state.journal.filter({ $0.reversesID == original.id }).count == 1,
                      entry.memo.hasPrefix("Tilbakeføring #\(original.number): "),
                      entry.memo != "Tilbakeføring #\(original.number): ",
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }),
                      entry.vat.isEmpty else { throw LedgerError("Tilbakeføringen av oppgjøret er ugyldig.") }
            case .purchaseReversal:
                guard let originalPurchase = state.purchases.first(where: { $0.id == entry.sourceID }),
                      state.purchasePayments.allSatisfy({ $0.purchaseID != originalPurchase.id || PurchaseEngine.isReversed($0, in: state) }),
                      state.supplementaryClaims.allSatisfy({ $0.side != .purchase || $0.obligationID != originalPurchase.id || SupplementaryClaimEngine.isReversed($0, state: state) }),
                      state.nonCashSettlements.allSatisfy({ $0.purchaseID != originalPurchase.id || NonCashSettlementEngine.isReversed($0, in: state) }),
                      let original = state.journal.first(where: { $0.id == originalPurchase.journalID && $0.source == .purchase }),
                      original.number < entry.number, entry.date == originalPurchase.invoiceDate,
                      entry.reversesID == original.id,
                      state.journal.filter({ $0.source == .purchaseReversal && $0.reversesID == original.id }).count == 1,
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }),
                      entry.vat == (try original.vat.map { VATBreakdown(code: $0.code, baseOre: try Money.negate($0.baseOre), taxOre: try Money.negate($0.taxOre)) }) else {
                    throw LedgerError("Tilbakeføringen av kjøpet samsvarer ikke med originalbilaget.")
                }
            case .reversal:
                guard let original = state.journal.first(where: { $0.id == entry.reversesID && [.manual, .externalSale].contains($0.source) }), original.number < entry.number,
                      state.journal.filter({ $0.reversesID == original.id }).count == 1, entry.date >= original.date,
                      entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }),
                      entry.vat == (try original.vat.map { VATBreakdown(code: $0.code, baseOre: try Money.negate($0.baseOre), taxOre: try Money.negate($0.taxOre)) }) else { throw LedgerError("En tilbakeføring er ugyldig.") }
            case .manual: guard entry.sourceID == nil, entry.reversesID == nil else { throw LedgerError("Ugyldig manuelt bilag.") }
            case .externalSale: guard entry.sourceID == nil, entry.reversesID == nil else { throw LedgerError("Ugyldig eksternt salgsoppgjør.") }
            case .vatMovement:
                guard let movement = state.vatSettlements.flatMap(\.movements).first(where: { $0.id == entry.sourceID }),
                      movement.journalID == entry.id, movement.date == entry.date, movement.reference == entry.reference,
                      movement.attachmentPaths == entry.attachmentPaths, entry.reversesID == nil, entry.vat.isEmpty,
                      entry.postings == VATEngine.postings(kind: movement.kind, amountOre: movement.amountOre,
                                                           account: movement.paymentAccount, costAccount: movement.costAccount) else {
                    throw LedgerError("MVA-betaling eller rente mangler riktig bilag.")
                }
            case .fxRevaluation:
                guard state.fxRevaluations.contains(where: { $0.journalID == entry.id && $0.id == entry.sourceID }) else {
                    throw LedgerError("Valutarevalueringen mangler referanse.")
                }
            case .badDebtWriteOff:
                if entry.reversesID != nil {
                    guard state.badDebtCases.contains(where: { $0.writeOffReversalJournalID == entry.id && $0.id == entry.sourceID }) else {
                        throw LedgerError("Reverseringen av tapsføringen mangler referanse til tapssaken.")
                    }
                } else {
                    guard state.badDebtCases.contains(where: { $0.writeOffJournalID == entry.id && $0.id == entry.sourceID }) else {
                        throw LedgerError("Tapsføringen mangler referanse til tapssaken.")
                    }
                }
            case .badDebtRecovery:
                if let reversedID = entry.reversesID {
                    // FIX2-K: a recovery REVERSAL journal must reverse one of
                    // the case's own recorded recovery journals — it never
                    // joins recoveryJournalIDs itself.
                    guard state.badDebtCases.contains(where: {
                        $0.id == entry.sourceID && $0.recoveryJournalIDs.contains(reversedID)
                            && !$0.recoveryJournalIDs.contains(entry.id)
                    }) else {
                        throw LedgerError("Reverseringen av innbetalingen mangler referanse til tapssaken.")
                    }
                } else {
                    guard state.badDebtCases.contains(where: { $0.recoveryJournalIDs.contains(entry.id) && $0.id == entry.sourceID }) else {
                        throw LedgerError("Innbetalingen etter tapsføring mangler referanse til tapssaken.")
                    }
                }
            case .vatSettlement:
                guard let settlement = state.vatSettlements.first(where: { $0.id == entry.sourceID }),
                      entry.date == settlement.period.endDate, entry.vat.isEmpty, entry.attachmentPaths.isEmpty else {
                    throw LedgerError("MVA-bilaget mangler et gyldig oppgjør.")
                }
                if let reversedID = entry.reversesID {
                    guard let original = state.journal.first(where: { $0.id == reversedID && $0.source == .vatSettlement && $0.reversesID == nil }),
                          original.sourceID == entry.sourceID, original.number < entry.number,
                          state.journal.filter({ $0.reversesID == original.id }).count == 1,
                          entry.postings == (try original.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) }) else {
                        throw LedgerError("Tilbakeføringen av MVA-oppgjøret er ugyldig.")
                    }
                } else {
                    let snapshots = settlement.history.filter { $0.action == "approved" }.compactMap(\.report)
                    var matches = try snapshots.contains { try VATEngine.settlementPostings(for: $0) == entry.postings }
                    // Round 8B (D8B-5): a contract-v2 approval's
                    // journal is validated against its own immutable
                    // approval record (per-component attribution),
                    // not only against the v1 row-class derivation of
                    // a history snapshot. Reversed v2 originals reach
                    // this branch too (they are not themselves
                    // reversals) and match through their record.
                    if !matches {
                        for record in settlement.approvalRecords where record.journalID == entry.id {
                            if try record.expectedPostings() == entry.postings { matches = true; break }
                        }
                    }
                    guard matches else { throw LedgerError("MVA-bilaget samsvarer ikke med et lagret godkjenningsgrunnlag.") }
                }
            }
        }
        let settings = state.vatSettings
        guard !settings.enabled || (settings.registered && DateOnly.isValid(settings.registrationDate)), !settings.annualReportingAllowed || settings.enabled else { throw LedgerError("MVA-ready krever bekreftet registrering og gyldig virkningsdato. Årstermin krever MVA-ready.") }
        guard Set(state.vatSettlements.map(\.id)).count == state.vatSettlements.count, Set(state.vatSettlements.map(\.period)).count == state.vatSettlements.count else { throw LedgerError("Dupliserte MVA-oppgjør.") }
        for settlement in state.vatSettlements {
            try VATEngine.validatePeriod(settlement.period, settings: settings)
            guard Set(settlement.history.map(\.id)).count == settlement.history.count,
                  settlement.history.allSatisfy({ DateOnly.isValid($0.date) }) else { throw LedgerError("MVA-kontrollhistorikken er ugyldig.") }
            // Round 8B (D8B-5): approval records only ever carry
            // contract version 2 (v1 approvals predate records and
            // have none); any other version is unverifiable and
            // fails closed at every status. The ACTIVE version flag
            // exists only while an approval is active — a draft or
            // merely reviewed settlement must not claim one.
            guard settlement.approvalRecords.allSatisfy({ $0.contractVersion == 2 }) else {
                throw LedgerError("MVA-oppgjøret har et godkjenningsgrunnlag med ukjent kontraktversjon.")
            }
            if settlement.status == .draft || settlement.status == .reviewed {
                guard settlement.settlementContractVersion == nil else {
                    throw LedgerError("Et åpent MVA-oppgjør kan ikke ha en aktiv oppgjørskontrakt.")
                }
            }
            let activeEntries = state.journal.filter { entry in
                entry.source == .vatSettlement && entry.sourceID == settlement.id && entry.reversesID == nil && !state.journal.contains(where: { $0.reversesID == entry.id })
            }
            if settlement.status == .approved || settlement.status == .submittedExternal {
                guard let frozen = settlement.frozenReport else { throw LedgerError("MVA-oppgjøret mangler godkjente tall.") }
                if let version = settlement.settlementContractVersion {
                    // Round 8B (D8B-5): contract v2 approvals validate
                    // against their immutable approval record, and the
                    // attribution is RE-DERIVED from the live journal:
                    // a tampered source component, settlement journal
                    // or record fails here (validate/commit/load)
                    // instead of silently re-basing the approval.
                    // Legacy approvals carry no version and keep the
                    // v1 semantics in the else branch; an unknown
                    // version fails closed, never a silent upgrade.
                    guard version == 2, settlement.approvalRecords.allSatisfy({ $0.contractVersion == 2 }),
                          let record = settlement.approvalRecords.last(where: { $0.contractVersion == 2 && $0.journalID == settlement.journalID }),
                          record.payableOre == frozen.payableOre else {
                        throw LedgerError("Det godkjente MVA-oppgjøret mangler gyldig versjonert godkjenningsgrunnlag.")
                    }
                    let expected = try record.expectedPostings()
                    let rederived = try VATEngine.attributedComponents(for: frozen, state: state)
                    guard rederived == record.components else {
                        throw LedgerError("MVA-oppgjørets tilskrivningsgrunnlag er endret etter godkjenning.")
                    }
                    if expected.isEmpty {
                        guard settlement.journalID == nil, activeEntries.isEmpty else { throw LedgerError("Nulloppgjøret har et uventet bilag.") }
                    } else {
                        guard activeEntries.count == 1, activeEntries[0].id == settlement.journalID, activeEntries[0].postings == expected else { throw LedgerError("Det godkjente MVA-oppgjøret mangler riktig oppgjørsbilag.") }
                    }
                } else {
                    let expected = try VATEngine.settlementPostings(for: frozen)
                    if expected.isEmpty {
                        guard settlement.journalID == nil, activeEntries.isEmpty else { throw LedgerError("Nulloppgjøret har et uventet bilag.") }
                    } else {
                        guard activeEntries.count == 1, activeEntries[0].id == settlement.journalID, activeEntries[0].postings == expected else { throw LedgerError("Det godkjente MVA-oppgjøret mangler riktig oppgjørsbilag.") }
                    }
                }
            } else {
                guard settlement.journalID == nil, activeEntries.isEmpty else { throw LedgerError("Et åpent MVA-oppgjør har et uavklart oppgjørsbilag.") }
            }
            if settlement.status != .draft {
                guard let report = settlement.frozenReport, report.period == settlement.period, report.issues.isEmpty, DateOnly.isValid(settlement.reviewedOn ?? ""), settlement.reviewedOn! > settlement.period.endDate,
                      report.payableOre == (try Money.sum(report.rows.map(\.taxOre))), report.sourceJournalIDs.allSatisfy({ id in state.journal.contains { $0.id == id && settlement.period.contains($0.date) && $0.source != .vatSettlement } }) else { throw LedgerError("MVA-oppgjørets kontrollgrunnlag er ugyldig.") }
            }
            if settlement.status == .approved || settlement.status == .submittedExternal {
                guard DateOnly.isValid(settlement.approvedOn ?? ""), settlement.approvedOn! >= (settlement.reviewedOn ?? ""),
                      let frozen = settlement.frozenReport,
                      frozen == (try VATEngine.reportForFrozen(frozen, state: state)) else { throw LedgerError("Et låst MVA-oppgjør er endret.") }
            }
            if settlement.status == .submittedExternal {
                guard DateOnly.isValid(settlement.submittedOn ?? ""), settlement.submittedOn! >= (settlement.approvedOn ?? ""), !settlement.externalReference.trimmed.isEmpty else { throw LedgerError("Innsendt oppgjør mangler bekreftelse.") }
                try validateAttachmentPath(settlement.receiptPath)
            }
            guard Set(settlement.movements.map(\.id)).count == settlement.movements.count,
                  Set(settlement.movements.map(\.journalID)).count == settlement.movements.count else {
                throw LedgerError("Dupliserte MVA-betalinger.")
            }
            if !settlement.movements.isEmpty || settlement.completedOn != nil {
                guard settlement.status == .submittedExternal, let payable = settlement.frozenReport?.payableOre,
                      payable != Int64.min else { throw LedgerError("MVA-bevegelser krever et innsendt oppgjør.") }
                for movement in settlement.movements {
                    guard movement.amountOre > 0, DateOnly.isValid(movement.date), movement.date >= (settlement.submittedOn ?? ""),
                          movement.date > settlement.period.endDate, !movement.reference.trimmed.isEmpty,
                          state.accounts.contains(where: { $0.code == movement.paymentAccount && $0.payment && $0.category == .asset }),
                          ((movement.kind == .interest || movement.kind == .fee) == (movement.costAccount != nil)),
                          (movement.costAccount == nil || state.accounts.contains(where: { $0.code == movement.costAccount && $0.category == .expense })),
                          state.journal.contains(where: { $0.id == movement.journalID }),
                          (movement.kind != .payment || payable > 0), (movement.kind != .refund || payable < 0) else {
                        throw LedgerError("MVA-betalingen er ugyldig eller mangler bokføring.")
                    }
                }
                guard try VATEngine.remainingOre(for: settlement) >= 0 else { throw LedgerError("MVA-oppgjøret er overbetalt.") }
                if let completed = settlement.completedOn {
                    guard DateOnly.isValid(completed), completed >= (settlement.submittedOn ?? ""),
                          try VATEngine.remainingOre(for: settlement) == 0,
                          settlement.history.contains(where: { $0.action == "completed" && $0.date == completed }) else {
                        throw LedgerError("Fullført MVA-oppgjør mangler nullsaldo eller kontrollhistorikk.")
                    }
                }
            }
        }
    }
}
private extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
