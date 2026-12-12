import CryptoKit
import Foundation

public struct LedgerError: Error, LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct CompanyBankAccount: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var type = "bank"
    public var provider: String = ""
    public var name = ""
    public var accountNumber = ""
    public var accountCode = "1920"
    public var iban: String? = ""
    public var bic: String? = ""
    public var isDefault = false
    /// Round 9 (P1/P2-B2): the user's choice to hide this bank from
    /// the reconciliation overview. Round 8B kept the flag only in
    /// the WebApp's in-memory company details, so it silently reset
    /// on every restart; it is now part of the persisted record,
    /// keyed by the bank's stable id. Decoded with a default of
    /// false so existing ledgers stay readable.
    public var hideFromReconciliation = false

    public init(id: UUID = UUID(), type: String = "bank", provider: String = "", name: String = "", accountNumber: String = "", accountCode: String = "1920", iban: String? = "", bic: String? = "", isDefault: Bool = false, hideFromReconciliation: Bool = false) {
        self.id = id
        self.type = type
        self.provider = provider
        self.name = name
        self.accountNumber = accountNumber
        self.accountCode = accountCode
        self.iban = iban
        self.bic = bic
        self.isDefault = isDefault
        self.hideFromReconciliation = hideFromReconciliation
    }

    /// Round 9 (P1-B2): whether this account can be reconciled
    /// against imported bank statements. Capability follows the
    /// account TYPE, never the GL code: the Round 8B selector
    /// inferred "bank" from 192x payment accounts, which let a
    /// payment-service account (Vipps, GL 1925) pose as a bank.
    /// Ordinary deposit accounts — including foreign-currency
    /// accounts, overdraft facilities and the skattetrekk account,
    /// which remains a real (no longer statutorily blocked) bank
    /// deposit — reconcile against statements. Payment services,
    /// credit cards and share accounts settle through other
    /// accounts and never appear as reconciliation banks.
    public var supportsBankStatementReconciliation: Bool {
        switch type {
        case "bank", "vanlig", "utenlandsk", "skattetrekk", "kassekreditt": return true
        default: return false
        }
    }

    /// Round 9 Architecture (Directive §4 / Part B1):
    /// Whether a category represents a bank account.
    public static func isBankCategory(_ category: String) -> Bool {
        switch category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "bank", "vanlig", "skattetrekk", "kassekreditt", "utenlandsk":
            return true
        default:
            return false
        }
    }

    /// Round 9 Architecture (Directive §4 / Part B1):
    /// Default GL by category, assigned when the user does not open the advanced view.
    public static func defaultGLCode(for category: String, provider: String = "", chart: [Account]? = nil, company: Company? = nil) -> String {
        let p = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let c = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let bankDefault = company?.bankAccounts.first(where: { $0.isDefault })?.accountCode ?? "1920"

        switch c {
        case "bank", "vanlig", "utenlandsk", "kassekreditt":
            return bankDefault
        case "skattetrekk":
            return "1950"
        case "wallet", "paymentservice", "betalingstjeneste":
            if p.contains("vipps") {
                if chart == nil || chart!.contains(where: { $0.code == "1925" }) { return "1925" }
            } else if p.contains("paypal") {
                if chart != nil && chart!.contains(where: { $0.code == "1980" }) { return "1980" }
                if chart != nil && chart!.contains(where: { $0.code == "1927" }) { return "1927" }
                if chart != nil && chart!.contains(where: { $0.code == "1925" }) { return "1925" }
            } else if p.contains("stripe") || p.contains("klarna") || p.contains("zettle") {
                if chart != nil && chart!.contains(where: { $0.code == "1927" }) { return "1927" }
                if chart != nil && chart!.contains(where: { $0.code == "1925" }) { return "1925" }
            }
            if chart != nil && chart!.contains(where: { $0.code == "1925" }) { return "1925" }
            return bankDefault
        case "other", "annet":
            return bankDefault
        default:
            return bankDefault
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, provider, name, accountNumber, accountCode, iban, bic, isDefault, hideFromReconciliation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "bank"
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        accountNumber = try c.decodeIfPresent(String.self, forKey: .accountNumber) ?? ""
        accountCode = try c.decodeIfPresent(String.self, forKey: .accountCode) ?? "1920"
        iban = try c.decodeIfPresent(String.self, forKey: .iban)
        bic = try c.decodeIfPresent(String.self, forKey: .bic)
        isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        hideFromReconciliation = try c.decodeIfPresent(Bool.self, forKey: .hideFromReconciliation) ?? false
    }
}

public struct Company: Codable, Equatable {
    public var businessForm: BusinessForm? = .enk
    public var name = ""
    public var organizationNumber = ""
    public var address = ""
    public var postalCode = ""
    public var city = ""
    public var bankAccount = ""
    public var bankAccounts: [CompanyBankAccount] = []
    public var email = ""
    public var industry: String? = ""
    public var logoPath: String?
    public var registeredInForetaksregisteret = false
    public var defaultInterestMethod: InterestMethod?
    public init() {}
    public var selectedBusinessForm: BusinessForm { businessForm ?? .enk }

    public var effectiveBankAccounts: [CompanyBankAccount] {
        if !bankAccounts.isEmpty { return bankAccounts }
        if !bankAccount.isEmpty {
            return [CompanyBankAccount(id: Self.deterministicLegacyBankAccountID(organizationNumber: organizationNumber, accountNumber: bankAccount),
                                       name: "Driftskonto", accountNumber: bankAccount, accountCode: "1920", isDefault: true)]
        }
        return []
    }

    /// Round 9 (P1-B1): the legacy single-account fallback used to
    /// mint a FRESH random UUID on every read, so one and the same
    /// bank carried a different identity in every bridge snapshot
    /// (Work's Round 8B bridge probe observed two different ids for
    /// the same bank within one session). The fallback id is now
    /// derived deterministically — SHA-256 over a versioned seed of
    /// the company organization number and the digits-only account
    /// number, laid out as a version-5 UUID: the same company and
    /// account number yield the same id on every read and every
    /// device, and a different account number can never collapse
    /// into the same bank. The GL account code alone never
    /// synthesizes an identity. A company that later records real
    /// `bankAccounts` replaces the fallback explicitly; nothing is
    /// migrated silently.
    public static func deterministicLegacyBankAccountID(organizationNumber: String, accountNumber: String) -> UUID {
        let digits = accountNumber.filter { $0.isNumber }
        let seed = "mini-regnskap-legacy-bank-v1|\(organizationNumber)|\(digits)"
        let digest = SHA256.hash(data: Data(seed.utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50 // UUID version 5
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 4122 variant
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private enum CodingKeys: String, CodingKey {
        case businessForm, name, organizationNumber, address, postalCode, city, bankAccount, bankAccounts, email, industry, logoPath, registeredInForetaksregisteret, defaultInterestMethod
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        businessForm = try c.decodeIfPresent(BusinessForm.self, forKey: .businessForm) ?? .enk
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        organizationNumber = try c.decodeIfPresent(String.self, forKey: .organizationNumber) ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        postalCode = try c.decodeIfPresent(String.self, forKey: .postalCode) ?? ""
        city = try c.decodeIfPresent(String.self, forKey: .city) ?? ""
        bankAccount = try c.decodeIfPresent(String.self, forKey: .bankAccount) ?? ""
        bankAccounts = try c.decodeIfPresent([CompanyBankAccount].self, forKey: .bankAccounts) ?? []
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        industry = try c.decodeIfPresent(String.self, forKey: .industry) ?? ""
        logoPath = try c.decodeIfPresent(String.self, forKey: .logoPath)
        registeredInForetaksregisteret = try c.decodeIfPresent(Bool.self, forKey: .registeredInForetaksregisteret) ?? false
        defaultInterestMethod = try c.decodeIfPresent(InterestMethod.self, forKey: .defaultInterestMethod)
    }
}

public enum BusinessForm: String, Codable, CaseIterable { case enk, asCompany = "as" }

public struct Customer: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var name = ""
    public var organizationNumber = ""
    public var address = ""
    public var postalCode = ""
    public var city = ""
    public var email = ""
    public var phone = ""
    public init() {}
    public init(id: UUID = UUID(), name: String, organizationNumber: String = "", address: String = "", postalCode: String = "", city: String = "", email: String = "", phone: String = "") {
        self.id = id
        self.name = name
        self.organizationNumber = organizationNumber
        self.address = address
        self.postalCode = postalCode
        self.city = city
        self.email = email
        self.phone = phone
    }
    private enum CodingKeys: String, CodingKey { case id, name, organizationNumber, address, postalCode, city, email, phone }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        organizationNumber = try c.decode(String.self, forKey: .organizationNumber)
        address = try c.decode(String.self, forKey: .address)
        postalCode = try c.decode(String.self, forKey: .postalCode)
        city = try c.decode(String.self, forKey: .city)
        email = try c.decode(String.self, forKey: .email)
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
    }
}

public struct Supplier: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var name = ""
    public var organizationNumber = ""
    public var address = ""
    public var postalCode = ""
    public var city = ""
    public var email = ""
    public var phone = ""
    public init() {}
    public init(id: UUID = UUID(), name: String, organizationNumber: String = "", address: String = "", postalCode: String = "", city: String = "", email: String = "", phone: String = "") {
        self.id = id
        self.name = name
        self.organizationNumber = organizationNumber
        self.address = address
        self.postalCode = postalCode
        self.city = city
        self.email = email
        self.phone = phone
    }
    private enum CodingKeys: String, CodingKey { case id, name, organizationNumber, address, postalCode, city, email, phone }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        organizationNumber = try c.decodeIfPresent(String.self, forKey: .organizationNumber) ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        postalCode = try c.decodeIfPresent(String.self, forKey: .postalCode) ?? ""
        city = try c.decodeIfPresent(String.self, forKey: .city) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
    }
}

