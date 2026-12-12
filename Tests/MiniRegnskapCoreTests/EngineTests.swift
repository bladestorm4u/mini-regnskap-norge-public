import XCTest
@testable import MiniRegnskapCore

func preparedLedger(vat: Bool = false) throws -> LedgerState {
    var state = LedgerState()
    var company = Company(); company.name = "Test ENK"; company.organizationNumber = "123456785"
    company.address = "Testveien 1"; company.postalCode = "0150"; company.city = "Oslo"; company.bankAccount = "12345678903"
    try LedgerEngine.saveCompany(company, state: &state)
    var customer = Customer(); customer.name = "Testkunde"; customer.address = "Kundegata 2"; customer.postalCode = "0160"; customer.city = "Oslo"
    try LedgerEngine.saveCustomer(customer, state: &state)
    if vat { state.vatSettings.enabled = true; state.vatSettings.registered = true; state.vatSettings.registrationDate = "2027-01-01" }
    return state
}
func draftInvoice(state: inout LedgerState, quantity: Decimal = 1, price: Int64 = 10000, code: VATCode = .none, date: String = "2027-01-15") throws -> InvoiceDraft {
    var line = InvoiceLine(); line.description = "Konsulenttjeneste"; line.quantity = quantity; line.unitPriceOre = price; line.taxCode = code
    var draft = InvoiceDraft(); draft.customerID = state.customers[0].id; draft.invoiceDate = date; draft.deliveryDate = date; draft.dueDate = DateOnly.addDays(14, to: date); draft.deliveryPlace = "Oslo"; draft.lines = [line]
    try LedgerEngine.saveDraft(draft, state: &state); return draft
}

