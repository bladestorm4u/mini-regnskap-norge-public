import Foundation

/// Result of committing a SAF-T migration, read back from the mutated state.
public struct MigrationCommitSummary: Equatable {
    public let migrationDate: String
    public let openingBalanceCount: Int
    public let addedAccounts: [String]
    public let addedCustomers: Int
    public let addedSuppliers: Int
    public let totalDebitOre: Int64
    public let totalCreditOre: Int64
    public let importedJournalCount: Int
    public let openItemCount: Int

    public init(
        migrationDate: String,
        openingBalanceCount: Int,
        addedAccounts: [String],
        addedCustomers: Int,
        addedSuppliers: Int,
        totalDebitOre: Int64,
        totalCreditOre: Int64,
        importedJournalCount: Int = 0,
        openItemCount: Int = 0
    ) {
        self.migrationDate = migrationDate
        self.openingBalanceCount = openingBalanceCount
        self.addedAccounts = addedAccounts
        self.addedCustomers = addedCustomers
        self.addedSuppliers = addedSuppliers
        self.totalDebitOre = totalDebitOre
        self.totalCreditOre = totalCreditOre
        self.importedJournalCount = importedJournalCount
        self.openItemCount = openItemCount
    }
}

/// Moves a reconciled SAF-T export into a fresh ledger without altering the source file.
public enum MigrationEngine {
    /// A suggestion only: a full-year SAF-T selection can end on 31 December even
    /// when the ledger's latest entry is in an earlier month.
    public static func suggestedMigrationDate(for preview: SAFTImportPreview) -> String {
        guard let last = preview.transactionEndDate, DateOnly.isValid(last) else {
            return preview.startDate ?? ""
        }
        if let end = preview.endDate, DateOnly.isValid(end), end >= last,
           !end.hasSuffix("-12-31") {
            return DateOnly.addDays(1, to: end)
        }
        let year = Int(last.prefix(4)) ?? 0
        let month = Int(last.dropFirst(5).prefix(2)) ?? 0
        guard (2000...2198).contains(year), (1...12).contains(month) else {
            return DateOnly.addDays(1, to: last)
        }
        return month == 12 ? String(format: "%04d-01-01", year + 1) :
            String(format: "%04d-%02d-01", year, month + 1)
    }
    /// SAF-T uses a suffix for each real payment account. Keep those accounts
    /// distinct and selectable instead of collapsing all bank and wallet money
    /// into the generic 1920 account.
    public static func isImportedPaymentAccount(_ code: String) -> Bool {
        let base = String(code.prefix(while: { $0.isNumber }))
        guard let number = Int(base) else { return false }
        return [1900, 1901, 1905].contains(number) || (1920...1969).contains(number)
    }

    public static func inferredCategory(for code: String) -> AccountCategory {
        if code.hasPrefix("1") { return .asset }
        if code.hasPrefix("20") { return .equity }
        if code.hasPrefix("2") { return .liability }
        if code.hasPrefix("3") { return .income }
        return .expense
    }