public struct InvoiceLine: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var description = ""
    public var quantity: Decimal = 1
    public var unit = "stk"
    public var unitPriceOre: Int64 = 0
    // Hundredths of one percent: 1,000 means a 10% line discount.
    public var discountBasisPoints: Int = 0
    public var revenueAccount = "3200"
    public var taxCode: VATCode = .none
    // A credit's amount is the change in the rounded cumulative credited quantity.
    // This freezes øre rounding without altering the original price or description.
    internal var settledTotalOre: Int64?
    internal var settledTaxOre: Int64?
    public init() {}
    public var totalOre: Int64 {
        settledTotalOre ?? ((try? Money.lineTotal(quantity: quantity, unitPriceOre: unitPriceOre, discountBasisPoints: discountBasisPoints)) ?? 0)
    }
    public var netTotalOre: Int64 { totalOre }
    public var vatTotalOre: Int64 { settledTaxOre ?? ((try? Money.tax(onNet: totalOre, percent: taxCode.ratePercent)) ?? 0) }
    public var grossTotalOre: Int64 { Money.safeSum([netTotalOre, vatTotalOre]) }
    private enum CodingKeys: String, CodingKey { case id, description, quantity, unit, unitPriceOre, discountBasisPoints, revenueAccount, taxCode, settledTotalOre, settledTaxOre }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); description = try c.decode(String.self, forKey: .description)
        quantity = try c.decode(Decimal.self, forKey: .quantity); unit = try c.decode(String.self, forKey: .unit)
        unitPriceOre = try c.decode(Int64.self, forKey: .unitPriceOre); revenueAccount = try c.decode(String.self, forKey: .revenueAccount)
        discountBasisPoints = try c.decodeIfPresent(Int.self, forKey: .discountBasisPoints) ?? 0
        taxCode = try c.decodeIfPresent(VATCode.self, forKey: .taxCode) ?? .none
        settledTotalOre = try c.decodeIfPresent(Int64.self, forKey: .settledTotalOre)
        settledTaxOre = try c.decodeIfPresent(Int64.self, forKey: .settledTaxOre)
    }
}

public struct InvoiceDraft: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var createdAt: String?
    public var customerID: UUID?
    public var invoiceDate = DateOnly.today
    public var deliveryDate = DateOnly.today
    public var deliveryPlace = ""
    public var dueDate = DateOnly.addDays(14, to: DateOnly.today)
    public var reference = ""
    public var note = ""
    public var lines: [InvoiceLine] = [InvoiceLine()]
    public var attachmentPaths: [String] = []
    public var pdfTemplate = 1
    public var pdfLanguage = "no"
    public var paymentQRCodePath: String?
    public init() {}
    private enum CodingKeys: String, CodingKey { case id, createdAt, customerID, invoiceDate, deliveryDate, deliveryPlace, dueDate, reference, note, lines, attachmentPaths, pdfTemplate, pdfLanguage, paymentQRCodePath }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        customerID = try c.decodeIfPresent(UUID.self, forKey: .customerID)
        deliveryDate = try c.decode(String.self, forKey: .deliveryDate)
        invoiceDate = try c.decodeIfPresent(String.self, forKey: .invoiceDate) ?? deliveryDate
        deliveryPlace = try c.decode(String.self, forKey: .deliveryPlace)
        dueDate = try c.decode(String.self, forKey: .dueDate)
        reference = try c.decode(String.self, forKey: .reference)
        note = try c.decode(String.self, forKey: .note)
        pdfTemplate = try c.decodeIfPresent(Int.self,forKey:.pdfTemplate) ?? 1
        pdfLanguage = try c.decodeIfPresent(String.self,forKey:.pdfLanguage) ?? "no"
        paymentQRCodePath = try c.decodeIfPresent(String.self,forKey:.paymentQRCodePath)
        lines = try c.decode([InvoiceLine].self, forKey: .lines)
        attachmentPaths = try c.decodeIfPresent([String].self, forKey: .attachmentPaths) ?? []
    }
}

public enum DocumentKind: String, Codable { case invoice, creditNote }

public struct SalesDocument: Codable, Equatable, Identifiable {
    public let id: UUID
    public let createdAt: String?
    public let number: Int
    public let kind: DocumentKind
    public let issuedOn: String
    public let dueOn: String
    public let deliveryDate: String
    public let deliveryPlace: String
    public let seller: Company
    public let buyer: Customer
    public let lines: [InvoiceLine]
    public let originalInvoiceID: UUID?
    public let originalInvoiceNumber: Int?
    public let vatRegistered: Bool
    public let reason: String
    public let reference: String
    public let note: String
    public let journalID: UUID
    public let attachmentPaths: [String]
    public let pdfTemplate: Int
    public let pdfLanguage: String
    public let paymentQRCodePath: String?
    public var netTotalOre: Int64 { Money.safeSum(lines.map(\.netTotalOre)) }
    public var vatTotalOre: Int64 { Money.safeSum(lines.map(\.vatTotalOre)) }
    public var totalOre: Int64 { Money.safeSum([netTotalOre, vatTotalOre]) }
    public var displayNumber: String { String(number) }
    public init(id: UUID = UUID(), number: Int, kind: DocumentKind, issuedOn: String, dueOn: String,
                deliveryDate: String, deliveryPlace: String, seller: Company, buyer: Customer,
                lines: [InvoiceLine], originalInvoiceID: UUID? = nil, originalInvoiceNumber: Int? = nil, vatRegistered: Bool = false, reason: String = "",
                reference: String = "", note: String = "", journalID: UUID = UUID(), attachmentPaths: [String] = [], pdfTemplate: Int = 1, pdfLanguage: String = "no", paymentQRCodePath: String? = nil, createdAt: String? = nil) {
        self.createdAt = createdAt
        self.pdfTemplate=pdfTemplate;self.pdfLanguage=pdfLanguage;self.paymentQRCodePath=paymentQRCodePath
        self.id = id; self.number = number; self.kind = kind; self.issuedOn = issuedOn; self.dueOn = dueOn
        self.deliveryDate = deliveryDate; self.deliveryPlace = deliveryPlace; self.seller = seller; self.buyer = buyer
        self.lines = lines; self.originalInvoiceID = originalInvoiceID; self.originalInvoiceNumber = originalInvoiceNumber
        self.vatRegistered = vatRegistered; self.reason = reason
        self.reference = reference; self.note = note; self.journalID = journalID; self.attachmentPaths = attachmentPaths
    }
    private enum CodingKeys: String, CodingKey { case id, createdAt, number, kind, issuedOn, dueOn, deliveryDate, deliveryPlace, seller, buyer, lines, originalInvoiceID, originalInvoiceNumber, vatRegistered, reason, reference, note, journalID, attachmentPaths, pdfTemplate, pdfLanguage, paymentQRCodePath }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), number: try c.decode(Int.self, forKey: .number), kind: try c.decode(DocumentKind.self, forKey: .kind),
                  issuedOn: try c.decode(String.self, forKey: .issuedOn), dueOn: try c.decode(String.self, forKey: .dueOn), deliveryDate: try c.decode(String.self, forKey: .deliveryDate),
                  deliveryPlace: try c.decode(String.self, forKey: .deliveryPlace), seller: try c.decode(Company.self, forKey: .seller), buyer: try c.decode(Customer.self, forKey: .buyer),
                  lines: try c.decode([InvoiceLine].self, forKey: .lines), originalInvoiceID: try c.decodeIfPresent(UUID.self, forKey: .originalInvoiceID),
                  originalInvoiceNumber: try c.decodeIfPresent(Int.self, forKey: .originalInvoiceNumber), vatRegistered: try c.decodeIfPresent(Bool.self, forKey: .vatRegistered) ?? false,
                  reason: try c.decode(String.self, forKey: .reason), reference: try c.decode(String.self, forKey: .reference), note: try c.decode(String.self, forKey: .note), journalID: try c.decode(UUID.self, forKey: .journalID),
                  attachmentPaths: try c.decodeIfPresent([String].self, forKey: .attachmentPaths) ?? [],
                  pdfTemplate:try c.decodeIfPresent(Int.self,forKey:.pdfTemplate) ?? 1,pdfLanguage:try c.decodeIfPresent(String.self,forKey:.pdfLanguage) ?? "no",
                  paymentQRCodePath:try c.decodeIfPresent(String.self,forKey:.paymentQRCodePath), createdAt:try c.decodeIfPresent(String.self,forKey:.createdAt))
    }
}

