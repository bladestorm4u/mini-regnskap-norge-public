import XCTest
import MiniRegnskapCore
@testable import MiniRegnskapApp

@MainActor
final class ReactBridgeTests: XCTestCase {
    private func fixture() throws -> (URL, AppStore) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReactBridge-\(UUID())",isDirectory:true)
        do {
            let repository = try LocalRepository(directory:folder)
            var state = try repository.load()
            var company=Company();company.name="Integration Fixture AS";company.organizationNumber="123456785"
            company.address="Testveien 1";company.postalCode="0150";company.city="Oslo";company.bankAccount="12345678903"
            try LedgerEngine.saveCompany(company,state:&state)
            state.reminderSettings.startOn="2026-01-01"
            state.vatSettings.enabled=true;state.vatSettings.registered=true;state.vatSettings.registrationDate="2026-01-01"
            _ = try repository.commit(state)
        }
        return (folder, AppStore(dataDirectoryOverride:folder))
    }
    private func invoice(_ id:UUID = UUID()) -> [String:Any] {
        ["id":id.uuidString,"date":"2026-10-23","dueDate":"2026-11-06","language":"no",
         "customer":["name":"Synthetic Customer","address":"Kundegata 2","postalCode":"0160","city":"Oslo"],
         "lines":[["description":"Consulting","quantity":2,"unitPrice":500,"account":"3000","vatRate":25]]]
    }
    func testClaimPreviewDoesNotPostAndConfirmedClaimCanBePaidAndReversed() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        store.selectedYear=2026
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let issued=try XCTUnwrap(try bridge.handle("issueInvoice",invoice()) as? [String:Any])
        let invoiceID=try XCTUnwrap(issued["id"] as? String)
        var claim:[String:Any]=["id":invoiceID,"side":"sale","kind":"lateInterest","date":"2026-11-21",
            "dueDate":"2026-12-05","reference":"R-100","basis":"Dokumentert rentenota"]
        let before=store.state
        let calculation=try XCTUnwrap(try bridge.handle("calculateLateInterest",["id":invoiceID,"date":"2026-11-21"]) as? [String:Any])
        XCTAssertGreaterThan(try XCTUnwrap(calculation["amount"] as? Double),0)
        XCTAssertEqual(store.state,before)
        let preview=try XCTUnwrap(try bridge.handle("previewSupplementaryClaim",claim) as? [String:Any])
        XCTAssertEqual(store.state,before)
        XCTAssertEqual(preview["debit"] as? String,"1500")
        XCTAssertEqual(preview["credit"] as? String,"8055")
        let amount=try XCTUnwrap(preview["amount"] as? Double)
        XCTAssertEqual(amount,try XCTUnwrap(calculation["amount"] as? Double))
        claim["amount"]=String(format:"%.2f",amount)
        claim["files"]=[["name":"rentenota.pdf","contentBase64":Data("%PDF-1.4\nSynthetic claim".utf8).base64EncodedString()]]
        XCTAssertThrowsError(try bridge.handle("issueSupplementaryClaim",claim))
        XCTAssertEqual(store.state,before)
        claim["claimConfirmed"]=true
        _ = try bridge.handle("issueSupplementaryClaim",claim)
        let record=try XCTUnwrap(store.state.supplementaryClaims.first)
        let snapshot=try bridge.snapshot()
        let tx=try XCTUnwrap((snapshot["transactions"] as? [[String:Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual((tx["claims"] as? [[String:Any]])?.count,1)
        XCTAssertEqual(tx["principalRemainingAmount"] as? Double,1250)
        XCTAssertEqual(try XCTUnwrap(tx["remainingAmount"] as? Double),1250+amount,accuracy:0.001)
        let total=String(format:"%.2f",1250+amount)
        _ = try bridge.handle("recordPayment",["id":invoiceID,"date":"2026-12-01","account":"1920",
            "amount":total,"principalAmount":"1250.00","claimAllocations":[["claimID":record.id.uuidString,"amount":claim["amount"]!]]])
        XCTAssertEqual(store.state.payments.last?.bankAmountOre,125_000+record.amountOre)
        XCTAssertThrowsError(try bridge.handle("reverseSupplementaryClaim",["id":record.id.uuidString,"date":"2026-12-02","reason":"Feil"]))
        let payment=try XCTUnwrap(store.state.payments.last)
        _ = try bridge.handle("reversePayment",["id":payment.id.uuidString,"reason":"Feil"])
        _ = try bridge.handle("reverseSupplementaryClaim",["id":record.id.uuidString,"date":"2026-12-02","reason":"Feil"])
        let saved=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        try LedgerEngine.validate(saved)
        XCTAssertTrue(SupplementaryClaimEngine.isReversed(record,state:saved))
    }
    func testInterestModesBridgeKeepsDatesAndSettings() throws {
        let (folder,store)=try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        _ = try bridge.handle("saveInterestSettings", ["method":"manual"])
        let settings = try XCTUnwrap(try bridge.snapshot()["interestSettings"] as? [String:Any])
        XCTAssertEqual(settings["method"] as? String, "manual")
        XCTAssertEqual((settings["rates"] as? [[String:Any]])?.last?["percent"] as? Double, 12.25)
        let invoiceID = try XCTUnwrap((try bridge.handle("issueInvoice",invoice()) as? [String:Any])?["id"] as? String)
        var claim: [String:Any] = ["id":invoiceID,"side":"sale","kind":"lateInterest", "interestMethod":"manual",
            "interestThrough":"2026-11-18", "date":"2026-11-21", "dueDate":"2026-12-05", "debtorType":"consumer",
            "amount":"1.00", "reference":"MANUAL-1", "reasonCode":"other", "basis":"Dokumentert beregning av rente"]
        let before=store.state
        let preview=try XCTUnwrap(try bridge.handle("previewSupplementaryClaim",claim) as? [String:Any])
        XCTAssertEqual(store.state,before)
        XCTAssertEqual(preview["amount"] as? Double,1.0)
        XCTAssertEqual(preview["basis"] as? String, "Dokumentert beregning av rente")
        XCTAssertEqual(preview["reasonCode"] as? String, "other")
        XCTAssertNotNil(preview["officialAmount"] as? Double)
        claim["claimConfirmed"]=true
        claim["files"]=[["name":"rente.pdf","contentBase64":Data("%PDF-1.4 synthetic".utf8).base64EncodedString()]]
        _ = try bridge.handle("issueSupplementaryClaim",claim)
        let record=try XCTUnwrap(store.state.supplementaryClaims.first)
        XCTAssertEqual(record.interestThrough,"2026-11-18")
        XCTAssertEqual(record.issuedOn,"2026-11-21")
        XCTAssertEqual(record.dueOn,"2026-12-05")
        XCTAssertEqual(record.interestTerms?.method,.manual)
        XCTAssertEqual(record.reasonCode,"other")
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: folder.appendingPathComponent("ledger.json")))
        XCTAssertEqual(reloaded.supplementaryClaims.first?.basis,"Dokumentert beregning av rente")
        XCTAssertEqual(reloaded.supplementaryClaims.first?.reasonCode,"other")
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String:Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual((tx["claims"] as? [[String:Any]])?.first?["basis"] as? String,"Dokumentert beregning av rente")
        try LedgerEngine.validate(store.state)
    }
    func testSelectedSourceRejectsAnIdentifiableDifferentSystem() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        var source=store.state
        _ = try LedgerEngine.postFreeEntry(date:"2026-10-23",memo:"Synthetic source",postings:[
            Posting(account:"1920",amountOre:10000),Posting(account:"3000",amountOre:-10000)
        ],state:&source)
        let xml=SAFTExporter.export(state:source,year:2026)
            .replacingOccurrences(of:"<SoftwareID>MiniRegnskap</SoftwareID>",with:"<SoftwareID>Fiken</SoftwareID>")
        let before=store.state
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        XCTAssertThrowsError(try bridge.handle("previewSAFT",[
            "fileName":"synthetic-fiken.xml","contentBase64":Data(xml.utf8).base64EncodedString(),"sourceSystem":"tripletex"
        ]))
        XCTAssertEqual(store.state,before)
    }
    func testDeliveryArchivesIssuedPDFAndEmailUsesItWithoutAnotherPosting() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let result=try XCTUnwrap(try bridge.handle("issueInvoice",invoice()) as? [String:Any])
        let id=try XCTUnwrap(result["id"] as? String)
        let before=store.state
        let pdf=Data("%PDF-1.4\nSelected invoice template\n%%EOF".utf8)
        _ = try bridge.handle("prepareInvoiceDelivery",["documentID":id,"data":pdf.base64EncodedString()])
        let email=try bridge.emailDraft(["documentID":id,"recipient":"customer@example.invalid","subject":"Faktura 1","body":"Vedlagt faktura."])
        XCTAssertEqual(email.attachment,pdf)
        XCTAssertEqual(email.filename,"Faktura-1.pdf")
        XCTAssertEqual(store.state,before)
        XCTAssertThrowsError(try bridge.emailDraft(["documentID":UUID().uuidString,"recipient":"customer@example.invalid","subject":"Test","body":"Test"]))
        XCTAssertThrowsError(try bridge.handle("prepareInvoiceDelivery",["documentID":id,"data":Data("not a PDF".utf8).base64EncodedString()]))
        XCTAssertEqual(store.state,before)
    }
    func testDiscountRoundTripThroughDraftIssueAndDisk() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        var payload=invoice();payload["type"]="income"
        payload["lines"]=[["description":"Discounted service","quantity":2,"unitPrice":1000,"discountPercent":"12.34","account":"3000","vatRate":25]]
        _ = try bridge.handle("saveDraft",payload)
        XCTAssertEqual(store.state.drafts.first?.lines.first?.discountBasisPoints,1234)
        let snapshot=try bridge.snapshot()
        let transactions=try XCTUnwrap(snapshot["transactions"] as? [[String:Any]])
        let draft=try XCTUnwrap(transactions.first{$0["id"] as? String == payload["id"] as? String})
        XCTAssertEqual((draft["lines"] as? [[String:Any]])?.first?["discountPercent"] as? Double,12.34)
        let issued=try XCTUnwrap(try bridge.handle("issueInvoice",payload) as? [String:Any])
        XCTAssertEqual((issued["lines"] as? [[String:Any]])?.first?["discountPercent"] as? Double,12.34)
        XCTAssertEqual(store.state.documents.first?.totalOre,219150)
        let saved=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        XCTAssertEqual(saved.documents.first?.lines.first?.discountBasisPoints,1234)
        XCTAssertEqual(saved.documents.first?.totalOre,219150)
    }
    func testBankCSVPreviewImportMatchAndOverviewConfirmation() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        store.selectedYear=2026
        XCTAssertTrue(store.perform { state in
            var input=ManualInput();input.kind = .privateDeposit;input.date="2026-10-23";input.memo="Synthetic deposit";input.amountOre=10000
            _ = try LedgerEngine.postManual(input,state:&state)
        })
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        var payload:[String:Any]=["fileName":"Synthetic-bank.csv","contentBase64":Data("Dato;Beløp;Beskrivelse\n23.10.2026;100,00;Synthetic deposit".utf8).base64EncodedString(),"account":"1920","periodStart":"2026-10-01","periodEnd":"2026-10-23","openingBalance":"0","closingBalance":"100"]
        let before=store.state
        let preview=try XCTUnwrap(try bridge.handle("previewBankStatement",payload) as? [[String:Any]])
        XCTAssertEqual(preview.count,1);XCTAssertEqual(store.state,before)
        let id=try XCTUnwrap(try bridge.handle("importBankStatement",payload) as? String)
        XCTAssertEqual(store.state.journal.count,1,"Importing a statement never creates a posting.")
        XCTAssertThrowsError(try bridge.handle("importBankStatement",payload))
        let first=try bridge.snapshot()
        let row=try XCTUnwrap((first["bankStatements"] as? [[String:Any]])?.first)
        XCTAssertEqual(row["complete"] as? Bool,false)
        let line=try XCTUnwrap((row["lines"] as? [[String:Any]])?.first)
        XCTAssertEqual((line["suggestions"] as? [[String:Any]])?.count,1)
        // Round 9 Architecture (W9A-03 / directive §3): matching on an unattributed statement throws:
        XCTAssertThrowsError(try bridge.handle("matchBankLine",["statementID":id,"lineID":line["id"]!,"journalID":store.state.journal[0].id.uuidString]))
        // Round 9 Architecture (§7, W9A-09 / directive §8.4) fixture addition: the statement
        // was imported without a bank identity, so it is a legacy
        // unattributed statement — the overview may not claim it
        // for the bank until a reviewer assigns it (the Round 9
        // sole-bank inference was removed after Work's audit showed
        // it rebinding between banks). The assignment goes through
        // the new assignBankStatement bridge action, against the
        // fixture's single (fallback) bank.
        let bankID=try XCTUnwrap(((first["bankAccounts"] as? [[String:Any]])?.first{$0["code"] as? String=="1920"})?["id"] as? String)
        _ = try bridge.handle("assignBankStatement",["statementID":id,"bankAccountID":bankID,"reviewedOn":"2026-10-24","reviewer":"TestBed regnskapsfører","reviewerRole":"Regnskapsfører","rationale":"Kontoutskriften er fra driftskontoen"])
        _ = try bridge.handle("matchBankLine",["statementID":id,"lineID":line["id"]!,"journalID":store.state.journal[0].id.uuidString])
        let snapshot=try bridge.snapshot()
        let summary=try XCTUnwrap((snapshot["bankAccounts"] as? [[String:Any]])?.first{$0["code"] as? String=="1920"})
        XCTAssertEqual(summary["reconciledOn"] as? String,"2026-10-23")
        XCTAssertEqual(summary["balance"] as? Double,100)
        XCTAssertEqual(store.state.journal.count,1,"Matching never duplicates the posted movement.")
        let saved=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        XCTAssertTrue(BankReconciliation.isReconciled(saved.bankStatements[0],state:saved))
        _ = try bridge.handle("unmatchBankLine",["statementID":id,"lineID":line["id"]!])
        XCTAssertEqual(store.state.bankStatements[0].activeMatches.count,0)
        XCTAssertEqual(store.state.bankStatements[0].matches.count,1,"Keep the original matching event for audit.")
        XCTAssertEqual(store.state.bankStatements[0].cancellations?.count,1)
        XCTAssertEqual(store.state.journal.count,1)
        let reopened=try bridge.snapshot()
        XCTAssertEqual((reopened["bankStatements"] as? [[String:Any]])?.first?["complete"] as? Bool,false)
        _ = try bridge.handle("matchBankLine",["statementID":id,"lineID":line["id"]!,"journalID":store.state.journal[0].id.uuidString])
        XCTAssertEqual(store.state.bankStatements[0].matches.count,2)
        XCTAssertEqual(store.state.bankStatements[0].activeMatches.count,1)
        payload["openingBalance"]="10";payload["closingBalance"]="100"
        XCTAssertThrowsError(try bridge.handle("importBankStatement",payload))
    }
    func testInvalidDiscountDoesNotPostOrSaveCustomer() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let before=store.state
        for discount in ["-1","100.01","0.001","NaN"] {
            var payload=invoice()
            payload["lines"]=[["description":"Invalid discount","quantity":1,"unitPrice":1000,"discountPercent":discount,"account":"3000","vatRate":25]]
            XCTAssertThrowsError(try bridge.handle("issueInvoice",payload),discount)
            XCTAssertEqual(store.state,before)
        }
    }
    func testVATOverviewReportsRefundAndPayableWithoutRecordingPayment() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        store.selectedYear=2026
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        _ = try bridge.handle("postPurchase",["id":UUID().uuidString,"type":"expense","name":"Synthetic VAT supplier","reference":"VAT-CARD-1","date":"2026-10-23","dueDate":"2026-11-06","description":"Supplies","amount":1000,"account":"6500","vat":25,"paid":false,"files":[["name":"Synthetic-receipt.pdf","contentBase64":Data("%PDF-1.4\nSynthetic receipt".utf8).base64EncodedString()]]])
        let refund=try bridge.snapshot()
        let period=try XCTUnwrap((refund["vatPeriods"] as? [[String:Any]])?.first{$0["term"] as? Int==5})
        XCTAssertEqual(period["payable"] as? Double,-200)
        XCTAssertEqual(period["remaining"] as? Double,200)
        _ = try bridge.handle("issueInvoice",invoice())
        let payable=try bridge.snapshot()
        let next=try XCTUnwrap((payable["vatPeriods"] as? [[String:Any]])?.first{$0["term"] as? Int==5})
        XCTAssertEqual(next["payable"] as? Double,50)
        XCTAssertEqual(next["remaining"] as? Double,50)
        XCTAssertTrue(store.state.vatSettlements.flatMap(\.movements).isEmpty)
        XCTAssertEqual(store.state.journal.count,2)
    }
    func testIssueIsPersistentIdempotentAndSnapshotUsesPositiveRevenue() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        store.selectedYear=2026
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        var payload=invoice();payload["template"]=3;payload["language"]="en"
        let first=try XCTUnwrap(try bridge.handle("issueInvoice",payload) as? [String:Any])
        let second=try XCTUnwrap(try bridge.handle("issueInvoice",payload) as? [String:Any])
        XCTAssertEqual(first["id"] as? String,second["id"] as? String)
        XCTAssertEqual(store.state.documents.first?.pdfTemplate,3)
        XCTAssertEqual(store.state.documents.first?.pdfLanguage,"en")
        XCTAssertEqual(store.state.documents.count,1)
        XCTAssertEqual(store.state.journal.count,1)
        let data=try bridge.snapshot()
        let financial=try XCTUnwrap(data["financialData"] as? [String:Double])
        XCTAssertEqual(financial["income"],1000)
        XCTAssertEqual(financial["result"],1000)
        XCTAssertEqual(data["demo"] as? Bool,false)
        let saved=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        XCTAssertEqual(saved.documents.count,1)
        XCTAssertEqual(saved.documents.first?.totalOre,125000)
        let accounts=try XCTUnwrap(data["accounts"] as? [[String:Any]])
        XCTAssertEqual(accounts.first{$0["code"] as? String == "4130"}?["defaultVAT"] as? Int,15)
    }
    func testInvalidInvoiceAndUnknownActionDoNotMutateLedger() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let before=store.state
        var payload=invoice();payload["lines"]=[["description":"Invalid VAT","quantity":1,"unitPrice":500,"account":"3000","vatRate":99]]
        XCTAssertThrowsError(try bridge.handle("issueInvoice",payload))
        XCTAssertEqual(store.state,before)
        XCTAssertThrowsError(try bridge.handle("writeArbitraryFile",["path":"/tmp/arbitrary"]))
        XCTAssertEqual(store.state,before)
    }
    func testPurchasePostsThroughCoreAndPreservesAttachmentName() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let payload:[String:Any] = ["id":UUID().uuidString,"type":"expense","name":"Synthetic Supplier","reference":"QA-001","date":"2026-10-23","dueDate":"2026-11-06","description":"Tools","amount":250,"account":"6500","vat":25,"paid":false,
            "files":[["name":"Original receipt.pdf","contentBase64":Data("%PDF-1.4\nSynthetic test document".utf8).base64EncodedString()]]]
        _ = try bridge.handle("postPurchase",payload)
        XCTAssertEqual(store.state.purchases.count,1)
        XCTAssertEqual(store.state.purchasePayments.count,0)
        let purchase=try XCTUnwrap(store.state.purchases.first)
        XCTAssertEqual(purchase.totalOre,25000)
        let path=try XCTUnwrap(purchase.attachmentPaths.first)
        XCTAssertEqual(store.state.attachmentOriginalNames[path],"Original receipt.pdf")
        let expense=store.state.journal.flatMap(\.postings).filter{$0.account == "6500"}.reduce(Int64(0)){$0+$1.amountOre}
        XCTAssertEqual(expense,20000)
    }
    func testVATPaymentPostsBeforeCompletionAndSupportsPartialPayments() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        var payload=invoice();payload["date"]="2026-01-15";payload["dueDate"]="2026-01-29"
        _ = try bridge.handle("issueInvoice",payload)
        let period=VATPeriod(year:2026,term:1)
        let receipt=folder.appendingPathComponent("synthetic-receipt.pdf")
        try Data("%PDF-1.4\nSynthetic VAT receipt".utf8).write(to:receipt)
        let imported=try XCTUnwrap(store.importAttachments(from:[receipt]).first)
        XCTAssertTrue(store.perform {state in
            _ = try VATEngine.review(period:period,today:"2026-03-01",state:&state)
            _ = try VATEngine.approve(period:period,today:"2026-03-01",state:&state)
            try VATEngine.markSubmitted(period:period,on:"2026-03-01",externalReference:"SYNTHETIC-ONLY",receiptPath:imported,state:&state)
        })
        XCTAssertThrowsError(try bridge.handle("vatComplete",["year":2026,"term":1]))
        let before=store.state.journal.count
        _ = try bridge.handle("vatPayment",["year":2026,"term":1,"amount":"100","date":"2026-03-10","account":"1920","reference":"PART-1"])
        XCTAssertEqual(store.state.journal.count,before+1)
        XCTAssertEqual(store.state.journal.last?.postings,[Posting(account:"2740",amountOre:10000),Posting(account:"1920",amountOre:-10000)])
        XCTAssertThrowsError(try bridge.handle("vatComplete",["year":2026,"term":1]))
        _ = try bridge.handle("vatPayment",["year":2026,"term":1,"amount":"150","date":"2026-03-11","account":"1920","reference":"PART-2"])
        _ = try bridge.handle("vatComplete",["year":2026,"term":1])
        let saved=try XCTUnwrap(store.state.vatSettlements.first{$0.period==period})
        XCTAssertNotNil(saved.completedOn)
        XCTAssertEqual(try VATEngine.remainingOre(for:saved),0)
        let frozen=store.state
        XCTAssertThrowsError(try bridge.handle("vatPayment",["year":2026,"term":1,"amount":"1","date":"2026-03-12","account":"1920"]))
        XCTAssertEqual(store.state,frozen)
    }

    func testDraftPresentationPersistsAndOlderDocumentsKeepDefaults() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        var payload=invoice();payload["type"]="income";payload["template"]=2;payload["language"]="en"
        _ = try bridge.handle("saveDraft",payload)
        let data=try Data(contentsOf:folder.appendingPathComponent("ledger.json"))
        let saved=try JSONDecoder().decode(LedgerState.self,from:data)
        XCTAssertEqual(saved.drafts.first?.pdfTemplate,2)
        XCTAssertEqual(saved.drafts.first?.pdfLanguage,"en")
        var legacy=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(try XCTUnwrap(saved.drafts.first))) as? [String:Any])
        legacy.removeValue(forKey:"pdfTemplate");legacy.removeValue(forKey:"pdfLanguage")
        let decoded=try JSONDecoder().decode(InvoiceDraft.self,from:JSONSerialization.data(withJSONObject:legacy))
        XCTAssertEqual(decoded.pdfTemplate,1);XCTAssertEqual(decoded.pdfLanguage,"no")
    }

    func testProviderQRIsSavedWithDraftAndFrozenOnIssuedInvoice() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYGAAAAAEAAH2FzhVAAAAAElFTkSuQmCC"
        var payload=invoice();payload["type"]="income"
        payload["paymentQRCode"]=["name":"Provider QR.png","contentBase64":png]
        _ = try bridge.handle("saveDraft",payload)
        let draft=try XCTUnwrap(store.state.drafts.first)
        let qr=try XCTUnwrap(draft.paymentQRCodePath)
        XCTAssertTrue(draft.attachmentPaths.contains(qr))
        XCTAssertEqual(store.attachmentDisplayName(qr),"Provider QR.png")
        payload["paymentQRCode"]=["nativePath":qr,"name":"Provider QR.png"]
        let result=try XCTUnwrap(try bridge.handle("issueInvoice",payload) as? [String:Any])
        XCTAssertTrue((result["paymentQRCodeDataURL"] as? String)?.hasPrefix("data:image/png;base64,") == true)
        XCTAssertEqual(store.state.documents.first?.paymentQRCodePath,qr)
        XCTAssertTrue(store.state.payments.isEmpty)
        let reloaded=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        XCTAssertEqual(reloaded.documents.first?.paymentQRCodePath,qr)
        _ = try bridge.handle("issueInvoice",payload)
        XCTAssertEqual(store.state.documents.count,1)
    }

    func testInvalidProviderQRDoesNotIssueInvoice() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        var payload=invoice()
        payload["paymentQRCode"]=["name":"Not a QR.pdf","contentBase64":Data("%PDF-1.4".utf8).base64EncodedString()]
        XCTAssertThrowsError(try bridge.handle("issueInvoice",payload))
        XCTAssertTrue(store.state.documents.isEmpty)
        XCTAssertTrue(store.state.journal.isEmpty)
    }

    func testIncompleteFormSurvivesReloadWithoutPostingOrCreatingContact() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let id=UUID()
        let fields:[String:Any]=["editor":["id":id.uuidString,"name":"Partially typed","date":"2026-10-23","dueDate":"2026-11-06","note":"Do not lose this"],"lines":[["id":"line","description":"Incomplete input","quantity":"1.","unitPrice":"12,"]],"template":3,"pdfLanguage":"en"]
        let payload:[String:Any]=["id":id.uuidString,"kind":"sale","fields":fields]
        _ = try bridge.handle("saveEditorSession",payload)
        XCTAssertTrue(store.state.journal.isEmpty);XCTAssertTrue(store.state.drafts.isEmpty);XCTAssertTrue(store.state.customers.isEmpty)
        let saved=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        let session=try XCTUnwrap(saved.editingSessions.first)
        let json=try XCTUnwrap(try JSONSerialization.jsonObject(with:session.fields) as? [String:Any])
        XCTAssertEqual((json["editor"] as? [String:String])?["note"],"Do not lose this")
        XCTAssertEqual((json["lines"] as? [[String:String]])?.first?["unitPrice"],"12,")
        let snapshot=try bridge.snapshot()
        XCTAssertEqual((snapshot["editingSessions"] as? [[String:Any]])?.count,1)
        XCTAssertEqual((snapshot["transactions"] as? [[String:Any]])?.first?["status"] as? String,"draft")
        _ = try bridge.handle("issueInvoice",invoice(id))
        XCTAssertTrue(store.state.editingSessions.isEmpty)
        _ = try bridge.handle("saveEditorSession",payload)
        XCTAssertTrue(store.state.editingSessions.isEmpty,"A delayed save cannot resurrect an issued invoice")
    }

    func testPendingAndReversedPurchaseStatusesMatchOpenInvoices() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let payload:[String:Any]=["id":UUID().uuidString,"type":"expense","name":"Supplier","reference":"STATUS-1","date":"2026-10-23","dueDate":"2026-11-06","description":"Tools","amount":250,"account":"6500","vat":25,"paid":false,"files":[["name":"Synthetic.pdf","contentBase64":Data("%PDF-1.4\nSynthetic test only".utf8).base64EncodedString()]]]
        _ = try bridge.handle("postPurchase",payload)
        let purchase=try XCTUnwrap(store.state.purchases.first)
        var snapshot=try bridge.snapshot()
        XCTAssertEqual((snapshot["pendingActions"] as? [[String:Any]])?.count,1)
        XCTAssertEqual((snapshot["transactions"] as? [[String:Any]])?.first?["status"] as? String,"pending")
        XCTAssertTrue(store.perform{state in _ = try PurchaseEngine.cancel(purchaseID:purchase.id,reason:"Wrong entry",in:&state)})
        snapshot=try bridge.snapshot()
        XCTAssertTrue((snapshot["pendingActions"] as? [[String:Any]])?.isEmpty == true)
        XCTAssertEqual((snapshot["transactions"] as? [[String:Any]])?.first{$0["id"] as? String == purchase.journalID.uuidString}?["status"] as? String,"reversed")
    }

    func testCompanyRemovalRetainsRecoverableProfileAndRequiresAnotherCompany() throws {
        let one=CompanyProfile(id:UUID(),name:"Keep",organizationNumber:"",dataDirectoryPath:"/test/keep")
        let two=CompanyProfile(id:UUID(),name:"Accidental company",organizationNumber:"",dataDirectoryPath:"/test/recover")
        let result=try CompanyProfileArchive.removing(two.id,from:[one,two])
        XCTAssertEqual(result.remaining,[one]);XCTAssertEqual(result.removed,two)
        XCTAssertEqual(try CompanyProfileArchive.restoring(result.removed,to:result.remaining),[one,two])
        XCTAssertThrowsError(try CompanyProfileArchive.removing(one.id,from:[one]))
        XCTAssertThrowsError(try CompanyProfileArchive.restoring(one,to:[one]))
    }

    func testDeadlineCheckboxCanBeCheckedAndUncheckedWithoutPosting() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let deadline=try XCTUnwrap(DeadlinePlanner.upcoming(in:store.state,asOf:DateOnly.today,horizonDays:365,includeHandled:true).first{$0.kind != .vatPayment})
        let count=store.state.journal.count
        _ = try bridge.handle("deadline",["id":deadline.id,"completed":true])
        XCTAssertTrue(DeadlinePlanner.isHandled(deadline,in:store.state))
        _ = try bridge.handle("deadline",["id":deadline.id,"completed":false])
        XCTAssertFalse(store.state.reminderEvents.last?.handled ?? true)
        XCTAssertEqual(store.state.journal.count,count)
    }
    func testMultiFileSaleInboxIsSeparatePersistentAndResumesSameDraft() throws {
        let (folder,store)=try fixture();defer{try? FileManager.default.removeItem(at:folder)}
        let bridge=ReactWebView.Coordinator(store:store,openNative:{_,_ in})
        let bytes=Data("%PDF-1.4\nSynthetic document".utf8).base64EncodedString()
        _ = try bridge.handle("enqueueFiles",["kind":"sale","files":[["name":"Invoice A.pdf","contentBase64":bytes],["name":"Invoice B.pdf","contentBase64":bytes]]])
        _ = try bridge.handle("enqueueFiles",["kind":"purchase","files":[["name":"Receipt.pdf","contentBase64":bytes]]])
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.sale,in:store.state),2)
        XCTAssertEqual(DocumentInboxEngine.pendingCount(.purchase,in:store.state),1)
        let sale=try XCTUnwrap(store.state.inboxDocuments.first{$0.kind == .sale})
        let first=try XCTUnwrap(try bridge.handle("startInbox",["id":sale.id.uuidString]) as? [String:Any])
        let second=try XCTUnwrap(try bridge.handle("startInbox",["id":sale.id.uuidString]) as? [String:Any])
        XCTAssertEqual(first["id"] as? String,second["id"] as? String)
        XCTAssertEqual(store.state.drafts.count,1)
        let saved=try JSONDecoder().decode(LedgerState.self,from:Data(contentsOf:folder.appendingPathComponent("ledger.json")))
        XCTAssertEqual(saved.inboxDocuments.count,3)
        XCTAssertEqual(saved.attachmentOriginalNames[sale.attachmentPath],"Invoice A.pdf")
    }

    func testPhase1MigrationFreePostingAndReportsRoundTripThroughBridge() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        let saftXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile>
          <Header>
            <AuditFileVersion>1.30</AuditFileVersion>
            <Company>
              <RegistrationNumber>123456785</RegistrationNumber>
              <Name>Test Migrering AS</Name>
            </Company>
            <SelectionCriteria>
              <PeriodStart>2026-01-01</PeriodStart>
              <PeriodEnd>2026-12-31</PeriodEnd>
            </SelectionCriteria>
          </Header>
          <MasterFiles>
            <GeneralLedgerAccounts>
              <Account><AccountID>1920</AccountID><AccountDescription>Bankinnskudd</AccountDescription><OpeningDebitBalance>100000.00</OpeningDebitBalance></Account>
              <Account><AccountID>2050</AccountID><AccountDescription>Annen egenkapital</AccountDescription><OpeningCreditBalance>100000.00</OpeningCreditBalance></Account>
            </GeneralLedgerAccounts>
            <Customers>
              <Customer><Name>Fjord Kunde AS</Name><RegistrationNumber>912345678</RegistrationNumber></Customer>
            </Customers>
            <Suppliers>
              <Supplier><Name>Nord Leverandør AS</Name><RegistrationNumber>987654321</RegistrationNumber></Supplier>
            </Suppliers>
          </MasterFiles>
        </AuditFile>
        """
        let base64 = Data(saftXML.utf8).base64EncodedString()

        let preview = try XCTUnwrap(try bridge.handle("previewSAFT", ["fileName": "fiken.xml", "contentBase64": base64]) as? [String: Any])
        XCTAssertEqual(preview["companyName"] as? String, "Test Migrering AS")
        XCTAssertEqual(preview["totalDebit"] as? Double, 100000.0)
        XCTAssertEqual(preview["totalCredit"] as? Double, 100000.0)
        XCTAssertEqual(preview["alreadyImported"] as? Bool, false)

        let committed = try XCTUnwrap(try bridge.handle("commitSAFT", ["fileName": "fiken.xml", "contentBase64": base64, "migrationDate": "2026-01-01"]) as? [String: Any])
        XCTAssertEqual(committed["openingBalanceCount"] as? Int, 2)
        XCTAssertEqual(committed["addedCustomers"] as? Int, 1)
        XCTAssertEqual(committed["addedSuppliers"] as? Int, 1)
        XCTAssertThrowsError(try bridge.handle("commitSAFT", ["fileName": "fiken.xml", "contentBase64": base64, "migrationDate": "2026-01-01"]))

        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-02-15",
            "memo": "Ubalansert",
            "reference": "",
            "postings": [["account": "7770", "debit": "250,00", "credit": ""], ["account": "1920", "debit": "", "credit": "100,00"]]
        ]))

        let freePosted = try XCTUnwrap(try bridge.handle("postFreeEntry", [
            "date": "2026-02-15",
            "memo": "Bankgebyr februar",
            "reference": "GEBYR-02",
            "postings": [["account": "7770", "debit": "250,00", "credit": ""], ["account": "1920", "debit": "", "credit": "250,00"]]
        ]) as? [String: Any])
        XCTAssertEqual(freePosted["number"] as? Int, 1)

        let reports = try XCTUnwrap(try bridge.handle("getReports", ["year": 2026]) as? [String: Any])
        XCTAssertEqual(reports["saldobalanseBalanced"] as? Bool, true)
        XCTAssertEqual(reports["balanseBalanced"] as? Bool, true)
        let journal = try XCTUnwrap(reports["bilagsjournal"] as? [[String: Any]])
        XCTAssertEqual(journal.count, 1)
        XCTAssertEqual(journal[0]["number"] as? Int, 1)
        XCTAssertEqual((journal[0]["postings"] as? [[String: Any]])?.count, 2)
        let vatPeriods = try XCTUnwrap(reports["vatPeriods"] as? [[String: Any]])
        XCTAssertTrue(vatPeriods.allSatisfy { ($0["id"] as? String)?.contains("2026") == true })
        let resultat = try XCTUnwrap(reports["resultat"] as? [String: Any])
        XCTAssertEqual(resultat["aarsresultatOre"] as? Int, -25000)

        let savedOnDisk = try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: folder.appendingPathComponent("ledger.json")))
        XCTAssertEqual(savedOnDisk.openingBalances.count, 2)
        XCTAssertEqual(savedOnDisk.journal.count, 1)

        let saftExport = try XCTUnwrap(try bridge.handle("exportSAFT", ["year": 2026]) as? [String: Any])
        XCTAssertEqual(saftExport["fileName"] as? String, "SAF-T-123456785-2026.xml")
        let xmlContent = try XCTUnwrap(saftExport["content"] as? String)
        XCTAssertTrue(xmlContent.contains("<AuditFileVersion>1.40</AuditFileVersion>"))

        let csvExport = try XCTUnwrap(try bridge.handle("exportReportCSV", ["year": 2026, "kind": "saldobalanse"]) as? [String: Any])
        XCTAssertEqual(csvExport["fileName"] as? String, "saldobalanse-2026.csv")
        let csvContent = try XCTUnwrap(csvExport["content"] as? String)
        XCTAssertTrue(csvContent.contains("Konto;Kontonavn;Kategori"))
        let journalCSV = try XCTUnwrap(try bridge.handle("exportReportCSV", ["year": 2026, "kind": "bilagsjournal"]) as? [String: Any])
        XCTAssertEqual(journalCSV["fileName"] as? String, "bilagsjournal-2026.csv")
        XCTAssertTrue((journalCSV["content"] as? String)?.contains("Bankgebyr februar") == true)
    }

    func testContactsAreSeparatedAndDoNotLeakJournalEntriesOrPurchases() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        // Save one customer and one supplier
        _ = try bridge.handle("saveContact", [
            "name": "Kunde AS",
            "type": "Khách hàng",
            "email": "kunde@example.example",
            "orgNumber": "123456785",
            "city": "Oslo"
        ])
        _ = try bridge.handle("saveContact", [
            "name": "Leverandør AS",
            "type": "Nhà cung cấp",
            "email": "post@leverandor.example",
            "orgNumber": "123456785",
            "city": "Bergen"
        ])

        // Post a free entry with a descriptive memo like "Betaling faktura 1"
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-03-01",
            "memo": "Betaling faktura 1",
            "reference": "BILAG-1",
            "postings": [
                ["account": "6000", "debit": "1000,00", "credit": ""],
                ["account": "1920", "debit": "", "credit": "1000,00"]
            ]
        ])

        let payload = try bridge.snapshot()
        let contactsData = try XCTUnwrap(payload["contactsData"] as? [[String: Any]])

        // Exactly 2 contacts should be present: the customer and supplier
        XCTAssertEqual(contactsData.count, 2)

        let customerNames = contactsData.filter { ($0["type"] as? String) == "Khách hàng" }.compactMap { $0["name"] as? String }
        let supplierNames = contactsData.filter { ($0["type"] as? String) == "Nhà cung cấp" }.compactMap { $0["name"] as? String }

        XCTAssertEqual(customerNames, ["Kunde AS"])
        XCTAssertEqual(supplierNames, ["Leverandør AS"])

        // Ensure NO journal memo or transaction leaked into contactsData
        XCTAssertFalse(contactsData.contains { ($0["name"] as? String) == "Betaling faktura 1" })
        XCTAssertFalse(contactsData.contains { (($0["name"] as? String) ?? "").contains("faktura") })
    }

    func testRecordPaymentRoundTripThroughBridge() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        // 1. Post a purchase for 5000 NOK through bridge
        let payload: [String: Any] = [
            "id": UUID().uuidString,
            "type": "expense",
            "name": "Supplier AS",
            "reference": "INV-999",
            "date": "2026-03-01",
            "dueDate": "2026-03-15",
            "description": "Tools",
            "amount": 5000,
            "account": "6500",
            "vat": 25,
            "paid": false,
            "files": [["name": "Synthetic.pdf", "contentBase64": Data("%PDF-1.4\nSynthetic test only".utf8).base64EncodedString()]]
        ]
        _ = try bridge.handle("postPurchase", payload)

        let purchase = try XCTUnwrap(store.state.purchases.first)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state), 500_000)

        // 2. Call recordPayment through bridge
        let result = try bridge.handle("recordPayment", [
            "id": purchase.id.uuidString,
            "amount": "5000,00",
            "date": "2026-03-05",
            "account": "1920",
            "reference": "BANK-BETALING-999"
        ]) as? Bool
        XCTAssertEqual(result, true)

        // 3. Verify purchase is now fully settled
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state), 0)
        XCTAssertEqual(store.state.purchasePayments.count, 1)
        XCTAssertEqual(store.state.purchasePayments.first?.amountOre, 500_000)

        // 4. Verify snapshot shows enriched document details: Oppgjort / isSettled == true
        let snapshot = try bridge.snapshot()
        let txs = try XCTUnwrap(snapshot["transactions"] as? [[String: Any]])
        let purchaseTx = try XCTUnwrap(txs.first { ($0["purchaseID"] as? String) == purchase.id.uuidString })
        XCTAssertEqual(purchaseTx["isSettled"] as? Bool, true)
        XCTAssertEqual(purchaseTx["remainingAmount"] as? Double, 0)
    }

    func testOwnerPaidSettlementPreviewCommitAndReverseThroughBridge() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let file = ["name": "evidence.pdf", "contentBase64": Data("%PDF-1.4\nSynthetic evidence".utf8).base64EncodedString()]
        _ = try bridge.handle("postPurchase", ["id": UUID().uuidString, "type": "expense", "name": "Synthetic supplier",
            "reference": "SYN-1", "date": "2026-03-01", "dueDate": "2026-03-15", "description": "Test",
            "amount": 5000, "account": "6500", "vat": 25, "paid": false, "files": [file]])
        let purchase = try XCTUnwrap(store.state.purchases.first)
        let operationID = UUID().uuidString
        let payload: [String: Any] = ["operationID": operationID, "kind": "ownerPaid", "purchaseID": purchase.id.uuidString,
            "date": "2026-03-05", "amount": "1000.00", "reason": "Synthetic owner payment", "ownerName": "Test owner",
            "ownerRepaymentShortTerm": true, "confirmed": true, "files": [file]]
        let preview = try XCTUnwrap(try bridge.handle("previewNonCashSettlement", payload) as? [String: Any])
        XCTAssertEqual(preview["debit"] as? String, "2400")
        XCTAssertTrue(store.state.nonCashSettlements.isEmpty)
        _ = try bridge.handle("createNonCashSettlement", payload)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state), 400_000)
        XCTAssertFalse(store.state.journal.last!.postings.contains { $0.account == "1920" })
        XCTAssertThrowsError(try bridge.handle("createNonCashSettlement", payload))
        _ = try bridge.handle("reverseNonCashSettlement", ["id": operationID, "date": "2026-03-06", "reason": "Synthetic reversal"])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: store.state), 500_000)
        try LedgerEngine.validate(store.state)
    }

    func testThemePersistenceRoundTripThroughBridge() throws {
        let previousTheme = UserDefaults.standard.object(forKey: "miniRegnskapTheme")
        defer { UserDefaults.standard.set(previousTheme, forKey: "miniRegnskapTheme") }
        let (folder, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let ok = try bridge.handle("theme", ["theme": "standard"]) as? Bool
        XCTAssertEqual(ok, true)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "miniRegnskapTheme"), "standard")
        let snapshot = try bridge.snapshot()
        XCTAssertEqual(snapshot["theme"] as? String, "standard")

        XCTAssertThrowsError(try bridge.handle("theme", ["theme": "rapport"]))
        XCTAssertThrowsError(try bridge.handle("theme", ["theme": "sovra"]))
        XCTAssertThrowsError(try bridge.handle("theme", ["theme": "invalid"]))
    }

    func testOpenTransactionAndOpenExternalBridgeHandlers() throws {
        let (folder, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        var openedSection: String?
        var openedID: UUID?
        let bridge = ReactWebView.Coordinator(store: store, openNative: { s, id in
            openedSection = s
            openedID = id
        })

        let purchasePayload: [String: Any] = [
            "id": UUID().uuidString,
            "type": "expense",
            "name": "Supplier AS",
            "reference": "FAKT-991",
            "date": "2026-10-23",
            "dueDate": "2026-11-06",
            "description": "Office supplies",
            "amount": 2500.0,
            "account": "6500",
            "vat": 25,
            "paid": false,
            "files": [["name": "receipt.pdf", "contentBase64": Data("%PDF-1.4\nSynthetic test".utf8).base64EncodedString()]]
        ]
        _ = try bridge.handle("postPurchase", purchasePayload)
        let purchase = try XCTUnwrap(store.state.purchases.first)

        _ = try bridge.handle("openTransaction", ["purchaseID": purchase.id.uuidString])
        XCTAssertEqual(openedSection, "journal")
        XCTAssertEqual(openedID, purchase.journalID)

        openedSection = nil; openedID = nil
        _ = try bridge.handle("openTransaction", ["reference": "FAKT-991"])
        XCTAssertEqual(openedSection, "journal")
        XCTAssertEqual(openedID, purchase.journalID)

        let tempFile = folder.appendingPathComponent("test-preview.pdf")
        try Data("%PDF-1.4 test".utf8).write(to: tempFile)
        let externalOk = try bridge.handle("openExternal", ["nativePath": tempFile.path]) as? Bool
        XCTAssertEqual(externalOk, true)
    }

    func testLinkExistingAndUnlinkViaBridge() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        // 1. Issue invoice via bridge
        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice()) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)

        // 2. Post unallocated receipt on account 1500 directly in state
        let pdfData = Data("%PDF-1.4\nReceipt evidence".utf8)
        let receiptFile = folder.appendingPathComponent("receipt-slip.pdf")
        try pdfData.write(to: receiptFile)
        let imported = store.importAttachments(from: [receiptFile])
        guard let receiptAttachment = imported.first else {
            XCTFail("Failed to import receipt attachment")
            return
        }

        var receiptEntryID: UUID = UUID()
        let postSuccess = store.perform { state in
            let receiptEntry = try LedgerEngine.postFreeEntry(
                date: "2026-10-24",
                memo: "Kunde innbetaling",
                reference: "KUNDE-REC-99",
                postings: [
                    Posting(account: "1920", amountOre: 125_000),
                    Posting(account: "1500", amountOre: -125_000)
                ],
                attachmentPaths: [receiptAttachment],
                state: &state
            )
            receiptEntryID = receiptEntry.id
        }
        XCTAssertTrue(postSuccess)

        // 3. Call getAllocationCandidates via bridge
        let candidates = try XCTUnwrap(try bridge.handle("getAllocationCandidates", ["id": invoiceID]) as? [[String: Any]])
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0]["journalID"] as? String, receiptEntryID.uuidString)
        XCTAssertEqual(candidates[0]["postingIndex"] as? Int, 1)
        XCTAssertEqual(candidates[0]["postingAmount"] as? Double, 1250.0)

        // Snapshot before link
        let snapshotBefore = try bridge.snapshot()
        let txBefore = try XCTUnwrap((snapshotBefore["transactions"] as? [[String: Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(txBefore["principalRemainingAmount"] as? Double, 1250.0)
        let journalCountBefore = store.state.journal.count

        // 4. Call allocateExistingPosting via bridge
        let opID = UUID()
        let allocResult = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID,
            "journalID": receiptEntryID.uuidString,
            "postingIndex": 1,
            "amount": "1250.00",
            "date": "2026-10-24",
            "operationID": opID.uuidString,
            "evidencePaths": [receiptAttachment]
        ]) as? Bool)
        XCTAssertTrue(allocResult)

        // Verify: 0 new journals created!
        XCTAssertEqual(store.state.journal.count, journalCountBefore)

        // Check snapshot after link
        let snapshotAfter = try bridge.snapshot()
        let txAfter = try XCTUnwrap((snapshotAfter["transactions"] as? [[String: Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(txAfter["principalRemainingAmount"] as? Double, 0.0)
        XCTAssertEqual(txAfter["isSettled"] as? Bool, true)
        let allocations = try XCTUnwrap(txAfter["openItemAllocations"] as? [[String: Any]])
        XCTAssertEqual(allocations.count, 1)
        XCTAssertEqual(allocations[0]["amount"] as? Double, 1250.0)
        XCTAssertEqual(allocations[0]["unlinked"] as? Bool, false)

        // 5. Unlink allocation via bridge
        let allocID = try XCTUnwrap(allocations[0]["id"] as? String)
        let unlinkResult = try XCTUnwrap(try bridge.handle("unlinkAllocation", [
            "allocationID": allocID,
            "reason": "Kunde betalte en annen faktura",
            "date": "2026-10-25"
        ]) as? Bool)
        XCTAssertTrue(unlinkResult)

        // Verify: journal count still unchanged!
        XCTAssertEqual(store.state.journal.count, journalCountBefore)

        // Check snapshot after unlink
        let snapshotUnlinked = try bridge.snapshot()
        let txUnlinked = try XCTUnwrap((snapshotUnlinked["transactions"] as? [[String: Any]])?.first { $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(txUnlinked["principalRemainingAmount"] as? Double, 1250.0)
        XCTAssertEqual(txUnlinked["isSettled"] as? Bool, false)
        let allocationsUnlinked = try XCTUnwrap(txUnlinked["openItemAllocations"] as? [[String: Any]])
        XCTAssertEqual(allocationsUnlinked.count, 1)
        XCTAssertEqual(allocationsUnlinked[0]["unlinked"] as? Bool, true)
    }

    /// Handoff remediation (F-05/F-06/F-07): template-guided postings carry a
    /// `guided` context that the bridge revalidates against the authoritative
    /// ledger before anything is persisted. These tests assert the actual
    /// persisted journal on disk — not just the bridge response.
    func testGuidedPostFreeEntryValidatesBankInventoryAndDepreciation() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        func persistedJournal() throws -> [JournalEntry] {
            try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: folder.appendingPathComponent("ledger.json"))).journal
        }

        // Guided bank leg on cash 1901 must be rejected and persist nothing.
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-03-01", "memo": "Privatuttak", "reference": "",
            "postings": [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1901", "debit": "", "credit": "100,00"]],
            "guided": ["kind": "bank", "templateID": "enk-privatuttak", "bankAccount": "1901"]
        ]))
        XCTAssertEqual(try persistedJournal().count, 0)

        // The fixture company configures 1920 (legacy bank account field).
        let bankPosted = try XCTUnwrap(try bridge.handle("postFreeEntry", [
            "date": "2026-03-01", "memo": "Privatuttak", "reference": "",
            "postings": [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1920", "debit": "", "credit": "100,00"]],
            "guided": ["kind": "bank", "templateID": "enk-privatuttak", "bankAccount": "1920"]
        ]) as? [String: Any])
        XCTAssertEqual(bankPosted["number"] as? Int, 1)
        var journal = try persistedJournal()
        XCTAssertEqual(journal.count, 1)
        XCTAssertEqual(journal[0].postings.first { $0.account == "1920" }?.amountOre, -10_000)
        XCTAssertFalse(journal.flatMap(\.postings).contains { $0.account == "1901" })

        // A manual posting to cash without guided context remains possible.
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-03-02", "memo": "Manuell kontantkorreksjon", "reference": "",
            "postings": [["account": "1901", "debit": "50,00", "credit": ""], ["account": "4000", "debit": "", "credit": "50,00"]]
        ])
        XCTAssertEqual(try persistedJournal().count, 2)

        // Guided inventory: seed stock, then the handoff oracle
        // booked 30,000 -> counted 22,000 posts D4390/K1461 8,000 exactly.
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-06-01", "memo": "Varekjøp", "reference": "",
            "postings": [["account": "1461", "debit": "30000,00", "credit": ""], ["account": "1920", "debit": "", "credit": "30000,00"]]
        ])
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Varetelling", "reference": "",
            "postings": [["account": "4390", "debit": "7000,00", "credit": ""], ["account": "1461", "debit": "", "credit": "7000,00"]],
            "guided": ["kind": "inventory", "templateID": "inventory-resale", "assetAccount": "1461", "changeAccount": "4390", "countedOre": 2_200_000]
        ]), "A guided amount that disagrees with the date-specific balance must be rejected")
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Varetelling", "reference": "",
            "postings": [["account": "4390", "debit": "8000,00", "credit": ""], ["account": "1461", "debit": "", "credit": "8000,00"]],
            "guided": ["kind": "inventory", "templateID": "inventory-resale", "assetAccount": "1461", "changeAccount": "4390", "countedOre": 2_200_000]
        ])
        journal = try persistedJournal()
        let inventoryEntry = try XCTUnwrap(journal.last)
        XCTAssertEqual(inventoryEntry.postings.first { $0.account == "4390" }?.amountOre, 800_000)
        XCTAssertEqual(inventoryEntry.postings.first { $0.account == "1461" }?.amountOre, -800_000)

        // Guided depreciation: remaining book value 1,000 rejects 1,500 and
        // accepts 400, verified in the persisted journal.
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-06-01", "memo": "Inventarkjøp", "reference": "",
            "postings": [["account": "1250", "debit": "1000,00", "credit": ""], ["account": "1920", "debit": "", "credit": "1000,00"]]
        ])
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Avskrivning", "reference": "",
            "postings": [["account": "6017", "debit": "1500,00", "credit": ""], ["account": "1250", "debit": "", "credit": "1500,00"]],
            "guided": ["kind": "depreciation", "templateID": "depreciation-inventar", "assetAccount": "1250", "changeAccount": "6017"]
        ]))
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Avskrivning", "reference": "",
            "postings": [["account": "6017", "debit": "400,00", "credit": ""], ["account": "1250", "debit": "", "credit": "400,00"]],
            "guided": ["kind": "depreciation", "templateID": "depreciation-inventar", "assetAccount": "1250", "changeAccount": "6017"]
        ])
        journal = try persistedJournal()
        XCTAssertEqual(journal.last?.postings.first { $0.account == "6017" }?.amountOre, 40_000)
        XCTAssertEqual(journal.last?.postings.first { $0.account == "1250" }?.amountOre, -40_000)
    }

    /// Round 2 (M-01/M-02): a present `guided` field is parsed strictly.
    /// Malformed guided data must be rejected before anything is persisted —
    /// it must never degrade into a manual posting. Only an absent field is
    /// a manual posting.
    func testMalformedGuidedContextsAreRejectedBeforePersisting() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let bytesBefore = try Data(contentsOf: ledgerURL)
        let cashPostings: [[String: Any]] = [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1901", "debit": "", "credit": "100,00"]]
        func attempt(_ guided: Any) throws {
            _ = try bridge.handle("postFreeEntry", [
                "date": "2026-03-01", "memo": "Probe", "reference": "",
                "postings": cashPostings, "guided": guided])
        }
        // Work's original M-01 reproduction: an unknown kind silently became
        // a manual posting D2060/K1901. It must now throw.
        XCTAssertThrowsError(try attempt(["kind": "invalid", "templateID": "enk-privatuttak", "bankAccount": "1901"]))
        // Missing kind.
        XCTAssertThrowsError(try attempt(["templateID": "enk-privatuttak", "bankAccount": "1920"]))
        // Guided field with the wrong type.
        XCTAssertThrowsError(try attempt("bank"))
        // Valid kind but missing the required bank account.
        XCTAssertThrowsError(try attempt(["kind": "bank", "templateID": "enk-privatuttak"]))
        // Unsupported template ID.
        XCTAssertThrowsError(try attempt(["kind": "bank", "templateID": "otp-template", "bankAccount": "1920"]))
        // Kind/template mismatch.
        XCTAssertThrowsError(try attempt(["kind": "bank", "templateID": "depreciation-inventar", "bankAccount": "1920"]))
        // Fractional countedOre — guided amounts must be integer øre.
        XCTAssertThrowsError(try attempt(["kind": "inventory", "templateID": "inventory-resale", "assetAccount": "1461", "changeAccount": "4390", "countedOre": 100.5]))
        // No rejected attempt persisted anything (journal, revision, bytes).
        XCTAssertEqual(try Data(contentsOf: ledgerURL), bytesBefore,
                       "Rejected guided requests must leave ledger bytes and revision unchanged")
        // M-02 at the bridge: a forged depreciation asset (bank 1920) throws.
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-06-01", "memo": "Inventarkjøp", "reference": "",
            "postings": [["account": "1250", "debit": "1000,00", "credit": ""], ["account": "1920", "debit": "", "credit": "1000,00"]]])
        let bytesAfterSeed = try Data(contentsOf: ledgerURL)
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Avskrivning", "reference": "",
            "postings": [["account": "6017", "debit": "400,00", "credit": ""], ["account": "1920", "debit": "", "credit": "400,00"]],
            "guided": ["kind": "depreciation", "templateID": "depreciation-inventar", "assetAccount": "1920", "changeAccount": "6017"]]),
            "A bank account must never validate as a depreciation asset")
        XCTAssertEqual(try Data(contentsOf: ledgerURL), bytesAfterSeed,
                       "A forged guided depreciation must not persist anything")
        // A valid supported guided request is still accepted.
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Avskrivning", "reference": "",
            "postings": [["account": "6017", "debit": "400,00", "credit": ""], ["account": "1250", "debit": "", "credit": "400,00"]],
            "guided": ["kind": "depreciation", "templateID": "depreciation-inventar", "assetAccount": "1250", "changeAccount": "6017"]])
        // And a manual posting with no guided field at all still works.
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-03-02", "memo": "Manuell kontantkorreksjon", "reference": "",
            "postings": [["account": "1901", "debit": "50,00", "credit": ""], ["account": "4000", "debit": "", "credit": "50,00"]]])
        let journal = try JSONDecoder().decode(LedgerState.self, from: Data(contentsOf: ledgerURL)).journal
        XCTAssertEqual(journal.count, 3, "Seed + valid guided + manual postings persist; every malformed attempt persisted nothing")
    }

    // MARK: - Round 3 (R3-01): rejected postings leave no orphaned attachments

    private func syntheticPDF(_ name: String = "vedlegg.pdf") -> [String: Any] {
        ["name": name, "contentBase64": Data("%PDF-1.4\n% synthetic test evidence\n".utf8).base64EncodedString()]
    }

    /// Full recursive snapshot of the data directory: relative path -> bytes.
    private func directorySnapshot(_ folder: URL) -> [String: Data] {
        var result: [String: Data] = [:]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return result }
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            result[String(url.path.dropFirst(folder.path.count + 1))] = (try? Data(contentsOf: url)) ?? Data()
        }
        return result
    }

    /// Work's exact Round 3 reproducer: a structurally valid guided
    /// payload (enk-privatuttak, bank 1901, D2060/K1901 100 kr, one
    /// synthetic PDF) is rejected by trusted guided validation. Before
    /// the fix, the PDF remained in Bilag/ as an orphan. The rejection
    /// must now leave the whole data directory byte-identical.
    func testR3RejectedGuidedPostingLeavesNoOrphanedAttachment() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let before = directorySnapshot(folder)
        let ledgerBefore = try Data(contentsOf: ledgerURL)

        let rejected: [String: Any] = [
            "date": "2026-03-01", "memo": "Privatuttak", "reference": "",
            "postings": [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1901", "debit": "", "credit": "100,00"]],
            "guided": ["kind": "bank", "templateID": "enk-privatuttak", "bankAccount": "1901"],
            "files": [syntheticPDF()]
        ]
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", rejected))
        XCTAssertEqual(directorySnapshot(folder), before,
                       "A rejected posting must not leave an orphaned file in Bilag/")
        XCTAssertEqual(try Data(contentsOf: ledgerURL), ledgerBefore,
                       "A rejected posting must not change the persisted ledger")

        // Retrying the identical rejected request must not accumulate files.
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", rejected))
        XCTAssertEqual(directorySnapshot(folder), before)
        XCTAssertEqual(store.state.journal.count, 0)
        XCTAssertEqual(store.state.attachmentOriginalNames.count, 0,
                       "A rejected posting must not register attachment names")
    }

    func testR3RejectedInventoryDepreciationAndInvalidFileLeaveNoOrphans() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-06-01", "memo": "Varekjøp", "reference": "",
            "postings": [["account": "1461", "debit": "30000,00", "credit": ""], ["account": "1920", "debit": "", "credit": "30000,00"]]])
        _ = try bridge.handle("postFreeEntry", [
            "date": "2026-06-01", "memo": "Inventarkjøp", "reference": "",
            "postings": [["account": "1250", "debit": "1000,00", "credit": ""], ["account": "1920", "debit": "", "credit": "1000,00"]]])
        let before = directorySnapshot(folder)

        // Rejected inventory posting (guided amount disagrees with the
        // date-specific balance) carrying TWO PDFs: neither may remain.
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Varetelling", "reference": "",
            "postings": [["account": "4390", "debit": "7000,00", "credit": ""], ["account": "1461", "debit": "", "credit": "7000,00"]],
            "guided": ["kind": "inventory", "templateID": "inventory-resale", "assetAccount": "1461", "changeAccount": "4390", "countedOre": 2_200_000],
            "files": [syntheticPDF("telling-1.pdf"), syntheticPDF("telling-2.pdf")]]))
        XCTAssertEqual(directorySnapshot(folder), before, "Rejected inventory posting left an orphaned attachment")

        // Rejected depreciation posting (exceeds book value) with a PDF.
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-12-31", "memo": "Avskrivning", "reference": "",
            "postings": [["account": "6017", "debit": "1500,00", "credit": ""], ["account": "1250", "debit": "", "credit": "1500,00"]],
            "guided": ["kind": "depreciation", "templateID": "depreciation-inventar", "assetAccount": "1250", "changeAccount": "6017"],
            "files": [syntheticPDF()]]))
        XCTAssertEqual(directorySnapshot(folder), before, "Rejected depreciation posting left an orphaned attachment")

        // Partial import failure: a valid PDF followed by a non-PDF file
        // with a .pdf name. The whole request fails, and the valid file
        // staged first must be rolled back as well.
        let fakePDF: [String: Any] = ["name": "falsk.pdf", "contentBase64": Data("dette er ikke en pdf".utf8).base64EncodedString()]
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-03-01", "memo": "Privatuttak", "reference": "",
            "postings": [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1920", "debit": "", "credit": "100,00"]],
            "guided": ["kind": "bank", "templateID": "enk-privatuttak", "bankAccount": "1920"],
            "files": [syntheticPDF("ekte.pdf"), fakePDF]]))
        XCTAssertEqual(directorySnapshot(folder), before, "Partial import failure left an orphaned attachment")
        XCTAssertEqual(store.state.journal.count, 2, "Only the two seed postings may persist")
    }

    func testR3SuccessfulPostingKeepsAttachmentAndLaterRejectionPreservesIt() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let posted = try XCTUnwrap(try bridge.handle("postFreeEntry", [
            "date": "2026-03-01", "memo": "Privatuttak", "reference": "",
            "postings": [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1920", "debit": "", "credit": "100,00"]],
            "guided": ["kind": "bank", "templateID": "enk-privatuttak", "bankAccount": "1920"],
            "files": [syntheticPDF("bevis.pdf")]]) as? [String: Any])
        let attachments = try XCTUnwrap(posted["attachments"] as? [String])
        XCTAssertEqual(attachments.count, 1)
        let path = attachments[0]
        XCTAssertEqual(store.state.attachmentOriginalNames[path], "bevis.pdf",
                       "The original name is recorded in the same commit as the posting")
        XCTAssertNotNil(store.state.attachmentDigests[path], "The evidence digest is recorded on commit")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path))
        let afterSuccess = directorySnapshot(folder)

        // A later rejected request must neither add orphans nor delete
        // the referenced evidence.
        XCTAssertThrowsError(try bridge.handle("postFreeEntry", [
            "date": "2026-03-02", "memo": "Privatuttak", "reference": "",
            "postings": [["account": "2060", "debit": "100,00", "credit": ""], ["account": "1901", "debit": "", "credit": "100,00"]],
            "guided": ["kind": "bank", "templateID": "enk-privatuttak", "bankAccount": "1901"],
            "files": [syntheticPDF("nytt-bevis.pdf")]]))
        XCTAssertEqual(directorySnapshot(folder), afterSuccess,
                       "A rejected request changed the data directory (orphan added or referenced evidence removed)")
        XCTAssertEqual(store.state.journal.count, 1)
    }

    func testR3RejectedPurchaseLeavesNoOrphan() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let before = directorySnapshot(folder)
        // An unparseable amount makes the purchase draft throw after the
        // file was staged; nothing may remain on disk or in the ledger.
        let payload: [String: Any] = ["id": UUID().uuidString, "type": "expense", "name": "Synthetic Supplier",
            "reference": "QA-R3", "date": "2026-10-23", "amount": "ikke et tall", "account": "6500", "vat": 25, "paid": false,
            "files": [syntheticPDF("kvittering.pdf")]]
        XCTAssertThrowsError(try bridge.handle("postPurchase", payload))
        XCTAssertEqual(directorySnapshot(folder), before, "A rejected purchase left an orphaned attachment")
        XCTAssertEqual(store.state.purchases.count, 0)
    }

    // MARK: - Round 4 (R4-A.1/A.2): claims, editor sessions, link/unlink atomicity

    /// Work's Round 3 probe on the claim route: an unparseable amount
    /// was rejected only AFTER the PDF had been imported, orphaning it.
    /// The amount now parses before staging, and invalid supplied
    /// evidence on link/unlink is an error — never silently discarded
    /// while the accounting change commits.
    func testR4ClaimInvalidAmountLeavesNoOrphan() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice()) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let before = directorySnapshot(folder)
        let ledgerBefore = try Data(contentsOf: ledgerURL)

        let claim: [String: Any] = ["id": invoiceID, "side": "sale", "kind": "reminderFee",
            "claimConfirmed": true, "amount": "INVALID", "date": "2026-11-21", "dueDate": "2026-12-05",
            "reference": "R-200", "basis": "Purregebyr", "files": [syntheticPDF("rentenota.pdf")]]
        XCTAssertThrowsError(try bridge.handle("issueSupplementaryClaim", claim))
        XCTAssertEqual(directorySnapshot(folder), before,
                       "A claim rejected for an invalid amount left an orphaned file")
        XCTAssertEqual(try Data(contentsOf: ledgerURL), ledgerBefore)
        XCTAssertTrue(store.state.supplementaryClaims.isEmpty)
    }

    /// Shared setup: issued invoice plus an allocated receipt posting,
    /// mirroring testLinkExistingAndUnlinkViaBridge.
    private func allocatedFixture() throws -> (URL, AppStore, ReactWebView.Coordinator, String, String) {
        let (folder, store) = try fixture()
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice()) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let pdfData = Data("%PDF-1.4\nReceipt evidence".utf8)
        let receiptFile = folder.appendingPathComponent("receipt-slip.pdf")
        try pdfData.write(to: receiptFile)
        let imported = store.importAttachments(from: [receiptFile])
        let receiptAttachment = try XCTUnwrap(imported.first)
        var receiptEntryID = UUID()
        let ok = store.perform { state in
            let entry = try LedgerEngine.postFreeEntry(date: "2026-10-24", memo: "Kunde innbetaling",
                reference: "KUNDE-REC-99",
                postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
                attachmentPaths: [receiptAttachment], state: &state)
            receiptEntryID = entry.id
        }
        XCTAssertTrue(ok)
        let linked = try XCTUnwrap(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": receiptEntryID.uuidString, "postingIndex": 1,
            "amount": "1250.00", "date": "2026-10-24", "operationID": UUID().uuidString,
            "evidencePaths": [receiptAttachment]]) as? Bool)
        XCTAssertTrue(linked)
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String: Any]])?.first {
            $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        let allocationID = try XCTUnwrap(((tx["openItemAllocations"] as? [[String: Any]])?.first)?["id"] as? String)
        return (folder, store, bridge, invoiceID, allocationID)
    }

    func testR4UnlinkWithInvalidEvidenceIsRejectedAndChangesNothing() throws {
        let (folder, store, bridge, invoiceID, allocationID) = try allocatedFixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let before = directorySnapshot(folder)
        let ledgerBefore = try Data(contentsOf: ledgerURL)

        // Work's Round 3 finding: this exact call used to SUCCEED,
        // commit the unlink and silently discard the invalid file.
        let badFile: [String: Any] = ["name": "bad.pdf", "contentBase64": "%%%invalid%%"]
        XCTAssertThrowsError(try bridge.handle("unlinkAllocation", [
            "allocationID": allocationID, "reason": "Feil kobling", "date": "2026-10-25",
            "files": [badFile]]))
        XCTAssertEqual(try Data(contentsOf: ledgerURL), ledgerBefore,
                       "A failed unlink must not change the persisted ledger")
        XCTAssertEqual(directorySnapshot(folder), before)
        // The receivable is still settled: the unlink did not happen.
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String: Any]])?.first {
            $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(tx["principalRemainingAmount"] as? Double, 0.0)
        XCTAssertEqual(tx["isSettled"] as? Bool, true)
    }

    func testR4LinkWithInvalidEvidenceIsRejectedAndChangesNothing() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice()) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let pdfData = Data("%PDF-1.4\nReceipt evidence".utf8)
        let receiptFile = folder.appendingPathComponent("receipt-slip.pdf")
        try pdfData.write(to: receiptFile)
        let receiptAttachment = try XCTUnwrap(store.importAttachments(from: [receiptFile]).first)
        var receiptEntryID = UUID()
        let ok = store.perform { state in
            let entry = try LedgerEngine.postFreeEntry(date: "2026-10-24", memo: "Kunde innbetaling",
                reference: "KUNDE-REC-99",
                postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
                attachmentPaths: [receiptAttachment], state: &state)
            receiptEntryID = entry.id
        }
        XCTAssertTrue(ok)
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let ledgerBefore = try Data(contentsOf: ledgerURL)

        let badFile: [String: Any] = ["name": "bad.pdf", "contentBase64": "%%%invalid%%"]
        XCTAssertThrowsError(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": receiptEntryID.uuidString, "postingIndex": 1,
            "amount": "1250.00", "date": "2026-10-24", "operationID": UUID().uuidString,
            "files": [badFile]]))
        XCTAssertEqual(try Data(contentsOf: ledgerURL), ledgerBefore,
                       "A failed link must not change the persisted ledger")
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String: Any]])?.first {
            $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(tx["principalRemainingAmount"] as? Double, 1250.0)
        XCTAssertEqual(tx["isSettled"] as? Bool, false)
    }

    func testR5EditorSessionWithInvalidFileLeavesNoOrphan() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let before = directorySnapshot(folder)
        // Round 5 (C3) correction of the Round 4 test at this spot: the
        // old fixture put a native Swift `Date` inside the payload and
        // relied on JSONSerialization throwing an NSInvalidArgument-
        // Exception. That input can never arrive from the WebApp — the
        // bridge receives JSON text, which contains only JSON types —
        // so the fixture proved nothing about supported input (Work,
        // Round 4 audit). The realistic rejection class for this route
        // is a malformed FILE: serialization runs before staging
        // (Round 4 fix), staging then throws, and nothing is persisted
        // or left on disk.
        let fields: [String: Any] = ["editor": ["id": UUID().uuidString, "note": "Utkast"]]
        let badFile: [String: Any] = ["name": "bad.pdf", "contentBase64": "%%%invalid%%"]
        let payload: [String: Any] = ["id": UUID().uuidString, "kind": "sale", "fields": fields,
                                      "files": [badFile]]
        XCTAssertThrowsError(try bridge.handle("saveEditorSession", payload))
        XCTAssertEqual(directorySnapshot(folder), before,
                       "A failed editor-session save left an orphaned file")
        XCTAssertTrue(store.state.editingSessions.isEmpty)
    }

    func testR5UnlinkWithWrongTypedFilesIsRejectedAndChangesNothing() throws {
        let (folder, store, bridge, invoiceID, allocationID) = try allocatedFixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let before = directorySnapshot(folder)
        let ledgerBefore = try Data(contentsOf: ledgerURL)

        // Work's Round 4 probe (R5-06 / R4-A.2): `files` present but of
        // the wrong type was reinterpreted as ABSENT evidence, and the
        // UNLINK committed. String, number and object values must all
        // be rejected before any mutation — including on retry.
        let wrongTypedValues: [Any] = ["invalid-payload", NSNumber(42), ["name": "x.pdf"]]
        for bad in wrongTypedValues {
            for _ in 0..<2 {
                XCTAssertThrowsError(try bridge.handle("unlinkAllocation", [
                    "allocationID": allocationID, "reason": "Feil kobling", "date": "2026-10-25",
                    "files": bad]))
            }
        }
        XCTAssertEqual(try Data(contentsOf: ledgerURL), ledgerBefore,
                       "A rejected unlink must not change the persisted ledger")
        XCTAssertEqual(directorySnapshot(folder), before,
                       "Previously valid attachments must remain intact")
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String: Any]])?.first {
            $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(tx["principalRemainingAmount"] as? Double, 0.0)
        XCTAssertEqual(tx["isSettled"] as? Bool, true)
    }

    func testR5LinkWithWrongTypedFilesIsRejectedAndChangesNothing() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice()) as? [String: Any])
        let invoiceID = try XCTUnwrap(issued["id"] as? String)
        let pdfData = Data("%PDF-1.4\nReceipt evidence".utf8)
        let receiptFile = folder.appendingPathComponent("receipt-slip.pdf")
        try pdfData.write(to: receiptFile)
        let receiptAttachment = try XCTUnwrap(store.importAttachments(from: [receiptFile]).first)
        var receiptEntryID = UUID()
        let ok = store.perform { state in
            let entry = try LedgerEngine.postFreeEntry(date: "2026-10-24", memo: "Kunde innbetaling",
                reference: "KUNDE-REC-99",
                postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
                attachmentPaths: [receiptAttachment], state: &state)
            receiptEntryID = entry.id
        }
        XCTAssertTrue(ok)
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let ledgerBefore = try Data(contentsOf: ledgerURL)

        XCTAssertThrowsError(try bridge.handle("allocateExistingPosting", [
            "id": invoiceID, "journalID": receiptEntryID.uuidString, "postingIndex": 1,
            "amount": "1250.00", "date": "2026-10-24", "operationID": UUID().uuidString,
            "files": "invalid-payload"]))
        XCTAssertEqual(try Data(contentsOf: ledgerURL), ledgerBefore,
                       "A rejected link must not change the persisted ledger")
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String: Any]])?.first {
            $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(tx["principalRemainingAmount"] as? Double, 1250.0)
        XCTAssertEqual(tx["isSettled"] as? Bool, false)
    }

    // MARK: - Round 6 (R4-A.2 matrix completion)

    /// The full payload-shape matrix for the `files` contract, at the
    /// same bridge seams Work probed independently in Round 5: absent,
    /// null and empty are the only "no evidence" shapes; every other
    /// non-array or malformed element shape throws, and a mixed
    /// valid/invalid staging batch stages nothing.
    func testR6PayloadFileListShapeMatrix() throws {
        let (folder, store) = try fixture(); defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
        XCTAssertTrue(try bridge.payloadFileList([:]).isEmpty)
        XCTAssertTrue(try bridge.payloadFileList(["files": NSNull()]).isEmpty)
        XCTAssertTrue(try bridge.payloadFileList(["files": []]).isEmpty)
        let invalidShapes: [Any] = ["invalid-payload", 42, ["name": "x.pdf"], ["bad"],
                                    [["name": "ok.pdf"], NSNull()]]
        for invalid in invalidShapes {
            XCTAssertThrowsError(try bridge.payloadFileList(["files": invalid]),
                                 "shape \(type(of: invalid)) must be rejected")
        }
        // A valid file stages; a batch mixing it with an invalid
        // base64 payload throws and stages nothing on disk.
        let good: [String: Any] = ["name": "synthetic.pdf",
                                   "contentBase64": Data("%PDF-1.4\n%%EOF".utf8).base64EncodedString()]
        let bad: [String: Any] = ["name": "bad.pdf", "contentBase64": "@@@"]
        let before = directorySnapshot(folder)
        XCTAssertThrowsError(try bridge.stageFilesStrictWhenSupplied(["files": [good, bad]]))
        XCTAssertEqual(directorySnapshot(folder), before, "A rejected batch must not stage partial files")
        let staged = try bridge.stageFilesStrictWhenSupplied(["files": [good]])
        XCTAssertEqual(staged.paths.count, 1)
        store.discardStagedAttachments(staged.imported)
    }

    /// UNLINK with a valid evidence file succeeds and persists the
    /// evidence on the unlink record; UNLINK with no `files` key at
    /// all also succeeds (evidence is optional, strictness applies to
    /// its SHAPE when supplied — R5-06 contract preserved).
    func testR6UnlinkWithValidEvidenceAndWithoutFiles() throws {
        let (folder, store, bridge, invoiceID, allocationID) = try allocatedFixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let evidence: [String: Any] = ["name": "unlink-evidence.pdf",
                                       "contentBase64": Data("%PDF-1.4\nUnlink evidence".utf8).base64EncodedString()]
        _ = try bridge.handle("unlinkAllocation", [
            "allocationID": allocationID, "reason": "Feil kobling", "date": "2026-10-25",
            "files": [evidence]])
        let unlinks = store.state.openItemAllocationUnlinks
        XCTAssertEqual(unlinks.count, 1)
        XCTAssertEqual(unlinks.first?.evidencePaths.count, 1)
        let evidencePath = try XCTUnwrap(unlinks.first?.evidencePaths.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(evidencePath).path),
                      "Evidence supplied with an unlink must be retained on disk")
        let snapshot = try bridge.snapshot()
        let tx = try XCTUnwrap((snapshot["transactions"] as? [[String: Any]])?.first {
            $0["documentID"] as? String == invoiceID && $0["source"] as? String == "invoice" })
        XCTAssertEqual(tx["isSettled"] as? Bool, false)

        // Second fixture: no files key at all.
        let (folder2, store2, bridge2, _, allocationID2) = try allocatedFixture()
        defer { try? FileManager.default.removeItem(at: folder2) }
        _ = try bridge2.handle("unlinkAllocation", [
            "allocationID": allocationID2, "reason": "Feil kobling", "date": "2026-10-25"])
        XCTAssertEqual(store2.state.openItemAllocationUnlinks.count, 1)
        XCTAssertEqual(store2.state.openItemAllocationUnlinks.first?.evidencePaths.count, 0)
    }

    // FIX3-A (F25): Contract for read-only bridge actions and byte-equivalence check.
    func testFIX3A_ReadOnlyBridgeActionsContractAndByteEquivalence() throws {
        // 1. Explicit set contract check
        let contract = ReactWebView.Coordinator.readOnlyBridgeActions
        XCTAssertTrue(contract.contains("getAllocationCandidates"), "getAllocationCandidates must be read-only")
        XCTAssertTrue(contract.contains("evaluateAllocationCapacity"), "evaluateAllocationCapacity must be read-only")
        XCTAssertFalse(contract.contains("previewBadDebtWriteOff"), "previewBadDebtWriteOff commits a receipt and must NOT be read-only")
        XCTAssertEqual(contract.count, 2, "readOnlyBridgeActions must be an explicit, minimal contract")

        // 2. Byte-equivalence verification on ledger.json
        let (folder, store, bridge, invoiceID, _) = try allocatedFixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledgerURL = folder.appendingPathComponent("ledger.json")
        let ledgerBytesBefore = try Data(contentsOf: ledgerURL)
        let stateBefore = store.state

        // Call getAllocationCandidates
        let candidates = try bridge.handle("getAllocationCandidates", ["id": invoiceID])
        XCTAssertNotNil(candidates)
        let ledgerBytesAfterCandidates = try Data(contentsOf: ledgerURL)
        XCTAssertEqual(ledgerBytesBefore, ledgerBytesAfterCandidates, "getAllocationCandidates must not mutate ledger.json by even 1 byte")
        XCTAssertEqual(store.state, stateBefore, "getAllocationCandidates must not mutate in-memory state")

        // Call evaluateAllocationCapacity
        let evalPayload: [String: Any] = [
            "id": invoiceID,
            "journalID": UUID().uuidString,
            "postingIndex": 0,
            "amount": "100.00",
            "date": "2026-10-25"
        ]
        let evalResult = try bridge.handle("evaluateAllocationCapacity", evalPayload)
        XCTAssertNotNil(evalResult)
        let ledgerBytesAfterEval = try Data(contentsOf: ledgerURL)
        XCTAssertEqual(ledgerBytesBefore, ledgerBytesAfterEval, "evaluateAllocationCapacity must not mutate ledger.json by even 1 byte")
        XCTAssertEqual(store.state, stateBefore, "evaluateAllocationCapacity must not mutate in-memory state")
    }

    // FIX3-A (F25): Performance & byte-equivalence matrix across J = 0, 1, 3, 5 candidates.
    func testFIX3A_CandidateMatrixZeroOneThreeFiveByteEquivalence() throws {
        for candidateCount in [0, 1, 3, 5] {
            let (folder, store) = try fixture()
            defer { try? FileManager.default.removeItem(at: folder) }
            store.selectedYear = 2026
            let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })
            let issued = try XCTUnwrap(try bridge.handle("issueInvoice", invoice()) as? [String: Any])
            let invoiceID = try XCTUnwrap(issued["id"] as? String)
            let pdfData = Data("%PDF-1.4\nReceipt evidence".utf8)
            let receiptFile = folder.appendingPathComponent("receipt-slip.pdf")
            try pdfData.write(to: receiptFile)
            let imported = store.importAttachments(from: [receiptFile])
            let receiptAttachment = try XCTUnwrap(imported.first)

            XCTAssertTrue(store.perform { state in
                for idx in 0..<candidateCount {
                    _ = try LedgerEngine.postFreeEntry(
                        date: "2026-10-2\(idx + 4)",
                        memo: "Innbetaling \(idx + 1)",
                        reference: "REF-\(idx + 1)",
                        postings: [
                            Posting(account: "1920", amountOre: 20_000),
                            Posting(account: "1500", amountOre: -20_000)
                        ],
                        attachmentPaths: [receiptAttachment],
                        state: &state
                    )
                }
            })
            let ledgerURL = folder.appendingPathComponent("ledger.json")
            let beforeBytes = try Data(contentsOf: ledgerURL)

            let start = CFAbsoluteTimeGetCurrent()
            let res = try bridge.handle("getAllocationCandidates", ["id": invoiceID]) as? [[String: Any]]
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0

            XCTAssertGreaterThanOrEqual(res?.count ?? 0, candidateCount, "Candidate count mismatch for J=\(candidateCount)")
            XCTAssertLessThan(elapsedMs, 250.0, "getAllocationCandidates for J=\(candidateCount) must complete well under 250ms")

            if let first = res?.first, let jid = first["journalID"] as? String, let pIdx = first["postingIndex"] as? Int {
                let evalRes = try bridge.handle("evaluateAllocationCapacity", [
                    "id": invoiceID,
                    "journalID": jid,
                    "postingIndex": pIdx,
                    "amount": "100.00",
                    "date": "2026-10-29"
                ]) as? [String: Any]
                XCTAssertNotNil(evalRes?["status"])
            }

            let afterBytes = try Data(contentsOf: ledgerURL)
            XCTAssertEqual(beforeBytes, afterBytes, "ledger.json must remain byte-identical for J=\(candidateCount)")
        }
    }

    // FIX3-H (H.1 & H.3): postExternalSale + reverseEntry + rejection atomicity (no orphan files).
    func testFIX3H_PostExternalSaleAndReverseAndRejectionAtomicity() throws {
        let (folder, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.selectedYear = 2026
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _, _ in })

        let pdfData = Data("%PDF-1.4\nZ-rapport 2026-10-20".utf8)
        let validPayload: [String: Any] = [
            "platform": "Z-rapport",
            "periodStart": "2026-10-20",
            "periodEnd": "2026-10-20",
            "reference": "Z-104",
            "settlementAccount": "1570",
            "feeAmount": "50.00",
            "feeAccount": "7770",
            "lines": [
                [
                    "description": "Dagsomsetning 25%",
                    "grossAmount": "1250.00",
                    "revenueAccount": "3000",
                    "taxCode": "output25",
                    "isRefund": false
                ],
                [
                    "description": "Takeaway mat 15%",
                    "grossAmount": "1150.00",
                    "revenueAccount": "3030",
                    "taxCode": "output15",
                    "isRefund": false
                ],
                [
                    "description": "Retur 25%",
                    "grossAmount": "250.00",
                    "revenueAccount": "3000",
                    "taxCode": "output25",
                    "isRefund": true
                ]
            ],
            "files": [
                ["name": "z-rapport-104.pdf", "contentBase64": pdfData.base64EncodedString()]
            ]
        ]

        let result = try bridge.handle("postExternalSale", validPayload) as? [String: Any]
        let entryIDStr = try XCTUnwrap(result?["id"] as? String)
        let entryID = try XCTUnwrap(UUID(uuidString: entryIDStr))
        let entry = try XCTUnwrap(store.state.journal.first(where: { $0.id == entryID }))

        XCTAssertEqual(entry.source, .externalSale)
        XCTAssertEqual(entry.date, "2026-10-20")
        XCTAssertEqual(entry.memo, "Salg fra Z-rapport · 2026-10-20–2026-10-20")
        XCTAssertEqual(entry.reference, "Z-104")
        XCTAssertEqual(entry.attachmentPaths.count, 1)
        let attachedPath = try XCTUnwrap(entry.attachmentPaths.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(attachedPath).path))

        // Verify postings:
        // Line 1 (1250 gross @ 25%): net -1000_00 on 3000, vat -250_00 on 2700
        // Line 2 (1150 gross @ 15%): net -1000_00 on 3030, vat -150_00 on 2700
        // Line 3 (250 refund @ 25%): net +200_00 on 3000, vat +50_00 on 2700
        // Fee: +50_00 on 7770
        // Settlement (1570): (1250 + 1150 - 250 - 50) = +2100_00 (210_000 øre)
        let settlementPosting = entry.postings.first(where: { $0.account == "1570" })
        XCTAssertEqual(settlementPosting?.amountOre, 210_000)
        let feePosting = entry.postings.first(where: { $0.account == "7770" })
        XCTAssertEqual(feePosting?.amountOre, 5_000)
        let net3000 = entry.postings.filter { $0.account == "3000" }.reduce(Int64(0)) { $0 + $1.amountOre }
        XCTAssertEqual(net3000, -80_000) // -1000 + 200 = -800 NOK
        let net3030 = entry.postings.filter { $0.account == "3030" }.reduce(Int64(0)) { $0 + $1.amountOre }
        XCTAssertEqual(net3030, -100_000) // -1000 NOK
        let net2700 = entry.postings.filter { $0.account == "2700" }.reduce(Int64(0)) { $0 + $1.amountOre }
        XCTAssertEqual(net2700, -35_000) // -250 - 150 + 50 = -350 NOK

        // Snapshot exposes externalSale entry with canReverse = true
        let snap1 = try bridge.snapshot()
        let txs1 = try XCTUnwrap(snap1["transactions"] as? [[String: Any]])
        let snapEntry1 = try XCTUnwrap(txs1.first(where: { $0["id"] as? String == entryIDStr }))
        XCTAssertEqual(snapEntry1["source"] as? String, "externalSale")
        XCTAssertEqual(snapEntry1["canReverse"] as? Bool, true)
        XCTAssertEqual(snapEntry1["isReversed"] as? Bool, false)

        // Reverse entry via bridge
        let revRes = try bridge.handle("reverseEntry", [
            "id": entryIDStr,
            "date": "2026-10-21",
            "reason": "Korrigering av Z-rapport"
        ]) as? [String: Any]
        XCTAssertNotNil(revRes?["id"])

        let snap2 = try bridge.snapshot()
        let txs2 = try XCTUnwrap(snap2["transactions"] as? [[String: Any]])
        let snapEntry2 = try XCTUnwrap(txs2.first(where: { $0["id"] as? String == entryIDStr }))
        XCTAssertEqual(snapEntry2["status"] as? String, "reversed")
        XCTAssertEqual(snapEntry2["isReversed"] as? Bool, true)
        XCTAssertEqual(snapEntry2["canReverse"] as? Bool, false)

        // Rejection cases: verify 0 new journal entries and 0 orphaned files on disk
        let journalCountBeforeRejections = store.state.journal.count
        let dirSnapshotBeforeRejections = directorySnapshot(folder)

        let invalidPayloads: [[String: Any]] = [
            // 1. Empty platform
            [
                "platform": "   ",
                "periodStart": "2026-10-20",
                "periodEnd": "2026-10-20",
                "settlementAccount": "1570",
                "lines": [["description": "Salg", "grossAmount": "100.00", "revenueAccount": "3000", "taxCode": "output25", "isRefund": false]],
                "files": [["name": "orphan1.pdf", "contentBase64": pdfData.base64EncodedString()]]
            ],
            // 2. Inverted period (periodStart > periodEnd)
            [
                "platform": "Shopify",
                "periodStart": "2026-10-25",
                "periodEnd": "2026-10-20",
                "settlementAccount": "1570",
                "lines": [["description": "Salg", "grossAmount": "100.00", "revenueAccount": "3000", "taxCode": "output25", "isRefund": false]],
                "files": [["name": "orphan2.pdf", "contentBase64": pdfData.base64EncodedString()]]
            ],
            // 3. Non-class-3 revenue account
            [
                "platform": "Shopify",
                "periodStart": "2026-10-20",
                "periodEnd": "2026-10-20",
                "settlementAccount": "1570",
                "lines": [["description": "Salg", "grossAmount": "100.00", "revenueAccount": "4000", "taxCode": "none", "isRefund": false]],
                "files": [["name": "orphan3.pdf", "contentBase64": pdfData.base64EncodedString()]]
            ],
            // 4. Invalid settlement account (neither payment nor 1570)
            [
                "platform": "Shopify",
                "periodStart": "2026-10-20",
                "periodEnd": "2026-10-20",
                "settlementAccount": "1500",
                "lines": [["description": "Salg", "grossAmount": "100.00", "revenueAccount": "3000", "taxCode": "output25", "isRefund": false]],
                "files": [["name": "orphan4.pdf", "contentBase64": pdfData.base64EncodedString()]]
            ],
            // 5. Non-positive line amount (<= 0)
            [
                "platform": "Shopify",
                "periodStart": "2026-10-20",
                "periodEnd": "2026-10-20",
                "settlementAccount": "1570",
                "lines": [["description": "Salg", "grossAmount": "0.00", "revenueAccount": "3000", "taxCode": "output25", "isRefund": false]],
                "files": [["name": "orphan5.pdf", "contentBase64": pdfData.base64EncodedString()]]
            ]
        ]

        for badPayload in invalidPayloads {
            XCTAssertThrowsError(try bridge.handle("postExternalSale", badPayload))
        }

        XCTAssertEqual(store.state.journal.count, journalCountBeforeRejections, "Rejected postExternalSale calls must not add journal entries")
        XCTAssertEqual(directorySnapshot(folder), dirSnapshotBeforeRejections, "Rejected postExternalSale calls must not leave orphaned attachment files on disk")
    }

}
