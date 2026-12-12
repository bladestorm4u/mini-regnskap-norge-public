import XCTest
@testable import MiniRegnskapCore
@testable import MiniRegnskapApp

@MainActor
final class K2WorkflowBridgeTests: XCTestCase {
    private func fixture() throws -> (URL, AppStore) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("K2Bridge-\(UUID())", isDirectory: true)
        do {
            let repository = try LocalRepository(directory: folder)
            var state = try repository.load()
            var company = Company()
            company.name = "TestBed AS"
            company.organizationNumber = "123456785"
            company.address = "Testveien 1"
            company.postalCode = "0150"
            company.city = "Oslo"
            company.bankAccount = "12345678903"
            try LedgerEngine.saveCompany(company, state: &state)
            state.reminderSettings.startOn = "2026-01-01"
            state.vatSettings.enabled = true
            state.vatSettings.registered = true
            state.vatSettings.registrationDate = "2026-01-01"
            _ = try repository.commit(state)
        }
        return (folder, AppStore(dataDirectoryOverride: folder))
    }

    private func pdfAttachment(_ name: String = "bevis.pdf") -> [String: Any] {
        [
            "name": name,
            "contentBase64": Data("%PDF-1.4\nSynthetic K2 evidence \(name)\n%%EOF".utf8).base64EncodedString()
        ]
    }

    func testK2BridgeEvaluatePreviewCommitRecoveryAndReversalWorkflow() throws {
        let (folder, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", [
            "id": UUID().uuidString,
            "date": "2026-01-10",
            "dueDate": "2026-01-24",
            "language": "no",
            "customer": ["name": "Debtor AS", "address": "Gate 1", "postalCode": "0160", "city": "Oslo"],
            "lines": [["description": "Konsulentbistand", "quantity": 1, "unitPrice": 1000, "account": "3000", "vatRate": 25]]
        ]) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)

        // Establish 0 kr security position via bridge so security check is satisfied
        _ = try bridge.handle("recordSecurityEvent", [
            "invoiceID": invoiceID,
            "kind": "established",
            "securityType": "Ingen sikkerhet",
            "recoverableAmount": "0.00",
            "effectiveOn": "2026-02-01",
            "recordedOn": "2026-02-01",
            "reviewer": "Bjørn",
            "reviewerRole": "Autorisert regnskapsfører",
            "attestationStatement": "Ingen sikkerhet stilt",
            "note": "Anna: Ingen sikkerhet",
            "files": [pdfAttachment("sikkerhet.pdf")]
        ])

        let beforeEval = store.state

        // 1. Evaluate commercial goodwill waiver on ground d -> routes to 7835 non-MVA guidance without mutating state
        let goodwillEval = try XCTUnwrap(try bridge.handle("evaluateBadDebt", [
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2026-06-15",
            "factsEstablishedOn": "2026-06-10",
            "ground": "debtRemissionOrComposition",
            "remissionOrCompositionDocumented": true,
            "isInabilityOrAccordWaiver": false,
            "isCommercialGoodwillWaiver": true,
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Kommersiell kulanse",
            "files": [pdfAttachment("kulanse.pdf")]
        ]) as? [String: Any])
        XCTAssertEqual(store.state, beforeEval)
        XCTAssertEqual((goodwillEval["vat"] as? [String: Any])?["decision"] as? String, "ineligible")
        XCTAssertTrue(((goodwillEval["commercialWaiverGuidance7835"] as? String) ?? "").contains("7835"))

        // 2. Evaluate related party 24-month cutoff (CLOSURE-05)
        let expiredRelatedEval = try XCTUnwrap(try bridge.handle("evaluateBadDebt", [
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2028-02-05",
            "factsEstablishedOn": "2028-02-01",
            "ground": "insolvencyProceedings",
            "insolvencyDocumented": true,
            "relationshipStatus": "related",
            "invoicingBasis": "issued",
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Konkurs etter 24 mnd frist",
            "files": [pdfAttachment("konkurs.pdf")]
        ]) as? [String: Any])
        XCTAssertEqual((expiredRelatedEval["relatedPartyCutoff"] as? [String: Any])?["isExpired"] as? Bool, true)
        XCTAssertEqual((expiredRelatedEval["vat"] as? [String: Any])?["decision"] as? String, "ineligible")

        // 3. Preview inability/akkord branch -> returns expected postings & 3 independent conclusions without mutating state
        let beforePreview = store.state
        let preview = try XCTUnwrap(try bridge.handle("previewBadDebtWriteOff", [
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2026-06-15",
            "factsEstablishedOn": "2026-06-10",
            "ground": "debtRemissionOrComposition",
            "remissionOrCompositionDocumented": true,
            "isInabilityOrAccordWaiver": true,
            "isCommercialGoodwillWaiver": false,
            "finallyLostDocumented": true,
            "actuallyClaimedTax": true,
            "claimedTaxYear": 2026,
            "relationshipStatus": "confirmedUnrelated",
            "relatedPartyBasisText": "Egen attestasjon: ikke nærstående",
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Offentlig akkord pga. manglende betalingsevne",
            "files": [pdfAttachment("akkord.pdf")]
        ]) as? [String: Any])
        // FIX3-F (F29): Restore deep-state equality comparison in bridge test.
        // Allowlisted deltas: writeOffPreviewReceipts and revision.
        // Everything else in store.state must be strictly identical to beforePreview.
        var normalizedAfter = store.state
        normalizedAfter.writeOffPreviewReceipts = beforePreview.writeOffPreviewReceipts
        normalizedAfter.revision = beforePreview.revision
        XCTAssertEqual(normalizedAfter, beforePreview, "Deep-state equality must hold across entire LedgerState outside allowlisted receipt and revision delta")
        XCTAssertEqual(store.state.writeOffPreviewReceipts.count, 1)
        XCTAssertEqual(store.state.revision, beforePreview.revision + 1)
        XCTAssertEqual(store.state.badDebtCases.count, 0)
        XCTAssertEqual(store.state.journal, beforePreview.journal)
        XCTAssertEqual((preview["accounting"] as? [String: Any])?["decision"] as? String, "eligible")
        XCTAssertEqual((preview["incomeTax"] as? [String: Any])?["decision"] as? String, "eligible")
        XCTAssertEqual((preview["vat"] as? [String: Any])?["decision"] as? String, "eligible")
        XCTAssertEqual(preview["vatCorrectionOre"] as? Int64, 25_000)
        XCTAssertEqual(preview["expenseOre"] as? Int64, 100_000)
        // FIX-E (K2-F08): the preview returns the payload token the commit must echo.
        let previewToken = try XCTUnwrap(preview["previewReceiptID"] as? String)

        // 4. Commit write-off with wrong revision -> rejected and rolls back staged file
        let bilagDir = folder.appendingPathComponent("Bilag", isDirectory: true)
        let bilagBeforeReject = (try? FileManager.default.contentsOfDirectory(atPath: bilagDir.path).count) ?? 0
        XCTAssertThrowsError(try bridge.handle("commitBadDebtWriteOff", [
            "idempotencyKey": "bridge-k2-commit-1",
            "expectedRevision": store.state.revision + 50,
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2026-06-15",
            "factsEstablishedOn": "2026-06-10",
            "ground": "debtRemissionOrComposition",
            "remissionOrCompositionDocumented": true,
            "isInabilityOrAccordWaiver": true,
            "isCommercialGoodwillWaiver": false,
            "finallyLostDocumented": true,
            "actuallyClaimedTax": true,
            "claimedTaxYear": 2026,
            "relationshipStatus": "confirmedUnrelated",
            "relatedPartyBasisText": "Egen attestasjon: ikke nærstående",
            "previewReceiptID": "00000000-0000-0000-0000-000000000777",
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Offentlig akkord pga. manglende betalingsevne",
            "files": [pdfAttachment("orphan-test.pdf")]
        ]))
        let bilagAfterReject = (try? FileManager.default.contentsOfDirectory(atPath: bilagDir.path).count) ?? 0
        XCTAssertEqual(bilagAfterReject, bilagBeforeReject)

        // 5. Commit write-off with valid revision -> books write-off and is idempotent on replay
        let commitRes = try XCTUnwrap(try bridge.handle("commitBadDebtWriteOff", [
            "idempotencyKey": "bridge-k2-commit-1",
            "expectedRevision": store.state.revision,
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2026-06-15",
            "factsEstablishedOn": "2026-06-10",
            "ground": "debtRemissionOrComposition",
            "remissionOrCompositionDocumented": true,
            "isInabilityOrAccordWaiver": true,
            "isCommercialGoodwillWaiver": false,
            "finallyLostDocumented": true,
            "actuallyClaimedTax": true,
            "claimedTaxYear": 2026,
            "relationshipStatus": "confirmedUnrelated",
            "relatedPartyBasisText": "Egen attestasjon: ikke nærstående",
            "previewReceiptID": previewToken,
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Offentlig akkord pga. manglende betalingsevne",
            "files": [pdfAttachment("akkord.pdf")]
        ]) as? [String: Any])
        let caseID = try XCTUnwrap(commitRes["id"] as? String)
        XCTAssertEqual(store.state.badDebtCases.count, 1)

        // Snapshot exposes badDebtCases on the invoice transaction
        let snap1 = try bridge.snapshot()
        let tx1 = try XCTUnwrap((snap1["transactions"] as? [[String: Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual((tx1["badDebtCases"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual(tx1["principalRemainingAmount"] as? Double, 0.0)

        // 6. Reverse write-off via dedicated bridge action -> preserves tapPåKrav and restores receivable
        let revRes = try XCTUnwrap(try bridge.handle("reverseBadDebtWriteOff", [
            "caseID": caseID,
            "companyOrganizationNumber": "123456785",
            "date": "2026-06-20",
            "reason": "Feilaktig tapsført før dividende var avklart",
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "files": [pdfAttachment("reversering.pdf")]
        ]) as? [String: Any])
        XCTAssertNotNil(revRes["journalID"] as? String)
        let snap2 = try bridge.snapshot()
        let tx2 = try XCTUnwrap((snap2["transactions"] as? [[String: Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(tx2["principalRemainingAmount"] as? Double, 1250.0)
        XCTAssertEqual((tx2["badDebtCases"] as? [[String: Any]])?.first?["isReversed"] as? Bool, true)
    }

    func testBridgeCrossPeriodVAT01VerificationSupersedeAndBooking() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("K2BridgeCross-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let invoiceID: String
        let origJournalID: UUID
        do {
            let repository = try LocalRepository(directory: folder)
            var state = try repository.load()
            var company = Company()
            company.name = "TestBed AS"
            company.organizationNumber = "123456785"
            company.address = "Testveien 1"
            company.postalCode = "0150"
            company.city = "Oslo"
            company.bankAccount = "12345678903"
            try LedgerEngine.saveCompany(company, state: &state)
            state.reminderSettings.startOn = "2026-01-01"
            state.vatSettings.enabled = true
            state.vatSettings.registered = true
            state.vatSettings.registrationDate = "2026-01-01"
            _ = try repository.commit(state)
        }
        do {
            let initialStore = AppStore(dataDirectoryOverride: folder)
            initialStore.selectedYear = 2026
            let initialBridge = ReactWebView.Coordinator(store: initialStore, openNative: { _, _ in })
            let issued = try XCTUnwrap(try initialBridge.handle("issueInvoice", [
                "id": UUID().uuidString,
                "date": "2026-03-15",
                "dueDate": "2026-03-29",
                "language": "no",
                "customer": ["name": "CrossPeriod AS", "address": "Gate 2", "postalCode": "0160", "city": "Oslo"],
                "lines": [["description": "Vareleveranse", "quantity": 1, "unitPrice": 1000, "account": "3000", "vatRate": 25]]
            ]) as? [String: Any])
            invoiceID = try XCTUnwrap(issued["id"] as? String)
            let docUUID = try XCTUnwrap(UUID(uuidString: invoiceID))
            let origJ = try XCTUnwrap(initialStore.state.journal.first { $0.source == .invoice && $0.sourceID == docUUID })
            origJournalID = origJ.id
        }

        // Simulate legacy unstamped invoice journal entry (vatPeriod = nil) on disk before opening AppStore
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let rawData = try Data(contentsOf: ledgerURL)
        var jsonObj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        var journalArr = try XCTUnwrap(jsonObj["journal"] as? [[String: Any]])
        for i in journalArr.indices where (journalArr[i]["id"] as? String)?.lowercased() == origJournalID.uuidString.lowercased() {
            journalArr[i].removeValue(forKey: "vatPeriod")
        }
        jsonObj["journal"] = journalArr
        try JSONSerialization.data(withJSONObject: jsonObj, options: [.prettyPrinted, .sortedKeys]).write(to: ledgerURL)

        let store = AppStore(dataDirectoryOverride: folder)
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        _ = try bridge.handle("recordSecurityEvent", [
            "invoiceID": invoiceID,
            "kind": "established",
            "securityType": "Ingen sikkerhet",
            "recoverableAmount": "0.00",
            "effectiveOn": "2026-04-01",
            "recordedOn": "2026-04-01",
            "reviewer": "Bjørn",
            "reviewerRole": "Revisor",
            "attestationStatement": "Ingen sikkerhet",
            "note": "Anna: Ingen sikkerhet",
            "files": [pdfAttachment("sec.pdf")]
        ])

        // Verify legacy VAT origin for T2 first, then supersede to T1 (cross-period Y != journal date in T2)
        let v1 = try XCTUnwrap(try bridge.handle("verifyLegacyVATOrigin", [
            "invoiceID": invoiceID,
            "journalID": origJournalID.uuidString,
            "year": 2026,
            "term": 2,
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "reviewedOn": "2026-04-05",
            "rationale": "Første kontroll T2",
            "files": [pdfAttachment("v1.pdf")]
        ]) as? [String: Any])
        let v1ID = try XCTUnwrap(v1["id"] as? String)

        let v2 = try XCTUnwrap(try bridge.handle("verifyLegacyVATOrigin", [
            "invoiceID": invoiceID,
            "journalID": origJournalID.uuidString,
            "year": 2026,
            "term": 1,
            "priorEventID": v1ID,
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "reviewedOn": "2026-04-06",
            "rationale": "Korrigert til T1 etter mva-melding",
            "files": [pdfAttachment("v2.pdf")]
        ]) as? [String: Any])
        XCTAssertEqual(v2["term"] as? Int, 1)

        // Commit bad-debt write-off through bridge using superseded cross-period origin Y (T1) -> succeeds!
        // FIX-E (K2-F08): preview first — the commit must echo the payload token.
        let crossPreview = try XCTUnwrap(try bridge.handle("previewBadDebtWriteOff", [
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2026-06-15",
            "factsEstablishedOn": "2026-06-10",
            "ground": "insolvencyProceedings",
            "insolvencyDocumented": true,
            "finallyLostDocumented": true,
            "actuallyClaimedTax": true,
            "claimedTaxYear": 2026,
            "relationshipStatus": "confirmedUnrelated",
            "relatedPartyBasisText": "Egen attestasjon: ikke nærstående",
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Konkurs åpnet",
            "files": [pdfAttachment("konkurs-cross.pdf")]
        ]) as? [String: Any])
        let crossToken = try XCTUnwrap(crossPreview["previewReceiptID"] as? String)
        let committed = try XCTUnwrap(try bridge.handle("commitBadDebtWriteOff", [
            "idempotencyKey": "bridge-cross-period-1",
            "expectedRevision": store.state.revision,
            "invoiceID": invoiceID,
            "companyOrganizationNumber": "123456785",
            "amount": "1250.00",
            "date": "2026-06-15",
            "factsEstablishedOn": "2026-06-10",
            "ground": "insolvencyProceedings",
            "insolvencyDocumented": true,
            "finallyLostDocumented": true,
            "actuallyClaimedTax": true,
            "claimedTaxYear": 2026,
            "relationshipStatus": "confirmedUnrelated",
            "relatedPartyBasisText": "Egen attestasjon: ikke nærstående",
            "previewReceiptID": crossToken,
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "rationale": "Konkurs åpnet",
            "files": [pdfAttachment("konkurs-cross.pdf")]
        ]) as? [String: Any])
        let caseID = try XCTUnwrap(committed["id"] as? String)
        XCTAssertNil(store.state.journal.first { $0.id == origJournalID }?.vatPeriod)

        // Record recovery through bridge -> restores proportional VAT with positive tapPåKrav line + DFØ remark
        let recRes = try XCTUnwrap(try bridge.handle("recordBadDebtRecovery", [
            "caseID": caseID,
            "companyOrganizationNumber": "123456785",
            "amount": "500.00",
            "date": "2026-08-10",
            "paymentAccount": "1920",
            "idempotencyKey": "bridge-cross-recovery-1",
            "expectedRevision": store.state.revision,
            "declaredBy": "Anna",
            "reviewedBy": "Bjørn",
            "files": [pdfAttachment("dividende.pdf")]
        ]) as? [String: Any])
        XCTAssertNotNil(recRes["journalID"] as? String)
        let t4Report = try VATEngine.report(period: VATPeriod(year: 2026, term: 4), state: store.state)
        let tapLineT4 = try XCTUnwrap(t4Report.rows.first { $0.specification == VATSpecification.tapPaKrav })
        XCTAssertEqual(tapLineT4.taxOre, 10_000)
        XCTAssertNotNil(tapLineT4.remark)
    }
}
