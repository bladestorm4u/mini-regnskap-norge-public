import XCTest
@testable import MiniRegnskapCore

final class ReportingEngineTests: XCTestCase {
    private func setupSampleState() throws -> LedgerState {
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)

        // 1. Inngående balanse pr 01.01.2026: 50 000 kr i bank (Debet), 50 000 kr egenkapital (Kredit)
        state.openingBalances = [
            OpeningBalanceLine(account: "1920", amountOre: 5_000_000, date: "2026-01-01", source: "SAF-T"),
            OpeningBalanceLine(account: "2050", amountOre: -5_000_000, date: "2026-01-01", source: "SAF-T")
        ]

        // 2. Giao dịch năm 2026:
        // Bilag 1: Salg 10 000 kr kontant til bank (Debet 1920 / Kredit 3000)
        try LedgerEngine.postFreeEntry(
            date: "2026-03-15",
            memo: "Kontantsalg",
            postings: [
                Posting(account: "1920", amountOre: 1_000_000),
                Posting(account: "3000", amountOre: -1_000_000)
            ],
            state: &state
        )

        // Bilag 2: Varekjøp 4 000 kr betalt fra bank (Debet 4000 / Kredit 1920)
        try LedgerEngine.postFreeEntry(
            date: "2026-04-20",
            memo: "Varekjøp",
            postings: [
                Posting(account: "4000", amountOre: 400_000),
                Posting(account: "1920", amountOre: -400_000)
            ],
            state: &state
        )

        // Bilag 3: Bankgebyr 150 kr (Debet 7770 / Kredit 1920)
        try LedgerEngine.postFreeEntry(
            date: "2026-05-31",
            memo: "Månedlig bankgebyr",
            postings: [
                Posting(account: "7770", amountOre: 15_000),
                Posting(account: "1920", amountOre: -15_000)
            ],
            state: &state
        )

