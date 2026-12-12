import Foundation
import XCTest
@testable import MiniRegnskapCore

final class WorkClosureLedgerTests: XCTestCase {
    private func fixture() throws -> (LedgerState, SalesDocument) {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, price: 100_000, date: "2027-01-15")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2027-01-15", state: &state)
        return (state, invoice)
    }
    private func waiver(_ invoice: SalesDocument, _ state: inout LedgerState, on date: String, amount: Int64, evidence: [String] = ["Bilag/synthetic.pdf"]) throws -> DebtForgiveness {
        let assessment = ForgivenessAssessment(invoiceID: invoice.id, companyOrganizationNumber: state.company.organizationNumber,
            assessedOn: date, basis: .commercial, relationship: .unrelated, declarant: "Test preparer", reviewer: "Test reviewer",
            reason: "Synthetic agreement", evidencePaths: evidence)
        return try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: assessment, date: date, amountOre: amount, state: &state)
    }
    private func writeOff(_ invoice: SalesDocument, _ state: inout LedgerState, on date: String, amount: Int64) throws -> BadDebtCase {
        let account = BadDebtEngine.evaluateAccountingLoss(evidence: ["Synthetic collection report"], asOf: date)
        return try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: amount, on: date, accounting: account,
            incomeTax: IncomeTaxDeductionAssessment(), vat: VATAdjustmentAssessment(), state: &state)
    }
    private func appendEntry(_ entry: JournalEntry, to state: inout LedgerState) {
        state.journal.append(JournalEntry(id: entry.id, number: state.nextVoucherNumber, date: entry.date, memo: entry.memo,
            reference: entry.reference, postings: entry.postings, attachmentPaths: entry.attachmentPaths,
            source: entry.source, sourceID: entry.sourceID, reversesID: entry.reversesID, vat: entry.vat, vatPeriod: entry.vatPeriod))
        state.nextVoucherNumber += 1
    }
    func testForgedCommercialWaiverThenWriteOffAndReverseOrderBothFailValidation() throws {
        let (base, invoice) = try fixture()
        var waived = base; let waiverRecord = try waiver(invoice,&waived,on:"2027-02-01",amount:60_000)
        var written = base; let loss = try writeOff(invoice,&written,on:"2027-03-01",amount:60_000)
        XCTAssertNoThrow(try LedgerEngine.validate(waived)); XCTAssertNoThrow(try LedgerEngine.validate(written))
        var forgedAfterWaiver = waived
        forgedAfterWaiver.badDebtCases.append(loss)
        appendEntry(try XCTUnwrap(written.journal.first(where: {$0.id == loss.writeOffJournalID})),to:&forgedAfterWaiver)
        XCTAssertThrowsError(try LedgerEngine.validate(forgedAfterWaiver)) { error in XCTAssertTrue(String(describing:error).contains("saldo"),"\(error)") }
        var forgedAfterLoss = written
        forgedAfterLoss.accounts.append(try XCTUnwrap(waived.accounts.first(where: {$0.code == "7835"})))
        forgedAfterLoss.forgivenessAssessments = waived.forgivenessAssessments
        forgedAfterLoss.debtForgiveness = [waiverRecord]
        let original = try XCTUnwrap(waived.journal.first(where: {$0.id == waiverRecord.journalID}))
        let shifted = JournalEntry(id: original.id, number: forgedAfterLoss.nextVoucherNumber, date: "2027-04-01", memo: original.memo,
            reference: original.reference, postings: original.postings, attachmentPaths: original.attachmentPaths,
            source: original.source, sourceID: original.sourceID)
        // Preserve record/journal integrity while moving the waiver date after the loss.
        forgedAfterLoss.debtForgiveness = [DebtForgiveness(id:waiverRecord.id,idempotencyKey:waiverRecord.idempotencyKey,invoiceID:invoice.id,
            assessmentID:waiverRecord.assessmentID,date:"2027-04-01",amountOre:waiverRecord.amountOre,journalID:waiverRecord.journalID)]
        appendEntry(shifted,to:&forgedAfterLoss)
        XCTAssertThrowsError(try LedgerEngine.validate(forgedAfterLoss)) { error in XCTAssertTrue(String(describing:error).contains("saldo"),"\(error)") }
    }
    func testActiveAllocationParticipatesAndUnlinkReopensWithoutMutatingJournal() throws {
        var (base, invoice) = try fixture()
        let receipt = try LedgerEngine.postFreeEntry(date:"2027-01-20",memo:"Synthetic unallocated receipt",
            postings:[Posting(account:"1920",amountOre:60_000),Posting(account:"1500",amountOre:-60_000)],
            attachmentPaths:["Bilag/receipt.pdf"],state:&base)
        let ref=PostingReference(journalID:receipt.id,postingIndex:1)
        _ = try LedgerEngine.attributePosting(source:ref,counterpartyID:invoice.buyer.id,sourceReference:"Synthetic",
            evidencePaths:["Bilag/receipt.pdf"],verified:true,state:&base)
        var linked = base
        let allocation=try LedgerEngine.allocateExistingPosting(idempotencyKey:UUID(),targetKind:.invoice,targetID:invoice.id,source:ref,
            amountOre:60_000,effectiveDate:"2027-02-01",evidencePaths:["Bilag/receipt.pdf"],state:&linked)
        var waived = base; let record=try waiver(invoice,&waived,on:"2027-03-01",amount:60_000)
        waived.openItemAllocations = linked.openItemAllocations
        XCTAssertThrowsError(try LedgerEngine.validate(waived)) { error in XCTAssertTrue(String(describing:error).contains("saldo"),"\(error)") }
        let beforeJournal=linked.journal
        _ = try LedgerEngine.unlinkAllocation(allocationID:allocation.id,effectiveDate:"2027-02-02",reason:"Synthetic unlink",evidencePaths:["Bilag/receipt.pdf"],state:&linked)
        XCTAssertEqual(linked.journal,beforeJournal)
        _ = try waiver(invoice,&linked,on:"2027-03-01",amount:60_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID:invoice.id,state:linked),40_000)
        XCTAssertNoThrow(try LedgerEngine.validate(linked))
        XCTAssertEqual(record.amountOre,60_000)
    }
    func testLaterPaymentCannotConsumeAlreadyWrittenOffAmount() throws {
        let (base, invoice) = try fixture()
        var written=base; let loss=try writeOff(invoice,&written,on:"2027-02-01",amount:60_000)
        var paid=base; let payment=try LedgerEngine.recordPayment(invoiceID:invoice.id,on:"2027-03-01",amountOre:60_000,account:"1920",state:&paid)
        written.payments = [payment]
        appendEntry(try XCTUnwrap(paid.journal.first(where: {$0.id == payment.journalID})),to:&written)
        XCTAssertThrowsError(try LedgerEngine.validate(written)) { error in XCTAssertTrue(String(describing:error).contains("saldo"),"\(error)") }
        XCTAssertEqual(loss.writtenOffOre,60_000)
    }
}
