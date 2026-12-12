import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct SAFTAccountSummary: Equatable, Identifiable {
    public let code: String
    public let name: String
    public let groupingCategory: String
    public let groupingCode: String
    public var id: String { code }
    public init(code: String, name: String, groupingCategory: String = "", groupingCode: String = "") {
        self.code = code; self.name = name
        self.groupingCategory = groupingCategory; self.groupingCode = groupingCode
    }
}

public struct SAFTTransactionSummary: Equatable, Identifiable {
    public let sourceID: String
    public let date: String
    public let description: String
    public let debitOre: Int64
    public let creditOre: Int64
    public let lineCount: Int
    public let accountCodes: [String]
    public var id: String { "\(sourceID)|\(date)|\(description)" }
    public var isBalanced: Bool { debitOre == creditOre }
}

/// Read-only inspection of a Norwegian SAF-T Financial XML file. It never changes a ledger.
public struct SAFTImportPreview: Equatable {
    public let version: String
    public let companyName: String
    public let organizationNumber: String
    public let softwareID: String
    public let accounts: [SAFTAccountSummary]
    public let transactions: [SAFTTransactionSummary]
    public let invalidTransactionCount: Int
    public let missingAccountLineCount: Int
    public let startDate: String?
    public let endDate: String?
    public let transactionStartDate: String?
    public let transactionEndDate: String?
    public let extractedCustomers: [Customer]
    public let extractedSuppliers: [Supplier]
    public let extractedOpeningBalances: [OpeningBalanceLine]
    public let extractedJournalEntries: [JournalEntry]
    public let extractedOpenItems: [MigratedOpenItem]
    public let unsupportedTaxCodes: [String]

    public var unbalancedTransactionCount: Int { transactions.filter { !$0.isBalanced }.count }
    public var accountCodesUsed: Set<String> { Set(transactions.flatMap(\.accountCodes)) }
    public var sourceTransactionCount: Int { transactions.count }

    /// FIX2-I: true when the file carries master data only — accounts and/or
    /// customers/suppliers — with zero transactions and zero opening
    /// balances. Per the official SAF-T Financial 1.40 XSD (Skatteetaten)
    /// every content section is optional, so a stamdata-only file is a fully
    /// valid SAF-T file and a legitimate migration import (kontoplan +
    /// kunder + leverandører, 0 bilag). The UI must surface the mode so the
    /// user knows it is not a full import.
    public var isStamdataOnly: Bool {
        transactions.isEmpty && extractedOpeningBalances.isEmpty &&
            (!accounts.isEmpty || !extractedCustomers.isEmpty || !extractedSuppliers.isEmpty)
    }
    /// FIX2-I: true when NOTHING extractable was found — no transactions, no
    /// opening balances and no master data at all.
    public var isCompletelyEmpty: Bool {
        transactions.isEmpty && extractedOpeningBalances.isEmpty && accounts.isEmpty &&
            extractedCustomers.isEmpty && extractedSuppliers.isEmpty
    }

    public init(
        version: String,
        companyName: String,
        organizationNumber: String,
        accounts: [SAFTAccountSummary],
        transactions: [SAFTTransactionSummary],
        invalidTransactionCount: Int,
        missingAccountLineCount: Int,
        startDate: String?,
        endDate: String?,
        transactionStartDate: String?,
        transactionEndDate: String?,
        extractedCustomers: [Customer] = [],
        extractedSuppliers: [Supplier] = [],
        extractedOpeningBalances: [OpeningBalanceLine] = [],
        extractedJournalEntries: [JournalEntry] = [],
        extractedOpenItems: [MigratedOpenItem] = [],
        unsupportedTaxCodes: [String] = [],
        softwareID: String = ""
    ) {
        self.version = version
        self.companyName = companyName
        self.organizationNumber = organizationNumber
        self.softwareID = softwareID
        self.accounts = accounts
        self.transactions = transactions
        self.invalidTransactionCount = invalidTransactionCount
        self.missingAccountLineCount = missingAccountLineCount
        self.startDate = startDate
        self.endDate = endDate
        self.transactionStartDate = transactionStartDate
        self.transactionEndDate = transactionEndDate
        self.extractedCustomers = extractedCustomers
        self.extractedSuppliers = extractedSuppliers
        self.extractedOpeningBalances = extractedOpeningBalances
        self.extractedJournalEntries = extractedJournalEntries
        self.extractedOpenItems = extractedOpenItems
        self.unsupportedTaxCodes = unsupportedTaxCodes
    }