        return state
    }

    func testSaldobalanseCombinesOpeningBalanceAndPeriodMovements() throws {
        let state = try setupSampleState()
        let report = ReportingEngine.generateSaldobalanse(state: state, year: 2026)

        XCTAssertTrue(report.isBalanced, "Saldobalanse må være i balanse")

        // 1920 Bank: 50 000 inngående + (10 000 - 4 000 - 150) = 55 850 kr
        let bankRow = try XCTUnwrap(report.rows.first { $0.accountCode == "1920" })
        XCTAssertEqual(bankRow.inngaendeBalanseOre, 5_000_000)
        XCTAssertEqual(bankRow.debetBevegelseOre, 1_000_000)
        XCTAssertEqual(bankRow.kreditBevegelseOre, 415_000)
        XCTAssertEqual(bankRow.nettoBevegelseOre, 585_000)
        XCTAssertEqual(bankRow.utgaendeBalanseOre, 5_585_000)

        // 2050 Egenkapital: -50 000 inngående + 0 bevegelse = -50 000 kr
        let equityRow = try XCTUnwrap(report.rows.first { $0.accountCode == "2050" })
        XCTAssertEqual(equityRow.inngaendeBalanseOre, -5_000_000)
        XCTAssertEqual(equityRow.nettoBevegelseOre, 0)
        XCTAssertEqual(equityRow.utgaendeBalanseOre, -5_000_000)

        // 3000 Salgsinntekt: Inngående må være 0 på resultatkonti
        let salesRow = try XCTUnwrap(report.rows.first { $0.accountCode == "3000" })
        XCTAssertEqual(salesRow.inngaendeBalanseOre, 0)
        XCTAssertEqual(salesRow.kreditBevegelseOre, 1_000_000)
        XCTAssertEqual(salesRow.utgaendeBalanseOre, -1_000_000)

        // 4000 Varekostnad: Inngående 0, debet 4 000 kr
        let cogsRow = try XCTUnwrap(report.rows.first { $0.accountCode == "4000" })
        XCTAssertEqual(cogsRow.inngaendeBalanseOre, 0)
        XCTAssertEqual(cogsRow.debetBevegelseOre, 400_000)
        XCTAssertEqual(cogsRow.utgaendeBalanseOre, 400_000)
    }

    func testResultatregnskapGroupsAndComputesNetProfit() throws {
        let state = try setupSampleState()
        let pnl = ReportingEngine.generateResultatregnskap(state: state, year: 2026)

        // Salgsinntekt 10 000 kr
        XCTAssertEqual(pnl.driftsinntekter.totalOre, 1_000_000)
        // Varekostnad 4 000 kr
        XCTAssertEqual(pnl.varekostnad.totalOre, 400_000)
        // Andre driftskostnader (7770 Gebyr) 150 kr
        XCTAssertEqual(pnl.andreDriftskostnader.totalOre, 15_000)
        // Sum driftskostnader 4 150 kr
        XCTAssertEqual(pnl.sumDriftskostnaderOre, 415_000)
        // Driftsresultat / Årsresultat = 10 000 - 4 150 = 5 850 kr
        XCTAssertEqual(pnl.driftsresultatOre, 585_000)
        XCTAssertEqual(pnl.aarsresultatOre, 585_000)
    }

    func testBalanserapportEquationsAssetsEqualEquityPlusLiabilities() throws {
        let state = try setupSampleState()
        let balance = ReportingEngine.generateBalanserapport(state: state, year: 2026)

        // Eiendeler: Bank 55 850 kr
        XCTAssertEqual(balance.sumEiendelerOre, 5_585_000)

        // Egenkapital: 50 000 kr inngående + 5 850 kr årsresultat = 55 850 kr
        XCTAssertEqual(balance.totalEgenkapitalOre, 5_585_000)
        XCTAssertEqual(balance.sumGjeldOre, 0)
        XCTAssertEqual(balance.sumEgenkapitalGjeldOre, 5_585_000)

        XCTAssertTrue(balance.isBalanced, "Eiendeler må være nøyaktig lik Egenkapital + Gjeld")
    }

    func testHovedbokTracksRunningBalancesAccurately() throws {
        let state = try setupSampleState()
        let hovedbok = ReportingEngine.generateHovedbok(state: state, year: 2026, accountCode: "1920")

        let bankAccount = try XCTUnwrap(hovedbok.accounts.first)
        XCTAssertEqual(bankAccount.accountCode, "1920")
        XCTAssertEqual(bankAccount.inngaendeBalanseOre, 5_000_000)
        XCTAssertEqual(bankAccount.lines.count, 3)

        // Linje 1: +10 000 kr -> Saldo 60 000 kr
        XCTAssertEqual(bankAccount.lines[0].debetOre, 1_000_000)
        XCTAssertEqual(bankAccount.lines[0].runningBalanceOre, 6_000_000)

        // Linje 2: -4 000 kr -> Saldo 56 000 kr
        XCTAssertEqual(bankAccount.lines[1].kreditOre, 400_000)
        XCTAssertEqual(bankAccount.lines[1].runningBalanceOre, 5_600_000)

        // Linje 3: -150 kr -> Saldo 55 850 kr
        XCTAssertEqual(bankAccount.lines[2].kreditOre, 15_000)
        XCTAssertEqual(bankAccount.lines[2].runningBalanceOre, 5_585_000)

        XCTAssertEqual(bankAccount.utgaendeBalanseOre, 5_585_000)
    }

    func testOtherClassEightAccountsRemainVisibleAndBalanceReconciles() throws {
        var state = try setupSampleState()
        state.accounts.append(Account(code: "8400", name: "Ekstraordinær inntekt", category: .income))
        try LedgerEngine.postFreeEntry(
            date: "2026-06-01", memo: "Annen resultatinntekt",
            postings: [Posting(account: "1920", amountOre: 12_345), Posting(account: "8400", amountOre: -12_345)],
            state: &state
        )
        try LedgerEngine.postFreeEntry(
            date: "2026-06-02", memo: "Resultatdisponering",
            postings: [Posting(account: "8900", amountOre: 5_000), Posting(account: "2050", amountOre: -5_000)],
            state: &state
        )

        let result = ReportingEngine.generateResultatregnskap(state: state, year: 2026)
        XCTAssertEqual(Set(result.ovrigeResultatposter.rows.map(\.accountCode)), ["8400", "8900"])
        XCTAssertEqual(result.ovrigeResultatposter.totalOre, 7_345)
        XCTAssertEqual(result.aarsresultatOre, 592_345)
        let balance = ReportingEngine.generateBalanserapport(state: state, year: 2026)
        XCTAssertTrue(balance.isBalanced)
        XCTAssertEqual(balance.sumEiendelerOre, 5_597_345)
        XCTAssertTrue(ReportingEngine.exportToCSV(kind: .resultat, state: state, year: 2026).contains("8400"))
    }
}
