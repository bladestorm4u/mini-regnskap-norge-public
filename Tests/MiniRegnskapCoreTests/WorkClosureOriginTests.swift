import Foundation
import XCTest
@testable import MiniRegnskapCore

final class WorkClosureOriginTests: XCTestCase {
    private let proof = "Bilag/00000000-0000-0000-0000-000000000001.pdf"
    private func legacy() throws -> (LedgerState, SalesDocument, JournalEntry) {
        var state = try preparedLedger(vat:true)
        state.vatSettings.registrationDate = "2026-01-01"
        let draft = try draftInvoice(state:&state, price:100_000, code:.output25, date:"2026-01-10")
        let invoice = try LedgerEngine.issueInvoice(draftID:draft.id,on:"2026-01-10",state:&state)
        let idx = try XCTUnwrap(state.journal.firstIndex { $0.id == invoice.journalID })
        let old = state.journal[idx]
        let entry = JournalEntry(id:old.id,number:old.number,date:old.date,memo:old.memo,reference:old.reference,
            postings:old.postings,attachmentPaths:old.attachmentPaths,source:old.source,sourceID:old.sourceID,
            reversesID:old.reversesID,vat:old.vat,vatPeriod:nil)
        state.journal[idx] = entry
        return (state,invoice,entry)
    }
    private func event(_ state:LedgerState,_ invoice:SalesDocument,_ journal:JournalEntry,term:Int,prior:UUID? = nil,company:String? = nil) -> ManualVATOriginVerification {
        ManualVATOriginVerification(invoiceID:invoice.id,journalID:journal.id,companyOrganizationNumber:company ?? state.company.organizationNumber,
            year:2026,term:term,declaredBy:"Test preparer",reviewedBy:"Test reviewer",reviewedOn:"2026-02-15",evidencePaths:[proof],rationale:"Synthetic external return",priorEventID:prior)
    }
    private func settlement(period:VATPeriod, ids:[UUID]?, embeddedPeriod:VATPeriod? = nil) -> VATSettlement {
        var settlement=VATSettlement(period:period)
        if let ids {
            settlement.status = .reviewed
            settlement.frozenReport = VATReport(period:embeddedPeriod ?? period,rows:[],payableOre:0,issues:[],sourceJournalIDs:ids)
        }
        return settlement
    }
    func testDateHintAndEmptyDraftCannotOverrideManualTerm() throws {
        var (state, invoice, journal) = try legacy()
        XCTAssertTrue(VATPeriod(year:2026,term:1).contains(journal.date))
        state.vatSettlements = [settlement(period:VATPeriod(year:2026,term:1),ids:nil)]
        let verification = event(state,invoice,journal,term:2)
        XCTAssertNoThrow(try BadDebtEngine.validateManualVATOriginAppend(verification,state:state))
        _ = try BadDebtEngine.verifyLegacyVATOrigin(verification,state:&state)
        XCTAssertEqual(BadDebtEngine.originalVATOrigin(invoiceID:invoice.id,state:state)?.term,2)
        XCTAssertEqual(BadDebtEngine.originalVATOrigin(invoiceID:invoice.id,state:state)?.provenance,.verifiedManual)
        let loaded = try JSONDecoder().decode(LedgerState.self,from:JSONEncoder().encode(state))
        XCTAssertEqual(BadDebtEngine.originalVATOrigin(invoiceID:invoice.id,state:loaded)?.term,2)
        var reloaded = loaded
        let newer = event(reloaded,invoice,journal,term:3,prior:verification.id)
        _ = try BadDebtEngine.verifyLegacyVATOrigin(newer,state:&reloaded)
        XCTAssertEqual(reloaded.manualVATOriginVerifications.count,2)
        XCTAssertEqual(reloaded.manualVATOriginVerifications[1].priorEventID,verification.id)
        XCTAssertEqual(BadDebtEngine.originalVATOrigin(invoiceID:invoice.id,state:reloaded)?.term,3)
        XCTAssertEqual(reloaded.assessmentHistory.filter { $0.kind == .vatOriginVerification }.count,2)
    }
    func testFrozenAssignmentMustReferenceSameJournalBeforeItCanConflict() throws {
        var (state,invoice,journal) = try legacy()
        let verification = event(state,invoice,journal,term:2)
        let x=VATPeriod(year:2026,term:1)
        state.vatSettlements=[settlement(period:x,ids:[UUID()])]
        XCTAssertNoThrow(try BadDebtEngine.validateManualVATOriginAppend(verification,state:state))
        state.vatSettlements=[settlement(period:x,ids:[journal.id])]
        XCTAssertThrowsError(try BadDebtEngine.validateManualVATOriginAppend(verification,state:state))
        let y=VATPeriod(year:2026,term:2)
        state.vatSettlements=[settlement(period:y,ids:[journal.id])]
        XCTAssertNoThrow(try BadDebtEngine.validateManualVATOriginAppend(verification,state:state))
        state.vatSettlements=[settlement(period:y,ids:[journal.id],embeddedPeriod:x)]
        XCTAssertThrowsError(try BadDebtEngine.validateManualVATOriginAppend(verification,state:state))
    }
    func testUnknownAndWrongCompanyStayFailClosed() throws {
        var (state,invoice,journal) = try legacy()
        let unverified = try XCTUnwrap(BadDebtEngine.originalVATOrigin(invoiceID:invoice.id,state:state))
        XCTAssertEqual(unverified.provenance,.derivedFromJournalDate)
        let wrong = event(state,invoice,journal,term:2,company:"999999999")
        let before=state
        XCTAssertThrowsError(try BadDebtEngine.verifyLegacyVATOrigin(wrong,state:&state))
        XCTAssertEqual(state,before)
        var vat = BadDebtEngine.evaluateVATAdjustment(invoice:invoice,outstandingOre:invoice.totalOre,
            ground:.insolvencyProceedings,insolvencyDocumented:true,vatInvoicedDate:"2026-01-10",
            vatPeriodYear:2026,evidence:["Synthetic bankruptcy"],asOf:"2026-09-01")
        vat.originalVATJournalID=journal.id; vat.originalVATTerm=2
        XCTAssertThrowsError(try BadDebtEngine.validateVATAssessmentForBooking(vat,invoice:invoice,writeOffDate:"2026-09-01",state:state))
        XCTAssertEqual(state,before)
    }
    func testManualOriginPersistsAndTamperedAttachedEvidenceFailsClosed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OriginClosure-\(UUID().uuidString)",isDirectory:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let file = directory.appendingPathComponent("synthetic-source.pdf")
        try Data("%PDF-1.4\nSynthetic original return\n%%EOF".utf8).write(to:file)
        let ledger = directory.appendingPathComponent("ledger",isDirectory:true)
        var repo:LocalRepository? = try LocalRepository(directory:ledger)
        _ = try repo!.load()
        var (state,invoice,journal) = try legacy()
        state = try repo!.commit(state)
        let path = try repo!.importAttachment(from:file)
        let verified = ManualVATOriginVerification(invoiceID:invoice.id,journalID:journal.id,
            companyOrganizationNumber:state.company.organizationNumber,year:2026,term:2,declaredBy:"Test preparer",
            reviewedBy:"Test reviewer",reviewedOn:"2026-02-15",evidencePaths:[path],rationale:"Synthetic return")
        _ = try BadDebtEngine.verifyLegacyVATOrigin(verified,state:&state)
        let saved = try repo!.commit(state)
        repo=nil
        repo=try LocalRepository(directory:ledger)
        let loaded=try repo!.load()
        XCTAssertEqual(loaded.manualVATOriginVerifications,[verified])
        XCTAssertEqual(BadDebtEngine.originalVATOrigin(invoiceID:invoice.id,state:loaded)?.term,2)
        XCTAssertEqual(loaded.attachmentDigests[path],saved.attachmentDigests[path])
        let before = try Data(contentsOf:ledger.appendingPathComponent("ledger.json"))
        try Data("tampered synthetic evidence".utf8).write(to:ledger.appendingPathComponent(path))
        XCTAssertThrowsError(try repo!.load())
        XCTAssertEqual(try Data(contentsOf:ledger.appendingPathComponent("ledger.json")),before)
    }
}
