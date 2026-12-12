import XCTest
@testable import MiniRegnskapCore

final class LateInterestTests: XCTestCase {
    func testDueDateHasNoInterestAndRateBoundaryUsesBothRates() throws {
        XCTAssertEqual(try LateInterestCalculator.preview(principalOre: 1_000_000,
            dueOn: "2026-06-30", through: "2026-06-30").amountOre, 0)
        let preview = try LateInterestCalculator.preview(principalOre: 1_000_000,
            dueOn: "2026-06-29", through: "2026-07-02")
        XCTAssertEqual(preview.firstInterestDay, "2026-06-30")
        XCTAssertEqual(preview.appliedRates.map(\.basisPoints), [1200, 1225])
        XCTAssertEqual(preview.amountOre, 1_000)
    }

    func testUnpublishedRateIsRejectedInsteadOfSilentlyReusingOldRate() {
        XCTAssertThrowsError(try LateInterestCalculator.preview(principalOre: 100_000,
            dueOn: "2026-12-31", through: "2027-01-01"))
    }

    func testLeapYearUses366ActualDays() throws {
        let rate = LateInterestRate(effectiveFrom: "2024-01-01", effectiveThrough: "2024-12-31",
                                    basisPoints: 10_000, sourceURL: "test")
        let preview = try LateInterestCalculator.preview(principalOre: 36_600,
            dueOn: "2024-02-28", through: "2024-02-29", rates: [rate])
        XCTAssertEqual(preview.amountOre, 100)
    }
}
