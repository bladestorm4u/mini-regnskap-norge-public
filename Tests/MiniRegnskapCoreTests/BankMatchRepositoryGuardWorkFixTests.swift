import Foundation
import XCTest
@testable import MiniRegnskapCore

final class BankMatchRepositoryGuardWorkFixTests: XCTestCase {
    private func fixture(sharedGL: Bool, duplicateIdentity: Bool, matched: Bool) throws -> (URL, LocalRepository, LedgerState, BankStatementLine, JournalEntry) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BankGuard-\(UUID().uuidString)")
        let repo = try LocalRepository(directory: folder)
        var state = try repo.load()
        let a = CompanyBankAccount(type: "bank", name: "A", accountNumber: "12345678903", accountCode: "1920")
        let b = CompanyBankAccount(type: "vanlig", name: "B", accountNumber: duplicateIdentity ? "12345678903" : "98765432109", accountCode: sharedGL ? "1920" : "1920:1")
        if !sharedGL { try LedgerEngine.addAccount(Account(code: "1920:1", name: "Synthetic Bank B", category: .asset, payment: true), state: &state) }
        state.company.bankAccounts = [a, b]
        let entry = try LedgerEngine.postFreeEntry(date: "2026-10-15", memo: "Synthetic deposit", postings: [Posting(account: "1920", amountOre: 10000), Posting(account: "2055", amountOre: -10000)], state: &state)
        let line = BankStatementLine(date: "2026-10-15", description: "Synthetic deposit", amountOre: 10000)
        let oldMatches = matched ? [BankMatch(statementLineID: line.id, journalID: entry.id)] : []
        let statement = BankStatement(account: "1920", bankAccountID: a.id, fileName: "synthetic.csv", lines: [line], matches: oldMatches, periodStart: "2026-10-01", periodEnd: "2026-10-15", openingBalanceOre: 0, closingBalanceOre: 10000)
        state.bankStatements = [statement]
        try JSONEncoder().encode(state).write(to: folder.appendingPathComponent("ledger.json"))
        return (folder, repo, try repo.load(), line, entry)
    }

    private func forged(_ state: LedgerState, line: BankStatementLine, entry: JournalEntry) -> LedgerState {
        var candidate = state
        let old = state.bankStatements[0]
        candidate.bankStatements[0] = BankStatement(id: old.id, account: old.account, bankAccountID: old.bankAccountID, fileName: old.fileName, importedAt: old.importedAt, lines: old.lines, matches: old.matches + [BankMatch(statementLineID: line.id, journalID: entry.id)], periodStart: old.periodStart, periodEnd: old.periodEnd, openingBalanceOre: old.openingBalanceOre, closingBalanceOre: old.closingBalanceOre, cancellations: old.cancellations)
        return candidate
    }

    func testForgedMatchAgainstConflictingIdentityRollsBack() throws {
        let (folder, repo, state, line, entry) = try fixture(sharedGL: false, duplicateIdentity: true, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(BankReconciliation.attribution(statement: state.bankStatements[0], state: state), .conflicted)
        let before = try Data(contentsOf: folder.appendingPathComponent("ledger.json"))
        XCTAssertThrowsError(try repo.commit(forged(state, line: line, entry: entry)))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("ledger.json")), before)
        XCTAssertTrue(try repo.load().bankStatements[0].matches.isEmpty)
    }

    func testForgedMatchAgainstSharedGLRollsBack() throws {
        let (folder, repo, state, line, entry) = try fixture(sharedGL: true, duplicateIdentity: false, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertTrue(BankReconciliation.hasSharedGLCode(state.bankStatements[0], state: state))
        XCTAssertThrowsError(try repo.commit(forged(state, line: line, entry: entry)))
        XCTAssertTrue(try repo.load().bankStatements[0].matches.isEmpty)
    }

    func testHistoricalMatchCanBeCancelledEvenWhenIdentityConflicts() throws {
        let (folder, repo, state, line, _) = try fixture(sharedGL: false, duplicateIdentity: true, matched: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var candidate = state
        try candidate.unmatchBankLine(statementID: state.bankStatements[0].id, lineID: line.id)
        let saved = try repo.commit(candidate)
        XCTAssertEqual(saved.bankStatements[0].matches.count, 1)
        XCTAssertTrue(saved.bankStatements[0].activeMatches.isEmpty)
        XCTAssertEqual(saved.bankStatements[0].cancellations?.count, 1)
    }
    func testMovingLegacySharedPairToAnotherSharedGLIsRejectedAndRolledBack() throws {
        let (folder, repo, state, _, _) = try fixture(sharedGL: true, duplicateIdentity: false, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        var candidate = state
        try LedgerEngine.addAccount(Account(code: "1920:1", name: "Synthetic Bank", category: .asset, payment: true), state: &candidate)
        candidate.company.bankAccounts[0].accountCode = "1920:1"
        candidate.company.bankAccounts[1].accountCode = "1920:1"
        let before = try Data(contentsOf: folder.appendingPathComponent("ledger.json"))
        XCTAssertThrowsError(try repo.commit(candidate)) { error in
            XCTAssertTrue((error as? LedgerError)?.message.contains("to avstemmingsbanker") == true)
        }
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("ledger.json")), before)
        XCTAssertEqual(try repo.load().company.bankAccounts.map(\.accountCode), ["1920", "1920"])
    }

    func testVerifiedDistinctBankAllowsNormalMatching() throws {
        let (folder, repo, state, line, entry) = try fixture(sharedGL: false, duplicateIdentity: false, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        var candidate = state
        try candidate.matchBankLine(statementID: state.bankStatements[0].id, lineID: line.id, journalID: entry.id)
        let saved = try repo.commit(candidate)
        XCTAssertEqual(saved.bankStatements[0].activeMatches.count, 1)
    }

    func testReferencedBankCannotChangeNumberOrAddIBANButFormattingAndNameAreAllowed() throws {
        let (folder, repo, state, _, _) = try fixture(sharedGL: false, duplicateIdentity: false, matched: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try Data(contentsOf: folder.appendingPathComponent("ledger.json"))
        var changed = state
        changed.company.bankAccounts[0].accountNumber = "98765432109"
        XCTAssertThrowsError(try repo.commit(changed))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("ledger.json")), before)
        var addedIBAN = state
        addedIBAN.company.bankAccounts[0].iban = "NO0012345678903"
        XCTAssertThrowsError(try repo.commit(addedIBAN))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("ledger.json")), before)
        var formatting = state
        formatting.company.bankAccounts[0].accountNumber = "1234.56.78903"
        formatting.company.bankAccounts[0].name = "Renamed synthetic bank"
        let saved = try repo.commit(formatting)
        XCTAssertEqual(saved.company.bankAccounts[0].accountNumber, "1234.56.78903")
        XCTAssertEqual(saved.bankStatements[0].matches.count, 1)
    }

    func testRemovedBankIDWithStatementCannotBeReused() throws {
        let (folder, repo, state, _, _) = try fixture(sharedGL: false, duplicateIdentity: false, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = state.company.bankAccounts[0].id
        var removed = state
        removed.company.bankAccounts.removeFirst()
        let saved = try repo.commit(removed)
        let before = try Data(contentsOf: folder.appendingPathComponent("ledger.json"))
        var reused = saved
        reused.company.bankAccounts.append(CompanyBankAccount(id: id, type: "bank", name: "Different bank", accountNumber: "55555555555", accountCode: "1920"))
        XCTAssertThrowsError(try repo.commit(reused))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("ledger.json")), before)
        XCTAssertEqual(try repo.load().company.bankAccounts.count, 1)
    }

    func testReferencedIBANCannotBeRemovedOrChanged() throws {
        let (folder, repo, state, _, _) = try fixture(sharedGL: false, duplicateIdentity: false, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Inject an earlier IBAN as a synthetic legacy ledger, before repository reload.
        var legacy = state
        legacy.company.bankAccounts[0].iban = "NO0012345678903"
        try JSONEncoder().encode(legacy).write(to: folder.appendingPathComponent("ledger.json"))
        let loaded = try repo.load()
        var changed = loaded
        changed.company.bankAccounts[0].iban = "NO9912345678903"
        XCTAssertThrowsError(try repo.commit(changed))
        changed.company.bankAccounts[0].iban = ""
        XCTAssertThrowsError(try repo.commit(changed))
        var formatting = loaded
        formatting.company.bankAccounts[0].iban = "no00 1234 5678 903"
        XCTAssertNoThrow(try repo.commit(formatting))
    }

    func testAssignmentAlsoProtectsBankIdentity() throws {
        let (folder, repo, state, _, _) = try fixture(sharedGL: false, duplicateIdentity: false, matched: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        var legacy = state
        let old = state.bankStatements[0]
        legacy.bankStatements[0] = BankStatement(id: old.id, account: old.account, fileName: old.fileName, importedAt: old.importedAt, lines: old.lines, matches: old.matches, periodStart: old.periodStart, periodEnd: old.periodEnd, openingBalanceOre: old.openingBalanceOre, closingBalanceOre: old.closingBalanceOre)
        legacy.bankStatementAssignments = [BankStatementAssignment(statementID: old.id, bankAccountID: state.company.bankAccounts[0].id, companyOrganizationNumber: state.company.organizationNumber, reviewedOn: "2026-10-15", reviewer: "Synthetic reviewer", rationale: "Synthetic evidence", reviewerRole: "Controller")]
        try JSONEncoder().encode(legacy).write(to: folder.appendingPathComponent("ledger.json"))
        let loaded = try repo.load()
        let before = try Data(contentsOf: folder.appendingPathComponent("ledger.json"))
        var changed = loaded
        changed.company.bankAccounts[0].accountNumber = "55555555555"
        XCTAssertThrowsError(try repo.commit(changed))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("ledger.json")), before)
        XCTAssertEqual(try repo.load().bankStatementAssignments.count, 1)
    }

}