    @discardableResult
    public static func commit(_ preview: SAFTImportPreview, migrationDate: String,
                              paymentAccountCodes: Set<String>? = nil,
                              state: inout LedgerState) throws -> MigrationCommitSummary {
        guard DateOnly.isValid(migrationDate) else { throw LedgerError("Ugyldig overgangsdato. Bruk ÅÅÅÅ-MM-DD.") }
        func digits(_ value: String) -> String { value.filter { $0.isASCII && $0.isNumber } }
        let sourceOrg = digits(preview.organizationNumber)
        let targetOrg = digits(state.company.organizationNumber)
        guard !sourceOrg.isEmpty, sourceOrg == targetOrg else {
            throw LedgerError("Organisasjonsnummeret i SAF-T-filen må være likt firmaet som skal motta importen.")
        }
        guard preview.invalidTransactionCount == 0, preview.unbalancedTransactionCount == 0,
              preview.missingAccountLineCount == 0,
              preview.sourceTransactionCount == preview.extractedJournalEntries.count else {
            throw LedgerError("SAF-T-filen har ugyldige, ubalanserte eller ufullstendig uttrukne bilag. Ingen data er importert.")
        }
        guard preview.unsupportedTaxCodes.isEmpty else {
            throw LedgerError("MVA-kodene \(preview.unsupportedTaxCodes.joined(separator: ", ")) støttes ennå ikke. Ingen data er importert.")
        }
        // FIX3-E (OD-FIX2-01): Chuyển sổ phải có số liệu kế toán (inngående balanse og/eller transaksjoner).
        // File chỉ có danh mục (stamdata-only: kontoplan, kunder, leverandører) bị từ chối trước khi hạch toán.
        guard !preview.isStamdataOnly else {
            throw LedgerError("SAF-T-filen inneholder bare stamdata (kontoplan, kunder eller leverandører) uten regnskapstall. Migrering krever inngående balanse eller transaksjoner.")
        }
        let stamdataOnly = preview.isStamdataOnly
        let sourceStartDate: String?
        if stamdataOnly {
            sourceStartDate = nil
        } else {
            guard let start = preview.startDate, DateOnly.isValid(start), migrationDate >= start else {
                throw LedgerError("Overgangsdatoen må være på eller etter starten av SAF-T-perioden.")
            }
            if let lastTransaction = preview.transactionEndDate, migrationDate <= lastTransaction {
                throw LedgerError("Overgangsdatoen må være etter siste bilag i SAF-T-filen (\(lastTransaction)).")
            }
            sourceStartDate = start
        }
        guard state.openingBalances.isEmpty else {
            throw LedgerError("Inngående balanse er allerede importert for dette firmaet. Bruk et nytt testfirma.")
        }
        guard state.journal.isEmpty, state.documents.isEmpty, state.purchases.isEmpty else {
            throw LedgerError("Import kan bare lagres i et firma uten eksisterende bilag.")
        }
        let lines = preview.extractedOpeningBalances.filter { $0.amountOre != 0 }
        if !stamdataOnly {
            guard !lines.isEmpty else { throw LedgerError("SAF-T-filen inneholder ingen inngående balanse.") }
        }
        try VATEngine.requireOpen(date: migrationDate, state: state)
        let debit = try Money.sum(lines.filter { $0.amountOre > 0 }.map(\.amountOre))
        let credit = try Money.sum(lines.filter { $0.amountOre < 0 }.map { -$0.amountOre })
        guard debit == credit else {
            throw LedgerError("Inngående balanse går ikke opp: debet \(Money.format(debit)), kredit \(Money.format(credit)).")
        }
        func closingBalance(_ account: String) throws -> Int64 {
            try Money.sum(lines.filter { $0.account == account }.map(\.amountOre) +
                preview.extractedJournalEntries.flatMap(\.postings).filter { $0.account == account }.map(\.amountOre))
        }
        let receivable = try closingBalance("1500")
        let payable = try Money.negate(closingBalance("2400"))
        let openReceivable = try Money.sum(preview.extractedOpenItems.filter { $0.type == .receivable }.map(\.remainingAmountOre))
        let openPayable = try Money.sum(preview.extractedOpenItems.filter { $0.type == .payable }.map(\.remainingAmountOre))
        guard receivable >= 0, payable >= 0, receivable == openReceivable, payable == openPayable else {
            throw LedgerError("Åpne poster stemmer ikke med konto 1500/2400 (kunder \(Money.format(openReceivable)) / \(Money.format(receivable)), leverandører \(Money.format(openPayable)) / \(Money.format(payable))). Hent åpne fakturaer fra kildesystemet og avstem før import.")
        }
        guard preview.extractedOpenItems.allSatisfy({
            !$0.invoiceNumber.hasPrefix("Saldo-") && !$0.invoiceNumber.isEmpty && DateOnly.isValid($0.dueDate)
        }) else {
            throw LedgerError("SAF-T viser saldo per kunde eller leverandør, men mangler fakturanummer eller forfallsdato for åpne poster. Importer en avstemt åpen-postliste fra kildesystemet før overføring.")
        }

        var next = state
        var addedAccounts: [String] = []
        var knownCodes = Set(next.accounts.map(\.code))
        let importedPaymentCodes = Set(preview.accounts.map(\.code)).union(preview.accountCodesUsed)
        let selectedPaymentCodes = paymentAccountCodes ?? Set(importedPaymentCodes.filter(isImportedPaymentAccount))
        guard selectedPaymentCodes.isSubset(of: importedPaymentCodes),
              selectedPaymentCodes.allSatisfy({ inferredCategory(for: $0) == .asset }) else {
            throw LedgerError("Betalingskontoene må finnes i SAF-T-filen og tilhøre eiendeler.")
        }
        for index in next.accounts.indices where importedPaymentCodes.contains(next.accounts[index].code) &&
            next.accounts[index].category == .asset {
            next.accounts[index].payment = next.accounts[index].payment || selectedPaymentCodes.contains(next.accounts[index].code)
        }
        for index in next.accounts.indices {
            if let imported = preview.accounts.first(where: { $0.code == next.accounts[index].code }) {
                next.accounts[index].saftGroupingCategory = imported.groupingCategory.isEmpty ? nil : imported.groupingCategory
                next.accounts[index].saftGroupingCode = imported.groupingCode.isEmpty ? nil : imported.groupingCode
            }
        }
        // Preserve the entire imported chart, including accounts with a zero opening
        // balance that will be needed for postings after the migration date.
        for account in preview.accounts where !account.code.isEmpty && knownCodes.insert(account.code).inserted {
            next.accounts.append(Account(code: account.code, name: account.name,
                                         category: inferredCategory(for: account.code),
                                         payment: selectedPaymentCodes.contains(account.code),
                                         saftGroupingCategory: account.groupingCategory.isEmpty ? nil : account.groupingCategory,
                                         saftGroupingCode: account.groupingCode.isEmpty ? nil : account.groupingCode))
            addedAccounts.append(account.code)
        }
        for line in lines where knownCodes.insert(line.account).inserted {
            next.accounts.append(Account(code: line.account, name: "Konto \(line.account)",
                                         category: inferredCategory(for: line.account),
                                         payment: selectedPaymentCodes.contains(line.account)))
            addedAccounts.append(line.account)
        }
        for code in preview.accountCodesUsed where knownCodes.insert(code).inserted {
            let name = preview.accounts.first { $0.code == code }?.name ?? "Konto \(code)"
            let imported = preview.accounts.first { $0.code == code }
            next.accounts.append(Account(code: code, name: name, category: inferredCategory(for: code),
                                         payment: selectedPaymentCodes.contains(code),
                                         saftGroupingCategory: imported?.groupingCategory, saftGroupingCode: imported?.groupingCode))
            addedAccounts.append(code)
        }
        next.openingBalances = lines.map {
            OpeningBalanceLine(account: $0.account, amountOre: $0.amountOre, date: sourceStartDate ?? migrationDate,
                               source: "SAF-T", memo: "Inngående balanse fra \(preview.companyName)")
        }

        var addedCustomers = 0
        let existingCustomers = next.customers
        for customer in preview.extractedCustomers where !customer.name.trimmingCharacters(in: .whitespaces).isEmpty {
            let org = digits(customer.organizationNumber)
            let exists = existingCustomers.contains {
                (!org.isEmpty && digits($0.organizationNumber) == org) || $0.name.caseInsensitiveCompare(customer.name) == .orderedSame
            }
            if !exists { next.customers.append(customer); addedCustomers += 1 }
        }
        var addedSuppliers = 0
        let existingSuppliers = next.suppliers
        for supplier in preview.extractedSuppliers where !supplier.name.trimmingCharacters(in: .whitespaces).isEmpty {
            let org = digits(supplier.organizationNumber)
            let exists = existingSuppliers.contains {
                (!org.isEmpty && digits($0.organizationNumber) == org) || $0.name.caseInsensitiveCompare(supplier.name) == .orderedSame
            }
            if !exists { next.suppliers.append(supplier); addedSuppliers += 1 }
        }

        // Import journal entries from SAF-T
        var importedJournals = 0
        var currentVoucherNum = next.nextVoucherNumber
        for entry in preview.extractedJournalEntries {
            let imported = JournalEntry(
                id: entry.id,
                number: currentVoucherNum,
                date: entry.date,
                memo: entry.memo,
                reference: entry.reference,
                postings: entry.postings,
                attachmentPaths: entry.attachmentPaths,
                source: entry.source,
                sourceID: entry.sourceID,
                reversesID: entry.reversesID,
                vat: entry.vat
            )
            next.journal.append(imported)
            currentVoucherNum += 1
            importedJournals += 1
        }
        next.nextVoucherNumber = currentVoucherNum

        // Map and preserve open items
        var finalOpenItems: [MigratedOpenItem] = []
        for var item in preview.extractedOpenItems {
            if item.type == .receivable {
                if let matched = next.customers.first(where: {
                    (!item.partyOrgnr.isEmpty && digits($0.organizationNumber) == digits(item.partyOrgnr)) ||
                    $0.name.caseInsensitiveCompare(item.partyName) == .orderedSame
                }) {
                    item.partyID = matched.id
                    item.partyName = matched.name
                    if item.partyOrgnr.isEmpty { item.partyOrgnr = matched.organizationNumber }
                }
            } else {
                if let matched = next.suppliers.first(where: {
                    (!item.partyOrgnr.isEmpty && digits($0.organizationNumber) == digits(item.partyOrgnr)) ||
                    $0.name.caseInsensitiveCompare(item.partyName) == .orderedSame
                }) {
                    item.partyID = matched.id
                    item.partyName = matched.name
                    if item.partyOrgnr.isEmpty { item.partyOrgnr = matched.organizationNumber }
                }
            }
            finalOpenItems.append(item)
        }
        next.migratedOpenItems = finalOpenItems

        state = next
        return MigrationCommitSummary(
            migrationDate: migrationDate,
            openingBalanceCount: next.openingBalances.count,
            addedAccounts: addedAccounts,
            addedCustomers: addedCustomers,
            addedSuppliers: addedSuppliers,
            totalDebitOre: debit,
            totalCreditOre: credit,
            importedJournalCount: importedJournals,
            openItemCount: finalOpenItems.count
        )
    }
}