public struct Posting: Codable, Equatable {
    public let account: String
    public let amountOre: Int64
    public init(account: String, amountOre: Int64) { self.account = account; self.amountOre = amountOre }
}
/// A posting is identified by its immutable journal ID and its zero-based position
/// in the append-only journal entry. No account/amount/date heuristic is used.
public struct PostingReference: Codable, Equatable, Hashable {
    public let journalID: UUID
    public let postingIndex: Int
    public init(journalID: UUID, postingIndex: Int) {
        self.journalID = journalID; self.postingIndex = postingIndex
    }
}
public enum AllocationOpenItemKind: String, Codable { case invoice, purchase, saleClaim, purchaseClaim }
/// Persisted allocation history. Creation is deliberately disabled until eligibility,
/// outstanding calculations and historic timeline validation are integrated.
public struct OpenItemAllocation: Codable, Equatable, Identifiable {
    public let version: Int
    public let id: UUID
    public let idempotencyKey: UUID
    public let companyOrganizationNumber: String
    public let openItemKind: AllocationOpenItemKind
    public let openItemID: UUID
    public let source: PostingReference
    public let amountOre: Int64
    public let effectiveDate: String
    public let counterpartyID: UUID
    public let evidencePaths: [String]
    /// Monotonic, company-scoped settlement event sequence (ROUND2-5 / CLOSURE-02).
    /// Nil on legacy unsequenced allocations; never fabricated retroactively.
    public var settlementSequence: Int?
    /// Highest voucher number present in the ledger at the moment this allocation was recorded,
    /// anchoring its intra-day position relative to same-day journal-backed settlement events.
    public var anchoredVoucherNumber: Int?
    public init(id: UUID = UUID(), idempotencyKey: UUID, companyOrganizationNumber: String,
                openItemKind: AllocationOpenItemKind, openItemID: UUID, source: PostingReference,
                amountOre: Int64, effectiveDate: String, counterpartyID: UUID, evidencePaths: [String],
                settlementSequence: Int? = nil, anchoredVoucherNumber: Int? = nil) {
        self.version = 1; self.id = id; self.idempotencyKey = idempotencyKey
        self.companyOrganizationNumber = companyOrganizationNumber; self.openItemKind = openItemKind
        self.openItemID = openItemID; self.source = source; self.amountOre = amountOre
        self.effectiveDate = effectiveDate; self.counterpartyID = counterpartyID; self.evidencePaths = evidencePaths
        self.settlementSequence = settlementSequence; self.anchoredVoucherNumber = anchoredVoucherNumber
    }
    private enum CodingKeys: String, CodingKey {
        case version, id, idempotencyKey, companyOrganizationNumber, openItemKind, openItemID, source, amountOre, effectiveDate, counterpartyID, evidencePaths, settlementSequence, anchoredVoucherNumber
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        idempotencyKey = try c.decode(UUID.self, forKey: .idempotencyKey)
        companyOrganizationNumber = try c.decode(String.self, forKey: .companyOrganizationNumber)
        openItemKind = try c.decode(AllocationOpenItemKind.self, forKey: .openItemKind)
        openItemID = try c.decode(UUID.self, forKey: .openItemID)
        source = try c.decode(PostingReference.self, forKey: .source)
        amountOre = try c.decode(Int64.self, forKey: .amountOre)
        effectiveDate = try c.decode(String.self, forKey: .effectiveDate)
        counterpartyID = try c.decode(UUID.self, forKey: .counterpartyID)
        evidencePaths = try c.decodeIfPresent([String].self, forKey: .evidencePaths) ?? []
        settlementSequence = try c.decodeIfPresent(Int.self, forKey: .settlementSequence)
        anchoredVoucherNumber = try c.decodeIfPresent(Int.self, forKey: .anchoredVoucherNumber)
    }
}
public struct OpenItemAllocationUnlink: Codable, Equatable, Identifiable {
    public let id: UUID
    public let allocationID: UUID
    public let effectiveDate: String
    public let reason: String
    public let evidencePaths: [String]
    public var companyOrganizationNumber: String?
    /// Monotonic, company-scoped settlement event sequence (ROUND2-5 / CLOSURE-02).
    /// Nil on legacy unsequenced unlinks; never fabricated retroactively.
    public var settlementSequence: Int?
    /// Highest voucher number present in the ledger at the moment this unlink was recorded,
    /// anchoring its intra-day position relative to same-day journal-backed settlement events.
    public var anchoredVoucherNumber: Int?
    public init(id: UUID = UUID(), allocationID: UUID, effectiveDate: String, reason: String, evidencePaths: [String],
                companyOrganizationNumber: String? = nil, settlementSequence: Int? = nil, anchoredVoucherNumber: Int? = nil) {
        self.id = id; self.allocationID = allocationID; self.effectiveDate = effectiveDate
        self.reason = reason; self.evidencePaths = evidencePaths
        self.companyOrganizationNumber = companyOrganizationNumber
        self.settlementSequence = settlementSequence; self.anchoredVoucherNumber = anchoredVoucherNumber
    }
    private enum CodingKeys: String, CodingKey {
        case id, allocationID, effectiveDate, reason, evidencePaths, companyOrganizationNumber, settlementSequence, anchoredVoucherNumber
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        allocationID = try c.decode(UUID.self, forKey: .allocationID)
        effectiveDate = try c.decode(String.self, forKey: .effectiveDate)
        reason = try c.decode(String.self, forKey: .reason)
        evidencePaths = try c.decodeIfPresent([String].self, forKey: .evidencePaths) ?? []
        companyOrganizationNumber = try c.decodeIfPresent(String.self, forKey: .companyOrganizationNumber)
        settlementSequence = try c.decodeIfPresent(Int.self, forKey: .settlementSequence)
        anchoredVoucherNumber = try c.decodeIfPresent(Int.self, forKey: .anchoredVoucherNumber)
    }
}
/// An evidence-backed attribution associating an AR/AP posting with a verified counterparty.
public struct PostingAttribution: Codable, Equatable, Identifiable {
    public let id: UUID
    public let companyOrganizationNumber: String
    public let source: PostingReference
    public let counterpartyID: UUID
    public let sourceReference: String
    public let eventType: String
    public let provenance: String
    public let evidencePaths: [String]
    public let verified: Bool
    public init(id: UUID = UUID(), companyOrganizationNumber: String, source: PostingReference,
                counterpartyID: UUID, sourceReference: String = "", eventType: String = "receipt",
                provenance: String = "userVerified", evidencePaths: [String], verified: Bool = true) {
        self.id = id; self.companyOrganizationNumber = companyOrganizationNumber; self.source = source
        self.counterpartyID = counterpartyID; self.sourceReference = sourceReference; self.eventType = eventType
        self.provenance = provenance; self.evidencePaths = evidencePaths; self.verified = verified
    }
}
public enum JournalSource: String, Codable { case manual, invoice, creditNote, payment, paymentReversal, reversal, vatSettlement, vatMovement, externalSale, purchase, purchasePayment, purchaseReversal, purchasePaymentReversal, supplementaryClaim, supplementaryClaimReversal, nonCashSettlement, nonCashSettlementReversal, debtForgiveness, debtForgivenessReversal, fxRevaluation, badDebtWriteOff, badDebtRecovery }
public struct JournalEntry: Codable, Equatable, Identifiable {
    public let id: UUID
    public let number: Int
    public let date: String
    public let memo: String
    public let reference: String
    public let postings: [Posting]
    public let attachmentPaths: [String]
    public let source: JournalSource
    public let sourceID: UUID?
    public let reversesID: UUID?
    public let vat: [VATBreakdown]
    public let vatPeriod: VATPeriod?
    public init(id: UUID = UUID(), number: Int, date: String, memo: String, reference: String = "",
                postings: [Posting], attachmentPaths: [String] = [], source: JournalSource = .manual,
                sourceID: UUID? = nil, reversesID: UUID? = nil, vat: [VATBreakdown] = [],
                vatPeriod: VATPeriod? = nil) {
        self.id = id; self.number = number; self.date = date; self.memo = memo; self.reference = reference
        self.postings = postings; self.attachmentPaths = attachmentPaths; self.source = source
        self.sourceID = sourceID; self.reversesID = reversesID; self.vat = vat; self.vatPeriod = vatPeriod
    }
    private enum CodingKeys: String, CodingKey { case id, number, date, memo, reference, postings, attachmentPaths, source, sourceID, reversesID, vat, vatPeriod }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), number: try c.decode(Int.self, forKey: .number), date: try c.decode(String.self, forKey: .date),
                  memo: try c.decode(String.self, forKey: .memo), reference: try c.decode(String.self, forKey: .reference), postings: try c.decode([Posting].self, forKey: .postings),
                  attachmentPaths: try c.decode([String].self, forKey: .attachmentPaths), source: try c.decode(JournalSource.self, forKey: .source), sourceID: try c.decodeIfPresent(UUID.self, forKey: .sourceID),
                  reversesID: try c.decodeIfPresent(UUID.self, forKey: .reversesID), vat: try c.decodeIfPresent([VATBreakdown].self, forKey: .vat) ?? [],
                  vatPeriod: try c.decodeIfPresent(VATPeriod.self, forKey: .vatPeriod))
    }
}

public struct OpeningBalanceLine: Codable, Equatable, Identifiable {
    public var id: UUID
    public var account: String
    public var amountOre: Int64
    public var date: String
    public var source: String
    public var memo: String
    public var partyID: UUID?

    public init(id: UUID = UUID(), account: String, amountOre: Int64, date: String, source: String = "Manuell", memo: String = "", partyID: UUID? = nil) {
        self.id = id; self.account = account; self.amountOre = amountOre; self.date = date; self.source = source; self.memo = memo; self.partyID = partyID
    }
}

public enum OpenItemType: String, Codable, CaseIterable {
    case receivable
    case payable
}

public struct MigratedOpenItem: Codable, Equatable, Identifiable {
    public var id: UUID
    public var type: OpenItemType
    public var partyID: UUID?
    public var partyName: String
    public var partyOrgnr: String
    public var invoiceNumber: String
    public var invoiceDate: String
    public var dueDate: String
    public var originalAmountOre: Int64
    public var remainingAmountOre: Int64
    public var kid: String
    public var currency: String
    public var settled: Bool
    public var settlementJournalID: UUID?

