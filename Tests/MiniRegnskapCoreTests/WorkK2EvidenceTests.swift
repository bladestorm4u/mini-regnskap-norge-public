import Foundation
import XCTest
@testable import MiniRegnskapCore

final class WorkK2EvidenceTests: XCTestCase {
    private func fixture(vat: Bool = false) throws -> (LedgerState, SalesDocument) {
        var state = try preparedLedger(vat: vat)
        if vat { state.vatSettings.registrationDate = "2026-01-01" }
        let draft = try draftInvoice(state: &state, price: 100_000, code: vat ? .output25 : .none, date: "2026-01-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-10", state: &state)
        return (state, invoice)
    }
    private var evidence: [String] { ["Bilag/00000000-0000-0000-0000-000000000001.pdf"] }
    private func event(_ invoice: SalesDocument, _ state: LedgerState, _ kind: CollectionWorkflowKind, _ date: String, deadline: String? = nil, reviewer: String = "Reviewer") -> CollectionWorkflowEvent {
        CollectionWorkflowEvent(invoiceID: invoice.id, companyOrganizationNumber: state.company.organizationNumber, kind: kind, occurredOn: date, recordedOn: date, channel: "email", deadline: deadline, evidencePaths: evidence, declaredBy: "Preparer", reviewedBy: reviewer, rationale: "Synthetic documentation")
    }
    func testNoticeRequiresFourteenDaysAndCannotProceedWhenDisputed() throws {
        var (state, invoice) = try fixture()
        XCTAssertThrowsError(try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.inkassoNotice,"2026-02-01",deadline:"2026-02-14"),state:&state))
        XCTAssertTrue(state.collectionWorkflowEvents.isEmpty)
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.dispute,"2026-02-01"),state:&state)
        XCTAssertThrowsError(try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.inkassoNotice,"2026-02-02",deadline:"2026-02-16"),state:&state))
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.disputeResolved,"2026-02-03"),state:&state)
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.inkassoNotice,"2026-02-04",deadline:"2026-02-18"),state:&state)
        XCTAssertThrowsError(try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.collectionCase,"2026-02-17"),state:&state))
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.collectionCase,"2026-02-18"),state:&state)
        XCTAssertEqual(state.collectionWorkflowEvents.count,4)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
    }
    func testDuplicateReminderAndSameReviewerRejected() throws {
        var (state, invoice) = try fixture()
        XCTAssertThrowsError(try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.reminder,"2026-02-01",reviewer:"preparer"),state:&state))
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.reminder,"2026-02-01"),state:&state)
        XCTAssertThrowsError(try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.reminder,"2026-02-01"),state:&state))
        XCTAssertEqual(state.collectionReminderEvents.count,1)
    }
    func testOrdinaryVATWriteOffRejectsAnUnresolvedDisputeWithoutMutation() throws {
        var (state, invoice) = try fixture(vat: true)
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.dispute,"2026-02-01"),state:&state)
        let accounting = BadDebtEngine.evaluateAccountingLoss(evidence:["Synthetic"],asOf:"2026-02-02")
        for ground in [BadDebtVATGround.unsuccessfulEnforcement, .sixMonthsThreeReminders] {
            let before = state
            let vat = VATAdjustmentAssessment(decision:.eligible,ground:ground,assessedOn:"2026-02-02")
            XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID:invoice.id,amountOre:10_000,on:"2026-02-02",accounting:accounting,incomeTax:IncomeTaxDeductionAssessment(),vat:vat,state:&state)) { error in
                XCTAssertTrue(String(describing:error).contains("bestridt"),"\(error)")
            }
            XCTAssertEqual(state,before)
        }
    }
    func testBackdatingDoesNotBypassCurrentlyKnownDispute() throws {
        var (state, invoice) = try fixture(vat: true)
        _ = try BadDebtEngine.recordCollectionWorkflowEvent(event(invoice,state,.dispute,"2026-02-03"),state:&state)
        let accounting = BadDebtEngine.evaluateAccountingLoss(evidence:["Synthetic"],asOf:"2026-02-02")
        let before = state
        let vat = VATAdjustmentAssessment(decision:.eligible,ground:.unsuccessfulEnforcement,assessedOn:"2026-02-02")
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID:invoice.id,amountOre:10_000,on:"2026-02-02",accounting:accounting,incomeTax:IncomeTaxDeductionAssessment(),vat:vat,state:&state)) { error in
            XCTAssertTrue(String(describing:error).contains("bestridt"),"\(error)")
        }
        XCTAssertEqual(state,before)
    }
    func testManualOriginRequiresJournalAndDistinctReviewer() throws {
        var (state, invoice) = try fixture(vat:true)
        let index = try XCTUnwrap(state.journal.firstIndex(where: {$0.id == invoice.journalID}))
        let old = state.journal[index]
        state.journal[index] = JournalEntry(id: old.id, number: old.number, date: old.date, memo: old.memo, reference: old.reference, postings: old.postings, attachmentPaths: old.attachmentPaths, source: old.source, sourceID: old.sourceID, reversesID: old.reversesID, vat: old.vat, vatPeriod: nil)
        func verification(_ reviewer: String, journalID: UUID) -> ManualVATOriginVerification {
            ManualVATOriginVerification(invoiceID: invoice.id, journalID: journalID, companyOrganizationNumber: state.company.organizationNumber, year: 2026, term: 1, declaredBy: "Preparer", reviewedBy: reviewer, reviewedOn: "2026-02-01", evidencePaths: evidence, rationale: "Synthetic original return")
        }
        XCTAssertThrowsError(try BadDebtEngine.verifyLegacyVATOrigin(verification("preparer",journalID: old.id),state:&state))
        XCTAssertThrowsError(try BadDebtEngine.verifyLegacyVATOrigin(verification("Reviewer",journalID: UUID()),state:&state))
        _ = try BadDebtEngine.verifyLegacyVATOrigin(verification("Reviewer",journalID: old.id),state:&state)
        let origin = try XCTUnwrap(BadDebtEngine.originalVATOrigin(invoiceID: invoice.id,state:state))
        XCTAssertEqual(origin.provenance,.verifiedManual)
        XCTAssertEqual(origin.term,1)
    }
}