    private static func containsXMLDeclaration(_ token: String, in data: Data) -> Bool {
        let ascii = Array(token.utf8)
        let littleEndian = ascii.flatMap { [$0, UInt8(0)] }
        let bigEndian = ascii.flatMap { [UInt8(0), $0] }
        return data.range(of: Data(ascii)) != nil || data.range(of: Data(littleEndian)) != nil || data.range(of: Data(bigEndian)) != nil
    }

    public static func read(_ data: Data, maximumBytes: Int = 100 * 1024 * 1024) throws -> SAFTImportPreview {
        guard !data.isEmpty, data.count <= maximumBytes else { throw LedgerError("SAF-T-filen er tom eller større enn 100 MB.") }
        guard !Self.containsXMLDeclaration("<!DOCTYPE", in: data), !Self.containsXMLDeclaration("<!ENTITY", in: data) else {
            throw LedgerError("SAF-T-filen inneholder en forbudt XML-definisjon.")
        }
        let delegate = SAFTXMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = false
        guard parser.parse() else {
            throw LedgerError(delegate.failure ?? "XML-filen kunne ikke leses som SAF-T Regnskap.")
        }
        guard let version = delegate.version, ["1.30", "1.40"].contains(version) else {
            throw LedgerError("Bare SAF-T Regnskap 1.30 og 1.40 kan forhåndskontrolleres. Fra 1. januar 2027 er 1.40 eneste gyldige format for nye perioder.")
        }
        // FIX2-I: a file with only master data (stamdata) is a valid SAF-T
        // import — the XSD makes every content section optional. A file with
        // NOTHING extractable is rejected with an honest message instead of
        // the old blanket "no transactions" error.
        let hasTransactions = delegate.sawGeneralLedger && !delegate.transactions.isEmpty
        let hasOpeningBalances = !delegate.openingBalances.isEmpty
        let hasStamdata = !delegate.accounts.isEmpty || !delegate.customers.isEmpty || !delegate.suppliers.isEmpty
        guard hasTransactions || hasOpeningBalances || hasStamdata else {
            throw LedgerError("SAF-T-filen inneholder ingen data som kan migreres — verken transaksjoner, åpningssaldoer eller stamdata (kontoer, kunder, leverandører).")
        }
        let dates = delegate.transactions.map(\.date).filter(DateOnly.isValid).sorted()
        let reportStartDate = delegate.selectionStartDate.flatMap { DateOnly.isValid($0) ? $0 : nil } ?? dates.first
        let reportEndDate = delegate.selectionEndDate.flatMap { DateOnly.isValid($0) ? $0 : nil } ?? dates.last
        delegate.finalizeOpenItems()
        return SAFTImportPreview(
            version: version,
            companyName: delegate.companyName,
            organizationNumber: delegate.organizationNumber,
            accounts: delegate.accounts.values.sorted { $0.code < $1.code },
            transactions: delegate.transactions,
            invalidTransactionCount: delegate.invalidTransactionCount,
            missingAccountLineCount: delegate.missingAccountLineCount,
            startDate: reportStartDate,
            endDate: reportEndDate,
            transactionStartDate: dates.first,
            transactionEndDate: dates.last,
            extractedCustomers: delegate.customers,
            extractedSuppliers: delegate.suppliers,
            extractedOpeningBalances: delegate.openingBalances,
            extractedJournalEntries: delegate.journalEntries,
            extractedOpenItems: delegate.openItems,
            unsupportedTaxCodes: delegate.unsupportedTaxCodes.sorted(),
            softwareID: delegate.softwareID
        )
    }
}