    public init(id: UUID = UUID(), type: OpenItemType, partyID: UUID? = nil, partyName: String, partyOrgnr: String = "", invoiceNumber: String, invoiceDate: String, dueDate: String, originalAmountOre: Int64, remainingAmountOre: Int64, kid: String = "", currency: String = "NOK", settled: Bool = false, settlementJournalID: UUID? = nil) {
        self.id = id; self.type = type; self.partyID = partyID; self.partyName = partyName; self.partyOrgnr = partyOrgnr; self.invoiceNumber = invoiceNumber; self.invoiceDate = invoiceDate; self.dueDate = dueDate; self.originalAmountOre = originalAmountOre; self.remainingAmountOre = remainingAmountOre; self.kid = kid; self.currency = currency; self.settled = settled; self.settlementJournalID = settlementJournalID
    }
}

public struct TemplatePosting: Codable, Equatable {
    public var account: String
    public var ratio: Double
    public var isVAT: Bool
    public init(account: String, ratio: Double, isVAT: Bool = false) {
        self.account = account; self.ratio = ratio; self.isVAT = isVAT
    }
}

public struct QuickTemplate: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var category: String
    public var defaultPostings: [TemplatePosting]
    public init(id: String, name: String, description: String, category: String, defaultPostings: [TemplatePosting]) {
        self.id = id; self.name = name; self.description = description; self.category = category; self.defaultPostings = defaultPostings
    }

    public static let defaults: [QuickTemplate] = [
        QuickTemplate(
            id: "egenuttak",
            name: "Privatuttak (Egenuttak)",
            description: "Overføring av penger fra bedriftskonto til privat konto (ENK)",
            category: "Eier",
            defaultPostings: [
                TemplatePosting(account: "2060", ratio: 1.0),
                TemplatePosting(account: "1920", ratio: -1.0)
            ]
        ),
        QuickTemplate(
            id: "forskuddsskatt",
            name: "Forskuddsskatt",
            description: "Betaling av forskuddsskatt til Skatteetaten (ENK)",
            category: "Skatt",
            defaultPostings: [
                TemplatePosting(account: "2070", ratio: 1.0),
                TemplatePosting(account: "1920", ratio: -1.0)
            ]
        ),
        QuickTemplate(
            id: "bankgebyr",
            name: "Bank- og kortgebyr",
            description: "Månedlig konto- eller transaksjonsgebyr fra banken",
            category: "Bank",
            defaultPostings: [
                TemplatePosting(account: "7770", ratio: 1.0),
                TemplatePosting(account: "1920", ratio: -1.0)
            ]
        ),
        QuickTemplate(
            id: "avskrivning",
            name: "Årlig avskrivning (Inventar/Maskiner)",
            description: "Verdireduksjon på driftsmidler ved årsoppgjør",
            category: "Drift",
            defaultPostings: [
                TemplatePosting(account: "6000", ratio: 1.0),
                TemplatePosting(account: "1250", ratio: -1.0)
            ]
        )
    ]
}

public struct Payment: Codable, Equatable, Identifiable {
    public let id: UUID
    public let invoiceID: UUID
    public let date: String
    public let amountOre: Int64
    public let account: String
    public let reference: String
    public let journalID: UUID
    public let claimAllocations: [ClaimAllocation]
    public var bankAmountOre: Int64 { Money.safeSum([amountOre] + claimAllocations.map(\.amountOre)) }
    public init(id: UUID = UUID(), invoiceID: UUID, date: String, amountOre: Int64, account: String,
                reference: String = "", journalID: UUID, claimAllocations: [ClaimAllocation] = []) {
        self.id = id; self.invoiceID = invoiceID; self.date = date; self.amountOre = amountOre
        self.account = account; self.reference = reference; self.journalID = journalID
        self.claimAllocations = claimAllocations
    }
    private enum CodingKeys: String, CodingKey { case id, invoiceID, date, amountOre, account, reference, journalID, claimAllocations }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), invoiceID: try c.decode(UUID.self, forKey: .invoiceID),
                  date: try c.decode(String.self, forKey: .date), amountOre: try c.decode(Int64.self, forKey: .amountOre),
                  account: try c.decode(String.self, forKey: .account), reference: try c.decode(String.self, forKey: .reference),
                  journalID: try c.decode(UUID.self, forKey: .journalID),
                  claimAllocations: try c.decodeIfPresent([ClaimAllocation].self, forKey: .claimAllocations) ?? [])
    }
}
public enum AccountCategory: String, Codable, CaseIterable { case asset, liability, equity, income, expense }
public struct Account: Codable, Equatable, Identifiable {
    public var code: String
    public var name: String
    public var category: AccountCategory
    public var payment: Bool
    public var businessForm: BusinessForm?
    public var saftGroupingCategory: String?
    public var saftGroupingCode: String?
    public var id: String { code }
    public init(code: String, name: String, category: AccountCategory, payment: Bool = false, businessForm: BusinessForm? = nil,
                saftGroupingCategory: String? = nil, saftGroupingCode: String? = nil) {
        self.code = code; self.name = name; self.category = category; self.payment = payment; self.businessForm = businessForm
        self.saftGroupingCategory = saftGroupingCategory; self.saftGroupingCode = saftGroupingCode
    }
    /// Practical NS 4102-style base chart for small Norwegian businesses. The published NS 4102
    /// standard is licensed by Standard Norge; this starter list is deliberately not presented
    /// as a verbatim or exhaustive copy of that paid standard.
    public static let defaults: [Account] = {
        func make(_ rows: [(String, String)], _ category: AccountCategory) -> [Account] {
            rows.map { Account(code: $0.0, name: $0.1, category: category) }
        }
        let assets = make([
            ("1000", "Forskning og utvikling"), ("1020", "Konsesjoner"), ("1030", "Patenter"), ("1040", "Lisenser"), ("1080", "Goodwill"),
            ("1100", "Bygninger"), ("1150", "Tomter"), ("1200", "Maskiner og anlegg"), ("1230", "Biler"), ("1250", "Inventar"), ("1280", "Kontormaskiner"),
            ("1300", "Aksjer i datterselskap"), ("1350", "Lån til ansatte"), ("1360", "Lån til eiere"), ("1390", "Andre langsiktige fordringer"),
            ("1400", "Råvarer"), ("1401", "Råvarer og halvfabrikata"), ("1460", "Innkjøpte varer for videresalg"), ("1461", "Innkjøpte varer for videresalg"),
            ("1500", "Kundefordringer"), ("1530", "Opptjent, ikke fakturert driftsinntekt"),
            ("1570", "Andre kortsiktige fordringer"), ("1571", "PayPal-oppgjør underveis"), ("1572", "Vipps-oppgjør underveis"), ("1574", "Kortsiktig lån til aksjonær / Eierfordring"),
            ("1580", "Avsetning tap på kundefordringer"), ("1700", "Forskuddsbetalte kostnader"),
            ("1740", "Forskuddsbetalt forsikring"), ("1900", "Kontanter"), ("1901", "Kontanter"), ("1905", "Kontantkasse"), ("1920", "Bankinnskudd"), ("1925", "Vipps"), ("1926", "Kort / Kortterminal"), ("1930", "Bankinnskudd skattetrekk"),
            ("1950", "Bankinnskudd for skattetrekk"), ("1960", "Bankinnskudd bundne midler"), ("1980", "PayPal"), ("2710", "Inngående MVA")
        ], .asset).map { account in
            var account = account
            if account.code == "1574" { account.businessForm = .asCompany }
            return account
        }
        let liabilities = make([
            ("2240", "Pantelån"), ("2250", "Gjeld til ansatte og eiere"), ("2300", "Konvertible lån"), ("2380", "Kassekreditt"),
            ("2390", "Annen gjeld til kredittinstitusjon"), ("2400", "Leverandørgjeld"), ("2540", "Forskuddsskatt (AS)"), ("2600", "Forskuddstrekk"),
            ("2700", "Utgående MVA"), ("2701", "Utgående MVA, høy sats"), ("2702", "Utgående MVA, kjøp tjenester fra utlandet"),
            ("2703", "Utgående MVA, middels sats"), ("2704", "Utgående MVA, lav sats"), ("2711", "Inngående MVA, høy sats"),
            ("2712", "Inngående MVA, kjøp tjenester fra utlandet"), ("2713", "Inngående MVA, middels sats"), ("2714", "Inngående MVA, lav sats"), ("2740", "Oppgjørskonto MVA"),
            ("2770", "Skyldig arbeidsgiveravgift"), ("2780", "Påløpt arbeidsgiveravgift"), ("2800", "Avsatt utbytte"), ("2900", "Forskudd fra kunder"),
            ("2915", "Kortsiktig gjeld til eiere"), ("2930", "Skyldig lønn"), ("2940", "Skyldige feriepenger"), ("2950", "Påløpte renter"), ("2960", "Påløpte kostnader"), ("2990", "Annen kortsiktig gjeld")
        ], .liability).map { account in
            var account = account
            if account.code == "2540" { account.businessForm = .asCompany }
            return account
        }
        let equity = make([
            ("2050", "Annen egenkapital"), ("2080", "Udekket tap"), ("2090", "Egenkapital"),
            ("2000", "Aksjekapital"), ("2020", "Overkursfond"), ("2030", "Annen innskutt egenkapital"),
            ("2055", "Privatinnskudd"), ("2060", "Privatuttak"), ("2070", "Forskuddsskatt")
        ], .equity).map { account in
            var account = account
            if account.code == "2000" || account.code == "2020" || account.code == "2030" { account.businessForm = .asCompany }
            if account.code == "2055" || account.code == "2060" || account.code == "2070" { account.businessForm = .enk }
            return account
        }
        let income = make([
            ("3000", "Salgsinntekt varer, høy MVA-sats"), ("3010", "Salgsinntekt egenproduserte varer, høy MVA-sats"), ("3020", "Salgsinntekt tjenester, høy MVA-sats"),
            ("3030", "Salgsinntekt varer, middels MVA-sats"), ("3040", "Salgsinntekt egenproduserte varer, middels MVA-sats"), ("3050", "Salgsinntekt tjenester, lav MVA-sats"),
            ("3100", "Salgsinntekt avgiftsfri"), ("3200", "Salgsinntekt uten MVA"), ("3400", "Offentlig tilskudd"), ("3600", "Leieinntekt"),
            ("3700", "Provisjonsinntekt"), ("3900", "Annen driftsrelatert inntekt"), ("8050", "Renteinntekt"),
            ("8051", "Renteinntekt bankinnskudd"), ("8055", "Renteinntekt kundefordringer"), ("8060", "Valutagevinst (agio)"), ("8070", "Annen finansinntekt")
        ], .income)
        let expenses = make([
            ("4000", "Råvarer og halvfabrikata"), ("4030", "Råvarer og halvfabrikata, middels MVA-sats"),
            ("4090", "Beholdningsendring råvarer"),
            ("4100", "Innkjøp varer under tilvirkning, høy MVA-sats"), ("4130", "Innkjøp varer under tilvirkning, middels MVA-sats"),
            ("4230", "Innkjøp ferdig egenproduserte varer, middels MVA-sats"), ("4300", "Varer for videresalg"), ("4330", "Varer for videresalg, middels MVA-sats"),
            ("4390", "Beholdningsendring varer for videresalg"),
            ("4500", "Fremmedytelser og underentreprise"), ("4600", "Emballasje og pakker"),
            ("5000", "Lønn til ansatte"), ("5020", "Feriepenger"), ("5400", "Arbeidsgiveravgift"), ("5420", "Pensjonskostnad"),
            ("5900", "Annen personalkostnad"), ("5950", "Obligatorisk tjenestepensjon (OTP) ansatte"), ("5951", "Egen pensjonsordning for ENK-eier"),
            ("6000", "Avskrivning på bygninger"), ("6010", "Avskrivning på transportmidler"), ("6017", "Avskrivning på inventar"), ("6100", "Frakt og transport"), ("6300", "Leie lokaler"),
            ("6340", "Lys, varme og strøm"), ("6400", "Leie maskiner og utstyr"), ("6500", "Verktøy og inventar"), ("6550", "Driftsmaterialer"), ("6553", "Programvare"),
            ("6600", "Reparasjon og vedlikehold"), ("6700", "Honorar regnskap og revisjon"), ("6800", "Kontorrekvisita"), ("6860", "Møte, kurs og oppdatering"),
            ("6900", "Telefon og internett"), ("7000", "Drivstoff og transportmiddel"), ("7100", "Bilgodtgjørelse"), ("7140", "Reisekostnad"),
            ("7300", "Salgskostnad"), ("7320", "Reklame"), ("7400", "Kontingent"), ("7500", "Forsikringspremie"), ("7600", "Lisens og royalty"),
            ("7700", "Annen kostnad"), ("7740", "Øreavrunding"), ("7770", "Bank- og kortgebyr"), ("7790", "Annen driftskostnad"),
            ("7798", "Annen kostnad med skattefradrag"),
            ("7821", "Innkommet på tidligere nedskrevne fordringer, skattepliktig"),
            ("7825", "Innkommet på tidligere nedskrevne fordringer, ikke skattepliktig"),
            ("7830", "Tap på fordringer"), ("8150", "Rentekostnad"),
            ("8151", "Rentekostnad banklån"), ("8155", "Rentekostnad leverandørgjeld"), ("8160", "Valutatap (disagio)"),
            ("8170", "Annen finanskostnad"), ("8300", "Betalbar skatt"), ("8900", "Overføring til egenkapital")
        ], .expense).map { account in
            var account = account
            if account.code == "5951" { account.businessForm = .enk }
            return account
        }
        var result = assets + liabilities + equity + income + expenses
        for index in result.indices where ["1571", "1572", "1900", "1901", "1905", "1920", "1930", "1950"].contains(result[index].code) {
            result[index].payment = true
        }
        // Retain stable, historically used entries and make every selectable code unique.
        var seen = Set<String>()
        return result.filter { seen.insert($0.code).inserted }.sorted { $0.code < $1.code }
    }()
}

