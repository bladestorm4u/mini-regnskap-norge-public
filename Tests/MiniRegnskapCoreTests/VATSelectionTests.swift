import XCTest
@testable import MiniRegnskapCore

final class VATSelectionTests: XCTestCase {
    func testAccountDefaultsUseDomesticRateAndRegistrationDate() throws {
        let state = try preparedLedger(vat: true)
        for code in ["4030", "4130", "4230", "4330"] {
            XCTAssertEqual(VATSelectionPolicy.defaultCode(for: code, on: "2027-01-15", settings: state.vatSettings), .input15)
        }
        XCTAssertEqual(VATSelectionPolicy.defaultCode(for: "6500", on: "2027-01-15", settings: state.vatSettings), .input25)
        XCTAssertEqual(VATSelectionPolicy.defaultCode(for: "3030", on: "2027-01-15", settings: state.vatSettings), .output15)
        XCTAssertEqual(VATSelectionPolicy.defaultCode(for: "3050", on: "2027-01-15", settings: state.vatSettings), .output12)
        for code in ["5000", "7500", "7770", "3200", "unknown"] {
            XCTAssertEqual(VATSelectionPolicy.defaultCode(for: code, on: "2027-01-15", settings: state.vatSettings), VATCode.none)
        }
        XCTAssertEqual(VATSelectionPolicy.defaultCode(for: "4130", on: "2026-12-31", settings: state.vatSettings), .none)
        var settings = state.vatSettings
        settings.registered = false
        XCTAssertEqual(VATSelectionPolicy.defaultCode(for: "4130", on: "2027-01-15", settings: settings), .none)
    }

    func testCompactLabelsKeepTaxCodesUnchanged() {
        XCTAssertEqual([VATCode.none, .input25, .input15, .input12].map(\.selectionLabel), ["Ingen MVA", "25 %", "15 %", "12 %"])
        XCTAssertEqual([VATCode.input25, .input15, .input12].map(\.rawValue), ["1", "11", "13"])
    }

    func testRulesCoverEveryCostAccountAndImportedSubaccounts() throws {
        let settings = try preparedLedger(vat: true).vatSettings
        for account in Account.defaults where account.category == .expense {
            let code = VATSelectionPolicy.defaultCode(for: account, on: "2027-01-15", settings: settings)
            XCTAssertTrue(code == .none || code.isInput, "Cost account \(account.code) must never select output VAT.")
        }
        for (code, name, expected) in [("6501", "Kontormaskiner", VATCode.input25), ("4131", "Varer", .input15),
                                       ("7141", "Hotell", .input12), ("5001", "Lønn", .none), ("7000", "Drivstoff og transportmiddel", .none)] {
            XCTAssertEqual(VATSelectionPolicy.defaultCode(for: Account(code: code, name: name, category: .expense),
                on: "2027-01-15", settings: settings), expected)
        }
    }
}
