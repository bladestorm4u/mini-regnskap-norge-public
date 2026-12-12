import XCTest
@testable import MiniRegnskapApp

final class DateDisplayTests: XCTestCase {
    func testDisplayedDatesUseReadableLocalizedMonthNamesInsteadOfISOSeparators() {
        let locale = Locale(identifier: "nb")
        let date = AppDateFormat.display("2026-01-01", locale: locale)
        let endDate = AppDateFormat.display("2026-02-28", locale: locale)

        XCTAssertTrue(date.contains("2026"))
        XCTAssertTrue(endDate.contains("2026"))
        XCTAssertFalse(date.contains("-"))
        XCTAssertFalse(endDate.contains("-"))
    }
}
