import XCTest
@testable import MiniRegnskapCore

/// Round 4, R4-A.4 (owner repayment balance validation) and R4-A.5
/// (inventory model consistency). Work's Round 3 retest proved both AS
/// repayment templates accepted 100 kr against a zero balance, and that
/// a capitalized inventory flow could be adjusted through the direct
/// expense account 4300 with no model check. All fixtures synthetic.
final class Round4RemediationTests: XCTestCase {

    private func postGuided(_ state: inout LedgerState, template: String, kind: LedgerEngine.GuidedFreeEntryContext.Kind = .bank,
                            bank: String? = nil, asset: String? = nil, change: String? = nil, counted: Int64? = nil,
                            date: String, postings: [Posting]) throws {
        let guided = LedgerEngine.GuidedFreeEntryContext(kind: kind, templateID: template,
            bankAccount: bank, assetAccount: asset, changeAccount: change, countedOre: counted)
        try LedgerEngine.validateGuidedFreeEntry(guided, date: date, postings: postings, state: state)
        _ = try LedgerEngine.postFreeEntry(date: date, memo: "Synthetic guided", postings: postings, state: &state)
    }

    private func validate(_ state: LedgerState, template: String, bank: String? = nil,
                          date: String, postings: [Posting]) throws {
        try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: template, bankAccount: bank),
            date: date, postings: postings, state: state)
    }

    // MARK: - R4-A.4 owner repayment caps

    func testR4ZeroBalanceOwnerLoanRepaymentIsRejected() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany
        // Work's exact observation: zero 2915 balance, D2915/K1920 100 kr.
        XCTAssertThrowsError(try validate(state, template: "as-tilbakebetaling-eierlaan", bank: "1920",
            date: "2026-06-01",
            postings: [Posting(account: "2915", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)]))
        // Zero 1574 balance, D1920/K1574 100 kr.
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-06-02",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "1574", amountOre: -10_000)]))
    }

    func testR4OwnerLoanRepaymentCappedAtOutstandingBalance() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany
        // Owner lends the company 500 kr: D1920 / K2915.
        try postGuided(&state, template: "as-laan-fra-eier", bank: "1920", date: "2026-06-01",
            postings: [Posting(account: "1920", amountOre: 50_000), Posting(account: "2915", amountOre: -50_000)])
        // Partial repayment of 100 kr is valid.
        XCTAssertNoThrow(try validate(state, template: "as-tilbakebetaling-eierlaan", bank: "1920",
            date: "2026-06-10",
            postings: [Posting(account: "2915", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)]))
        // Repayment above the outstanding 500 kr is rejected.
        XCTAssertThrowsError(try validate(state, template: "as-tilbakebetaling-eierlaan", bank: "1920",
            date: "2026-06-10",
            postings: [Posting(account: "2915", amountOre: 50_001), Posting(account: "1920", amountOre: -50_001)]))
        // Backdated before the loan existed: no eligible balance at that date.
        XCTAssertThrowsError(try validate(state, template: "as-tilbakebetaling-eierlaan", bank: "1920",
            date: "2026-05-15",
            postings: [Posting(account: "2915", amountOre: 10_000), Posting(account: "1920", amountOre: -10_000)]))
        // Full repayment posts, and a repeated repayment is then rejected.
        try postGuided(&state, template: "as-tilbakebetaling-eierlaan", bank: "1920", date: "2026-06-10",
            postings: [Posting(account: "2915", amountOre: 50_000), Posting(account: "1920", amountOre: -50_000)])
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "2915", date: "2026-06-10", state: state), 0)
        XCTAssertThrowsError(try validate(state, template: "as-tilbakebetaling-eierlaan", bank: "1920",
            date: "2026-06-11",
            postings: [Posting(account: "2915", amountOre: 1_000), Posting(account: "1920", amountOre: -1_000)]))
    }

    func testR4ShareholderRepaymentCappedAtReceivable() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany
        // Shareholder charges 300 kr privately on the company card: D1574 / K1920.
        try postGuided(&state, template: "as-privat-firmakort-aksjonaer", bank: "1920", date: "2026-06-01",
            postings: [Posting(account: "1574", amountOre: 30_000), Posting(account: "1920", amountOre: -30_000)])
        XCTAssertNoThrow(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-06-05",
            postings: [Posting(account: "1920", amountOre: 30_000), Posting(account: "1574", amountOre: -30_000)]))
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-06-05",
            postings: [Posting(account: "1920", amountOre: 30_001), Posting(account: "1574", amountOre: -30_001)]))
    }

    func testR4EnkWithdrawalRepaymentCappedAtWithdrawals() throws {
        var state = try preparedLedger()
        // Zero withdrawals: repayment against 2060 is rejected.
        XCTAssertThrowsError(try validate(state, template: "enk-privat-tilbakebetaling", bank: "1920",
            date: "2026-06-01",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "2060", amountOre: -10_000)]))
        // Owner withdraws 200 kr: D2060 / K1920.
        try postGuided(&state, template: "enk-privatuttak", bank: "1920", date: "2026-06-01",
            postings: [Posting(account: "2060", amountOre: 20_000), Posting(account: "1920", amountOre: -20_000)])
        XCTAssertNoThrow(try validate(state, template: "enk-privat-tilbakebetaling", bank: "1920",
            date: "2026-06-03",
            postings: [Posting(account: "1920", amountOre: 20_000), Posting(account: "2060", amountOre: -20_000)]))
        XCTAssertThrowsError(try validate(state, template: "enk-privat-tilbakebetaling", bank: "1920",
            date: "2026-06-03",
            postings: [Posting(account: "1920", amountOre: 20_001), Posting(account: "2060", amountOre: -20_001)]))
        // The 2055 contribution variant is an equity settlement, not a
        // balance repayment, and is not capped by this rule.
        XCTAssertNoThrow(try validate(state, template: "enk-privat-tilbakebetaling", bank: "1920",
            date: "2026-06-03",
            postings: [Posting(account: "1920", amountOre: 20_001), Posting(account: "2055", amountOre: -20_001)]))
    }

    // MARK: - R4-A.5 inventory model consistency

    private func validateInventory(_ state: LedgerState, template: String = "inventory-resale",
                                     asset: String, change: String, counted: Int64,
                                     date: String = "2026-12-31", postings: [Posting]) throws {
        try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .inventory, templateID: template, assetAccount: asset, changeAccount: change, countedOre: counted),
            date: date, postings: postings, state: state)
    }

    func testR4CapitalizedInventoryRejectsDirectExpenseChangeAccount() throws {
        var state = try preparedLedger()
        // Capitalized model: goods bought onto the stock account.
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic capitalized goods",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "1920", amountOre: -3_000_000)], state: &state)
        // Work's probe: D4300/K1461 against a capitalized flow must fail.
        XCTAssertThrowsError(try validateInventory(state, asset: "1461", change: "4300", counted: 2_200_000,
            postings: [Posting(account: "4300", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        // The consumption account of the same model remains valid.
        XCTAssertNoThrow(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
    }

    func testR4DirectExpenseInventoryRejectsConsumptionChangeAccount() throws {
        var state = try preparedLedger()
        // Stock exists without purchase evidence (equity-funded opening),
        // while purchases are expensed directly to 4300.
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic opening stock",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "2050", amountOre: -3_000_000)], state: &state)
        _ = try LedgerEngine.postFreeEntry(date: "2026-02-01", memo: "Synthetic direct purchase",
            postings: [Posting(account: "4300", amountOre: 500_000), Posting(account: "1920", amountOre: -500_000)], state: &state)
        XCTAssertThrowsError(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        XCTAssertNoThrow(try validateInventory(state, asset: "1461", change: "4300", counted: 2_200_000,
            postings: [Posting(account: "4300", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
    }

    func testR4MixedInventoryHistoryFailsClosed() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic capitalized goods",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "1920", amountOre: -3_000_000)], state: &state)
        _ = try LedgerEngine.postFreeEntry(date: "2026-02-01", memo: "Synthetic direct purchase",
            postings: [Posting(account: "4300", amountOre: 500_000), Posting(account: "1920", amountOre: -500_000)], state: &state)
        // Both models already appear in the ledger: neither change
        // account may be silently treated as approved.
        XCTAssertThrowsError(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        XCTAssertThrowsError(try validateInventory(state, asset: "1461", change: "4300", counted: 2_200_000,
            postings: [Posting(account: "4300", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
    }

    func testR4InventoryWithoutPurchaseEvidenceKeepsBothModelsAvailable() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic opening stock",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "2050", amountOre: -3_000_000)], state: &state)
        // Historical valuation is preserved untouched; with no purchase
        // evidence either way, no model is contradicted.
        XCTAssertNoThrow(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        XCTAssertNoThrow(try validateInventory(state, asset: "1461", change: "4300", counted: 2_200_000,
            postings: [Posting(account: "4300", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1461", date: "2026-12-31", state: state), 3_000_000)
    }

    func testR4RawMaterialsModelIsCheckedToo() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic capitalized raw materials",
            postings: [Posting(account: "1401", amountOre: 1_000_000), Posting(account: "1920", amountOre: -1_000_000)], state: &state)
        XCTAssertThrowsError(try validateInventory(state, template: "inventory-raw-materials", asset: "1401", change: "4000", counted: 400_000,
            postings: [Posting(account: "4000", amountOre: 600_000), Posting(account: "1401", amountOre: -600_000)]))
        XCTAssertNoThrow(try validateInventory(state, template: "inventory-raw-materials", asset: "1401", change: "4090", counted: 400_000,
            postings: [Posting(account: "4090", amountOre: 600_000), Posting(account: "1401", amountOre: -600_000)]))
    }

    // MARK: - Round 5 additions (R4-A.4 / R4-A.5 acceptance lists)

    func testR5RepaymentValidationSurvivesReload() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany
        try postGuided(&state, template: "as-laan-fra-eier", bank: "1920", date: "2026-06-01",
            postings: [Posting(account: "1920", amountOre: 50_000), Posting(account: "2915", amountOre: -50_000)])
        try postGuided(&state, template: "as-tilbakebetaling-eierlaan", bank: "1920", date: "2026-06-10",
            postings: [Posting(account: "2915", amountOre: 50_000), Posting(account: "1920", amountOre: -50_000)])
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        try LedgerEngine.validate(reloaded)
        // After reload the loan is still fully repaid: a duplicate
        // repayment is still rejected against the reloaded balances.
        XCTAssertThrowsError(try validate(reloaded, template: "as-tilbakebetaling-eierlaan", bank: "1920",
            date: "2026-06-11",
            postings: [Posting(account: "2915", amountOre: 1_000), Posting(account: "1920", amountOre: -1_000)]))
    }

    func testR5InventoryEvidenceIncludesSupplierCreditPurchases() throws {
        var state = try preparedLedger()
        // Capitalized purchase on supplier credit (credit leg on 2400)
        // is purchase evidence for the capitalized model too.
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic goods on credit",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "2400", amountOre: -3_000_000)], state: &state)
        XCTAssertThrowsError(try validateInventory(state, asset: "1461", change: "4300", counted: 2_200_000,
            postings: [Posting(account: "4300", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        XCTAssertNoThrow(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
    }

    func testR5BackdatedInventoryAdjustmentUsesEvidenceAsOfItsDate() throws {
        var state = try preparedLedger()
        _ = try LedgerEngine.postFreeEntry(date: "2026-01-02", memo: "Synthetic capitalized goods",
            postings: [Posting(account: "1461", amountOre: 3_000_000), Posting(account: "1920", amountOre: -3_000_000)], state: &state)
        // An adjustment dated BEFORE the later direct purchase is
        // judged only on evidence effective at its own date: at
        // 2026-01-31 the ledger shows the capitalized model only.
        XCTAssertNoThrow(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            date: "2026-01-31",
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        _ = try LedgerEngine.postFreeEntry(date: "2026-02-01", memo: "Synthetic direct purchase",
            postings: [Posting(account: "4300", amountOre: 500_000), Posting(account: "1920", amountOre: -500_000)], state: &state)
        // From February on, the history is mixed and fails closed.
        XCTAssertThrowsError(try validateInventory(state, asset: "1461", change: "4390", counted: 2_200_000,
            postings: [Posting(account: "4390", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
        // The model verdict survives a persistence round trip.
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        try LedgerEngine.validate(reloaded)
        XCTAssertThrowsError(try validateInventory(reloaded, asset: "1461", change: "4300", counted: 2_200_000,
            postings: [Posting(account: "4300", amountOre: 800_000), Posting(account: "1461", amountOre: -800_000)]))
    }
}

/// Round 6 additions completing the R4-A.4 acceptance list Work kept
/// open: the 1570 counter-account variant of the shareholder
/// templates, backdated repayments on 1574 and ENK 2060, and
/// duplicate repayment attempts after a posted repayment (not just
/// validation against a hypothetical one). All fixtures synthetic.
final class Round6R4ATests: XCTestCase {

    private func postGuided(_ state: inout LedgerState, template: String, bank: String? = nil,
                            date: String, postings: [Posting]) throws {
        let guided = LedgerEngine.GuidedFreeEntryContext(kind: .bank, templateID: template, bankAccount: bank)
        try LedgerEngine.validateGuidedFreeEntry(guided, date: date, postings: postings, state: state)
        _ = try LedgerEngine.postFreeEntry(date: date, memo: "Synthetic guided", postings: postings, state: &state)
    }

    private func validate(_ state: LedgerState, template: String, bank: String? = nil,
                          date: String, postings: [Posting]) throws {
        try LedgerEngine.validateGuidedFreeEntry(
            .init(kind: .bank, templateID: template, bankAccount: bank),
            date: date, postings: postings, state: state)
    }

    /// 1570 is the second counter account of the shareholder
    /// templates (LedgerEngine's spec lists 1574 and 1570): the same
    /// cap, backdate and duplicate rules must hold for it.
    func testR6OwnerReceivable1570RepaymentCapsBackdateAndDuplicate() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany
        // Zero balance on 1570: repayment rejected.
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-06-02",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "1570", amountOre: -10_000)]))
        // Owner charges 300 kr on the company card against 1570.
        try postGuided(&state, template: "as-privat-firmakort-aksjonaer", bank: "1920", date: "2026-06-01",
            postings: [Posting(account: "1570", amountOre: 30_000), Posting(account: "1920", amountOre: -30_000)])
        // Backdated before the charge existed: rejected.
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-05-20",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "1570", amountOre: -10_000)]))
        // Post the full repayment; a duplicate attempt is rejected.
        try postGuided(&state, template: "as-aksjonaer-tilbakebetaling", bank: "1920", date: "2026-06-05",
            postings: [Posting(account: "1920", amountOre: 30_000), Posting(account: "1570", amountOre: -30_000)])
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1570", date: "2026-06-05", state: state), 0)
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-06-06",
            postings: [Posting(account: "1920", amountOre: 1_000), Posting(account: "1570", amountOre: -1_000)]))
        try LedgerEngine.validate(state)
    }

    /// 1574: a repayment dated before the private charge is rejected,
    /// and after the repayment is actually posted the same repayment
    /// cannot be posted twice.
    func testR6Shareholder1574BackdatedAndDuplicateRepayment() throws {
        var state = try preparedLedger()
        state.company.businessForm = .asCompany
        try postGuided(&state, template: "as-privat-firmakort-aksjonaer", bank: "1920", date: "2026-06-01",
            postings: [Posting(account: "1574", amountOre: 30_000), Posting(account: "1920", amountOre: -30_000)])
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-05-20",
            postings: [Posting(account: "1920", amountOre: 10_000), Posting(account: "1574", amountOre: -10_000)]))
        try postGuided(&state, template: "as-aksjonaer-tilbakebetaling", bank: "1920", date: "2026-06-05",
            postings: [Posting(account: "1920", amountOre: 30_000), Posting(account: "1574", amountOre: -30_000)])
        XCTAssertThrowsError(try validate(state, template: "as-aksjonaer-tilbakebetaling", bank: "1920",
            date: "2026-06-05",
            postings: [Posting(account: "1920", amountOre: 30_000), Posting(account: "1574", amountOre: -30_000)]))
        // Balances reconcile after the single valid repayment + reload.
        let reloaded = try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1574", date: "2026-06-05", state: reloaded), 0)
        XCTAssertEqual(LedgerEngine.bookedBalanceOre(account: "1920", date: "2026-06-05", state: reloaded), 0)
    }

    /// ENK 2060: a repayment backdated before the withdrawal it is
    /// meant to settle is rejected (the R4 suite covered the same-day
    /// and excess cases; the backdate case was still open).
    func testR6Enk2060BackdatedRepaymentIsRejected() throws {
        var state = try preparedLedger()
        try postGuided(&state, template: "enk-privatuttak", bank: "1920", date: "2026-06-10",
            postings: [Posting(account: "2060", amountOre: 20_000), Posting(account: "1920", amountOre: -20_000)])
        XCTAssertThrowsError(try validate(state, template: "enk-privat-tilbakebetaling", bank: "1920",
            date: "2026-06-01",
            postings: [Posting(account: "1920", amountOre: 20_000), Posting(account: "2060", amountOre: -20_000)]))
        XCTAssertNoThrow(try validate(state, template: "enk-privat-tilbakebetaling", bank: "1920",
            date: "2026-06-10",
            postings: [Posting(account: "1920", amountOre: 20_000), Posting(account: "2060", amountOre: -20_000)]))
    }
}