final class EngineTests: XCTestCase {
    func testInvoiceDiscountReducesRevenueAndVATAndSurvivesReload() throws {
        var state = try preparedLedger(vat: true)
        var draft = try draftInvoice(state: &state, quantity: 2, price: 100000, code: .output25)
        draft.lines[0].discountBasisPoints = 1000
        try LedgerEngine.saveDraft(draft, state: &state)
        let issued = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        XCTAssertEqual(issued.netTotalOre, 180000)
        XCTAssertEqual(issued.vatTotalOre, 45000)
        XCTAssertEqual(issued.totalOre, 225000)
        XCTAssertEqual(state.journal.last?.postings.first { $0.account == "3200" }?.amountOre, -180000)
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(reloaded.documents.first?.lines.first?.discountBasisPoints, 1000)
        try LedgerEngine.validate(reloaded)
    }
    func testDiscountRoundsAfterCalculationAndCreditsExactlyReverseOriginal() throws {
        XCTAssertEqual(try Money.lineTotal(quantity: Decimal(string: "0.5")!, unitPriceOre: 1, discountBasisPoints: 1000), 0)
        XCTAssertEqual(try Money.lineTotal(quantity: 1, unitPriceOre: 15, discountBasisPoints: 7000), 5)
        var state = try preparedLedger(vat: true)
        var draft = try draftInvoice(state: &state, quantity: 3, price: 101, code: .output25)
        draft.lines[0].discountBasisPoints = 1234
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        var credits: [SalesDocument] = []
        for _ in 0..<3 {
            credits.append(try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2027-01-20", reason: "Retur med rabatt", state: &state))
        }
        XCTAssertTrue(credits.allSatisfy { $0.lines[0].discountBasisPoints == 1234 })
        XCTAssertEqual(credits.reduce(Int64(0)) { $0 + $1.netTotalOre }, invoice.netTotalOre)
        XCTAssertEqual(credits.reduce(Int64(0)) { $0 + $1.vatTotalOre }, invoice.vatTotalOre)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        try LedgerEngine.validate(state)
    }
    func testDiscountDefaultsToZeroForOlderDataAndRejectsInvalidRates() throws {
        var line = InvoiceLine(); line.description = "Older line"; line.unitPriceOre = 10000
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(line)) as? [String: Any])
        json.removeValue(forKey: "discountBasisPoints")
        let old = try JSONDecoder().decode(InvoiceLine.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.discountBasisPoints, 0)
        XCTAssertEqual(old.totalOre, 10000)
        XCTAssertThrowsError(try Money.lineTotal(quantity: 1, unitPriceOre: 10000, discountBasisPoints: -1))
        XCTAssertThrowsError(try Money.lineTotal(quantity: 1, unitPriceOre: 10000, discountBasisPoints: 10001))
        XCTAssertEqual(try Money.lineTotal(quantity: 1, unitPriceOre: 10000, discountBasisPoints: 10000), 0)
    }
    func testSupplierDirectoryCanAddUpdateAndDecodeOlderLedgers() throws {
        var state = LedgerState()
        var supplier = Supplier()
        supplier.name = "ChatGPT subscription"
        supplier.organizationNumber = "US-12345"
        supplier.email = "billing@example.test"
        try LedgerEngine.saveSupplier(supplier, state: &state)
        XCTAssertEqual(state.suppliers, [supplier])

        supplier.phone = "+1 555 0100"
        try LedgerEngine.saveSupplier(supplier, state: &state)
        XCTAssertEqual(state.suppliers.count, 1)
        XCTAssertEqual(state.suppliers[0].phone, "+1 555 0100")

        var encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        encoded.removeValue(forKey: "suppliers")
        let olderLedger = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: encoded))
        XCTAssertTrue(olderLedger.suppliers.isEmpty)
    }

    func testSupplierRequiresNameAndRejectsInvalidNorwegianOrganizationNumber() throws {
        var state = LedgerState()
        XCTAssertThrowsError(try LedgerEngine.saveSupplier(Supplier(), state: &state))
        var supplier = Supplier(); supplier.name = "Local supplier"; supplier.organizationNumber = "123456789"
        XCTAssertThrowsError(try LedgerEngine.saveSupplier(supplier, state: &state))
        XCTAssertTrue(state.suppliers.isEmpty)
    }

    func testSalesQueueCountRemainsUntilInvoiceIsIssued() throws {
        var state = try preparedLedger()
        try DocumentInboxEngine.enqueue(["Bilag/sales.pdf"], kind: .sale, in: &state)
        let queuedID = try XCTUnwrap(state.inboxDocuments.first?.id)
        var draft = try DocumentInboxEngine.startSale(queuedID, in: &state)
        draft.customerID = state.customers[0].id
        draft.invoiceDate = "2027-01-15"
        draft.deliveryDate = "2027-01-15"
        draft.dueDate = "2027-01-29"
        draft.lines[0].description = "Salg"
        draft.lines[0].unitPriceOre = 10_000
        try LedgerEngine.saveDraft(draft, state: &state)

        var incomplete = draft
        incomplete.lines[0].quantity = -1
        try LedgerEngine.saveDraft(incomplete, state: &state)
        XCTAssertThrowsError(try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state))
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.sale, in: state), 1)

        try LedgerEngine.saveDraft(draft, state: &state)
        _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.sale, in: state), 0)
        try LedgerEngine.validate(state)
    }

    func testInvoiceDraftAttachmentsRoundTripAndOlderDraftsDecode() throws {
        var draft = InvoiceDraft()
        draft.attachmentPaths = ["Bilag/faktura.pdf"]
        let encoder = JSONEncoder()
        let encoded = try encoder.encode(draft)
        XCTAssertEqual(try JSONDecoder().decode(InvoiceDraft.self, from: encoded).attachmentPaths, draft.attachmentPaths)
        XCTAssertEqual(try JSONDecoder().decode(InvoiceDraft.self, from: encoded).invoiceDate, draft.invoiceDate)

        var oldDraft = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        oldDraft.removeValue(forKey: "attachmentPaths")
        oldDraft.removeValue(forKey: "invoiceDate")
        let oldData = try JSONSerialization.data(withJSONObject: oldDraft)
        let decodedOldDraft = try JSONDecoder().decode(InvoiceDraft.self, from: oldData)
        XCTAssertEqual(decodedOldDraft.attachmentPaths, [])
        XCTAssertEqual(decodedOldDraft.invoiceDate, decodedOldDraft.deliveryDate)
    }

    func testExpandedChartContainsCommonAccountsAndEntitySpecificEquity() {
        let accounts = Account.defaults
        XCTAssertGreaterThan(accounts.count, 90)
        XCTAssertEqual(Set(accounts.map(\.code)).count, accounts.count)
        XCTAssertTrue(accounts.contains { $0.code == "6300" && $0.category == .expense })
        XCTAssertTrue(accounts.contains { $0.code == "7320" && $0.category == .expense })
        XCTAssertTrue(accounts.contains { $0.code == "3000" && $0.category == .income })
        XCTAssertEqual(accounts.first { $0.code == "2060" }?.businessForm, .enk)
        XCTAssertEqual(accounts.first { $0.code == "2000" }?.businessForm, .asCompany)
    }
    func testDraftDoesNotConsumeNumberAndIssuedSnapshotIsImmutable() throws {
        var state = try preparedLedger()
        var draft = try draftInvoice(state: &state)
        XCTAssertEqual(state.nextDocumentNumber, 1)
        draft.note = "Oppdatert"; try LedgerEngine.saveDraft(draft, state: &state)
        let issued = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        XCTAssertEqual(issued.issuedOn, draft.invoiceDate)
        state.company.name = "Nytt firmanavn"; state.customers[0].name = "Endret kunde"
        XCTAssertEqual(issued.seller.name, "Test ENK"); XCTAssertEqual(issued.buyer.name, "Testkunde")
        XCTAssertEqual(issued.number, 1); XCTAssertEqual(state.nextDocumentNumber, 2); XCTAssertTrue(state.drafts.isEmpty)
        XCTAssertThrowsError(try LedgerEngine.saveDraft(draft, state: &state))
        XCTAssertEqual(state.journal[0].postings.reduce(0) { $0 + $1.amountOre }, 0)
        try LedgerEngine.validate(state)
    }
    func testInvoiceMayOmitDeliveryPlaceWhenItHasNoBearingOnTheSale() throws {
        var state = try preparedLedger()
        var draft = try draftInvoice(state: &state)
        draft.deliveryPlace = ""
        try LedgerEngine.saveDraft(draft, state: &state)

        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)

        XCTAssertEqual(invoice.deliveryPlace, "")
        try LedgerEngine.validate(state)
    }
    func testInvoiceBuyerMayBeIdentifiedByOrganizationNumberInsteadOfAddress() throws {
        var state = try preparedLedger()
        state.customers[0].address = ""
        state.customers[0].postalCode = ""
        state.customers[0].city = ""
        state.customers[0].organizationNumber = "123456785"
        let draft = try draftInvoice(state: &state)

        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)

        XCTAssertEqual(invoice.buyer.organizationNumber, "123456785")
        try LedgerEngine.validate(state)
    }
    func testFailedIssueDoesNotConsumeCountersOrMutateDraft() throws {
        var state = try preparedLedger(); var draft = try draftInvoice(state: &state)
        draft.lines[0].quantity = -1; try LedgerEngine.saveDraft(draft, state: &state)
        let original = state
        XCTAssertThrowsError(try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state))
        XCTAssertEqual(state, original)
    }
    func testPartialCreditUsesCumulativeRoundingAndCannotOverCredit() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, quantity: 3, price: 1, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        var credits: [SalesDocument] = []
        for _ in 0..<3 { credits.append(try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2027-01-20", reason: "Retur", state: &state)) }
        XCTAssertEqual(credits.map(\.totalOre), [1, 2, 1])
        XCTAssertEqual(credits.reduce(0) { $0 + $1.totalOre }, invoice.totalOre)
        let creditEntry = try XCTUnwrap(state.journal.first { $0.source == .creditNote })
        XCTAssertTrue(creditEntry.postings.contains { $0.account == invoice.lines[0].revenueAccount })
        XCTAssertFalse(creditEntry.postings.contains { posting in
            state.accounts.contains { $0.code == posting.account && $0.category == .expense }
        }, "Credit notes reverse the original sales account and never post to a cost account.")
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertThrowsError(try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2027-01-20", reason: "Ekstra", state: &state))
        try LedgerEngine.validate(state)
    }
    func testPaymentAndCreditRefundDoNotDuplicateRevenue() throws {
        var state = try preparedLedger(vat: true); let draft = try draftInvoice(state: &state, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-16", amountOre: 12500, account: "1920", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertThrowsError(try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-16", amountOre: 1, account: "1920", state: &state))
        _ = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: Decimal(string: "0.5")!], on: "2027-01-20", reason: "Halv retur", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), -6250)
        XCTAssertThrowsError(try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-17", amountOre: -6250, account: "1920", state: &state))
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-20", amountOre: -6250, account: "1920", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(state.journal.filter { $0.source == .payment }.flatMap(\.postings).filter { $0.account == "3200" }.count, 0)
        try LedgerEngine.validate(state)
    }
    func testManualOperationsAndReversalBalance() throws {
        var state = try preparedLedger()
        for kind in ManualKind.allCases {
            var input = ManualInput(); input.kind = kind; input.date = "2027-01-15"; input.memo = kind.rawValue; input.amountOre = 10000
            input.account = kind == .income ? "3200" : kind == .transfer ? "1900" : "4000"
            let entry = try LedgerEngine.postManual(input, state: &state)
            XCTAssertEqual(entry.postings.reduce(0) { $0 + $1.amountOre }, 0)
            if kind == .expense {
                _ = try LedgerEngine.reverseEntry(id: entry.id, on: "2027-01-16", reason: "Feilføring", state: &state)
                XCTAssertThrowsError(try LedgerEngine.reverseEntry(id: entry.id, on: "2027-01-16", reason: "Igjen", state: &state))
            }
        }
        try LedgerEngine.validate(state)
    }
    func testExternalPlatformSalesBalanceVATFeesRefundsAndCanBeReversed() throws {
        var state = try preparedLedger(vat: true)
        var input = ExternalSaleInput()
        input.platform = "Shopify"
        input.periodStart = "2027-01-01"
        input.periodEnd = "2027-01-31"
        input.reference = "Payout report 2027-01"
        input.settlementAccount = "1570"
        input.feeAmountOre = 300
        input.lines = [
            ExternalSaleLine(description: "Sales 25%", grossOre: 12_500, revenueAccount: "3200", taxCode: .output25),
            ExternalSaleLine(description: "Refunds 25%", grossOre: 2_500, revenueAccount: "3200", taxCode: .output25, isRefund: true)
        ]

        let entry = try LedgerEngine.postExternalSale(input, state: &state)

        XCTAssertEqual(entry.source, .externalSale)
        XCTAssertEqual(entry.date, "2027-01-31")
        XCTAssertEqual(entry.reference, "Payout report 2027-01")
        XCTAssertEqual(entry.postings.reduce(0) { $0 + $1.amountOre }, 0)
        XCTAssertEqual(entry.postings.filter { $0.account == "1570" }.map(\.amountOre), [9_700])
        XCTAssertEqual(entry.postings.filter { $0.account == "7770" }.map(\.amountOre), [300])
        XCTAssertEqual(entry.vat.reduce(0) { $0 + $1.baseOre }, 8_000)
        XCTAssertEqual(entry.vat.reduce(0) { $0 + $1.taxOre }, 2_000)
        try LedgerEngine.validate(state)

        let reversal = try LedgerEngine.reverseEntry(id: entry.id, on: "2027-02-01", reason: "Feil rapport", state: &state)
        XCTAssertEqual(reversal.postings, entry.postings.map { Posting(account: $0.account, amountOre: -$0.amountOre) })
        try LedgerEngine.validate(state)
    }
    func testExternalSalesRejectUnsupportedCostAccountAndInvalidReportPeriod() throws {
        var state = try preparedLedger()
        var input = ExternalSaleInput()
        input.platform = "Z-rapport"
        input.periodStart = "2027-02-01"
        input.periodEnd = "2027-01-31"
        input.lines = [ExternalSaleLine(description: "Sales", grossOre: 1000, revenueAccount: "4000")]
        XCTAssertThrowsError(try LedgerEngine.postExternalSale(input, state: &state))

        input.periodStart = "2027-01-01"
        input.periodEnd = "2027-01-31"
        XCTAssertThrowsError(try LedgerEngine.postExternalSale(input, state: &state))
    }
    func testTaxDisabledAndInputCannotAppearOnInvoice() throws {
        var state = try preparedLedger(); let draft = try draftInvoice(state: &state, code: .output25)
        XCTAssertThrowsError(try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state))
        state.vatSettings.enabled = true; state.vatSettings.registered = true; state.vatSettings.registrationDate = "2027-01-01"
        var invalid = draft; invalid.lines[0].taxCode = .input25; try LedgerEngine.saveDraft(invalid, state: &state)
        XCTAssertThrowsError(try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state))
    }
    func testMoneyAndDatesRejectInvalidAndOverflow() throws {
        XCTAssertEqual(try Money.parse("1 250,50"), 125050)
        XCTAssertThrowsError(try Money.parse("12,345")); XCTAssertThrowsError(try Money.parse("99999999999999999999999"))
        XCTAssertThrowsError(try Money.lineTotal(quantity: 2, unitPriceOre: .max))
        XCTAssertFalse(DateOnly.isValid("2027-02-29")); XCTAssertEqual(DateOnly.addDays(1, to: "2028-02-28"), "2028-02-29")
        XCTAssertTrue(LedgerEngine.organizationNumberIsValid("123 456 785")); XCTAssertFalse(LedgerEngine.organizationNumberIsValid("123456786"))
    }
    func testCorruptUnbalancedJournalIsRejected() throws {
        var state = try preparedLedger()
        state.journal = [JournalEntry(number: 1, date: "2027-01-15", memo: "Corrupt", postings: [Posting(account: "1920", amountOre: 100), Posting(account: "4000", amountOre: -99)])]
        state.nextVoucherNumber = 2
        XCTAssertThrowsError(try LedgerEngine.validate(state))
    }
    func testCodablePreservesLockedDocumentsAndVAT() throws {
        var state = try preparedLedger(vat: true); let draft = try draftInvoice(state: &state, code: .output15)
        state.customers[0].phone = "+47 900 00 000"
        _ = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let decoded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded, state); try LedgerEngine.validate(decoded)
    }
    func testCustomerWithoutPhoneInOlderLedgerStillDecodes() throws {
        let customer = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Legacy","organizationNumber":"","address":"","postalCode":"","city":"","email":""}"#
        let decoded = try JSONDecoder().decode(Customer.self, from: Data(customer.utf8))
        XCTAssertEqual(decoded.name, "Legacy")
        XCTAssertEqual(decoded.phone, "")
    }
}