private final class SAFTXMLReader: NSObject, XMLParserDelegate {
    private struct Frame { let name: String; var text: String }
    private struct CustomerBuilder {
        var id = ""
        var name = ""
        var organizationNumber = ""
        var address = ""
        var postalCode = ""
        var city = ""
        var phone = ""
        var email = ""
        var openingDebitOre: Int64 = 0
        var openingCreditOre: Int64 = 0
    }
    private struct SupplierBuilder {
        var id = ""
        var name = ""
        var organizationNumber = ""
        var address = ""
        var postalCode = ""
        var city = ""
        var phone = ""
        var email = ""
        var openingDebitOre: Int64 = 0
        var openingCreditOre: Int64 = 0
    }
    private struct AccountBuilder {
        var code = ""
        var name = ""
        var groupingCategory = ""
        var groupingCode = ""
        var openingDebitOre: Int64 = 0
        var openingCreditOre: Int64 = 0
    }
    private struct LineBuilder {
        var account = ""
        var debit: Int64 = 0
        var credit: Int64 = 0
        var customerID = ""
        var supplierID = ""
        var sourceDocumentID = ""
        var description = ""
        var dueDate = ""
        var taxes: [TaxBuilder] = []
    }
    private struct TaxBuilder {
        var code = ""
        var standardCode = ""
        var baseOre: Int64?
        var debitTaxOre: Int64 = 0
        var creditTaxOre: Int64 = 0
        var invalid = false
    }
    private struct TransactionBuilder {
        var id = ""
        var date = ""
        var description = ""
        var debit: Int64 = 0
        var credit: Int64 = 0
        var lines = 0
        var accountCodes = Set<String>()
        var missingAccountLines = 0
        var invalid = false
        var lineItems: [LineBuilder] = []
    }

