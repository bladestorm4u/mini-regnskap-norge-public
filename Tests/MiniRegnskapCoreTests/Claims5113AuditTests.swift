import XCTest
@testable import MiniRegnskapCore

/// Synthetic, independently calculated audit example. Monetary amounts are øre.
final class Claims5113AuditTests: XCTestCase {
    func testCustomerInvoiceInterestAndReminderPaidTogether() throws {
        var state = try preparedLedger()
        state.customers[0].organizationNumber = "123456785"
        let draft = try draftInvoice(state: &state, price: 500_000, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &state)
        let terms = InterestTerms(method: .manual, calculatedThrough: "2026-10-15", debtorType: .business, businessConfirmed: true)
        let interest = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-10-15", dueOn: "2026-10-29", amountOre: 7_500, reference: "AUDIT-INT",
            basis: "Dokumentert særskilt rentekrav", attachmentPaths: ["Bilag/interest.pdf"], interestTerms: terms, reasonCode: "other", state: &state)
        let fee = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .reminderFee,
            on: "2026-10-15", dueOn: "2026-10-29", amountOre: 3_800, reference: "AUDIT-FEE",
            basis: "Dokumentert betalingspåminnelse", attachmentPaths: ["Bilag/reminder.pdf"], reasonCode: "payment_reminder", state: &state)
        XCTAssertEqual(state.journal.first(where: {$0.id == interest.journalID})?.postings, [Posting(account:"1500",amountOre:7_500),Posting(account:"8055",amountOre:-7_500)])
        XCTAssertEqual(state.journal.first(where: {$0.id == fee.journalID})?.postings, [Posting(account:"1500",amountOre:3_800),Posting(account:"3900",amountOre:-3_800)])
        let p = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-10-30", amountOre: 500_000, account: "1920",
            claimAllocations: [ClaimAllocation(claimID:interest.id,amountOre:7_500),ClaimAllocation(claimID:fee.id,amountOre:3_800)], state: &state)
        let entry = try XCTUnwrap(state.journal.first(where: {$0.id == p.journalID}))
        XCTAssertEqual(entry.postings,[Posting(account:"1920",amountOre:511_300),Posting(account:"1500",amountOre:-511_300)])
        XCTAssertTrue(entry.vat.isEmpty)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id,state:state),0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID:interest.id,state:state),0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID:fee.id,state:state),0)
        XCTAssertEqual(state.journal.filter {$0.source == .payment}.count,1)
        try LedgerEngine.validate(state)
    }
    func testSupplierInvoiceInterestAndReminderPaidTogether() throws {
        var state = try preparedLedger()
        var line = PurchaseLine(); line.description="Synthetic service"; line.expenseAccount="6700"; line.grossOre=500_000
        var draft = PurchaseDraft(); draft.supplierName="Test supplier"; draft.invoiceNumber="SYN-1"; draft.invoiceDate="2026-09-01"; draft.dueDate="2026-09-15"; draft.lines=[line]; draft.attachmentPaths=["Bilag/test.pdf"]
        let purchase = try PurchaseEngine.post(draft,in:&state)
        let interest = try SupplementaryClaimEngine.issue(side:.purchase, obligationID:purchase.id, kind:.lateInterest, on:"2026-10-15", dueOn:"2026-10-29", amountOre:7_500, reference:"S-INT", basis:"Dokumentert rentekrav", attachmentPaths:["Bilag/interest.pdf"], state:&state)
        let fee = try SupplementaryClaimEngine.issue(side:.purchase, obligationID:purchase.id, kind:.reminderFee, on:"2026-10-15", dueOn:"2026-10-29", amountOre:3_800, reference:"S-FEE", basis:"Dokumentert purring", attachmentPaths:["Bilag/reminder.pdf"], state:&state)
        XCTAssertEqual(state.journal.first(where: {$0.id == interest.journalID})?.postings,[Posting(account:"8155",amountOre:7_500),Posting(account:"2400",amountOre:-7_500)])
        XCTAssertEqual(state.journal.first(where: {$0.id == fee.journalID})?.postings,[Posting(account:"7798",amountOre:3_800),Posting(account:"2400",amountOre:-3_800)])
        let payment = try PurchaseEngine.recordPayment(purchaseID:purchase.id,on:"2026-10-30",amountOre:500_000,account:"1920",claimAllocations:[ClaimAllocation(claimID:interest.id,amountOre:7_500),ClaimAllocation(claimID:fee.id,amountOre:3_800)],in:&state)
        let entry=try XCTUnwrap(state.journal.first(where: {$0.id == payment.journalID}))
        XCTAssertEqual(entry.postings,[Posting(account:"2400",amountOre:511_300),Posting(account:"1920",amountOre:-511_300)])
        XCTAssertTrue(entry.vat.isEmpty)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID:purchase.id,in:state),0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID:interest.id,state:state),0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID:fee.id,state:state),0)
        XCTAssertEqual(state.journal.filter {$0.source == .purchasePayment}.count,1)
        try LedgerEngine.validate(state)
    }
}
