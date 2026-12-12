import Foundation
import XCTest
@testable import MiniRegnskapCore

final class VATOriginDraftSafetyTests: XCTestCase {
    private func unstampedInvoice() throws -> (LedgerState, SalesDocument) {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2020-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        let index = try XCTUnwrap(state.journal.firstIndex(where: { $0.id == invoice.journalID }))
        let old = state.journal[index]
        state.journal[index] = JournalEntry(id: old.id, number: old.number, date: old.date, memo: old.memo,
                                            reference: old.reference, postings: old.postings,
                                            attachmentPaths: old.attachmentPaths, source: old.source,
                                            sourceID: old.sourceID, reversesID: old.reversesID,
                                            vat: old.vat, vatPeriod: nil)
        return (state, invoice)
    }

    func testDraftAndReviewedSettlementAreNotOriginalInvoicePeriodEvidence() throws {
        var (state, invoice) = try unstampedInvoice()
        var settlement = VATSettlement(period: VATPeriod(year: 2027, term: 0))
        for status in [VATStatus.draft, .reviewed, .approved, .submittedExternal] {
            settlement.status = status
            state.vatSettlements = [settlement]
            let origin = try XCTUnwrap(BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state))
            XCTAssertEqual(origin.provenance, .derivedFromJournalDate)
            XCTAssertEqual(origin.term, 1)
        }
    }

    func testDraftCannotAuthorizeAssertedOriginalPeriod() throws {
        var (state, invoice) = try unstampedInvoice()
        state.vatSettlements = [VATSettlement(period: VATPeriod(year: 2027, term: 0))]
        var assessment = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Synthetic evidence"], asOf: "2027-08-01")
        // Omitting the term must never bypass provenance validation either.
        assessment.originalVATTerm = nil
        XCTAssertThrowsError(try BadDebtEngine.validateVATAssessmentForBooking(assessment,
            invoice: invoice, writeOffDate: "2027-08-01", state: state))
        assessment.originalVATTerm = 0
        XCTAssertThrowsError(try BadDebtEngine.validateVATAssessmentForBooking(assessment,
            invoice: invoice, writeOffDate: "2027-08-01", state: state)) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("Krever manuell avklaring") == true)
        }
    }

    func testStampedInvoiceRemainsRecordedDespiteConflictingDraft() throws {
        var state = try preparedLedger(vat: true)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        state.vatSettlements = [VATSettlement(period: VATPeriod(year: 2027, term: 0))]
        let origin = try XCTUnwrap(BadDebtEngine.originalVATOrigin(invoiceID: invoice.id, state: state))
        XCTAssertEqual(origin.provenance, .recorded)
        XCTAssertEqual(origin.term, 1)
    }
    func testConflictingOriginalJournalIDCannotAuthorizeAdjustment() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2020-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        var assessment = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, vatInvoicedDate: "2027-01-15",
            vatPeriodYear: 2027, evidence: ["Synthetic evidence"], asOf: "2027-08-01")
        assessment.originalVATJournalID = UUID()
        XCTAssertThrowsError(try BadDebtEngine.validateVATAssessmentForBooking(assessment,
            invoice: invoice, writeOffDate: "2027-08-01", state: state))
    }

}
