import Foundation
import XCTest
@testable import MiniRegnskapCore

final class DeadlinePlannerTests: XCTestCase {
    private func configuredState() -> LedgerState {
        var state = LedgerState()
        state.reminderSettings.startOn = "2026-10-22"
        state.reminderSettings.filesAMelding = true
        state.reminderSettings.paysEmployerContribution = true
        state.company.businessForm = .asCompany
        state.vatSettings.registered = true
        state.vatSettings.enabled = true
        state.vatSettings.registrationDate = "2026-01-01"
        return state
    }

    func testDatesMatchRelevantObligationsAndMoveWorkingDay() {
        let state = configuredState()
        let rows = DeadlinePlanner.upcoming(in: state, asOf: "2026-10-22", horizonDays: 365)
        func due(_ id: String) -> String? { rows.first(where: { $0.id == id })?.dueOn }
        XCTAssertEqual(due("a-melding-2026-10"), "2026-11-05")
        XCTAssertEqual(due("arbeidsgiveravgift-2026-5"), "2026-11-16")
        XCTAssertEqual(due("vat-2026-5"), "2026-12-10")
        XCTAssertEqual(due("vat-betaling-2026-5"), "2026-12-10")
        XCTAssertEqual(due("a-melding-2026-11"), "2026-12-07")
        XCTAssertEqual(due("aksjonaerregister-2026"), "2027-02-01")
        XCTAssertEqual(due("skattemelding-2026"), "2027-05-31")
        XCTAssertEqual(due("arsregnskap-2026"), "2027-07-31")
        XCTAssertEqual(DeadlinePlanner.nextBusinessDay("2023-04-10"), "2023-04-11")
    }

    func testCompanyTypeAndEnabledDutiesFilterCalendar() {
        var state = LedgerState()
        state.reminderSettings.startOn = "2026-11-01"
        let rows = DeadlinePlanner.upcoming(in: state, asOf: "2026-11-01", horizonDays: 365)
        XCTAssertTrue(rows.contains(where: { $0.id == "skattemelding-2026" }))
        XCTAssertFalse(rows.contains(where: { $0.kind == .aMelding || $0.kind == .employerContribution || $0.kind == .vat || $0.kind == .shareholderRegister || $0.kind == .annualAccounts }))
        state.reminderSettings.enkFilesAnnualAccounts = true
        XCTAssertTrue(DeadlinePlanner.upcoming(in: state, asOf: "2026-11-01", horizonDays: 365)
            .contains(where: { $0.id == "arsregnskap-2026" }))
    }

    func testTwelveMonthDashboardWindowIncludesNextAnnualTaxReturn() {
        var state = LedgerState()
        state.reminderSettings.startOn = "2026-10-22"
        let rows = DeadlinePlanner.upcoming(in: state, asOf: "2026-10-22", horizonDays: 365)
        let taxReturn = rows.first { $0.id == "skattemelding-2026" }
        XCTAssertEqual(taxReturn?.dueOn, "2027-05-31")
    }

    func testManualCheckCanBeReopenedAndSurvivesRepositoryReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskap-frist-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try LocalRepository(directory: directory)
        var state = try repository.load()
        state.reminderSettings.startOn = "2026-10-22"
        state.reminderSettings.filesAMelding = true
        state = try repository.commit(state)
        let target = try XCTUnwrap(DeadlinePlanner.upcoming(in: state, asOf: "2026-11-01")
            .first(where: { $0.id == "a-melding-2026-10" }))
        try DeadlinePlanner.record(target, handled: true, on: "2026-11-01", in: &state)
        state = try repository.commit(state)
        XCTAssertTrue(DeadlinePlanner.upcoming(in: state, asOf: "2026-11-01").contains(target))
        let reloaded = try repository.load()
        XCTAssertTrue(DeadlinePlanner.isHandled(target, in: reloaded))
        XCTAssertFalse(DeadlinePlanner.upcoming(in: reloaded, asOf: "2026-12-08").contains(target))
        XCTAssertTrue(DeadlinePlanner.upcoming(in: reloaded, asOf: "2026-12-08", includeHandled: true).contains(target))
        try DeadlinePlanner.record(target, handled: false, on: "2026-11-02", in: &state)
        state = try repository.commit(state)
        XCTAssertTrue(DeadlinePlanner.upcoming(in: state, asOf: "2026-11-02").contains(target))
        XCTAssertEqual(state.reminderEvents.count, 2)
    }

    func testEarlyCompletionStaysVisibleUntilDueDateThenLeavesOpenList() throws {
        var state = configuredState()
        let taxReturn = try XCTUnwrap(DeadlinePlanner.upcoming(in: state, asOf: "2026-10-22", horizonDays: 365)
            .first(where: { $0.id == "skattemelding-2026" }))

        try DeadlinePlanner.record(taxReturn, handled: true, on: "2026-10-22", in: &state)
        XCTAssertTrue(DeadlinePlanner.isHandled(taxReturn, in: state))
        XCTAssertTrue(DeadlinePlanner.upcoming(in: state, asOf: "2026-10-22", horizonDays: 365).contains(taxReturn))
        XCTAssertTrue(DeadlinePlanner.upcoming(in: state, asOf: taxReturn.dueOn, horizonDays: 365).contains(taxReturn))
        XCTAssertFalse(DeadlinePlanner.upcoming(in: state, asOf: "2027-06-01", horizonDays: 365).contains(taxReturn))
        XCTAssertTrue(DeadlinePlanner.upcoming(in: state, asOf: "2027-06-01", horizonDays: 365, includeHandled: true).contains(taxReturn))
    }

    func testOldLedgerDecodesWithMigrationFlag() throws {
        let data = try JSONEncoder().encode(LedgerState())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "reminderSettings")
        object.removeValue(forKey: "reminderEvents")
        let old = try JSONSerialization.data(withJSONObject: object)
        let restored = try JSONDecoder().decode(LedgerState.self, from: old)
        XCTAssertTrue(restored.requiresReminderMigration)
        XCTAssertEqual(restored.reminderEvents.count, 0)
        XCTAssertTrue(DateOnly.isValid(restored.reminderSettings.startOn))
    }
}