    private var stack: [Frame] = []
    private var currentAccount: AccountBuilder?
    private var currentCustomer: CustomerBuilder?
    private var currentSupplier: SupplierBuilder?
    private var currentLine: LineBuilder?
    private var currentTaxInformation: TaxBuilder?
    private var currentTaxCodeDetail: TaxBuilder?
    private var standardTaxCodes: [String: String] = [:]
    private var currentTransaction: TransactionBuilder?
    private(set) var version: String?
    private(set) var companyName = ""
    private(set) var organizationNumber = ""
    private(set) var softwareID = ""
    private(set) var sawGeneralLedger = false
    private(set) var accounts: [String: SAFTAccountSummary] = [:]
    private(set) var customers: [Customer] = []
    private(set) var suppliers: [Supplier] = []
    private(set) var openingBalances: [OpeningBalanceLine] = []
    private(set) var transactions: [SAFTTransactionSummary] = []
    private(set) var journalEntries: [JournalEntry] = []
    private(set) var openItems: [MigratedOpenItem] = []
    private(set) var unsupportedTaxCodes = Set<String>()
    private var customerBuilders: [CustomerBuilder] = []
    private var supplierBuilders: [SupplierBuilder] = []
    private var customerPostings: [String: (debit: Int64, credit: Int64, name: String, orgnr: String, lastDoc: String, lastDate: String)] = [:]
    private var supplierPostings: [String: (debit: Int64, credit: Int64, name: String, orgnr: String, lastDoc: String, lastDate: String)] = [:]
    private(set) var invalidTransactionCount = 0
    private(set) var missingAccountLineCount = 0
    private(set) var failure: String?
    private(set) var selectionStartDate: String?
    private(set) var selectionEndDate: String?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let name = Self.localName(elementName, qualifiedName: qName)
        stack.append(Frame(name: name, text: ""))
        if stack.count == 1 {
            let namespaceVersion = namespaceURI?.split(separator: ":").last.map(String.init)
            if let namespaceVersion, namespaceVersion.first?.isNumber == true { version = namespaceVersion }
        }
        if name == "GeneralLedgerEntries" { sawGeneralLedger = true }
        if name == "Account", stack.dropLast().contains(where: { $0.name == "MasterFiles" }) { currentAccount = AccountBuilder() }
        if name == "Customer", stack.dropLast().contains(where: { $0.name == "Customers" }) { currentCustomer = CustomerBuilder() }
        if name == "Supplier", stack.dropLast().contains(where: { $0.name == "Suppliers" }) { currentSupplier = SupplierBuilder() }
        if name == "Transaction", stack.dropLast().contains(where: { $0.name == "GeneralLedgerEntries" }) { currentTransaction = TransactionBuilder() }
        if name == "Line", currentTransaction != nil { currentLine = LineBuilder() }
        if name == "TaxInformation", currentLine != nil { currentTaxInformation = TaxBuilder() }
        if name == "TaxCodeDetails", currentLine == nil { currentTaxCodeDetail = TaxBuilder() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        for index in stack.indices { stack[index].text += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let text = String(data: CDATABlock, encoding: .utf8) else { return }
        self.parser(parser, foundCharacters: text)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard let frame = stack.popLast() else { return }
        let name = Self.localName(elementName, qualifiedName: qName)
        let value = frame.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let versionText = value.nilIfEmpty, name == "AuditFileVersion" { version = versionText }
        if name == "SoftwareID", stack.last?.name == "Header" { softwareID = value }
        if stack.contains(where: { $0.name == "Header" }), stack.last?.name == "SelectionCriteria" {
            if name == "SelectionStartDate" || name == "PeriodStart" { selectionStartDate = String(value.prefix(10)) }
            if name == "SelectionEndDate" || name == "PeriodEnd" { selectionEndDate = String(value.prefix(10)) }
        }
        if currentTaxCodeDetail != nil, stack.contains(where: { $0.name == "TaxCodeDetails" }) || name == "TaxCodeDetails" {
            if name == "TaxCode", stack.last?.name == "TaxCodeDetails" { currentTaxCodeDetail?.code = value }
            if name == "StandardTaxCode", stack.last?.name == "TaxCodeDetails" { currentTaxCodeDetail?.standardCode = value }
            if name == "TaxCodeDetails", let detail = currentTaxCodeDetail {
                if !detail.code.isEmpty && !detail.standardCode.isEmpty { standardTaxCodes[detail.code] = detail.standardCode }
                currentTaxCodeDetail = nil
            }
        }
        if currentTaxInformation != nil, stack.contains(where: { $0.name == "TaxInformation" }) || name == "TaxInformation" {
            if name == "TaxCode", stack.last?.name == "TaxInformation" { currentTaxInformation?.code = value }
            if name == "TaxBase", stack.last?.name == "TaxInformation" {
                if let amount = Self.amountOre(value) { currentTaxInformation?.baseOre = amount }
                else { currentTaxInformation?.invalid = true }
            }
            if name == "DebitTaxAmount" {
                if let amount = Self.amountOre(value) { currentTaxInformation?.debitTaxOre = amount }
                else { currentTaxInformation?.invalid = true }
            }
            if name == "CreditTaxAmount" {
                if let amount = Self.amountOre(value) { currentTaxInformation?.creditTaxOre = amount }
                else { currentTaxInformation?.invalid = true }
            }
            if name == "TaxInformation", let tax = currentTaxInformation {
                currentLine?.taxes.append(tax)
                if tax.invalid { currentTransaction?.invalid = true }
                currentTaxInformation = nil
            }
        }

        if currentAccount != nil {
            if name == "AccountID" { currentAccount?.code = value }
            // SAF-T 1.30/1.40 uses AccountDescription. Keep Description as a
            // fallback for older/non-standard exports, scoped to the account.
            if name == "AccountDescription" || (name == "Description" && stack.last?.name == "Account") {
                currentAccount?.name = value
            }
            if name == "GroupingCategory" { currentAccount?.groupingCategory = value }
            if name == "GroupingCode" { currentAccount?.groupingCode = value }
            if name == "OpeningDebitBalance" {
                if let amount = Self.amountOre(value) { currentAccount?.openingDebitOre = amount }
            }
            if name == "OpeningCreditBalance" {
                if let amount = Self.amountOre(value) { currentAccount?.openingCreditOre = amount }
            }
            if name == "Account", let account = currentAccount {
                if !account.code.isEmpty {
                    accounts[account.code] = SAFTAccountSummary(code: account.code, name: account.name,
                                                               groupingCategory: account.groupingCategory,
                                                               groupingCode: account.groupingCode)
                    if account.openingDebitOre > 0 || account.openingCreditOre > 0 {
                        let netOre = account.openingDebitOre - account.openingCreditOre
                        openingBalances.append(OpeningBalanceLine(
                            account: account.code,
                            amountOre: netOre,
                            date: selectionStartDate ?? "2026-01-01",
                            source: "SAF-T",
                            memo: "SAF-T Inngående balanse"
                        ))
                    }
                }
                currentAccount = nil
            }
        }

        if currentCustomer != nil {
            if name == "CustomerID" { currentCustomer?.id = value }
            if name == "Name" { currentCustomer?.name = value }
            if name == "RegistrationNumber", stack.last?.name == "Customer" {
                currentCustomer?.organizationNumber = value
            } else if name == "TaxRegistrationNumber", currentCustomer?.organizationNumber.isEmpty == true {
                currentCustomer?.organizationNumber = value
            }
            if name == "AddressDetail" || name == "StreetName" { currentCustomer?.address = value }
            if name == "PostalCode" { currentCustomer?.postalCode = value }
            if name == "City" { currentCustomer?.city = value }
            if name == "Telephone" || name == "Phone" { currentCustomer?.phone = value }
            if name == "Email" { currentCustomer?.email = value }
            if name == "OpeningDebitBalance" { if let amount = Self.amountOre(value) { currentCustomer?.openingDebitOre = amount } }
            if name == "OpeningCreditBalance" { if let amount = Self.amountOre(value) { currentCustomer?.openingCreditOre = amount } }
            if name == "Customer", let c = currentCustomer {
                if !c.name.isEmpty {
                    customerBuilders.append(c)
                    var cust = Customer()
                    cust.name = c.name
                    cust.organizationNumber = c.organizationNumber
                    cust.address = c.address
                    cust.postalCode = c.postalCode
                    cust.city = c.city
                    cust.phone = c.phone
                    cust.email = c.email
                    customers.append(cust)
                }
                currentCustomer = nil
            }
        }

        if currentSupplier != nil {
            if name == "SupplierID" { currentSupplier?.id = value }
            if name == "Name" { currentSupplier?.name = value }
            if name == "RegistrationNumber", stack.last?.name == "Supplier" {
                currentSupplier?.organizationNumber = value
            } else if name == "TaxRegistrationNumber", currentSupplier?.organizationNumber.isEmpty == true {
                currentSupplier?.organizationNumber = value
            }
            if name == "AddressDetail" || name == "StreetName" { currentSupplier?.address = value }
            if name == "PostalCode" { currentSupplier?.postalCode = value }
            if name == "City" { currentSupplier?.city = value }
            if name == "Telephone" || name == "Phone" { currentSupplier?.phone = value }
            if name == "Email" { currentSupplier?.email = value }
            if name == "OpeningDebitBalance" { if let amount = Self.amountOre(value) { currentSupplier?.openingDebitOre = amount } }
            if name == "OpeningCreditBalance" { if let amount = Self.amountOre(value) { currentSupplier?.openingCreditOre = amount } }
            if name == "Supplier", let s = currentSupplier {
                if !s.name.isEmpty {
                    supplierBuilders.append(s)
                    var sup = Supplier()
                    sup.name = s.name
                    sup.organizationNumber = s.organizationNumber
                    sup.address = s.address
                    sup.postalCode = s.postalCode
                    sup.city = s.city
                    sup.phone = s.phone
                    sup.email = s.email
                    suppliers.append(sup)
                }
                currentSupplier = nil
            }
        }

        if currentTransaction != nil {
            if name == "TransactionID", currentLine == nil { currentTransaction?.id = value }
            if name == "TransactionDate" { currentTransaction?.date = String(value.prefix(10)) }
            if name == "Description", currentLine == nil, !value.isEmpty { currentTransaction?.description = value }
            if name == "AccountID", currentLine != nil { currentLine?.account = value }
            if name == "DebitAmount", currentLine != nil {
                if let amount = Self.amountOre(value) { currentLine?.debit = amount }
                else { currentTransaction?.invalid = true }
            }
            if name == "CreditAmount", currentLine != nil {
                if let amount = Self.amountOre(value) { currentLine?.credit = amount }
                else { currentTransaction?.invalid = true }
            }
            if name == "CustomerID", currentLine != nil { currentLine?.customerID = value }
            if name == "SupplierID", currentLine != nil { currentLine?.supplierID = value }
            if name == "SourceDocumentID", currentLine != nil { currentLine?.sourceDocumentID = value }
            if name == "Description", currentLine != nil, !value.isEmpty { currentLine?.description = value }
            if name == "DueDate", currentLine != nil { currentLine?.dueDate = String(value.prefix(10)) }
            if name == "ReferenceNumber", currentLine != nil, currentLine?.sourceDocumentID.isEmpty == true {
                currentLine?.sourceDocumentID = value
            }
            if name == "Line", let line = currentLine {
                if var transaction = currentTransaction {
                    transaction.lines += 1
                    transaction.debit = Self.safeAdd(transaction.debit, line.debit)
                    transaction.credit = Self.safeAdd(transaction.credit, line.credit)
                    if line.account.isEmpty {
                        transaction.missingAccountLines += 1
                        transaction.invalid = true
                    } else {
                        transaction.accountCodes.insert(line.account)
                    }
                    transaction.lineItems.append(line)
                    currentTransaction = transaction
                }
                currentLine = nil
            }
            if name == "Transaction", let transaction = currentTransaction {
                if !DateOnly.isValid(transaction.date) || transaction.id.isEmpty || transaction.lines == 0 { currentTransaction?.invalid = true }
                if transaction.missingAccountLines > 0 { missingAccountLineCount += transaction.missingAccountLines }
                if transaction.invalid { invalidTransactionCount += 1 }
                transactions.append(SAFTTransactionSummary(
                    sourceID: transaction.id.isEmpty ? "(mangler ID)" : transaction.id,
                    date: transaction.date,
                    description: transaction.description,
                    debitOre: transaction.debit,
                    creditOre: transaction.credit,
                    lineCount: transaction.lines,
                    accountCodes: transaction.accountCodes.sorted()
                ))

                if !transaction.invalid && transaction.debit == transaction.credit && DateOnly.isValid(transaction.date) {
                    var postings: [Posting] = []
                    var vatRows: [VATBreakdown] = []
                    for item in transaction.lineItems {
                        let netOre = item.debit - item.credit
                        if netOre != 0 && !item.account.isEmpty {
                            postings.append(Posting(account: item.account, amountOre: netOre))
                        }
                        for tax in item.taxes {
                            let standard = standardTaxCodes[tax.code] ?? (tax.code == "10" ? "1" : tax.code)
                            if standard == "0" && tax.debitTaxOre == 0 && tax.creditTaxOre == 0 { continue }
                            guard let code = VATCode(rawValue: standard), code != .none else {
                                unsupportedTaxCodes.insert(tax.code.isEmpty ? "(mangler kode)" : tax.code)
                                continue
                            }
                            let taxOre = code.isOutput ? tax.debitTaxOre - tax.creditTaxOre : tax.creditTaxOre - tax.debitTaxOre
                            let baseOre = tax.baseOre.map { netOre < 0 ? -$0 : $0 } ?? netOre
                            vatRows.append(VATBreakdown(code: code, baseOre: code.isOutput ? -baseOre : baseOre, taxOre: taxOre))
                        }
                        if item.account == "1500" {
                            let partyKey = !item.customerID.isEmpty ? item.customerID : transaction.id
                            let current = customerPostings[partyKey] ?? (debit: 0, credit: 0, name: "", orgnr: "", lastDoc: "", lastDate: "")
                            let matchedCust = customers.first(where: { !item.customerID.isEmpty && $0.name.contains(item.customerID) })
                            customerPostings[partyKey] = (
                                debit: current.debit + item.debit,
                                credit: current.credit + item.credit,
                                name: current.name.isEmpty ? (matchedCust?.name ?? (!item.customerID.isEmpty ? item.customerID : "Kunde \(partyKey)")) : current.name,
                                orgnr: current.orgnr.isEmpty ? (matchedCust?.organizationNumber ?? "") : current.orgnr,
                                lastDoc: !item.sourceDocumentID.isEmpty ? item.sourceDocumentID : current.lastDoc,
                                lastDate: transaction.date
                            )
                        }
                        if item.account == "2400" {
                            let partyKey = !item.supplierID.isEmpty ? item.supplierID : transaction.id
                            let current = supplierPostings[partyKey] ?? (debit: 0, credit: 0, name: "", orgnr: "", lastDoc: "", lastDate: "")
                            let matchedSupp = suppliers.first(where: { !item.supplierID.isEmpty && $0.name.contains(item.supplierID) })
                            supplierPostings[partyKey] = (
                                debit: current.debit + item.debit,
                                credit: current.credit + item.credit,
                                name: current.name.isEmpty ? (matchedSupp?.name ?? (!item.supplierID.isEmpty ? item.supplierID : "Leverandør \(partyKey)")) : current.name,
                                orgnr: current.orgnr.isEmpty ? (matchedSupp?.organizationNumber ?? "") : current.orgnr,
                                lastDoc: !item.sourceDocumentID.isEmpty ? item.sourceDocumentID : current.lastDoc,
                                lastDate: transaction.date
                            )
                        }
                    }
                    if postings.count >= 2, (try? Money.sum(postings.map(\.amountOre))) == 0 {
                        let memoText = transaction.description.trimmingCharacters(in: .whitespacesAndNewlines)
                        let entry = JournalEntry(
                            id: UUID(),
                            number: journalEntries.count + 1,
                            date: transaction.date,
                            memo: memoText.isEmpty ? "SAF-T \(transaction.id)" : memoText,
                            reference: transaction.id,
                            postings: postings,
                            attachmentPaths: [],
                            source: .manual,
                            sourceID: nil,
                            reversesID: nil,
                            vat: vatRows
                        )
                        journalEntries.append(entry)
                    }
                }
                currentTransaction = nil
                currentLine = nil
            }
        }

        // SAF-T 1.30/1.40 puts company details under Header/Company. Some
        // exporters use the older flat CompanyName/TaxRegistrationNumber
        // elements, so accept both while keeping similarly named customer or
        // supplier fields out of the company profile.
        if currentTransaction == nil, stack.contains(where: { $0.name == "Header" }) {
            if name == "CompanyName" { companyName = value }
            if name == "TaxRegistrationNumber", organizationNumber.isEmpty { organizationNumber = value }
            if stack.last?.name == "Company" {
                if name == "Name" { companyName = value }
                if name == "RegistrationNumber" { organizationNumber = value }
            }
        }
    }

    func finalizeOpenItems() {
        openItems.removeAll()
        // SAF-T party balances describe the start of the period. Combine them
        // with movements for the same party before estimating a closing balance;
        // treating each positive opening and each positive movement as a separate
        // invoice counts invoices paid during the period twice.
        let customerKeys = Set(customerBuilders.map { $0.id.isEmpty ? $0.name : $0.id })
        let supplierKeys = Set(supplierBuilders.map { $0.id.isEmpty ? $0.name : $0.id })
        for c in customerBuilders {
            let key = c.id.isEmpty ? c.name : c.id
            let movement = customerPostings[key]
            let lastDate = movement?.lastDate ?? ""
            let net = c.openingDebitOre - c.openingCreditOre + (movement?.debit ?? 0) - (movement?.credit ?? 0)
            guard net > 0 else { continue }
            openItems.append(MigratedOpenItem(
                type: .receivable,
                partyID: nil,
                partyName: c.name,
                partyOrgnr: c.organizationNumber,
                invoiceNumber: "Saldo-\(key)",
                invoiceDate: lastDate.isEmpty ? (selectionStartDate ?? "2026-01-01") : lastDate,
                dueDate: "",
                originalAmountOre: net,
                remainingAmountOre: net
            ))
        }
        for s in supplierBuilders {
            let key = s.id.isEmpty ? s.name : s.id
            let movement = supplierPostings[key]
            let lastDate = movement?.lastDate ?? ""
            let net = s.openingCreditOre - s.openingDebitOre + (movement?.credit ?? 0) - (movement?.debit ?? 0)
            guard net > 0 else { continue }
            openItems.append(MigratedOpenItem(
                type: .payable,
                partyID: nil,
                partyName: s.name,
                partyOrgnr: s.organizationNumber,
                invoiceNumber: "Saldo-\(key)",
                invoiceDate: lastDate.isEmpty ? (selectionStartDate ?? "2026-01-01") : lastDate,
                dueDate: "",
                originalAmountOre: net,
                remainingAmountOre: net
            ))
        }
        for (key, data) in customerPostings where !customerKeys.contains(key) {
            let net = data.debit - data.credit
            if net > 0 {
                openItems.append(MigratedOpenItem(
                    type: .receivable,
                    partyID: nil,
                    partyName: data.name,
                    partyOrgnr: data.orgnr,
                    invoiceNumber: "Saldo-\(key)",
                    invoiceDate: data.lastDate.isEmpty ? (selectionStartDate ?? "2026-01-01") : data.lastDate,
                    dueDate: "",
                    originalAmountOre: net,
                    remainingAmountOre: net
                ))
            }
        }
        for (key, data) in supplierPostings where !supplierKeys.contains(key) {
            let net = data.credit - data.debit
            if net > 0 {
                openItems.append(MigratedOpenItem(
                    type: .payable,
                    partyID: nil,
                    partyName: data.name,
                    partyOrgnr: data.orgnr,
                    invoiceNumber: "Saldo-\(key)",
                    invoiceDate: data.lastDate.isEmpty ? (selectionStartDate ?? "2026-01-01") : data.lastDate,
                    dueDate: "",
                    originalAmountOre: net,
                    remainingAmountOre: net
                ))
            }
        }
        // A party-free export can still expose only a control-account balance.
        // This is a review placeholder, not an invoice with a known due date.
        func controlBalance(_ account: String) -> Int64 {
            openingBalances.filter { $0.account == account }.reduce(0) { $0 + $1.amountOre }
                + journalEntries.flatMap(\.postings).filter { $0.account == account }.reduce(0) { $0 + $1.amountOre }
        }
        if openItems.filter({ $0.type == .receivable }).isEmpty,
           controlBalance("1500") > 0 {
            let amount = controlBalance("1500")
            openItems.append(MigratedOpenItem(
                type: .receivable,
                partyID: nil,
                partyName: "Kundefordringer (saldokontroll)",
                partyOrgnr: "",
                invoiceNumber: "Saldo-1500",
                invoiceDate: selectionStartDate ?? "2026-01-01",
                dueDate: "",
                originalAmountOre: amount,
                remainingAmountOre: amount
            ))
        }
        if openItems.filter({ $0.type == .payable }).isEmpty,
           controlBalance("2400") < 0 {
            let absAmt = -controlBalance("2400")
            openItems.append(MigratedOpenItem(
                type: .payable,
                partyID: nil,
                partyName: "Leverandørgjeld (saldokontroll)",
                partyOrgnr: "",
                invoiceNumber: "Saldo-2400",
                invoiceDate: selectionStartDate ?? "2026-01-01",
                dueDate: "",
                originalAmountOre: absAmt,
                remainingAmountOre: absAmt
            ))
        }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        failure = "XML-feil: \(parseError.localizedDescription)"
    }

    private static func localName(_ element: String, qualifiedName: String?) -> String {
        let candidate = qualifiedName ?? element
        return candidate.split(separator: ":").last.map(String.init) ?? candidate
    }

    private static func amountOre(_ text: String) -> Int64? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), value >= 0 else { return nil }
        var source = value
        var scaled = Decimal()
        guard NSDecimalMultiplyByPowerOf10(&scaled, &source, 2, .plain) == .noError else { return nil }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        guard rounded >= Decimal(0), rounded <= Decimal(Int64.max) else { return nil }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    private static func safeAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? Int64.max : sum
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
