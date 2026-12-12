import XCTest
@testable import MiniRegnskapCore

final class DateSlicedAllocationCapacityTests: XCTestCase {

    private func createCustomerAndInvoice(state: inout LedgerState, amountOre: Int64, date: String = "2026-10-01") throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, quantity: 1, price: amountOre, code: .none, date: date)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: date, state: &state)
    }

    private func createAttributedReceipt(state: inout LedgerState, amountOre: Int64, date: String = "2026-10-01", customerID: UUID) throws -> PostingReference {
        let receiptEntry = try LedgerEngine.postFreeEntry(
            date: date,
            memo: "Innbetaling",
            reference: "INPAY-01",
            postings: [
                Posting(account: "1920", amountOre: amountOre),
                Posting(account: "1500", amountOre: -amountOre)
            ],
            attachmentPaths: ["Bilag/receipt.pdf"],
            state: &state
        )
        let sourceRef = PostingReference(journalID: receiptEntry.id, postingIndex: 1)
        let attribution = PostingAttribution(
            id: UUID(),
            companyOrganizationNumber: state.company.organizationNumber,
            source: sourceRef,
            counterpartyID: customerID,
            evidencePaths: ["Bilag/receipt.pdf"],
            verified: true
        )
        state.postingAttributions.append(attribution)
        return sourceRef
    }

    /// Fixture 2: F-CONFLICT
    /// Invoice 3.750 kr, Source 1.250 kr.
    /// Alloc 1: 500 kr @ 2026-10-02 (active, no unlink).
    /// Alloc 2: 700 kr @ 2026-10-31 (unlinked @ 2026-11-01).
    /// Candidate: 100 kr @ 2026-10-15.
    /// Before fix: commit succeeded because validate() excluded unlinked allocations across the board.
    /// After fix: both preview and commit must reject, reporting conflict at 2026-10-31 with 50 kr overage on source.
    func testFixtureFConflict_ReproduceBeforeAndVerifyAfter() throws {
        var state = try preparedLedger(vat: false)
        let invoice = try createCustomerAndInvoice(state: &state, amountOre: 375_000, date: "2026-10-01")
        let sourceRef = try createAttributedReceipt(state: &state, amountOre: 125_000, date: "2026-10-01", customerID: invoice.buyer.id)

        // Alloc 1: 500 kr @ 2026-10-02
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 50_000,
            effectiveDate: "2026-10-02",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Alloc 2: 700 kr @ 2026-10-31
        let alloc2 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 70_000,
            effectiveDate: "2026-10-31",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Unlink Alloc 2 @ 2026-11-01
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: alloc2.id,
            effectiveDate: "2026-11-01",
            reason: "Feilkobling av 700 kr",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Candidate: 100 kr @ 2026-10-15
        // On 2026-10-31, active allocations are 500 + 700 + 100 = 1300 kr > 1250 kr (overage 50 kr / 5.000 øre).
        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: UUID(),
                targetKind: .invoice,
                targetID: invoice.id,
                source: sourceRef,
                amountOre: 10_000,
                effectiveDate: "2026-10-15",
                evidencePaths: ["Bilag/receipt.pdf"],
                state: &state
            ),
            "F-CONFLICT candidate must be rejected because on 2026-10-31 total active allocations (1.300 kr) exceed source (1.250 kr)"
        ) { error in
            let msg = (error as? LedgerError)?.message ?? String(describing: error)
            XCTAssertTrue(msg.contains("2026-10-31"), "Error message must report the first conflict date 2026-10-31, got: \(msg)")
            XCTAssertTrue(msg.contains("50,00") || msg.contains("5000"), "Error message must report overage of 50 kr, got: \(msg)")
        }
    }

    /// Fixture 1: F22 gốc của Work
    /// Invoice 1.000 kr, Source 1.000 kr.
    /// Alloc 1: 250 kr @ 2026-10-15 (unlink @ 2026-10-31).
    /// Alloc 2: 1.000 kr @ 2026-10-31 (unlink @ 2026-11-01).
    /// Candidate: 100 kr @ 2026-10-15.
    /// On 2026-10-31: Alloc 2 (1.000 kr) + Candidate (100 kr) = 1.100 kr > 1.000 kr on both source and target.
    /// Must be rejected by shared evaluator reporting conflict at 2026-10-31 with 100 kr overage.
    func testFixtureF22_ReproduceBeforeAndVerifyAfter() throws {
        var state = try preparedLedger(vat: false)
        let invoice = try createCustomerAndInvoice(state: &state, amountOre: 100_000, date: "2026-10-01")
        let sourceRef = try createAttributedReceipt(state: &state, amountOre: 100_000, date: "2026-10-01", customerID: invoice.buyer.id)

        // Alloc 1: 250 kr @ 2026-10-15
        let alloc1 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 25_000,
            effectiveDate: "2026-10-15",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Unlink Alloc 1 @ 2026-10-31
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: alloc1.id,
            effectiveDate: "2026-10-31",
            reason: "Fjernet 250 kr",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Alloc 2: 1.000 kr @ 2026-10-31
        let alloc2 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 100_000,
            effectiveDate: "2026-10-31",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Unlink Alloc 2 @ 2026-11-01
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: alloc2.id,
            effectiveDate: "2026-11-01",
            reason: "Fjernet 1.000 kr",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        // Candidate: 100 kr @ 2026-10-15
        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: UUID(),
                targetKind: .invoice,
                targetID: invoice.id,
                source: sourceRef,
                amountOre: 10_000,
                effectiveDate: "2026-10-15",
                evidencePaths: ["Bilag/receipt.pdf"],
                state: &state
            ),
            "F22 candidate must be rejected because on 2026-10-31 both source and target are overdrawn by 100 kr"
        ) { error in
            let msg = (error as? LedgerError)?.message ?? String(describing: error)
            XCTAssertTrue(msg.contains("2026-10-31"), "Error message must report the conflict date 2026-10-31, got: \(msg)")
            XCTAssertTrue(msg.contains("100,00") || msg.contains("10000"), "Error message must report overage of 100 kr, got: \(msg)")
        }
    }

    /// Case: Source-only conflict
    /// Source: 1.000 kr, Invoice: 5.000 kr.
    /// Alloc 1: 800 kr @ 2026-10-01.
    /// Candidate: 300 kr @ 2026-10-05.
    /// Expected: Rejected on source only, conflict date 2026-10-05, overage 100 kr.
    func testSourceOnlyConflictReporting() throws {
        var state = try preparedLedger(vat: false)
        let invoice = try createCustomerAndInvoice(state: &state, amountOre: 500_000, date: "2026-10-01")
        let sourceRef = try createAttributedReceipt(state: &state, amountOre: 100_000, date: "2026-10-01", customerID: invoice.buyer.id)

        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 80_000,
            effectiveDate: "2026-10-01",
            evidencePaths: ["Bilag/receipt.pdf"],
            state: &state
        )

        let candidate = OpenItemAllocation(
            id: UUID(),
            idempotencyKey: UUID(),
            companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice,
            openItemID: invoice.id,
            source: sourceRef,
            amountOre: 30_000,
            effectiveDate: "2026-10-05",
            counterpartyID: invoice.buyer.id,
            evidencePaths: ["Bilag/receipt.pdf"],
            settlementSequence: 2,
            anchoredVoucherNumber: 1
        )
        let eval = DateSlicedAllocationCapacityEvaluator.evaluate(candidate: candidate, state: state)
        XCTAssertFalse(eval.isValid)
        XCTAssertEqual(eval.conflict?.conflictDate, "2026-10-05")
        XCTAssertEqual(eval.conflict?.side, .source)
        XCTAssertEqual(eval.conflict?.overageOre, 10_000)

        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: UUID(),
                targetKind: .invoice,
                targetID: invoice.id,
                source: sourceRef,
                amountOre: 30_000,
                effectiveDate: "2026-10-05",
                evidencePaths: ["Bilag/receipt.pdf"],
                state: &state
            )
        )
    }

    /// Case: Target-only conflict
    /// Source: 10.000 kr, Invoice: 1.000 kr.
    /// Candidate: 1.200 kr @ 2026-10-05.
    /// Expected: Rejected on target only, conflict date 2026-10-05, overage 200 kr.
    func testTargetOnlyConflictReporting() throws {
        var state = try preparedLedger(vat: false)
        let invoice = try createCustomerAndInvoice(state: &state, amountOre: 100_000, date: "2026-10-01")
        let sourceRef = try createAttributedReceipt(state: &state, amountOre: 1_000_000, date: "2026-10-01", customerID: invoice.buyer.id)

        let candidate = OpenItemAllocation(
            id: UUID(),
            idempotencyKey: UUID(),
            companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice,
            openItemID: invoice.id,
            source: sourceRef,
            amountOre: 120_000,
            effectiveDate: "2026-10-05",
            counterpartyID: invoice.buyer.id,
            evidencePaths: ["Bilag/receipt.pdf"],
            settlementSequence: 1,
            anchoredVoucherNumber: 1
        )
        let eval = DateSlicedAllocationCapacityEvaluator.evaluate(candidate: candidate, state: state)
        XCTAssertFalse(eval.isValid)
        XCTAssertEqual(eval.conflict?.conflictDate, "2026-10-05")
        XCTAssertEqual(eval.conflict?.side, .target)
        XCTAssertEqual(eval.conflict?.overageOre, 20_000)

        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: UUID(),
                targetKind: .invoice,
                targetID: invoice.id,
                source: sourceRef,
                amountOre: 120_000,
                effectiveDate: "2026-10-05",
                evidencePaths: ["Bilag/receipt.pdf"],
                state: &state
            )
        )
    }

    /// Historic ledger preservation: existing allocations with historical timeline overlaps must not fail validation on load
    func testHistoricLedgerValidationLoadsWithoutThrowing() throws {
        var state = try preparedLedger(vat: false)
        let invoice = try createCustomerAndInvoice(state: &state, amountOre: 375_000, date: "2026-10-01")
        let sourceRef = try createAttributedReceipt(state: &state, amountOre: 125_000, date: "2026-10-01", customerID: invoice.buyer.id)

        // Directly construct an existing state that historically had an overage (e.g. from an older version)
        let alloc1 = OpenItemAllocation(
            id: UUID(),
            idempotencyKey: UUID(),
            companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice,
            openItemID: invoice.id,
            source: sourceRef,
            amountOre: 100_000,
            effectiveDate: "2026-10-02",
            counterpartyID: invoice.buyer.id,
            evidencePaths: ["Bilag/receipt.pdf"],
            settlementSequence: 1,
            anchoredVoucherNumber: 1
        )
        let alloc2 = OpenItemAllocation(
            id: UUID(),
            idempotencyKey: UUID(),
            companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice,
            openItemID: invoice.id,
            source: sourceRef,
            amountOre: 50_000,
            effectiveDate: "2026-10-03",
            counterpartyID: invoice.buyer.id,
            evidencePaths: ["Bilag/receipt.pdf"],
            settlementSequence: 2,
            anchoredVoucherNumber: 1
        )
        let unlink2 = OpenItemAllocationUnlink(
            id: UUID(),
            allocationID: alloc2.id,
            effectiveDate: "2026-10-04",
            reason: "Historisk",
            evidencePaths: []
        )
        state.openItemAllocations = [alloc1, alloc2]
        state.openItemAllocationUnlinks = [unlink2]
        state.nextSettlementSequence = 3

        // Validate must not fail to open/restore this historical ledger
        XCTAssertNoThrow(try LedgerEngine.validate(state))
    }
}
