import XCTest
@testable import MiniRegnskapCore

final class FreePostingTests: XCTestCase {
    private func makeState() -> LedgerState {
        var state = LedgerState()
        LedgerEngine.installMissingDefaultAccounts(in: &state)
        return state
    }

    func testPostFreeEntryBalancedSuccess() throws {
        var state = makeState()
        let initialVoucher = state.nextVoucherNumber

        let postings = [
            Posting(account: "6000", amountOre: 15_000), // Debet 150 kr Avskrivning
            Posting(account: "1250", amountOre: -15_000)  // Kredit 150 kr Inventar
        ]

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-11-01",
            memo: "Månedlig avskrivning inventar",
            reference: "REF-001",
            postings: postings,
            state: &state
        )

        XCTAssertEqual(entry.number, initialVoucher)
        XCTAssertEqual(entry.memo, "Månedlig avskrivning inventar")
        XCTAssertEqual(entry.postings.count, 2)
        XCTAssertEqual(state.nextVoucherNumber, initialVoucher + 1)
        XCTAssertTrue(state.journal.contains { $0.id == entry.id })
    }

    func testPostFreeEntryMultiLineBalancedSuccess() throws {
        var state = makeState()
        let postings = [
            Posting(account: "1920", amountOre: 100_000), // Debet 1 000 kr Bank
            Posting(account: "7770", amountOre: 2_500),   // Debet 25 kr Gebyr
            Posting(account: "2055", amountOre: -102_500) // Kredit 1 025 kr Eierinnskudd
        ]

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-11-01",
            memo: "Innskudd med gebyr",
            postings: postings,
            state: &state
        )

        XCTAssertEqual(entry.postings.count, 3)
        XCTAssertEqual(try Money.sum(entry.postings.map(\.amountOre)), 0)
    }

    func testPostFreeEntryRejectsUnbalanced() {
        var state = makeState()
        let postings = [
            Posting(account: "6000", amountOre: 15_000),
            Posting(account: "1250", amountOre: -14_999) // Lệch 1 øre!
        ]

        XCTAssertThrowsError(try LedgerEngine.postFreeEntry(
            date: "2026-11-01",
            memo: "Ubalansert bilag",
            postings: postings,
            state: &state
        )) { error in
            guard let ledgerError = error as? LedgerError else {
                XCTFail("Forventet LedgerError")
                return
            }
            XCTAssertTrue(ledgerError.message.contains("balanse"))
        }
    }

    func testPostFreeEntryRejectsUnknownAccount() {
        var state = makeState()
        let postings = [
            Posting(account: "9999", amountOre: 10_000),
            Posting(account: "1920", amountOre: -10_000)
        ]

        XCTAssertThrowsError(try LedgerEngine.postFreeEntry(
            date: "2026-11-01",
            memo: "Ukjent konto",
            postings: postings,
            state: &state
        ))
    }

    func testPostFreeEntryRejectsLockedVATPeriod() throws {
        var state = makeState()
        state.vatSettings.enabled = true
        state.vatSettings.registered = true
        state.vatSettings.registrationDate = "2026-01-01"

        // Lås termin 1 (Jan-Feb 2026)
        let period = VATPeriod(year: 2026, term: 1)
        var settlement = VATSettlement(period: period)
        settlement.status = .approved
        state.vatSettlements.append(settlement)

        let postings = [
            Posting(account: "6000", amountOre: 10_000),
            Posting(account: "1250", amountOre: -10_000)
        ]

        // Ngày 2026-01-15 thuộc kỳ đã khóa
        XCTAssertThrowsError(try LedgerEngine.postFreeEntry(
            date: "2026-01-15",
            memo: "Prøver å føre i låst termin",
            postings: postings,
            state: &state
        ))
    }

    func testQuickTemplatesHaveBalancedRatiosAndValidAccounts() {
        let templates = QuickTemplate.defaults
        XCTAssertFalse(templates.isEmpty)
        let standardAccountCodes = Set(Account.defaults.map(\.code))

        for template in templates {
            XCTAssertFalse(template.id.isEmpty)
            XCTAssertFalse(template.name.isEmpty)
            XCTAssertFalse(template.defaultPostings.isEmpty)

            let totalRatio = template.defaultPostings.reduce(0.0) { $0 + $1.ratio }
            XCTAssertEqual(totalRatio, 0.0, accuracy: 0.0001, "Template \(template.id) må ha balansert sum av ratios == 0")

            for posting in template.defaultPostings {
                XCTAssertTrue(standardAccountCodes.contains(posting.account) || posting.account == "2070",
                             "Template \(template.id) refererer til ukjent konto \(posting.account)")
            }
        }
    }

    func testPostFreeEntryWithAttachments() throws {
        var state = makeState()
        let postings = [
            Posting(account: "6000", amountOre: 10_000),
            Posting(account: "1920", amountOre: -10_000)
        ]
        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-11-01",
            memo: "Bokføring med bilag",
            postings: postings,
            attachmentPaths: ["attachments/receipt.pdf", "attachments/photo.jpg"],
            state: &state
        )
        XCTAssertEqual(entry.attachmentPaths, ["attachments/receipt.pdf", "attachments/photo.jpg"])
        XCTAssertEqual(state.journal.last?.attachmentPaths.count, 2)
    }

    func testFreePostingWithVATAccountsPopulatesVATBreakdownAndAggregatesIntoVATReport() throws {
        var state = makeState()
        state.vatSettings.enabled = true
        state.vatSettings.registered = true
        state.vatSettings.registrationDate = "2026-01-01"

        // Ensure accounts 2712 and 2752 exist
        if !state.accounts.contains(where: { $0.code == "2752" }) {
            state.accounts.append(Account(code: "2752", name: "Utgående MVA utland", category: .liability))
        }

        let postings = [
            Posting(account: "6700", amountOre: 1_000_000), // 10.000 kr
            Posting(account: "2712", amountOre: 250_000),   // 2.500 kr Inngående MVA
            Posting(account: "2752", amountOre: -250_000),  // 2.500 kr Utgående MVA
            Posting(account: "2400", amountOre: -1_000_000) // 10.000 kr Leverandørgjeld
        ]

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-02-15",
            memo: "Kjøp av rådgivning utland",
            postings: postings,
            state: &state
        )

        // 1. Verify VATBreakdown was automatically populated
        XCTAssertFalse(entry.vat.isEmpty, "Fri postering med MVA-kontoer må automatisk generere VATBreakdown")
        XCTAssertTrue(entry.vat.contains(where: { $0.code == .input25 }), "Må ha inngående MVA 25%")
        XCTAssertTrue(entry.vat.contains(where: { $0.code == .output25 }), "Må ha utgående MVA 25%")

        // 2. Verify VATEngine picks up this entry in the exact VAT period
        let term1 = VATPeriod(year: 2026, term: 1) // Jan-Feb 2026
        let report = try VATEngine.report(period: term1, state: state)

        XCTAssertTrue(report.sourceJournalIDs.contains(entry.id), "MVA-rapporten må inkludere fri postering i kildelisten")
        let inputLine = try XCTUnwrap(report.rows.first(where: { $0.code == .input25 }))
        let outputLine = try XCTUnwrap(report.rows.first(where: { $0.code == .output25 }))

        XCTAssertEqual(inputLine.taxOre, -250_000, "Inngående MVA fradrag må være -2 500 kr")
        XCTAssertEqual(outputLine.taxOre, 250_000, "Utgående MVA må være 2 500 kr")
        XCTAssertEqual(outputLine.baseOre, 1_000_000, "MVA-grunnlag må være 10 000 kr")
    }

    func testSettleMigratedOpenItemSuccess() throws {
        var state = makeState()
        let openID = UUID()
        let openItem = MigratedOpenItem(
            id: openID,
            type: .receivable,
            partyName: "Test Kunde AS",
            invoiceNumber: "INV-100",
            invoiceDate: "2026-01-01",
            dueDate: "2026-01-31",
            originalAmountOre: 50_000,
            remainingAmountOre: 50_000
        )
        state.migratedOpenItems = [openItem]

        let paymentEntry = try LedgerEngine.settleMigratedOpenItem(
            itemID: openID,
            on: "2026-02-10",
            amountOre: 50_000,
            paymentAccount: "1920",
            reference: "INNBET-100",
            state: &state
        )

        XCTAssertEqual(paymentEntry.postings.count, 2)
        XCTAssertEqual(paymentEntry.postings.first(where: { $0.account == "1920" })?.amountOre, 50_000)
        XCTAssertEqual(paymentEntry.postings.first(where: { $0.account == "1500" })?.amountOre, -50_000)

        let updatedItem = try XCTUnwrap(state.migratedOpenItems.first(where: { $0.id == openID }))
        XCTAssertEqual(updatedItem.remainingAmountOre, 0)
        XCTAssertTrue(updatedItem.settled)
        XCTAssertEqual(updatedItem.settlementJournalID, paymentEntry.id)
    }
}