/// Which of the three independent bad-debt decisions an assessment
/// history entry records (Round 8A, R7-02/R7-03). The income-tax
/// decision is never recorded here: it is not consumed by a booking
/// boundary in the Core engine.
public enum AssessmentKind: String, Codable {
    case accounting, vat, vatOriginVerification
}

/// One immutable entry in the ledger's append-only assessment history
/// (Round 8A, R7-02/R7-03). Work's Round 7 audit proved that a free,
/// mutable assessment object could be replayed across companies and
/// after it had been superseded by a newer revision, because nothing
/// in the persisted state was authoritative about which assessments
/// had actually been recorded. A booking that consumes an identified
/// assessment appends one entry — in the same candidate state, so the
/// record commits atomically with the case and journal it authorizes
/// (there is no side registry that can diverge from the ledger on
/// failure). Entries are never edited or removed; a newer revision
/// of the same assessment is a new entry, and the highest recorded
/// revision is the only one a later booking may consume. The company
/// binding is the organization number of the ledger's own company at
/// recording time, and the invoice binding is the issued document's
/// immutable seller snapshot — never a value the caller supplies.
public struct AssessmentHistoryEntry: Codable, Equatable, Identifiable {
    public let id: UUID
    /// Date the entry was recorded (the booking date that consumed
    /// the assessment).
    public let recordedOn: String
    public let companyOrganizationNumber: String
    public let invoiceID: UUID
    /// The bad-debt case created by the booking that consumed the
    /// assessment, when the entry was written by a booking.
    public let caseID: UUID?
    public let kind: AssessmentKind
    public let assessmentID: UUID
    public let revision: Int
    public let decision: AssessmentDecision
    public let assessedOn: String
    /// VAT assessments only: the security facts the booking relied
    /// on, so a later replay with altered amounts is detectable.
    public let securedAmountOre: Int64?
    public let eligibleAmountOre: Int64?
    public init(id: UUID = UUID(), recordedOn: String, companyOrganizationNumber: String,
                invoiceID: UUID, caseID: UUID? = nil, kind: AssessmentKind,
                assessmentID: UUID, revision: Int, decision: AssessmentDecision,
                assessedOn: String, securedAmountOre: Int64? = nil, eligibleAmountOre: Int64? = nil) {
        self.id = id; self.recordedOn = recordedOn
        self.companyOrganizationNumber = companyOrganizationNumber
        self.invoiceID = invoiceID; self.caseID = caseID; self.kind = kind
        self.assessmentID = assessmentID; self.revision = revision
        self.decision = decision; self.assessedOn = assessedOn
        self.securedAmountOre = securedAmountOre; self.eligibleAmountOre = eligibleAmountOre
    }
}

/// What a security event does to the recorded security state of one
/// receivable (Round 8B, D8B-2).
public enum SecurityEventKind: String, Codable {
    /// First authoritative recording of the security position relied
    /// on by an assessment or a booking.
    case established
    /// The security was released (frigitt) in whole or in part.
    case released
    /// The security's recoverable value was re-estimated.
    case revalued
    /// The security was realised (collateral sold / guarantee called).
    case realised
}

/// One immutable, append-only security event for one customer
/// receivable (Round 8B, D8B-2). Work's Round 8A audit (R8A-B)
/// proved that the `securedAmountOre` field on a caller-supplied
/// assessment object is not a trustworthy source: lowering it from
/// 50 000 to 0 in memory raised the VAT-eligible write-off from
/// 25 000 to 75 000 øre. Security facts are therefore recorded as
/// versioned events in the trusted ledger state — type, the
/// estimated recoverable value relevant to the remaining debt (NOT
/// the collateral's nominal face value), the date the position is
/// effective from, the evidence it rests on and the reviewer note —
/// and a booking derives the secured portion from the latest event
/// effective at the loss date, never from a mutable field alone.
/// A release or revaluation is a NEW event with its own effective
/// date and evidence; events are never edited or removed
/// (LocalRepository.commit enforces the append-only prefix and
/// validates every appended entry). The VAT rule behind the secured
/// cap is FMVA § 4-7-1 (2): a receivable is not considered lost to
/// the extent it is adequately secured. That precise rule governs
/// the VAT correction; the accounting and income-tax legs keep their
/// own, separately documented assessments.
public struct SecurityEvent: Codable, Equatable, Identifiable {
    public let id: UUID
    /// Date the event was recorded in the ledger.
    public let recordedOn: String
    public let companyOrganizationNumber: String
    public let invoiceID: UUID
    public let kind: SecurityEventKind
    /// Kind of security (for example "pant", "garanti", "kausjon");
    /// free text from the documenting reviewer — the engine does not
    /// invent a type the facts do not state.
    public let securityType: String?
    /// Estimated amount (øre) economically recoverable from the
    /// security for the remaining debt, as documented. 0 after a full
    /// release or a realisation that yielded nothing.
    public let recoverableAmountOre: Int64
    /// Date the recorded security position is effective from.
    public let effectiveOn: String
    public let evidence: [String]
    public let note: String
    /// Round 9 Architecture (directive §4): the named human reviewer
    /// who verified this security fact, when recorded. Work's Round 9
    /// audit showed that a security position carried only by free
    /// text "documentation" is still a caller assertion: a release
    /// written as three text strings persisted and released the full
    /// secured amount. A recorded event therefore counts as a
    /// VERIFIED fact at the booking boundary only when its evidence
    /// resolves to a real imported bilag file or a named reviewer is
    /// recorded here; an unreviewed text-only event stays readable
    /// history but cannot carry a VAT correction. Optional so events
    /// recorded before this field existed decode unchanged.
    public let reviewer: String?
    /// Round 9 Architecture (OD-4 / directive §8.2): reviewer role and
    /// attestation statement required when verification is by reviewer
    /// attestation rather than by bilag-form evidence. A bare name no
    /// longer verifies.
    public let reviewerRole: String?
    public let attestationStatement: String?
    /// Round 9 Architecture (directive §8.1): the earlier security
    /// position this event continues, releases or reduces, establishing
    /// an immutable, tamper-evident lineage per receivable.
    public let priorEventID: UUID?
    public init(id: UUID = UUID(), recordedOn: String, companyOrganizationNumber: String,
                invoiceID: UUID, kind: SecurityEventKind, securityType: String? = nil,
                recoverableAmountOre: Int64, effectiveOn: String,
                evidence: [String] = [], note: String = "", reviewer: String? = nil,
                reviewerRole: String? = nil, attestationStatement: String? = nil,
                priorEventID: UUID? = nil) {
        self.id = id; self.recordedOn = recordedOn
        self.companyOrganizationNumber = companyOrganizationNumber
        self.invoiceID = invoiceID; self.kind = kind
        self.securityType = securityType
        self.recoverableAmountOre = recoverableAmountOre
        self.effectiveOn = effectiveOn; self.evidence = evidence; self.note = note
        self.reviewer = reviewer; self.reviewerRole = reviewerRole
        self.attestationStatement = attestationStatement; self.priorEventID = priorEventID
    }
}

