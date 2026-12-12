import XCTest
@testable import MiniRegnskapCore

final class SalesCorrectionTests: XCTestCase {
    func testPaymentUndoRestoresReceivableAndBankWithoutChangingRevenue() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-16", amountOre: invoice.totalOre, account: "1920", state: &state)
        let originalPaymentEntry = try XCTUnwrap(state.journal.last)
        let reversal = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil dato", state: &state)

        XCTAssertEqual(state.payments, [payment])
        XCTAssertEqual(state.journal.first { $0.id == originalPaymentEntry.id }, originalPaymentEntry)
        XCTAssertEqual(reversal.date, payment.date)
        XCTAssertEqual(reversal.reversesID, payment.journalID)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre)
        XCTAssertEqual(state.journal.flatMap(\.postings).filter { $0.account == "1920" }.reduce(0) { $0 + $1.amountOre }, 0)
        XCTAssertEqual(state.journal.filter { [.payment, .paymentReversal].contains($0.source) }.flatMap(\.postings).filter { ["3200", "2700"].contains($0.account) }, [])
        XCTAssertTrue(CSVExporter.customers(state: state, year: 2027).contains("\"0,00\";\"125,00\""))
        let snapshot = state
        XCTAssertThrowsError(try LedgerEngine.reversePayment(paymentID: payment.id, reason: "En gang til", state: &state))
        XCTAssertEqual(state, snapshot)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-18", amountOre: invoice.totalOre, account: "1920", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        try LedgerEngine.validate(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)))
    }

    func testUndoPaymentIsAtomicAndRespectsLockedPaymentPeriod() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-16", amountOre: invoice.totalOre, account: "1920", state: &state)
        let period = VATPeriod(year: 2027, term: 1)
        _ = try VATEngine.review(period: period, today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: period, today: "2027-03-01", state: &state)
        let frozen = state
        XCTAssertThrowsError(try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil dato", state: &state))
        XCTAssertEqual(state, frozen)
    }

    func testLockedInvoicePeriodDoesNotBlockUndoOfOpenPeriodPayment() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        _ = try VATEngine.review(period: VATPeriod(year: 2027, term: 1), today: "2027-03-01", state: &state)
        _ = try VATEngine.approve(period: VATPeriod(year: 2027, term: 1), today: "2027-03-01", state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-03-05", amountOre: invoice.totalOre, account: "1920", state: &state)
        _ = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil konto", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre)
    }

    func testRefundMustBeUndoneBeforeItsFundingPayment() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, code: .output25)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-16", amountOre: invoice.totalOre, account: "1920", state: &state)
        _ = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [invoice.lines[0].id: 1], on: "2027-01-17", reason: "Retur", state: &state)
        let refund = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-01-18", amountOre: -invoice.totalOre, account: "1920", state: &state)
        let before = state
        XCTAssertThrowsError(try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil", state: &state))
        XCTAssertEqual(state, before)
        _ = try LedgerEngine.reversePayment(paymentID: refund.id, reason: "Feil refusjon", state: &state)
        _ = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil betaling", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        try LedgerEngine.validate(state)
    }

    func testCorrectionPreservesInvoiceCreditsExactlyAndCreatesEditableDraft() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, code: .output15)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let corrected = try LedgerEngine.prepareInvoiceCorrection(invoiceID: invoice.id, on: "2027-01-20", reason: "Feil beløp", state: &state)
        XCTAssertEqual(state.documents.first, invoice)
        XCTAssertEqual(state.documents.last?.originalInvoiceID, invoice.id)
        XCTAssertEqual(state.documents.last?.totalOre, invoice.totalOre)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(state.drafts, [corrected])
        XCTAssertEqual(corrected.lines[0].taxCode, .output15)
        XCTAssertEqual(corrected.lines[0].grossTotalOre, invoice.lines[0].grossTotalOre)
        XCTAssertNotEqual(corrected.lines[0].id, invoice.lines[0].id)
        let before = state
        XCTAssertThrowsError(try LedgerEngine.prepareInvoiceCorrection(invoiceID: invoice.id, on: "2027-01-21", reason: "En gang til", state: &state))
        XCTAssertEqual(state, before)
        try LedgerEngine.validate(state)
    }
}
