import XCTest
@testable import MiniRegnskapCore

final class SupplementaryClaimTests: XCTestCase {
    private func purchase(_ state: inout LedgerState) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Tjeneste"; line.expenseAccount = "6700"; line.grossOre = 161_679
        var draft = PurchaseDraft()
        draft.supplierName = "Testleverandør AS"; draft.invoiceNumber = "TEST-1"
        draft.invoiceDate = "2026-09-30"; draft.dueDate = "2026-10-14"
        draft.lines = [line]; draft.attachmentPaths = ["Bilag/original.pdf"]
        return try PurchaseEngine.post(draft, in: &state)
    }

    func testPurchaseInterestAndFeeUseSeparateAccountsAndOneCombinedBankPosting() throws {
        var state = LedgerState()
        let original = try purchase(&state)
        let interest = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .lateInterest, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 2_000,
            reference: "R-1", basis: "Leverandørens rentenota", attachmentPaths: ["Bilag/rente.pdf"],
            state: &state)
        let fee = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .reminderFee, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 3_800,
            reference: "P-1", basis: "Skriftlig purring", attachmentPaths: ["Bilag/purring.pdf"],
            state: &state)
        XCTAssertEqual(interest.account, "8155")
        XCTAssertEqual(fee.account, "7798")
        XCTAssertEqual(state.journal[1].postings, [Posting(account: "8155", amountOre: 2_000),
            Posting(account: "2400", amountOre: -2_000)])
        let payment = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-11-09",
            amountOre: original.totalOre, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: interest.id, amountOre: 2_000),
                               ClaimAllocation(claimID: fee.id, amountOre: 3_800)], in: &state)
        XCTAssertEqual(payment.bankAmountOre, 167_479)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "2400", amountOre: 167_479),
            Posting(account: "1920", amountOre: -167_479)])
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), 0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: interest.id, state: state), 0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: fee.id, state: state), 0)
        try LedgerEngine.validate(state)
        _ = try PurchaseEngine.reversePayment(paymentID: payment.id, reason: "Feil dato", in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), original.totalOre)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: interest.id, state: state), 2_000)
        try LedgerEngine.validate(state)
    }

    func testPaidPrincipalCanLeaveInterestOpenAndClaimOnlyPaymentCanCloseIt() throws {
        var state = LedgerState()
        let original = try purchase(&state)
        _ = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-10-20",
            amountOre: original.totalOre, account: "1920", in: &state)
        let interest = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .lateInterest, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 2_000,
            reference: "R-2", basis: "Rente etter betaling", attachmentPaths: ["Bilag/rente2.pdf"],
            state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), 0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: interest.id, state: state), 2_000)
        _ = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-11-10",
            amountOre: 0, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: interest.id, amountOre: 2_000)], in: &state)
        try LedgerEngine.validate(state)
        let restored = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored, state)
    }

    func testSeveralPartialPaymentsCanAllocateFeesBeforePrincipal() throws {
        var state = LedgerState()
        let original = try purchase(&state)
        let fee = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .reminderFee, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 3_800,
            reference: "P-PARTIAL", basis: "Skriftlig purring", attachmentPaths: ["Bilag/p-partial.pdf"], state: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-10-26", amountOre: 0, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: fee.id, amountOre: 1_000)], in: &state)
        _ = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-10-27", amountOre: 60_000, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: fee.id, amountOre: 1_500)], in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), 101_679)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: fee.id, state: state), 1_300)
        _ = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-10-28", amountOre: 101_679, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: fee.id, amountOre: 1_300)], in: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: original.id, in: state), 0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: fee.id, state: state), 0)
        try LedgerEngine.validate(state)
    }

    func testOverAllocationAndUnsupportedChargeDoNotChangeLedger() throws {
        var state = LedgerState()
        let original = try purchase(&state)
        let claim = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .reminderFee, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 3_800,
            reference: "P-2", basis: "Purring", attachmentPaths: ["Bilag/p2.pdf"], state: &state)
        let before = state
        XCTAssertThrowsError(try PurchaseEngine.recordPayment(purchaseID: original.id,
            on: "2026-11-10", amountOre: 0, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: claim.id, amountOre: 3_801)], in: &state))
        XCTAssertEqual(state, before)
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .purchase,
            obligationID: original.id, kind: .ownCollectionFee, on: "2026-10-25",
            dueOn: "2026-11-08", amountOre: 1_000, reference: "X", basis: "Feil",
            attachmentPaths: ["Bilag/x.pdf"], state: &state))
        XCTAssertEqual(state, before)
    }

    func testSaleInterestAndReminderAreOutsideVATAndCanShareOneReceipt() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, price: 10_000, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &state)
        let calculated = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-10-01", state: state)
        let interest = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .lateInterest, on: "2026-10-01", dueOn: "2026-10-15", amountOre: calculated.amountOre,
            reference: "R-3", basis: "Godkjent rentekrav", attachmentPaths: ["Bilag/r3.pdf"],
            state: &state)
        let reminder = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .reminderFee, on: "2026-10-01", dueOn: "2026-10-15", amountOre: 3_800,
            reference: "P-3", basis: "Skriftlig purring med 14 dagers frist",
            attachmentPaths: ["Bilag/p3.pdf"], state: &state)
        XCTAssertEqual(interest.account, "8055")
        XCTAssertEqual(reminder.account, "3900")
        XCTAssertTrue(state.journal.suffix(2).allSatisfy { $0.vat.isEmpty })
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-10-16",
            amountOre: invoice.totalOre, account: "1920",
            claimAllocations: [ClaimAllocation(claimID: interest.id, amountOre: calculated.amountOre),
                               ClaimAllocation(claimID: reminder.id, amountOre: 3_800)],
            state: &state)
        let paidOre = invoice.totalOre + calculated.amountOre + 3_800
        XCTAssertEqual(payment.bankAmountOre, paidOre)
        XCTAssertEqual(state.journal.last?.postings, [Posting(account: "1920", amountOre: paidOre),
            Posting(account: "1500", amountOre: -paidOre)])
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: interest.id, state: state), 0)
        try LedgerEngine.validate(state)
        _ = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil registrering", state: &state)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: reminder.id, state: state), 3_800)
        try LedgerEngine.validate(state)
    }

    func testSaleFeeWindowAndB2BCompensationDoNotStack() throws {
        var state = try preparedLedger()
        state.customers[0].organizationNumber = "123456785"
        let draft = try draftInvoice(state: &state, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &state)
        let original = state
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .reminderFee, on: "2026-09-20", dueOn: "2026-10-04", amountOre: 3_800,
            reference: "Early", basis: "For tidlig", attachmentPaths: ["Bilag/early.pdf"], state: &state))
        XCTAssertEqual(state, original)
        _ = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .businessCompensation, on: "2026-10-01", dueOn: "2026-10-15",
            amountOre: 43_000, reference: "S-1", basis: "Næringsdrivende kunde",
            attachmentPaths: ["Bilag/s1.pdf"], state: &state)
        let before = state
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .reminderFee, on: "2026-10-02", dueOn: "2026-10-16",
            amountOre: 3_800, reference: "P-4", basis: "Purring",
            attachmentPaths: ["Bilag/p4.pdf"], state: &state))
        XCTAssertEqual(state, before)
        try LedgerEngine.validate(state)
    }

    func testBusinessCompensationUsesDateSpecific2026Rate() throws {
        var state = try preparedLedger()
        state.customers[0].organizationNumber = "123456785"
        let draft = try draftInvoice(state: &state, date: "2026-05-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-05-01", state: &state)
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .businessCompensation, on: "2026-06-01", dueOn: "2026-06-15", amountOre: 46_001,
            reference: "OVER", basis: "Næringsdrivende kunde", attachmentPaths: ["Bilag/over.pdf"], state: &state))
        _ = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .businessCompensation, on: "2026-06-01", dueOn: "2026-06-15", amountOre: 46_000,
            reference: "JUNE", basis: "Næringsdrivende kunde", attachmentPaths: ["Bilag/june.pdf"], state: &state)
        try LedgerEngine.validate(state)
    }

    func testInterestUsesDatedPartialPaymentsAndCannotBeChargedTwice() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, price: 1_000_000, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-09-21", amountOre: 400_000, account: "1920", state: &state)
        let before = state
        let calculation = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-09-25", state: state)
        XCTAssertEqual(calculation.amountOre, 2_819)
        XCTAssertEqual(state, before, "Calculating must not create a receivable or revenue.")
        let claim = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-09-25", dueOn: "2026-10-09", amountOre: calculation.amountOre, reference: "R1",
            basis: "Rentenota", attachmentPaths: ["Bilag/r1.pdf"], state: &state)
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-09-25", dueOn: "2026-10-09", amountOre: calculation.amountOre, reference: "R2",
            basis: "Dobbelt", attachmentPaths: ["Bilag/r2.pdf"], state: &state))
        XCTAssertThrowsError(try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil", state: &state))
        _ = try SupplementaryClaimEngine.reverse(claimID: claim.id, on: "2026-09-26", reason: "Korriger betaling", state: &state)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: claim.id, state: state), 0)
        _ = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil", state: &state)
        XCTAssertGreaterThan(try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-09-25", state: state).amountOre, calculation.amountOre)
        try LedgerEngine.validate(state)
    }

    func testCustomerCanPayOnlyInterestWhilePrincipalRemainsOpen() throws {
        var state = try preparedLedger()
        let draft = try draftInvoice(state: &state, price: 100_000, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &state)
        let calculated = try SupplementaryClaimEngine.saleInterestPreview(invoiceID: invoice.id, through: "2026-10-26", state: state)
        let claim = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id, kind: .lateInterest,
            on: "2026-10-26", dueOn: "2026-11-09", amountOre: calculated.amountOre, reference: "R-ONLY",
            basis: "Rentenota", attachmentPaths: ["Bilag/r-only.pdf"], state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-10-26", amountOre: 0,
            account: "1920", claimAllocations: [ClaimAllocation(claimID: claim.id, amountOre: calculated.amountOre)], state: &state)
        try LedgerEngine.validate(state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 100_000)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: claim.id, state: state), 0)
        XCTAssertEqual(payment.bankAmountOre, calculated.amountOre)
        _ = try LedgerEngine.reversePayment(paymentID: payment.id, reason: "Feil", state: &state)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: claim.id, state: state), calculated.amountOre)
        try LedgerEngine.validate(state)
    }

    func testCombinedBankLineMatchesOnceAndReportsContainFeesWithoutVAT() throws {
        var state = LedgerState()
        state.accounts.removeAll { $0.code == "8155" }
        let original = try purchase(&state)
        let interest = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .lateInterest, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 2_000,
            reference: "R-bank", basis: "Rentekrav", attachmentPaths: ["Bilag/rbank.pdf"], state: &state)
        let fee = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .reminderFee, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 3_800,
            reference: "P-bank", basis: "Purring", attachmentPaths: ["Bilag/pbank.pdf"], state: &state)
        XCTAssertEqual(state.accounts.filter { $0.code == "8155" }.count, 1)
        let bank = CompanyBankAccount(name: "DNB", accountNumber: "12345678903", accountCode: "1920")
        state.company.bankAccounts = [bank]
        let line = BankStatementLine(date: "2026-11-09", description: "Kjøp og renter", amountOre: -167_479)
        let statement = BankStatement(account: "1920", bankAccountID: bank.id, fileName: "bank.csv", lines: [line])
        try state.addBankStatement(statement)
        XCTAssertTrue(BankReconciliation.purchasePaymentCandidates(for: line, state: state).contains { $0.id == original.id })
        let payment = try state.recordPurchasePaymentFromBankStatement(statementID: statement.id, lineID: line.id, purchaseID: original.id)
        XCTAssertEqual(payment.bankAmountOre, 167_479)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: interest.id, state: state), 0)
        XCTAssertEqual(SupplementaryClaimEngine.outstanding(claimID: fee.id, state: state), 0)
        let journalCount = state.journal.count
        XCTAssertThrowsError(try state.recordPurchasePaymentFromBankStatement(statementID: statement.id, lineID: line.id, purchaseID: original.id))
        XCTAssertEqual(state.journal.count, journalCount)
        let result = ReportingEngine.generateResultatregnskap(state: state, year: 2026)
        XCTAssertEqual(result.finanskostnader.totalOre, 2_000)
        XCTAssertTrue(result.andreDriftskostnader.rows.contains { $0.accountCode == "7798" && $0.nettoBevegelseOre == 3_800 })
        XCTAssertTrue(ReportingEngine.generateBalanserapport(state: state, year: 2026).isBalanced)
        let xml = SAFTExporter.export(state: state, year: 2026)
        XCTAssertTrue(xml.contains("<AccountID>8155</AccountID>"))
        XCTAssertTrue(xml.contains("<AccountID>7798</AccountID>"))
        let preview = try SAFTImportPreview.read(Data(xml.utf8))
        XCTAssertEqual(preview.unbalancedTransactionCount, 0)
        XCTAssertTrue(state.journal.filter { $0.source == .supplementaryClaim }.allSatisfy { $0.vat.isEmpty })
        try LedgerEngine.validate(state)
    }

    func testExistingBankEntryMustBeMatchedInsteadOfDuplicated() throws {
        var state = LedgerState()
        let original = try purchase(&state)
        let payment = try PurchaseEngine.recordPayment(purchaseID: original.id, on: "2026-10-25", amountOre: 50_000, account: "1920", in: &state)
        let bank = CompanyBankAccount(name: "DNB", accountNumber: "12345678903", accountCode: "1920")
        state.company.bankAccounts = [bank]
        let line = BankStatementLine(date: "2026-10-25", description: "Partial", amountOre: -50_000)
        let statement = BankStatement(account: "1920", bankAccountID: bank.id, fileName: "bank.csv", lines: [line])
        try state.addBankStatement(statement)
        let count = state.journal.count
        XCTAssertThrowsError(try state.recordPurchasePaymentFromBankStatement(statementID: statement.id, lineID: line.id, purchaseID: original.id))
        try state.matchBankLine(statementID: statement.id, lineID: line.id, journalID: payment.journalID)
        XCTAssertEqual(state.journal.count, count)
    }

    func testOldLedgerAndPaymentDecodeWithoutClaimFields() throws {
        let state = LedgerState()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        object.removeValue(forKey: "supplementaryClaims")
        let decoded = try JSONDecoder().decode(LedgerState.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(decoded.supplementaryClaims.isEmpty)
        let payment = Payment(id: UUID(), invoiceID: UUID(), date: "2026-10-01", amountOre: 1, account: "1920", journalID: UUID())
        var encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(payment)) as? [String: Any])
        encoded.removeValue(forKey: "claimAllocations")
        XCTAssertTrue(try JSONDecoder().decode(Payment.self, from: JSONSerialization.data(withJSONObject: encoded)).claimAllocations.isEmpty)
    }

    func testCollectionServiceNeedsSeparateTreatmentAndOwnCollectionNeedsPriorNotice() throws {
        var purchaseState = LedgerState()
        let original = try purchase(&purchaseState)
        let unchanged = purchaseState
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .supplierCollectionCost, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 5_000,
            reference: "SERVICE", basis: "Inkassotjeneste med MVA", attachmentPaths: ["Bilag/service.pdf"],
            state: &purchaseState))
        XCTAssertEqual(purchaseState, unchanged)
        _ = try SupplementaryClaimEngine.issue(side: .purchase, obligationID: original.id,
            kind: .supplierCollectionCost, on: "2026-10-25", dueOn: "2026-11-08", amountOre: 5_000,
            reference: "SALAER", basis: "Lovlig inkassosalær", attachmentPaths: ["Bilag/salaer.pdf"],
            statutoryCollectionCostConfirmed: true, state: &purchaseState)
        try LedgerEngine.validate(purchaseState)

        var salesState = try preparedLedger()
        let draft = try draftInvoice(state: &salesState, date: "2026-09-01")
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-09-01", state: &salesState)
        XCTAssertThrowsError(try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .ownCollectionFee, on: "2026-10-10", dueOn: "2026-10-24", amountOre: 11_300,
            reference: "INK", basis: "Betalingsoppfordring", attachmentPaths: ["Bilag/ink.pdf"],
            collectionNoticeDate: "2026-10-01", state: &salesState))
        _ = try SupplementaryClaimEngine.issue(side: .sale, obligationID: invoice.id,
            kind: .ownCollectionFee, on: "2026-10-16", dueOn: "2026-10-30", amountOre: 11_300,
            reference: "INK", basis: "Betalingsoppfordring", attachmentPaths: ["Bilag/ink.pdf"],
            collectionNoticeDate: "2026-10-01", state: &salesState)
        try LedgerEngine.validate(salesState)
    }
}
