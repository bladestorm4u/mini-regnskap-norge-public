import XCTest
import SwiftUI
import AppKit
import MiniRegnskapCore
@testable import MiniRegnskapApp

final class AppearanceTests: XCTestCase {
    func testAppearanceChoiceMapsToLightDarkOrSystemDefault() {
        XCTAssertEqual(AppAppearance.preferredColorScheme(for: "light"), .light)
        XCTAssertEqual(AppAppearance.preferredColorScheme(for: "dark"), .dark)
        XCTAssertNil(AppAppearance.preferredColorScheme(for: "system"))
        XCTAssertNil(AppAppearance.preferredColorScheme(for: "unknown"))
    }

    func testNativeAppearanceMapsToAquaDarkAquaOrSystemDefault() {
        XCTAssertEqual(AppAppearance.nativeAppearanceName(for: "light"), .aqua)
        XCTAssertEqual(AppAppearance.nativeAppearanceName(for: "dark"), .darkAqua)
        XCTAssertNil(AppAppearance.nativeAppearanceName(for: "system"))
    }

    func testCustomerAndSupplierSidebarIconsAreDistinctAndAvailable() {
        XCTAssertNotEqual(AppSection.customers.symbol, AppSection.suppliers.symbol)
        XCTAssertNotNil(NSImage(systemSymbolName: AppSection.customers.symbol, accessibilityDescription: nil))
        XCTAssertNotNil(NSImage(systemSymbolName: AppSection.suppliers.symbol, accessibilityDescription: nil))
    }

    func testSelectedAccountAppearsInsideAccountSearchFieldText() {
        let bank = Account(code: "1920", name: "Bank", category: .asset, payment: true)
        XCTAssertEqual(
            accountSearchDisplayText(bank, companyName: "Example Company", bankAccount: "12345678901"),
            "1920 · Example Company (1234 56 78901)"
        )

        let expense = Account(code: "4030", name: "Råvarer", category: .expense)
        XCTAssertEqual(
            accountSearchDisplayText(expense, companyName: "Example Company", bankAccount: "12345678901"),
            "4030 · Råvarer"
        )
    }

    func testPurchasePaymentLabelsResolveInNorwegianAndEnglish() throws {
        let resources = Bundle.module
        let norwegianPath = try XCTUnwrap(resources.path(forResource: "nb", ofType: "lproj"))
        let englishPath = try XCTUnwrap(resources.path(forResource: "en", ofType: "lproj"))
        let norwegian = try XCTUnwrap(Bundle(path: norwegianPath))
        let english = try XCTUnwrap(Bundle(path: englishPath))

        XCTAssertEqual(norwegian.localizedString(forKey: "Betalt fra", value: nil, table: "Localizable"), "Betalt fra")
        XCTAssertEqual(norwegian.localizedString(forKey: "Kryss av dersom kjøpet er betalt", value: nil, table: "Localizable"), "Kryss av dersom kjøpet er betalt")
        XCTAssertEqual(english.localizedString(forKey: "Betalt fra", value: nil, table: "Localizable"), "Paid from")
        XCTAssertEqual(english.localizedString(forKey: "Kryss av dersom kjøpet er betalt", value: nil, table: "Localizable"), "Check if the purchase has been paid")
    }
}
