import XCTest
@testable import MiniRegnskapCore

final class PurchaseTests: XCTestCase {
    func testMoneyFormatGroupsThousandsWithSpaces() {
        XCTAssertEqual(Money.format(1_000_000), "10 000,00 kr")
        XCTAssertEqual(Money.format(-123_456_789), "−1 234 567,89 kr")
    }

    func testForeignCurrencyConversionAndEffectivePaymentRate() throws {
        let invoiceRate = try Money.parseExchangeRate("11,0000")
        XCTAssertEqual(try Money.convertForeignMinorToNOKOre(10_000, rateTenThousandths: invoiceRate), 110_000)
        XCTAssertEqual(try Money.exchangeRateTenThousandths(nokOre: 123_600, foreignMinor: 10_000), 123_600)
        XCTAssertEqual(Money.formatExchangeRate(invoiceRate), "11,0000")
        XCTAssertThrowsError(try Money.parseExchangeRate("0"))
        XCTAssertThrowsError(try Money.parseExchangeRate("11,12345"))
    }

    func testAccountSearchMatchesAnyDigitAndPutsFavoritesFirst() {
        let accounts = Account.defaults.filter { $0.category == .expense }
        let matches = AccountSearch.filter(accounts, query: "4", favorites: ["7400"])
        XCTAssertEqual(matches.first?.code, "7400")
        XCTAssertTrue(matches.allSatisfy { $0.code.contains("4") || $0.name.localizedStandardContains("4") })
        XCTAssertTrue(matches.contains { $0.code == "4000" })
        XCTAssertTrue(matches.contains { $0.code == "5400" })
        XCTAssertFalse(matches.contains { $0.category == .income })
    }