/// One immutable, append-only record that a collection reminder
/// (purring) was actually sent for one customer receivable (Round 9
/// Architecture, directive §4.2). Work's Round 9 audit satisfied the
/// FMVA § 4-7-1 (1) b ground with three distinct TEXT references and
/// a self-declared review — strings on the caller-supplied assessment
/// object, not facts in the ledger. Reminder facts now live in the
/// ledger like security facts: what was sent, when it was sent, when
/// it was recorded, and the evidence it rests on. Several events may
/// legitimately point to the same evidence file (for example one PDF
/// containing three reminder letters) — the events are the facts,
/// the file is their shared documentation. Events are never edited
/// or removed (LocalRepository.commit enforces the append-only
/// prefix and validates every appended entry).
public struct CollectionReminderEvent: Codable, Equatable, Identifiable {
    public let id: UUID
    /// Date the event was recorded in the ledger.
    public let recordedOn: String
    public let companyOrganizationNumber: String
    public let invoiceID: UUID
    /// Date the reminder was sent to the debtor.
    public let sentOn: String
    public let evidence: [String]
    public let note: String
    /// Round 9 Architecture (OD-4 / directive §8.2): named reviewer,
    /// role and attestation statement required when verification is by
    /// reviewer attestation rather than by bilag-form evidence.
    public let reviewer: String?
    public let reviewerRole: String?
    public let attestationStatement: String?
    public init(id: UUID = UUID(), recordedOn: String, companyOrganizationNumber: String,
                invoiceID: UUID, sentOn: String, evidence: [String] = [], note: String = "",
                reviewer: String? = nil, reviewerRole: String? = nil, attestationStatement: String? = nil) {
        self.id = id; self.recordedOn = recordedOn
        self.companyOrganizationNumber = companyOrganizationNumber
        self.invoiceID = invoiceID; self.sentOn = sentOn
        self.evidence = evidence; self.note = note
        self.reviewer = reviewer; self.reviewerRole = reviewerRole
        self.attestationStatement = attestationStatement
    }
}

/// One immutable, append-only manual assignment of a legacy bank
/// statement (imported before statements carried a bank identity) to
/// one configured bank account (Round 9 Architecture, directive §7).
/// Work's Round 9 audit showed a legacy nil-ID statement silently
/// REBINDING from bank A to bank B when the configuration changed:
/// attribution derived from "the only bank on the GL code" is a
/// guess that moves. Attribution is therefore never inferred from
/// the current configuration: a statement belongs to a bank when it
/// was stamped with the bank's id at import, or when a named
/// reviewer has recorded the assignment here — with the date, the
/// rationale and the evidence. Without either, the statement stays
/// viewable but unattributed, and matching / "Avstemt" is blocked
/// for it. Assignments are never edited or removed.
public struct BankStatementAssignment: Codable, Equatable, Identifiable {
    public let id: UUID
    public let statementID: UUID
    public let bankAccountID: UUID
    public let companyOrganizationNumber: String
    public let reviewedOn: String
    public let reviewer: String
    public let rationale: String
    public let evidence: [String]
    public let reviewerRole: String?
    public init(id: UUID = UUID(), statementID: UUID, bankAccountID: UUID,
                companyOrganizationNumber: String, reviewedOn: String,
                reviewer: String, rationale: String, evidence: [String] = [],
                reviewerRole: String? = nil) {
        self.id = id; self.statementID = statementID; self.bankAccountID = bankAccountID
        self.companyOrganizationNumber = companyOrganizationNumber
        self.reviewedOn = reviewedOn; self.reviewer = reviewer
        self.rationale = rationale; self.evidence = evidence
        self.reviewerRole = reviewerRole
    }
}

/// Round 9 Architecture (OD-1 / directive §4): the kind of bank
/// configuration change recorded in the append-only event log.
public enum BankConfigurationEventKind: String, Codable {
    case bankAdded
    case bankRemoved
    case bankGLChanged
}

/// Round 9 Architecture (OD-1 / directive §4): one immutable,
/// append-only bank configuration event. Shared-GL ambiguity is
/// judged historically across the lifetime of statements and journals;
/// removing a bank never silently unblocks historical ambiguity.
public struct BankConfigurationEvent: Codable, Equatable, Identifiable {
    public let id: UUID
    public let recordedOn: String
    public let effectiveDate: String
    public let kind: BankConfigurationEventKind
    public let bankAccountID: UUID
    public let accountCode: String
    public let previousAccountCode: String?

    public init(id: UUID = UUID(), recordedOn: String, effectiveDate: String,
                kind: BankConfigurationEventKind, bankAccountID: UUID,
                accountCode: String, previousAccountCode: String? = nil) {
        self.id = id; self.recordedOn = recordedOn; self.effectiveDate = effectiveDate
        self.kind = kind; self.bankAccountID = bankAccountID
        self.accountCode = accountCode; self.previousAccountCode = previousAccountCode
    }
}

/// Round 9 Architecture (W9A-03 / directive §3): bank statement attribution
/// state. A statement is either stamped at import, assigned by a recorded
/// review, unattributed (matching and completion blocked), or conflicted
/// (mismatched GL code or missing bank).
public enum BankStatementAttribution: Equatable {
    case stamped(UUID)
    case assigned(UUID)
    case unattributed
    case conflicted
}

