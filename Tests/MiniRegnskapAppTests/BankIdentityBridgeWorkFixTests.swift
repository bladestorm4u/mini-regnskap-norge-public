import XCTest
import MiniRegnskapCore
@testable import MiniRegnskapApp

@MainActor
final class BankIdentityBridgeWorkFixTests: XCTestCase {
    func testThreeBanksAreAllocatedDistinctAccountsAndSurviveReload() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BankBridgeSynthetic-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func createBanks() throws -> [String] {
        let store = AppStore(dataDirectoryOverride: folder)
        let bridge = ReactWebView.Coordinator(store: store, openNative: { _,_ in })
        let numbers = (10000000000...10000010000).map(String.init).filter(LedgerEngine.bankAccountIsValid)
        XCTAssertGreaterThanOrEqual(numbers.count, 3)
        let ids = (0..<3).map { _ in UUID().uuidString }
        let banks: [[String: Any]] = (0..<3).map { i in
            ["id": ids[i], "type": "vanlig", "name": "Synthetic bank \(i)", "accountNumber": numbers[i], "accountCode": "", "autoMapAccount": true, "isDefault": i == 0]
        }
        let response = try XCTUnwrap(try bridge.handle("saveCompany", ["name": "TestBed AS", "bankAccounts": banks]) as? [String: Any])
        let saved = try XCTUnwrap(response["bankAccounts"] as? [[String: Any]])
        XCTAssertEqual(saved.count, 3)
        let codes = saved.compactMap { $0["accountCode"] as? String }
        XCTAssertEqual(Set(codes).count, 3)
        XCTAssertTrue(codes.allSatisfy { $0.hasPrefix("1920:") })
        XCTAssertTrue(store.state.journal.isEmpty)
        XCTAssertThrowsError(try bridge.handle("saveCompany", ["name": "TestBed AS", "bankAccounts": banks]))
        return codes
        }
        let codes = try createBanks()
        let reopened = try LocalRepository(directory: folder).load()
        XCTAssertEqual(reopened.company.bankAccounts.map(\.accountCode), codes)
        XCTAssertTrue(reopened.journal.isEmpty)
    }
}