    func testPurchaseAndSalesFavoritesPersistSeparately() throws {
        var state = LedgerState()
        state.favoritePurchaseAccounts = ["4000", "7400"]
        state.favoriteSalesAccounts = ["3000"]
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.favoritePurchaseAccounts, ["4000", "7400"])
        XCTAssertEqual(restored.favoriteSalesAccounts, ["3000"])
        try LedgerEngine.validate(restored)
    }

    func testPurchaseCreatesPayableAndLaterPaymentClosesIt() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.expenseAccount = "4000"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceNumber = "K-17"
        draft.invoiceDate = "2026-11-02"; draft.dueDate = "2026-11-16"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/test.pdf"]
        try PurchaseEngine.saveDraft(draft, in: &state)
        let purchase = try PurchaseEngine.post(draft, in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 12_500)
        XCTAssertEqual(state.journal[0].postings, [Posting(account: "4000", amountOre: 12_500), Posting(account: "2400", amountOre: -12_500)])
        XCTAssertThrowsError(try PurchaseEngine.post(draft, in: &state))
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-10", amountOre: 12_500, account: "1920", in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-11", amountOre: 1, account: "1920", in: &state))
        try LedgerEngine.validate(state)
    }

    func testCorrectingUnpaidPurchaseKeepsHistoryAndPostsReversalAtomically() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.expenseAccount = "4000"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceNumber = "K-77"
        draft.invoiceDate = "2026-10-22"; draft.dueDate = "2026-11-05"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/k77.pdf"]
        let original = try PurchaseEngine.post(draft, in: &state)
        let originalEntry = try XCTUnwrap(state.journal.first { $0.id == original.journalID })

        var correction = draft
        correction.id = UUID()
        correction.correctsPurchaseID = original.id
        correction.lines[0].grossOre = 15_000
        correction.lines[0].expenseAccount = "4030"
        let fixed = try PurchaseEngine.post(correction, in: &state)

        XCTAssertEqual(state.purchases.count, 2)
        XCTAssertEqual(state.purchases.first, original, "The original record remains unchanged for audit history.")
        XCTAssertEqual(state.journal.count, 3)
        let reversal = try XCTUnwrap(state.journal.first { $0.source == .purchaseReversal })
        XCTAssertEqual(reversal.reversesID, originalEntry.id)
        XCTAssertEqual(reversal.postings, try originalEntry.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) })
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), 0)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: fixed.id, in: state), 15_000)
        try LedgerEngine.validate(state)
    }

    func testCancellingPurchaseKeepsOriginalAndReversesItsFullVoucher() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.expenseAccount = "4000"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceNumber = "K-78"
        draft.invoiceDate = "2026-10-22"; draft.dueDate = "2026-11-05"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/k78.pdf"]
        let original = try PurchaseEngine.post(draft, in: &state)
        let originalEntry = try XCTUnwrap(state.journal.first { $0.id == original.journalID })

        let reversal = try PurchaseEngine.cancel(purchaseID: original.id,
            reason: "Feilregistrert kjøp", in: &state)

        XCTAssertEqual(state.purchases, [original], "Cancellation must retain the purchase history.")
        XCTAssertEqual(reversal.source, .purchaseReversal)
        XCTAssertEqual(reversal.reversesID, originalEntry.id)
        XCTAssertEqual(reversal.postings, try originalEntry.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) })
        XCTAssertTrue(PurchaseEngine.isReversed(original, in: state))
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), 0)
        XCTAssertFalse(PurchaseEngine.canCancel(original, in: state))
        try LedgerEngine.validate(state)
    }

    func testCancellingPurchaseWithActivePaymentLeavesLedgerUnchanged() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceDate = "2026-10-22"
        draft.dueDate = "2026-11-05"; draft.lines = [line]; draft.attachmentPaths = ["Bilag/k79.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-10-22",
            amountOre: 12_500, account: "1920", in: &state)
        let before = state

        XCTAssertThrowsError(try PurchaseEngine.cancel(purchaseID: purchase.id,
            reason: "Feilregistrert kjøp", in: &state))
        XCTAssertEqual(state, before)
    }

    func testCancellingPurchaseIsBlockedOnlyAfterItsVATPeriodIsLocked() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceDate = "2026-10-20"
        draft.dueDate = "2026-11-03"; draft.lines = [line]; draft.attachmentPaths = ["Bilag/k80.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        _ = try PurchaseEngine.cancel(purchaseID: purchase.id, reason: "Feil", in: &state)
        try LedgerEngine.validate(state)

        var locked = try preparedLedger(vat: true)
        locked.vatSettings.registrationDate = "2026-01-01"
        let lockedPurchase = try PurchaseEngine.post(draft, in: &locked)
        let period = VATPeriod(year: 2026, term: 5)
        _ = try VATEngine.review(period: period, today: "2026-12-01", state: &locked)
        _ = try VATEngine.approve(period: period, today: "2026-12-01", state: &locked)
        let before = locked
        XCTAssertThrowsError(try PurchaseEngine.cancel(purchaseID: lockedPurchase.id,
            reason: "Feil", in: &locked))
        XCTAssertEqual(locked, before)
    }

    func testCorrectingPurchaseWithPaymentLeavesLedgerUnchanged() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.grossOre = 12_500
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceDate = "2026-10-22"
        draft.dueDate = "2026-11-05"; draft.lines = [line]; draft.attachmentPaths = ["Bilag/k78.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-10-22", amountOre: 12_500, account: "1920", in: &state)
        var correction = draft
        correction.id = UUID(); correction.correctsPurchaseID = purchase.id
        correction.lines[0].grossOre = 15_000
        let before = state
        XCTAssertThrowsError(try PurchaseEngine.post(correction, in: &state))
        XCTAssertEqual(state, before)
    }

    func testUndoPaymentKeepsHistoryAndRestoresPrePaymentBalances() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.grossOre = 25_000
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceNumber = "K-79"
        draft.invoiceDate = "2026-10-20"; draft.dueDate = "2026-11-03"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/k79.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-10-22",
            amountOre: 25_000, account: "1920", reference: "bank-1", in: &state)
        let originalEntry = try XCTUnwrap(state.journal.first { $0.id == payment.journalID })
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)

        let reversal = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Feil dato", in: &state)
        let reversalEntry = try XCTUnwrap(state.journal.first { $0.id == reversal.journalID })
        XCTAssertEqual(state.purchasePayments, [payment], "The original payment is retained for audit history.")
        XCTAssertEqual(reversal.date, payment.date)
        XCTAssertEqual(reversalEntry.date, payment.date)
        XCTAssertEqual(reversalEntry.reversesID, originalEntry.id)
        XCTAssertEqual(reversalEntry.postings, try originalEntry.postings.map { Posting(account: $0.account, amountOre: try Money.negate($0.amountOre)) })
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), purchase.totalOre)
        XCTAssertThrowsError(try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Angre på nytt", in: &state))

        let correctedPayment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-10-23",
            amountOre: 25_000, account: "1920", reference: "bank-1", in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertEqual(correctedPayment.date, "2026-10-23")
        try LedgerEngine.validate(state)
    }

    func testUndoPaymentIsBlockedWhenItsMVAReportingPeriodIsLocked() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.grossOre = 25_000
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceNumber = "K-80"
        draft.invoiceDate = "2026-10-20"; draft.dueDate = "2026-11-03"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/k80.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-10-22",
            amountOre: 25_000, account: "1920", in: &state)
        let period = VATPeriod(year: 2026, term: 5)
        _ = try VATEngine.review(period: period, today: "2026-12-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2026-12-01", state: &state)
        let before = state
        XCTAssertThrowsError(try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Feil dato", in: &state))
        XCTAssertEqual(state, before)
    }

    func testPossibleDuplicateInvoiceUsesSupplierAndNumberAcrossDatesAndRequiresOverride() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.expenseAccount = "4000"; line.grossOre = 12_500
        var first = PurchaseDraft()
        first.supplierName = "Testleverandør"; first.invoiceNumber = "K-17"
        first.invoiceDate = "2026-11-02"; first.dueDate = "2026-11-16"
        first.lines = [line]; first.attachmentPaths = ["Bilag/first.pdf"]
        _ = try PurchaseEngine.post(first, in: &state)

        var duplicate = first
        duplicate.id = UUID()
        duplicate.invoiceNumber = " k-17 "
        XCTAssertEqual(PurchaseEngine.possibleDuplicate(of: duplicate, in: state)?.id, first.id)
        XCTAssertThrowsError(try PurchaseEngine.post(duplicate, in: &state))
        _ = try PurchaseEngine.post(duplicate, allowDuplicate: true, in: &state)

        var differentDate = duplicate
        differentDate.id = UUID()
        differentDate.invoiceDate = "2026-11-03"
        XCTAssertNotNil(PurchaseEngine.possibleDuplicate(of: differentDate, in: state))
    }

    func testPurchaseWithInputVATSplitsNetAndTax() throws {
        var state = LedgerState()
        state.vatSettings.registered = true; state.vatSettings.enabled = true
        state.vatSettings.registrationDate = "2026-01-01"
        var line = PurchaseLine()
        line.description = "Varekjøp"; line.expenseAccount = "4000"; line.grossOre = 12_500; line.taxCode = .input25
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør"; draft.invoiceDate = "2026-11-02"; draft.dueDate = "2026-11-16"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/test.pdf"]
        _ = try PurchaseEngine.post(draft, in: &state)
        XCTAssertEqual(state.journal[0].postings, [Posting(account: "4000", amountOre: 10_000), Posting(account: "2710", amountOre: 2_500), Posting(account: "2400", amountOre: -12_500)])
        try LedgerEngine.validate(state)
    }

    func testForeignInvoicePaymentSeparatesBankFeeAndCurrencyLoss() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"; line.grossOre = 415_657
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "USD", originalAmountMinor: 42_344,
            conversionDate: "2026-11-02", conversionSource: "Documented transaction rate", remoteService: false)
        let purchase = try PurchaseEngine.post(draft, in: &state)
        let foreign = ForeignPaymentDetails(paidForeignMinor: 42_344, actualDebitOre: 441_295, bankFeeOre: 1_000)
        _ = try PurchaseEngine.recordPayment(purchaseID: purchase.id, on: "2026-11-03", amountOre: 415_657,
            account: "1920", foreign: foreign, in: &state)
        // Round 5 (R5-05C): realized FX differences post to the approved
        // 8160 account (was 8170 before the mapping decision).
        XCTAssertEqual(state.journal.last?.postings, [
            Posting(account: "2400", amountOre: 415_657), Posting(account: "7770", amountOre: 1_000),
            Posting(account: "8160", amountOre: 24_638), Posting(account: "1920", amountOre: -441_295)
        ])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        try LedgerEngine.validate(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)))
    }

    func testNewForeignPurchaseConvertsCurrencyLinesWithInvoiceDateRate() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 10_000; line.grossOre = 110_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "USD", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Supplier invoice rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)

        let purchase = try PurchaseEngine.post(draft, in: &state)
        XCTAssertEqual(purchase.totalOre, 110_000)
        XCTAssertEqual(state.journal[0].postings, [
            Posting(account: "6550", amountOre: 110_000), Posting(account: "2400", amountOre: -110_000)
        ])
        try LedgerEngine.validate(state)
    }

    func testForeignPurchaseRejectsCurrencyLinesThatDoNotMatchInvoiceTotal() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Programvare"; line.expenseAccount = "6550"
        line.foreignGrossMinor = 9_999; line.grossOre = 109_989
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "USD", originalAmountMinor: 10_000,
            conversionDate: "2026-11-02", conversionSource: "Supplier invoice rate", remoteService: false,
            exchangeRateTenThousandths: 110_000)
        let before = state
        XCTAssertThrowsError(try PurchaseEngine.post(draft, in: &state))
        XCTAssertEqual(state, before)
    }

    func testRemoteDigitalServiceCannotPostAsDomesticPurchase() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Subscription"; line.expenseAccount = "6550"; line.grossOre = 20_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "USD", originalAmountMinor: 2_000,
            conversionDate: "2026-11-02", conversionSource: "Documented transaction rate", remoteService: true)
        try PurchaseEngine.saveDraft(draft, in: &state)
        XCTAssertThrowsError(try PurchaseEngine.post(draft, in: &state))
        XCTAssertTrue(state.journal.isEmpty)
        XCTAssertEqual(state.purchaseDrafts.count, 1)
    }

    func testInvalidImmediateForeignPaymentLeavesLedgerUnchanged() throws {
        var state = LedgerState()
        var line = PurchaseLine()
        line.description = "Goods"; line.grossOre = 10_000
        var draft = PurchaseDraft()
        draft.supplierName = "Example supplier"; draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/example.pdf"]
        draft.foreignDetails = ForeignPurchaseDetails(currencyCode: "USD", originalAmountMinor: 1_000,
            conversionDate: "2026-11-02", conversionSource: "Documented rate", remoteService: false)
        draft.paid = true
        draft.foreignPayment = ForeignPaymentDetails(paidForeignMinor: 1_001, actualDebitOre: 10_000)
        let before = state
        XCTAssertThrowsError(try PurchaseEngine.post(draft, in: &state))
        XCTAssertEqual(state, before)
        draft.foreignPayment = ForeignPaymentDetails(paidForeignMinor: 999, actualDebitOre: 10_000)
        XCTAssertThrowsError(try PurchaseEngine.post(draft, in: &state))
        XCTAssertEqual(state, before)
    }

    func testMultipleDroppedDocumentsBecomeSeparatePersistentDrafts() throws {
        var state = LedgerState()
        try DocumentInboxEngine.enqueue(["Bilag/first.pdf", "Bilag/second.pdf"], kind: .purchase, in: &state)
        try DocumentInboxEngine.enqueue(["Bilag/sale.pdf"], kind: .sale, in: &state)
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.inboxDocuments.count, 3)
        var current = restored
        let first = try DocumentInboxEngine.startPurchase(current.inboxDocuments[0].id, in: &current)
        XCTAssertEqual(first.attachmentPaths, ["Bilag/first.pdf"])
        XCTAssertEqual(current.inboxDocuments.count, 3, "Opening a file as a draft must not clear its pending count.")
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.purchase, in: current), 2)
        let resumed = try DocumentInboxEngine.startPurchase(current.inboxDocuments[0].id, in: &current)
        XCTAssertEqual(resumed.id, first.id, "Reopening a queued file should resume its existing draft.")
        let saleID = try XCTUnwrap(current.inboxDocuments.first { $0.kind == .sale }?.id)
        let sale = try DocumentInboxEngine.startSale(saleID, in: &current)
        XCTAssertEqual(sale.attachmentPaths, ["Bilag/sale.pdf"])
        XCTAssertEqual(current.inboxDocuments.count, 3)
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.sale, in: current), 1)
        XCTAssertEqual(try DocumentInboxEngine.startSale(saleID, in: &current).id, sale.id)
        try LedgerEngine.validate(current)
    }

    func testPurchaseQueueCountDropsOnlyAfterSuccessfulPosting() throws {
        var state = LedgerState()
        try DocumentInboxEngine.enqueue(["Bilag/purchase.pdf", "Bilag/another.pdf"], kind: .purchase, in: &state)
        let id = try XCTUnwrap(state.inboxDocuments.first?.id)
        var draft = try DocumentInboxEngine.startPurchase(id, in: &state)
        draft.supplierName = "Testleverandør"
        draft.invoiceDate = "2026-11-02"
        draft.dueDate = "2026-11-16"
        draft.lines[0].description = "Varekjøp"
        draft.lines[0].grossOre = 12_500
        try PurchaseEngine.saveDraft(draft, in: &state)
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.purchase, in: state), 2, "Saving a draft should keep the document in the pending queue.")

        _ = try PurchaseEngine.post(draft, in: &state)

        XCTAssertEqual(DocumentInboxEngine.pendingCount(.purchase, in: state), 1)
        XCTAssertFalse(state.inboxDocuments.contains { $0.processingDraftID == draft.id })
        try LedgerEngine.validate(state)
    }
}