public struct LedgerState: Codable, Equatable {
    public var company = Company()
    public var vatSettings = VATSettings()
    public var reminderSettings = ReminderSettings()
    public internal(set) var reminderEvents: [ReminderEvent] = []
    public var requiresReminderMigration = false
    public var favoritePurchaseAccounts: [String] = []
    public var favoriteSalesAccounts: [String] = []
    /// Original names shown to the user for imported files. The on-disk attachment path stays UUID-based.
    public var attachmentOriginalNames: [String: String] = [:]
    /// SHA-256 digest of the exact attachment bytes, keyed by attachment path
    /// (F-03). The repository records the digest when a committed state first
    /// references the attachment and verifies it on every load, commit and
    /// restore, so a referenced evidence file cannot be replaced with
    /// different bytes unnoticed. A recorded digest proves the bytes have not
    /// changed since they were recorded; it is not backdated proof of what
    /// the bytes were before recording began. Attachments referenced by
    /// ledgers written before digests existed have no entry until their next
    /// commit (legacy policy: existence and path safety only until then).
    public var attachmentDigests: [String: String] = [:]
    public var inboxDocuments: [InboxDocument] = []
    public var editingSessions: [EditingSession] = []
    public var openingBalances: [OpeningBalanceLine] = []
    public var migratedOpenItems: [MigratedOpenItem] = []
    public internal(set) var vatSettlements: [VATSettlement] = []
    public var customers: [Customer] = []
    public var suppliers: [Supplier] = []
    public var drafts: [InvoiceDraft] = []
    public var purchaseDrafts: [PurchaseDraft] = []
    public internal(set) var purchases: [PurchaseRecord] = []
    public internal(set) var purchasePayments: [PurchasePayment] = []
    public internal(set) var purchasePaymentReversals: [PurchasePaymentReversal] = []
    public internal(set) var supplementaryClaims: [SupplementaryClaim] = []
    /// Bad-debt cases (K2): accounting, income-tax and VAT assessments are
    /// stored and decided independently per case; see BadDebt.swift.
    public internal(set) var badDebtCases: [BadDebtCase] = []
    /// FIX2-A (K2-F14/F15): append-only registry of committed K2
    /// operations keyed by (company, operation ID) with the canonical
    /// payload fingerprint — same ID + same payload replays the recorded
    /// result, same ID + different payload is rejected. See
    /// CommittedOperationRecord in BadDebt.swift.
    public internal(set) var committedOperations: [CommittedOperationRecord] = []
    /// FIX2-B (K2-F16): Core-issued preview receipts binding a write-off
    /// commit to the exact previewed payload, revision and evidence
    /// digests. See WriteOffPreviewReceipt in BadDebt.swift.
    public internal(set) var writeOffPreviewReceipts: [WriteOffPreviewReceipt] = []
    /// Period-end foreign-currency revaluations of open purchases (K3);
    /// see FXRevaluation.swift.
    public internal(set) var fxRevaluations: [FXRevaluation] = []
    /// Append-only recorded source reviews for legacy FX revaluation
    /// records (Round 9, P1-FX1); see FXSourceReview. Decoded with a
    /// default of [] so older ledgers stay readable; absence of a
    /// review never fabricates provenance for a legacy record.
    public internal(set) var fxSourceReviews: [FXSourceReview] = []
    /// Append-only history of identified bad-debt assessments consumed
    /// by bookings (Round 8A, R7-02/R7-03); see AssessmentHistoryEntry.
    /// Decoded with a default of [] so ledgers written before the
    /// history existed stay readable; absence of history never
    /// fabricates a binding for a legacy assessment.
    public internal(set) var assessmentHistory: [AssessmentHistoryEntry] = []
    /// Append-only security events per receivable (Round 8B, D8B-2);
    /// see SecurityEvent. Decoded with a default of [] so ledgers
    /// written before security events existed stay readable; absence
    /// of events never fabricates a security position.
    public internal(set) var securityEvents: [SecurityEvent] = []
    /// Append-only collection-reminder events per receivable (Round 9
    /// Architecture, §4.2); see CollectionReminderEvent. Decoded with
    /// a default of [] so ledgers written before reminder events
    /// existed stay readable; absence of events never fabricates a
    /// reminder history.
    public internal(set) var collectionReminderEvents: [CollectionReminderEvent] = []
    /// Explicit, append-only verified provenance for unstamped legacy VAT origins.
    public internal(set) var manualVATOriginVerifications: [ManualVATOriginVerification] = []
    /// Documented collection workflow events, independent of accounting postings.
    public internal(set) var collectionWorkflowEvents: [CollectionWorkflowEvent] = []
    /// Append-only manual assignments of legacy (nil-ID) bank
    /// statements to configured banks (Round 9 Architecture, §7);
    /// see BankStatementAssignment. Decoded with a default of [] so
    /// older ledgers stay readable; absence of an assignment never
    /// fabricates an attribution.
    public internal(set) var bankStatementAssignments: [BankStatementAssignment] = []
    /// Append-only bank configuration events (Round 9 Architecture, OD-1);
    /// see BankConfigurationEvent. Historical ambiguity on shared GL codes
    /// is judged against this event log.
    public internal(set) var bankConfigurationEvents: [BankConfigurationEvent] = []
    public internal(set) var nonCashSettlements: [NonCashSettlement] = []
    public internal(set) var forgivenessAssessments: [ForgivenessAssessment] = []
    public internal(set) var debtForgiveness: [DebtForgiveness] = []
    public internal(set) var openItemAllocations: [OpenItemAllocation] = []
    public internal(set) var openItemAllocationUnlinks: [OpenItemAllocationUnlink] = []
    public internal(set) var postingAttributions: [PostingAttribution] = []
    public internal(set) var bankStatements: [BankStatement] = []
    public internal(set) var documents: [SalesDocument] = []
    public internal(set) var journal: [JournalEntry] = []
    public internal(set) var payments: [Payment] = []
    public internal(set) var accounts: [Account] = Account.defaults
    public internal(set) var nextDocumentNumber = 1
    public internal(set) var nextVoucherNumber = 1
    public internal(set) var nextSettlementSequence = 1
    public internal(set) var schemaVersion = 1
    public internal(set) var revision = 0
    public init() {}
    public mutating func addBankStatement(_ statement: BankStatement) throws {
        guard !bankStatements.contains(where: { previous in
            previous.account == statement.account && previous.lines.count == statement.lines.count &&
            zip(previous.lines, statement.lines).allSatisfy { left, right in
                left.date == right.date && left.amountOre == right.amountOre && left.description == right.description && left.reference == right.reference
            }
        }) else {
            throw LedgerError("Denne kontoutskriften er allerede importert.")
        }
        // Round 9 Architecture (W9A-05 / directive §5): validate the stamped
        // bank ID against the company's configured banks and GL at this authoritative boundary.
        if let bankAccountID = statement.bankAccountID {
            guard let bank = company.effectiveBankAccounts.first(where: { $0.id == bankAccountID }),
                  bank.accountCode == statement.account else {
                let configuredCode = company.effectiveBankAccounts.first(where: { $0.id == bankAccountID })?.accountCode ?? "mangler"
                throw LedgerError("Kontoutskriftens bankidentitet finnes ikke blant foretakets bankkontoer, eller føringskontoen (\(statement.account)) samsvarer ikke med bankens konto (\(configuredCode)).")
            }
        }
        try BankReconciliation.validate(statement, state: self)
        bankStatements.append(statement)
    }
    public mutating func matchBankLine(statementID: UUID, lineID: UUID, journalID: UUID) throws {
        guard let i = bankStatements.firstIndex(where: { $0.id == statementID }) else { throw LedgerError("Kontoutskriften finnes ikke.") }
        let statement = bankStatements[i]
        // Round 9 Architecture (W9A-03 / directive §3): unattributed or conflicted
        // statements are blocked from matching.
        let attribution = BankReconciliation.attribution(statement: statement, state: self)
        guard attribution != .unattributed && attribution != .conflicted else {
            let reason = attribution == .conflicted ? "konflikt i banktilknytning" : "uavklart bank"
            throw LedgerError("Kobling er sperret: kontoutskriften mangler bekreftet banktilhørighet (\(reason)). Tildel kontoutskriften til en konfigurert bank med samme føringskonto før kobling.")
        }
        // Round 9 Architecture (§7): matching is blocked on a GL
        // account shared by two or more reconciliation-capable
        // configured banks. The book balance of a shared GL is an
        // aggregate of several banks' money, so a match there could
        // lend one bank's movements to another bank's reconciliation
        // (Work's Round 9 probe matched each bank's own journal on
        // shared 1920 and neither could ever complete). The
        // statement stays viewable and its existing matches are
        // untouched; separating the banks onto distinct GL accounts
        // is a user-previewed, separately approved process — never
        // an automatic move of balances, journals or ownership.
        guard !BankReconciliation.hasSharedGLCode(statement, state: self) else {
            throw LedgerError("Kobling er sperret: føringskonto \(statement.account) deles av flere avstemmingsbanker i foretaket, så kontoutskriften kan ikke avstemmes uavhengig for én bank. Gi bankene hver sin føringskonto, eller avklar tilhørigheten manuelt.")
        }
        guard !statement.activeMatches.contains(where: { $0.statementLineID == lineID || $0.journalID == journalID }) else { throw LedgerError("Banklinjen eller bilaget er allerede koblet.") }
        let updated = BankStatement(id: statement.id, account: statement.account, bankAccountID: statement.bankAccountID, fileName: statement.fileName,
            importedAt: statement.importedAt, lines: statement.lines,
            matches: statement.matches + [BankMatch(statementLineID: lineID, journalID: journalID)],
            periodStart:statement.periodStart,periodEnd:statement.periodEnd,openingBalanceOre:statement.openingBalanceOre,closingBalanceOre:statement.closingBalanceOre,cancellations:statement.cancellations)
        try BankReconciliation.validate(updated, state: self)
        bankStatements[i] = updated
    }
    public mutating func unmatchBankLine(statementID:UUID,lineID:UUID) throws {
        guard let index=bankStatements.firstIndex(where:{$0.id==statementID}) else{throw LedgerError("Kontoutskriften finnes ikke.")}
        let statement=bankStatements[index]
        guard let match=statement.activeMatches.first(where:{$0.statementLineID==lineID}) else{throw LedgerError("Banklinjen er ikke koblet.")}
        let updated=BankStatement(id:statement.id,account:statement.account,bankAccountID:statement.bankAccountID,fileName:statement.fileName,importedAt:statement.importedAt,lines:statement.lines,matches:statement.matches,periodStart:statement.periodStart,periodEnd:statement.periodEnd,openingBalanceOre:statement.openingBalanceOre,closingBalanceOre:statement.closingBalanceOre,cancellations:(statement.cancellations ?? [])+[BankMatchCancellation(matchID:match.id)])
        try BankReconciliation.validate(updated,state:self)
        bankStatements[index]=updated
    }

