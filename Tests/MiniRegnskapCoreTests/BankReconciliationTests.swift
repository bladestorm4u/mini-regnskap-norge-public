import XCTest
@testable import MiniRegnskapCore

final class BankReconciliationTests: XCTestCase {
    func testRequiresBankAndBookBalancesBeforeShowingReconciled() throws {
        var state=LedgerState()
        let bank = CompanyBankAccount(name: "Test Bank", accountNumber: "12345678903", accountCode: "1920")
        state.company.bankAccounts = [bank]
        let entry=JournalEntry(number:1,date:"2026-10-23",memo:"Deposit",postings:[Posting(account:"1920",amountOre:10000),Posting(account:"2055",amountOre:-10000)])
        state.journal=[entry]
        let line=BankStatementLine(date:"2026-10-23",description:"Deposit",amountOre:10000)
        let statement=BankStatement(account:"1920",bankAccountID: bank.id,fileName:"bank.csv",lines:[line],periodStart:"2026-10-01",periodEnd:"2026-10-23",openingBalanceOre:0,closingBalanceOre:10000)
        try state.addBankStatement(statement)
        XCTAssertFalse(BankReconciliation.isReconciled(statement,state:state))
        try state.matchBankLine(statementID:statement.id,lineID:line.id,journalID:entry.id)
        XCTAssertTrue(BankReconciliation.isReconciled(state.bankStatements[0],state:state))
        // Later movements cannot change the amount confirmed through the statement date.
        state.journal.append(JournalEntry(number:2,date:"2026-11-01",memo:"Later",postings:[Posting(account:"1920",amountOre:2000),Posting(account:"2055",amountOre:-2000)]))
        XCTAssertTrue(BankReconciliation.isReconciled(state.bankStatements[0],state:state))
        XCTAssertEqual(state.bankStatements[0].closingBalanceOre,10000)
        let noBalances=BankStatement(account:"1920",fileName:"old.csv",lines:[line],matches:[BankMatch(statementLineID:line.id,journalID:entry.id)])
        XCTAssertFalse(BankReconciliation.isReconciled(noBalances,state:state))
        let mismatch=BankStatement(account:"1920",fileName:"wrong-balance.csv",lines:[line],matches:[BankMatch(statementLineID:line.id,journalID:entry.id)],openingBalanceOre:500,closingBalanceOre:10500)
        var isolated=state;isolated.bankStatements=[]
        XCTAssertFalse(BankReconciliation.isReconciled(mismatch,state:isolated))
        let encoded=try JSONEncoder().encode(state.bankStatements[0])
        XCTAssertEqual(try JSONDecoder().decode(BankStatement.self,from:encoded),state.bankStatements[0])
    }
    func testRejectsDuplicateCSVWithFreshRowIDsAndCrossStatementMatches() throws {
        var state=LedgerState()
        let bank = CompanyBankAccount(name: "Test Bank", accountNumber: "12345678903", accountCode: "1920")
        state.company.bankAccounts = [bank]
        let entry=JournalEntry(number:1,date:"2026-10-23",memo:"Deposit",postings:[Posting(account:"1920",amountOre:10000),Posting(account:"2055",amountOre:-10000)])
        state.journal=[entry]
        let csv=Data("Dato;Beløp;Beskrivelse\n23.10.2026;100,00;Deposit".utf8)
        let first=BankStatement(account:"1920",bankAccountID: bank.id,fileName:"bank.csv",lines:try BankReconciliation.readCSV(csv))
        try state.addBankStatement(first)
        let duplicate=BankStatement(account:"1920",fileName:"renamed.csv",lines:try BankReconciliation.readCSV(csv))
        XCTAssertThrowsError(try state.addBankStatement(duplicate))
        try state.matchBankLine(statementID:first.id,lineID:first.lines[0].id,journalID:entry.id)
        let overlap=BankStatement(account:"1920",fileName:"overlap.csv",lines:[BankStatementLine(date:"2026-10-23",description:"Overlapping line",amountOre:10000)])
        try state.addBankStatement(overlap)
        let before=state
        XCTAssertThrowsError(try state.matchBankLine(statementID:overlap.id,lineID:overlap.lines[0].id,journalID:entry.id))
        XCTAssertEqual(state,before)
        XCTAssertTrue(BankReconciliation.suggestions(for:overlap.lines[0],account:"1920",state:state).isEmpty)
    }
    func testRejectsInvalidCSVAmountsDatesAndInconsistentBankBalances() throws {
        for row in ["31.02.2026;100,00","23.10.2026;12abc","23.10.2026;1,234"] {
            XCTAssertThrowsError(try BankReconciliation.readCSV(Data(("Dato;Beløp\n"+row).utf8)),row)
        }
        let statement=BankStatement(account:"1920",fileName:"bad.csv",lines:[BankStatementLine(date:"2026-10-23",description:"Deposit",amountOre:10000)],openingBalanceOre:0,closingBalanceOre:20000)
        XCTAssertThrowsError(try BankReconciliation.validate(statement,state:LedgerState()))
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(statement)) as? [String:Any])
        for key in ["periodStart","periodEnd","openingBalanceOre","closingBalanceOre"] {json.removeValue(forKey:key)}
        let old=try JSONDecoder().decode(BankStatement.self,from:JSONSerialization.data(withJSONObject:json))
        XCTAssertNil(old.openingBalanceOre)
        XCTAssertEqual(old.start,"2026-10-23")
    }
    func testReadsNorwegianSemicolonCSVAndSignedAmounts() throws {
        let csv = "Dato;Beskrivelse;Beløp;Referanse\n22.10.2026;Vippsoppgjør;1.234,50;V123\n23.10.2026;ChatGPT;-20,00;USD"
        let rows = try BankReconciliation.readCSV(Data(csv.utf8))
        XCTAssertEqual(rows.map(\.date), ["2026-10-22", "2026-10-23"])
        XCTAssertEqual(rows.map(\.amountOre), [123_450, -2_000])
        XCTAssertEqual(rows[0].reference, "V123")
    }

    func testRequiresRecognizableDateAndAmountHeaders() {
        XCTAssertThrowsError(try BankReconciliation.readCSV(Data("Dato;Tekst\n22.10.2026;Salg".utf8)))
    }

    func testSuggestsOnlySameDateAndExactBankAccountAmount() throws {
        var state = LedgerState()
        state.journal = [
            JournalEntry(number: 1, date: "2026-10-22", memo: "Vipps", postings: [Posting(account: "1920", amountOre: 12_300), Posting(account: "3000", amountOre: -12_300)]),
            JournalEntry(number: 2, date: "2026-10-21", memo: "Yesterday", postings: [Posting(account: "1920", amountOre: 12_300)]),
            JournalEntry(number: 3, date: "2026-10-22", memo: "Other amount", postings: [Posting(account: "1920", amountOre: 12_301)])
        ]
        let line = BankStatementLine(date: "2026-10-22", description: "Vipps", amountOre: 12_300)
        XCTAssertEqual(BankReconciliation.suggestions(for: line, account: "1920", state: state).map(\.voucherNumber), [1])
    }

    func testPaymentFromStatementUsesBankDateAndMatchesInOneLedgerChange() throws {
        var (state, statementID, lineID, purchaseID) = try stateWithOpenPurchase(bankAmount: 12_300)

        let payment = try state.recordPurchasePaymentFromBankStatement(
            statementID: statementID, lineID: lineID, purchaseID: purchaseID)

        XCTAssertEqual(payment.date, "2026-10-15")
        XCTAssertEqual(payment.account, "1920")
        XCTAssertEqual(payment.amountOre, 12_300)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchaseID, in: state), 0)
        let statement = try XCTUnwrap(state.bankStatements.first { $0.id == statementID })
        XCTAssertEqual(statement.matches.map(\.statementLineID), [lineID])
        XCTAssertEqual(statement.matches.map(\.journalID), [payment.journalID])
        XCTAssertTrue(BankReconciliation.isComplete(statement, state: state))
    }

    func testPartialStatementPaymentCannotBeRecordedTwice() throws {
        var (state, statementID, lineID, purchaseID) = try stateWithOpenPurchase(bankAmount: 4_000)

        let payment = try state.recordPurchasePaymentFromBankStatement(
            statementID: statementID, lineID: lineID, purchaseID: purchaseID)

        XCTAssertEqual(payment.date, "2026-10-15")
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchaseID, in: state), 8_300)
        XCTAssertThrowsError(try state.recordPurchasePaymentFromBankStatement(
            statementID: statementID, lineID: lineID, purchaseID: purchaseID))
        XCTAssertEqual(state.purchasePayments.filter { $0.purchaseID == purchaseID }.count, 1)
        XCTAssertEqual(state.bankStatements.first { $0.id == statementID }?.matches.count, 1)
    }

    private func stateWithOpenPurchase(bankAmount: Int64) throws -> (LedgerState, UUID, UUID, UUID) {
        var state = LedgerState()
        let bank = CompanyBankAccount(name: "Test Bank", accountNumber: "12345678903", accountCode: "1920")
        state.company.bankAccounts = [bank]
        let purchaseID = UUID()
        let originalJournalID = UUID()
        var purchaseLine = PurchaseLine()
        purchaseLine.description = "Office supplies"
        purchaseLine.expenseAccount = "4000"
        purchaseLine.grossOre = 12_300
        let purchase = PurchaseRecord(id: purchaseID, supplierName: "Example Supplier",
            supplierOrganizationNumber: "", invoiceNumber: "INV-42", invoiceDate: "2026-10-01",
            dueDate: "2026-11-01", isCashPurchase: false, lines: [purchaseLine],
            attachmentPaths: ["Bilag/example.pdf"], journalID: originalJournalID)
        state.purchases = [purchase]
        state.journal = [JournalEntry(id: originalJournalID, number: 1, date: "2026-10-01",
            memo: "Purchase from Example Supplier", reference: "INV-42",
            postings: [Posting(account: "4000", amountOre: 12_300), Posting(account: "2400", amountOre: -12_300)],
            attachmentPaths: ["Bilag/example.pdf"], source: .purchase, sourceID: purchaseID)]
        state.nextVoucherNumber = 2

        let line = BankStatementLine(date: "2026-10-15", description: "Example Supplier",
            amountOre: -bankAmount, reference: "BANK-42")
        let statement = BankStatement(account: "1920", bankAccountID: bank.id, fileName: "statement.csv", lines: [line])
        try state.addBankStatement(statement)
        return (state, statement.id, line.id, purchaseID)
    }
}
