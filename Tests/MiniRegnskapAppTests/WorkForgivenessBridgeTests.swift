import XCTest
import MiniRegnskapCore
@testable import MiniRegnskapApp

@MainActor
final class WorkForgivenessBridgeTests: XCTestCase {
    func testPreviewCommitDuplicateReverseAndEvidence() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ForgivenessBridge-\(UUID())", isDirectory:true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let repo = try LocalRepository(directory: folder); var state = try repo.load()
            var company = Company(); company.name="TestBed AS"; company.organizationNumber="123456785"
            company.address="Testveien 1"; company.postalCode="0150"; company.city="Oslo"; company.bankAccount="12345678903"
            try LedgerEngine.saveCompany(company,state:&state); _ = try repo.commit(state)
        }
        let store=AppStore(dataDirectoryOverride:folder)
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let invoice:[String:Any] = ["id":UUID().uuidString,"date":"2026-10-01","dueDate":"2026-10-15","language":"no",
            "customer":["name":"Synthetic customer","address":"Kundeveien 2","postalCode":"0160","city":"Oslo"],
            "lines":[["description":"Synthetic consulting","quantity":1,"unitPrice":1000,"account":"3000","vatRate":0]]]
        let issued = try XCTUnwrap(try bridge.handle("issueInvoice",invoice) as? [String:Any])
        let invoiceID=try XCTUnwrap(issued["id"] as? String)
        let securityFile:[[String:Any]] = [["name":"security.pdf","contentBase64":Data("%PDF-1.4\nsynthetic security".utf8).base64EncodedString()]]
        let security:[String:Any] = ["invoiceID":invoiceID,"kind":"established","effectiveOn":"2026-10-30",
            "recordedOn":"2026-10-30","securityType":"Synthetic guarantee","recoverableAmount":"100.00",
            "reviewer":"Test Reviewer","reviewerRole":"Accountant","attestationStatement":"Synthetic evidence",
            "note":"Test declarant: synthetic evidence","files":securityFile]
        _ = try bridge.handle("recordSecurityEvent",security)
        XCTAssertEqual(store.state.securityEvents.count,1)
        XCTAssertEqual(store.state.securityEvents.first?.recoverableAmountOre,10_000)
        var noPrior = security; noPrior["kind"]="released"; noPrior["recoverableAmount"]="0.00"
        XCTAssertThrowsError(try bridge.handle("recordSecurityEvent",noPrior))
        XCTAssertEqual(store.state.securityEvents.count,1)
        var payload:[String:Any] = ["invoiceID":invoiceID,"operationID":UUID().uuidString,"date":"2026-10-30", "amount":"250.00", "relationship":"unrelated", "declaredBy":"Preparer", "reviewedBy":"Reviewer", "reason":"Synthetic commercial agreement"]
        let before = store.state
        let preview = try XCTUnwrap(try bridge.handle("previewDebtForgiveness",payload) as? [String:Any])
        XCTAssertEqual(preview["debit"] as? String,"7835"); XCTAssertEqual(preview["credit"] as? String,"1500")
        XCTAssertEqual(store.state,before)
        XCTAssertThrowsError(try bridge.handle("createDebtForgiveness",payload))
        payload["confirmed"]=true
        payload["files"]=[["name":"synthetic.pdf","contentBase64":Data("%PDF-1.4\nsynthetic".utf8).base64EncodedString()]]
        _ = try bridge.handle("createDebtForgiveness",payload)
        let record=try XCTUnwrap(store.state.debtForgiveness.first)
        XCTAssertEqual(record.amountOre,25_000); XCTAssertTrue(store.state.payments.isEmpty)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID:UUID(uuidString:invoiceID)!,state:store.state),75_000)
        XCTAssertTrue(FileManager.default.fileExists(atPath:folder.appendingPathComponent(try XCTUnwrap(store.state.forgivenessAssessments.first?.evidencePaths.first)).path))
        let saved = store.state
        XCTAssertThrowsError(try bridge.handle("createDebtForgiveness",payload)); XCTAssertEqual(store.state,saved)
        _ = try bridge.handle("reverseDebtForgiveness",["id":record.id.uuidString,"date":"2026-10-31","reason":"Synthetic correction"])
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID:UUID(uuidString:invoiceID)!,state:store.state),100_000)
        XCTAssertThrowsError(try bridge.handle("reverseDebtForgiveness",["id":record.id.uuidString,"date":"2026-10-31","reason":"Duplicate"]))
        for relationship in ["related", "unknown"] {
            payload["operationID"] = UUID().uuidString
            payload["relationship"] = relationship
            payload["taxRiskConfirmed"] = false
            let before = store.state
            XCTAssertThrowsError(try bridge.handle("createDebtForgiveness", payload))
            XCTAssertEqual(store.state, before)
            payload["taxRiskConfirmed"] = true
            _ = try bridge.handle("createDebtForgiveness", payload)
            XCTAssertEqual(store.state.forgivenessAssessments.last?.relationship.rawValue, relationship)
            let entry = try XCTUnwrap(store.state.journal.last)
            XCTAssertTrue(entry.vat.isEmpty)
            XCTAssertEqual(entry.postings, [Posting(account:"7835",amountOre:25_000), Posting(account:"1500",amountOre:-25_000)])
        }
        try LedgerEngine.validate(store.state)
    }
}