    /// Records an unpaid NOK purchase directly from a selected outgoing bank statement line.
    /// Payment creation and bank matching are committed together, so the line cannot be ticked
    /// as paid without a corresponding ledger payment.
    @discardableResult public mutating func recordPurchasePaymentFromBankStatement(
        statementID: UUID, lineID: UUID, purchaseID: UUID
    ) throws -> PurchasePayment {
        guard let statement = bankStatements.first(where: { $0.id == statementID }),
              let line = statement.lines.first(where: { $0.id == lineID }) else {
            throw LedgerError("Kontoutskriften eller banklinjen finnes ikke.")
        }
        guard !statement.activeMatches.contains(where: { $0.statementLineID == lineID }),
              line.amountOre < 0,
              let purchase = purchases.first(where: { $0.id == purchaseID }),
              purchase.foreignDetails == nil else {
            throw LedgerError("Velg en ubokført NOK-faktura og en banklinje som er en utbetaling.")
        }
        let amount = try Money.negate(line.amountOre)
        guard amount > 0 else {
            throw LedgerError("Bankbeløpet overstiger det utestående beløpet på kjøpet.")
        }
        guard BankReconciliation.suggestions(for: line, account: statement.account, state: self).isEmpty else {
            throw LedgerError("Det finnes allerede et bilag som passer banklinjen. Kontroller og koble det i stedet for å bokføre en ny betaling.")
        }
        let principal = min(amount, PurchaseEngine.outstanding(purchaseID: purchaseID, in: self))
        var left = amount - principal
        var allocations: [ClaimAllocation] = []
        let claims = supplementaryClaims.filter {
            $0.side == .purchase && $0.obligationID == purchaseID && $0.issuedOn <= line.date &&
            !SupplementaryClaimEngine.isReversed($0, state: self)
        }.sorted { $0.issuedOn == $1.issuedOn ? $0.id.uuidString < $1.id.uuidString : $0.issuedOn < $1.issuedOn }
        for claim in claims where left > 0 {
            let allocated = min(left, SupplementaryClaimEngine.outstanding(claimID: claim.id, state: self))
            if allocated > 0 { allocations.append(ClaimAllocation(claimID: claim.id, amountOre: allocated)); left -= allocated }
        }
        guard left == 0 else { throw LedgerError("Bankbeløpet overstiger utestående hovedstol og tilleggskrav.") }

        var candidate = self
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchaseID, on: line.date,
            amountOre: principal, account: statement.account,
            reference: line.reference.isEmpty ? purchase.invoiceNumber : line.reference,
            claimAllocations: allocations, in: &candidate)
        try candidate.matchBankLine(statementID: statementID, lineID: lineID, journalID: payment.journalID)
        self = candidate
        return payment
    }
    private enum CodingKeys: String, CodingKey { case company, vatSettings, vatSettlements, reminderSettings, reminderEvents, favoritePurchaseAccounts, favoriteSalesAccounts, attachmentOriginalNames, attachmentDigests, inboxDocuments, editingSessions, customers, suppliers, drafts, purchaseDrafts, purchases, purchasePayments, purchasePaymentReversals, supplementaryClaims, badDebtCases, committedOperations, writeOffPreviewReceipts, fxRevaluations, fxSourceReviews, assessmentHistory, securityEvents, collectionReminderEvents, manualVATOriginVerifications, collectionWorkflowEvents, bankStatementAssignments, bankConfigurationEvents, nonCashSettlements, forgivenessAssessments, debtForgiveness, openItemAllocations, openItemAllocationUnlinks, postingAttributions, bankStatements, documents, journal, payments, accounts, nextDocumentNumber, nextVoucherNumber, nextSettlementSequence, schemaVersion, revision, openingBalances, migratedOpenItems }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        company = try c.decode(Company.self, forKey: .company)
        vatSettings = try c.decodeIfPresent(VATSettings.self, forKey: .vatSettings) ?? VATSettings()
        vatSettlements = try c.decodeIfPresent([VATSettlement].self, forKey: .vatSettlements) ?? []
        requiresReminderMigration = !c.contains(.reminderSettings)
        reminderSettings = try c.decodeIfPresent(ReminderSettings.self, forKey: .reminderSettings) ?? ReminderSettings()
        reminderEvents = try c.decodeIfPresent([ReminderEvent].self, forKey: .reminderEvents) ?? []
        favoritePurchaseAccounts = try c.decodeIfPresent([String].self, forKey: .favoritePurchaseAccounts) ?? []
        favoriteSalesAccounts = try c.decodeIfPresent([String].self, forKey: .favoriteSalesAccounts) ?? []
        attachmentOriginalNames = try c.decodeIfPresent([String: String].self, forKey: .attachmentOriginalNames) ?? [:]
        attachmentDigests = try c.decodeIfPresent([String: String].self, forKey: .attachmentDigests) ?? [:]
        inboxDocuments = try c.decodeIfPresent([InboxDocument].self, forKey: .inboxDocuments) ?? []
        editingSessions = try c.decodeIfPresent([EditingSession].self, forKey: .editingSessions) ?? []
        customers = try c.decode([Customer].self, forKey: .customers); drafts = try c.decode([InvoiceDraft].self, forKey: .drafts)
        suppliers = try c.decodeIfPresent([Supplier].self, forKey: .suppliers) ?? []
        purchaseDrafts = try c.decodeIfPresent([PurchaseDraft].self, forKey: .purchaseDrafts) ?? []
        purchases = try c.decodeIfPresent([PurchaseRecord].self, forKey: .purchases) ?? []
        purchasePayments = try c.decodeIfPresent([PurchasePayment].self, forKey: .purchasePayments) ?? []
        purchasePaymentReversals = try c.decodeIfPresent([PurchasePaymentReversal].self, forKey: .purchasePaymentReversals) ?? []
        supplementaryClaims = try c.decodeIfPresent([SupplementaryClaim].self, forKey: .supplementaryClaims) ?? []
        badDebtCases = try c.decodeIfPresent([BadDebtCase].self, forKey: .badDebtCases) ?? []
        // FIX2-A (K2-F14/F15): committed-operation registry; FIX2-B (K2-F16):
        // Core-issued write-off preview receipts. Both decode empty on legacy
        // ledgers — nothing is backfilled.
        committedOperations = try c.decodeIfPresent([CommittedOperationRecord].self, forKey: .committedOperations) ?? []
        writeOffPreviewReceipts = try c.decodeIfPresent([WriteOffPreviewReceipt].self, forKey: .writeOffPreviewReceipts) ?? []
        fxRevaluations = try c.decodeIfPresent([FXRevaluation].self, forKey: .fxRevaluations) ?? []
        fxSourceReviews = try c.decodeIfPresent([FXSourceReview].self, forKey: .fxSourceReviews) ?? []
        assessmentHistory = try c.decodeIfPresent([AssessmentHistoryEntry].self, forKey: .assessmentHistory) ?? []
        securityEvents = try c.decodeIfPresent([SecurityEvent].self, forKey: .securityEvents) ?? []
        collectionReminderEvents = try c.decodeIfPresent([CollectionReminderEvent].self, forKey: .collectionReminderEvents) ?? []
        manualVATOriginVerifications = try c.decodeIfPresent([ManualVATOriginVerification].self, forKey: .manualVATOriginVerifications) ?? []
        collectionWorkflowEvents = try c.decodeIfPresent([CollectionWorkflowEvent].self, forKey: .collectionWorkflowEvents) ?? []
        bankStatementAssignments = try c.decodeIfPresent([BankStatementAssignment].self, forKey: .bankStatementAssignments) ?? []
        bankConfigurationEvents = try c.decodeIfPresent([BankConfigurationEvent].self, forKey: .bankConfigurationEvents) ?? []
        nonCashSettlements = try c.decodeIfPresent([NonCashSettlement].self, forKey: .nonCashSettlements) ?? []
        forgivenessAssessments = try c.decodeIfPresent([ForgivenessAssessment].self, forKey: .forgivenessAssessments) ?? []
        debtForgiveness = try c.decodeIfPresent([DebtForgiveness].self, forKey: .debtForgiveness) ?? []
        openItemAllocations = try c.decodeIfPresent([OpenItemAllocation].self, forKey: .openItemAllocations) ?? []
        openItemAllocationUnlinks = try c.decodeIfPresent([OpenItemAllocationUnlink].self, forKey: .openItemAllocationUnlinks) ?? []
        postingAttributions = try c.decodeIfPresent([PostingAttribution].self, forKey: .postingAttributions) ?? []
        bankStatements = try c.decodeIfPresent([BankStatement].self, forKey: .bankStatements) ?? []
        documents = try c.decode([SalesDocument].self, forKey: .documents); journal = try c.decode([JournalEntry].self, forKey: .journal)
        payments = try c.decode([Payment].self, forKey: .payments); accounts = try c.decode([Account].self, forKey: .accounts)
        nextDocumentNumber = try c.decode(Int.self, forKey: .nextDocumentNumber); nextVoucherNumber = try c.decode(Int.self, forKey: .nextVoucherNumber)
        let maxExistingSettlementSeq = max(
            openItemAllocations.compactMap(\.settlementSequence).max() ?? 0,
            openItemAllocationUnlinks.compactMap(\.settlementSequence).max() ?? 0
        )
        nextSettlementSequence = max(try c.decodeIfPresent(Int.self, forKey: .nextSettlementSequence) ?? 1, maxExistingSettlementSeq + 1)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion); revision = try c.decode(Int.self, forKey: .revision)
        openingBalances = try c.decodeIfPresent([OpeningBalanceLine].self, forKey: .openingBalances) ?? []
        migratedOpenItems = try c.decodeIfPresent([MigratedOpenItem].self, forKey: .migratedOpenItems) ?? []
    }
}
public enum ManualKind: String, CaseIterable, Codable { case income, expense, privateWithdrawal, privateDeposit, transfer }
public struct ManualInput {
    public var kind = ManualKind.expense
    public var date = DateOnly.today
    public var memo = ""
    public var reference = ""
    public var amountOre: Int64 = 0
    public var account = "4000"
    public var paymentAccount = "1920"
    public var attachmentPaths: [String] = []
    public var taxCode: VATCode = .none
    public init() {}
}

/// A summarized sales report imported from a POS, online store, or another external platform.
/// Amounts are entered as positive gross totals; refund rows reverse the sale and its VAT.
public struct ExternalSaleLine: Equatable {
    public var description: String
    public var grossOre: Int64
    public var revenueAccount: String
    public var taxCode: VATCode
    public var isRefund: Bool
    public init(description: String = "", grossOre: Int64 = 0, revenueAccount: String = "3200", taxCode: VATCode = .none, isRefund: Bool = false) {
        self.description = description; self.grossOre = grossOre; self.revenueAccount = revenueAccount
        self.taxCode = taxCode; self.isRefund = isRefund
    }
}

public struct ExternalSaleInput {
    public var platform = ""
    public var periodStart = DateOnly.today
    public var periodEnd = DateOnly.today
    public var reference = ""
    public var settlementAccount = "1570"
    public var feeAmountOre: Int64 = 0
    public var feeAccount = "7770"
    public var attachmentPaths: [String] = []
    public var lines: [ExternalSaleLine] = [ExternalSaleLine()]
    public init() {}
}
