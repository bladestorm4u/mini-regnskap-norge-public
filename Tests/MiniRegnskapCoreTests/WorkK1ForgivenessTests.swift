import Foundation
import XCTest
@testable import MiniRegnskapCore

final class WorkK1ForgivenessTests: XCTestCase {
    private func fixture() throws -> (LedgerState, SalesDocument) {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-10", state: &state)
        return (state, invoice)
    }
    private func assessment(_ invoice: SalesDocument, _ state: LedgerState, relationship: ForgivenessRelationship = .unrelated,
                            declarant: String = "Preparer", reviewer: String = "Reviewer", evidence: [String] = ["Bilag/synthetic.pdf"]) -> ForgivenessAssessment {
        ForgivenessAssessment(invoiceID: invoice.id, companyOrganizationNumber: state.company.organizationNumber,
            assessedOn: "2026-02-01", basis: .commercial, relationship: relationship,
            declarant: declarant, reviewer: reviewer, reason: "Documented commercial agreement", evidencePaths: evidence)
    }
    func testTwoPartialWaiversAndReversalDoNotAdjustVATOrCreateBankPayment() throws {
        var (state, invoice) = try fixture()
        let vatBefore = state.journal.flatMap(\.vat)
        let first = try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: assessment(invoice,state), date: "2026-02-01", amountOre: 30_000, state: &state)
        let second = try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: assessment(invoice,state), date: "2026-02-02", amountOre: 20_000, state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre - 50_000)
        let entry = try XCTUnwrap(state.journal.first(where: { $0.id == first.journalID }))
        XCTAssertEqual(entry.postings, [Posting(account: "7835", amountOre: 30_000), Posting(account: "1500", amountOre: -30_000)])
        XCTAssertTrue(entry.vat.isEmpty); XCTAssertEqual(state.journal.flatMap(\.vat), vatBefore); XCTAssertTrue(state.payments.isEmpty)
        let before = state
        XCTAssertThrowsError(try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: assessment(invoice,state), date: "2026-02-03", amountOre: invoice.totalOre, state: &state))
        XCTAssertEqual(state,before)
        let reversal = try ForgivenessEngine.reverse(id: second.id, date: "2026-02-03", reason: "Synthetic correction", state: &state)
        XCTAssertEqual(reversal.reversesID, second.journalID)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre - 30_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state, through: "2026-02-02"), invoice.totalOre - 50_000)
        XCTAssertNoThrow(try LedgerEngine.validate(state))
    }
    func testRelatedAndUnknownCommercialWaiverAreRecordedWithoutVAT() throws {
        for rel in [ForgivenessRelationship.related, .unknown] {
            var (state, invoice) = try fixture()
            let beforeVAT = state.journal.flatMap(\.vat)
            let record = try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: assessment(invoice,state,relationship: rel), date: "2026-02-01", amountOre: 1_000, state: &state)
            XCTAssertEqual(state.forgivenessAssessments.last?.relationship, rel)
            XCTAssertTrue(try XCTUnwrap(state.journal.first(where: { $0.id == record.journalID })).vat.isEmpty)
            XCTAssertEqual(state.journal.flatMap(\.vat), beforeVAT)
            XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), invoice.totalOre - 1_000)
        }
    }
    func testMissingEvidenceAndSelfReviewFailClosed() throws {
        for mode in 0...1 {
            var (state, invoice) = try fixture(); let before = state
            let a = mode == 0 ? assessment(invoice,state,evidence: []) : assessment(invoice,state,declarant: "same", reviewer: "SAME")
            XCTAssertThrowsError(try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: a, date: "2026-02-01", amountOre: 1_000, state: &state))
            XCTAssertEqual(state,before)
        }
    }
    func testIdempotencyAndExistingWrongAccountAreRejected() throws {
        var (state, invoice) = try fixture(); let id = UUID()
        _ = try ForgivenessEngine.create(id: id, idempotencyKey: id, assessment: assessment(invoice,state), date: "2026-02-01", amountOre: 1_000, state: &state)
        let before = state
        XCTAssertThrowsError(try ForgivenessEngine.create(id: UUID(), idempotencyKey: id, assessment: assessment(invoice,state), date: "2026-02-02", amountOre: 1_000, state: &state))
        XCTAssertEqual(state,before)
        var (other, otherInvoice) = try fixture()
        try LedgerEngine.addAccount(Account(code: "7835", name: "Unrelated custom account", category: .expense), state: &other)
        let otherBefore = other
        XCTAssertThrowsError(try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: assessment(otherInvoice,other), date: "2026-02-01", amountOre: 1_000, state: &other))
        XCTAssertEqual(other,otherBefore)
    }
    func testRepositoryPersistsEvidenceAndRejectsStaleRevision() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ForgivenessWork-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("evidence.pdf")
        try Data("%PDF-1.4\n% synthetic\n%%EOF".utf8).write(to: source)
        let root = directory.appendingPathComponent("ledger")
        var repo: LocalRepository? = try LocalRepository(directory: root)
        _ = try repo!.load()
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2026-01-01"
        state = try repo!.commit(state)
        let draft = try draftInvoice(state: &state, price: 100_000, code: .output25, date: "2026-01-10")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-01-10", state: &state)
        state = try repo!.commit(state)
        let stale = state
        let attachment = try repo!.importAttachment(from: source)
        let attestation = assessment(invoice, state, evidence: [attachment])
        let record = try ForgivenessEngine.create(id: UUID(), idempotencyKey: UUID(), assessment: attestation, date: "2026-02-01", amountOre: 30_000, state: &state)
        let saved = try repo!.commit(state)
        XCTAssertThrowsError(try repo!.commit(stale))
        XCTAssertEqual(try repo!.load(), saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(attachment).path))
        repo = nil
        let reopened = try LocalRepository(directory: root)
        let loaded = try reopened.load()
        XCTAssertEqual(loaded.debtForgiveness.first?.id, record.id)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: loaded), invoice.totalOre - 30_000)
    }
}
