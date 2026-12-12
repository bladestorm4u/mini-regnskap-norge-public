import XCTest
@testable import MiniRegnskapCore

final class K1AdversarialStressTests: XCTestCase {

    struct Parties {
        let customerA: Customer
        let customerB: Customer
        let customerC: Customer
        let supplierA: Supplier
        let supplierB: Supplier
    }

    private func createTestEnvironment() throws -> (LedgerState, Parties) {
        var state = LedgerState()
        var company = Company()
        company.name = "TestBed AS"
        company.organizationNumber = "123456785"
        company.address = "Storgata 1"
        company.postalCode = "0150"
        company.city = "Oslo"
        company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        state.vatSettings.enabled = true
        state.vatSettings.registered = true
        state.vatSettings.registrationDate = "2026-01-01"

        // Customer C-A: Nordlys Studio AS
        var cA = Customer()
        cA.name = "Nordlys Studio AS"
        cA.organizationNumber = "987654325"
        cA.address = "Strandveien 10"
        cA.postalCode = "0150"
        cA.city = "Oslo"
        try LedgerEngine.saveCustomer(cA, state: &state)

        // Customer C-B: Fjord Design AS
        var cB = Customer()
        cB.name = "Fjord Design AS"
        cB.organizationNumber = "876543214"
        cB.address = "Fjordgata 4"
        cB.postalCode = "5000"
        cB.city = "Bergen"
        try LedgerEngine.saveCustomer(cB, state: &state)

        // Customer C-C: Vestfold Media AS
        var cC = Customer()
        cC.name = "Vestfold Media AS"
        cC.organizationNumber = "912345688"
        cC.address = "Medieveien 2"
        cC.postalCode = "3100"
        cC.city = "Tønsberg"
        try LedgerEngine.saveCustomer(cC, state: &state)

        // Supplier S-A: Kontorpartner AS
        var sA = Supplier()
        sA.name = "Kontorpartner AS"
        sA.organizationNumber = "923456783"
        sA.address = "Kontorveien 8"
        sA.postalCode = "7000"
        sA.city = "Trondheim"
        state.suppliers.append(sA)

        // Supplier S-B: Nordic Supplies AS
        var sB = Supplier()
        sB.name = "Nordic Supplies AS"
        sB.organizationNumber = "934567897"
        sB.address = "Industriveien 12"
        sB.postalCode = "4000"
        sB.city = "Stavanger"
        state.suppliers.append(sB)

        return (state, Parties(customerA: cA, customerB: cB, customerC: cC, supplierA: sA, supplierB: sB))
    }

    private func createSalesInvoice(
        customer: Customer,
        netOre: Int64,
        taxCode: VATCode = .output25,
        date: String = "2026-06-15",
        description: String = "Konsulenttjenester",
        state: inout LedgerState
    ) throws -> SalesDocument {
        var line = InvoiceLine()
        line.description = description
        line.quantity = 1
        line.unitPriceOre = netOre
        line.taxCode = taxCode

        var draft = InvoiceDraft()
        draft.customerID = customer.id
        draft.invoiceDate = date
        draft.deliveryDate = date
        draft.dueDate = "2026-06-29"
        draft.lines = [line]
        draft.attachmentPaths = []
        try LedgerEngine.saveDraft(draft, state: &state)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: date, state: &state)
    }

    private func createUnallocatedReceipt(
        customer: Customer,
        amountOre: Int64,
        date: String = "2026-06-16",
        reference: String = "BANK-REC",
        evidence: String? = nil,
        repo: LocalRepository? = nil,
        verified: Bool = true,
        state: inout LedgerState
    ) throws -> (JournalEntry, PostingReference) {
        let evidencePath: String
        if let repo = repo {
            let tempFile = repo.directory.appendingPathComponent(".temp-evidence-\(UUID().uuidString).pdf")
            try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: tempFile)
            defer { try? FileManager.default.removeItem(at: tempFile) }
            evidencePath = try repo.importAttachment(from: tempFile)
        } else {
            evidencePath = evidence ?? "Bilag/\(UUID().uuidString.lowercased()).pdf"
        }
        let entry = try LedgerEngine.postFreeEntry(
            date: date,
            memo: "Kunde innbetaling",
            reference: reference,
            postings: [
                Posting(account: "1920", amountOre: amountOre),
                Posting(account: "1500", amountOre: -amountOre)
            ],
            attachmentPaths: [],
            state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)
        if verified {
            _ = try LedgerEngine.attributePosting(
                source: sourceRef,
                counterpartyID: customer.id,
                sourceReference: reference,
                eventType: "receipt",
                provenance: "userVerified",
                evidencePaths: [evidencePath],
                verified: true,
                state: &state
            )
        }
        return (entry, sourceRef)
    }

    private func createPurchase(
        supplier: Supplier,
        grossOre: Int64,
        taxCode: VATCode = .input25,
        date: String = "2026-06-15",
        state: inout LedgerState
    ) throws -> PurchaseRecord {
        var line = PurchaseLine()
        line.description = "Varer"
        line.expenseAccount = "4000"
        line.grossOre = grossOre
        line.taxCode = taxCode

        var draft = PurchaseDraft()
        draft.supplierName = supplier.name
        draft.supplierOrganizationNumber = supplier.organizationNumber
        draft.invoiceNumber = "LEV-\(UUID().uuidString.prefix(6))"
        draft.invoiceDate = date
        draft.dueDate = "2026-06-29"
        draft.lines = [line]
        draft.attachmentPaths = ["Bilag/\(UUID().uuidString.lowercased()).pdf"]

        return try PurchaseEngine.post(draft, in: &state)
    }

    private func createUnallocatedDisbursement(
        supplier: Supplier,
        amountOre: Int64,
        date: String = "2026-06-16",
        reference: String = "BANK-DISB",
        evidence: String = "Bilag/\(UUID().uuidString.lowercased()).pdf",
        verified: Bool = true,
        state: inout LedgerState
    ) throws -> (JournalEntry, PostingReference) {
        let entry = try LedgerEngine.postFreeEntry(
            date: date,
            memo: "Leverandørutbetaling",
            reference: reference,
            postings: [
                Posting(account: "2400", amountOre: amountOre),
                Posting(account: "1920", amountOre: -amountOre)
            ],
            attachmentPaths: [],
            state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 0)
        if verified {
            _ = try LedgerEngine.attributePosting(
                source: sourceRef,
                counterpartyID: supplier.id,
                sourceReference: reference,
                eventType: "disbursement",
                provenance: "userVerified",
                evidencePaths: [evidence],
                verified: true,
                state: &state
            )
        }
        return (entry, sourceRef)
    }

    private func glBalance(account: String, in state: LedgerState) -> Int64 {
        state.journal.flatMap(\.postings).filter { $0.account == account }.map(\.amountOre).reduce(0, +)
    }

    // MARK: - 4. Positive Test Scenarios (T01 - T10)

    func testT01_FullSalesAllocationAndUnlink() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)

        let (_, sourceRef) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)
        let assessBefore = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assessBefore.availableOre, 125_000)

        let journalCountBefore = state.journal.count
        let gl1500Before = glBalance(account: "1500", in: state)
        let gl2700Before = glBalance(account: "2700", in: state)

        // LINK
        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        )

        // Expected invariants
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
        let assessAfter = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assessAfter.availableOre, 0)
        XCTAssertEqual(state.journal.count, journalCountBefore, "No new journal entries may be created")
        XCTAssertEqual(glBalance(account: "1500", in: state), gl1500Before, "1500 GL balance must remain unchanged")
        XCTAssertEqual(glBalance(account: "2700", in: state), gl2700Before, "Output VAT balance must remain unchanged")
        XCTAssertEqual(state.openItemAllocations.count, 1)

        // UNLINK
        let unlink = try LedgerEngine.unlinkAllocation(
            allocationID: alloc.id,
            effectiveDate: "2026-06-17",
            reason: "Kunde betalte feil faktura",
            state: &state
        )
        XCTAssertEqual(unlink.allocationID, alloc.id)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)
        let assessUnlinked = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-17", state: state)
        XCTAssertEqual(assessUnlinked.availableOre, 125_000)
        XCTAssertEqual(state.journal.count, journalCountBefore)
        XCTAssertEqual(state.openItemAllocations.count, 1)
        XCTAssertEqual(state.openItemAllocationUnlinks.count, 1)
    }

    func testT02_FullPurchaseAllocationAndUnlink() throws {
        var (state, parties) = try createTestEnvironment()
        let purchase = try createPurchase(supplier: parties.supplierA, grossOre: 125_000, state: &state)
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 125_000)

        let (_, sourceRef) = try createUnallocatedDisbursement(supplier: parties.supplierA, amountOre: 125_000, state: &state)
        let assessBefore = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assessBefore.availableOre, 125_000)

        let journalCountBefore = state.journal.count
        let gl2400Before = glBalance(account: "2400", in: state)
        let gl2710Before = glBalance(account: "2710", in: state)

        // LINK
        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .purchase,
            targetID: purchase.id,
            source: sourceRef,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        )

        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        let assessAfter = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assessAfter.availableOre, 0)
        XCTAssertEqual(state.journal.count, journalCountBefore)
        XCTAssertEqual(glBalance(account: "2400", in: state), gl2400Before)
        XCTAssertEqual(glBalance(account: "2710", in: state), gl2710Before)

        // UNLINK
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: alloc.id,
            effectiveDate: "2026-06-17",
            reason: "Feilutbetaling",
            state: &state
        )
        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 125_000)
        let assessUnlinked = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-17", state: state)
        XCTAssertEqual(assessUnlinked.availableOre, 125_000)
        XCTAssertEqual(state.journal.count, journalCountBefore)
    }

    func testT03_TwoPartialReceiptsToSingleInvoice() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)

        let (_, r101) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 70_000, reference: "R-101", state: &state)
        let (_, r102) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 55_000, reference: "R-102", state: &state)

        // LINK R-101 (700 NOK)
        let a101 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: r101,
            amountOre: 70_000,
            effectiveDate: "2026-06-16",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 55_000)

        // LINK R-102 (550 NOK)
        let a102 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: r102,
            amountOre: 55_000,
            effectiveDate: "2026-06-16",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)

        // UNLINK R-101
        _ = try LedgerEngine.unlinkAllocation(allocationID: a101.id, effectiveDate: "2026-06-17", reason: "R-101 avkoblet", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 70_000)

        // UNLINK R-102
        _ = try LedgerEngine.unlinkAllocation(allocationID: a102.id, effectiveDate: "2026-06-17", reason: "R-102 avkoblet", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 125_000)
    }

    func testT04_OneReceiptSplitAcrossTwoInvoices() throws {
        var (state, parties) = try createTestEnvironment()
        let s201 = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state) // Total 1,250 NOK
        let s202 = try createSalesInvoice(customer: parties.customerA, netOre: 60_000, state: &state)  // Total 750 NOK

        let (_, r201) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 200_000, reference: "R-201", state: &state) // 2,000 NOK

        let assess0 = try AllocationEligibilityValidator.assess(source: r201, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: s201.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess0.availableOre, 200_000)

        // Allocate 1,250 NOK to S-201
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: s201.id,
            source: r201,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: s201.id, state: state), 0)

        let assess1 = try AllocationEligibilityValidator.assess(source: r201, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: s202.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess1.availableOre, 75_000)

        // Allocate 750 NOK to S-202
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: s202.id,
            source: r201,
            amountOre: 75_000,
            effectiveDate: "2026-06-16",
            state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: s202.id, state: state), 0)

        let assess2 = try AllocationEligibilityValidator.assess(source: r201, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: s202.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess2.availableOre, 0)

        // Attempt another allocation of 1 øre (0.01 NOK) -> REJECT
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: s201.id,
            source: r201,
            amountOre: 1,
            effectiveDate: "2026-06-16",
            state: &state
        ))
    }

    func testT05_MultipleSourcesToSingleInvoice() throws {
        var (state, parties) = try createTestEnvironment()
        // Invoice 2,500.00 NOK (200,000 net + 50,000 vat)
        let invoice = try createSalesInvoice(customer: parties.customerB, netOre: 200_000, state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 250_000)

        let (_, r301) = try createUnallocatedReceipt(customer: parties.customerB, amountOre: 100_000, reference: "R-301", state: &state)
        let (_, r302) = try createUnallocatedReceipt(customer: parties.customerB, amountOre: 150_000, reference: "R-302", state: &state)

        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: r301, amountOre: 100_000, effectiveDate: "2026-06-16", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 150_000)

        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: r302, amountOre: 150_000, effectiveDate: "2026-06-16", state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)

        // Cannot allocate again
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: r301, amountOre: 1, effectiveDate: "2026-06-16", state: &state))
    }

    func testT06_OneOrePrecisionAndFormatting() throws {
        var (state, parties) = try createTestEnvironment()
        // Issue invoice for 34 øre (0.34 NOK) without tax
        let invoice = try createSalesInvoice(customer: parties.customerC, netOre: 34, taxCode: .none, state: &state)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 34)

        let (_, r401) = try createUnallocatedReceipt(customer: parties.customerC, amountOre: 1, reference: "R-401", state: &state)  // 1 øre
        let (_, r402) = try createUnallocatedReceipt(customer: parties.customerC, amountOre: 33, reference: "R-402", state: &state) // 33 øre

        // Allocate 1 øre
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: r401, amountOre: 1, effectiveDate: "2026-06-16", state: &state)
        let outstandingAfter1 = LedgerEngine.outstanding(invoiceID: invoice.id, state: state)
        XCTAssertEqual(outstandingAfter1, 33)

        // Verify formatting of 33 øre is non-zero
        let formatted = String(format: "%.2f kr", Double(outstandingAfter1) / 100.0).replacingOccurrences(of: ".", with: ",")
        XCTAssertEqual(formatted, "0,33 kr")
        XCTAssertNotEqual(formatted, "0,00 kr")

        // Allocate remaining 33 øre
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: r402, amountOre: 33, effectiveDate: "2026-06-16", state: &state)
        let outstandingAfter2 = LedgerEngine.outstanding(invoiceID: invoice.id, state: state)
        XCTAssertEqual(outstandingAfter2, 0)
        XCTAssertFalse(outstandingAfter2.signum() < 0)
    }

    func testT07_IdempotentRepeatAndSubsequentRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        let idempotencyKey = UUID()

        // 1st submit
        let alloc1 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: idempotencyKey,
            targetKind: .invoice,
            targetID: invoice.id,
            source: receipt,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        )

        // 2nd submit with SAME idempotency key -> returns existing allocation
        let alloc2 = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: idempotencyKey,
            targetKind: .invoice,
            targetID: invoice.id,
            source: receipt,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        )
        XCTAssertEqual(alloc1.id, alloc2.id)
        XCTAssertEqual(state.openItemAllocations.count, 1)

        // 3rd submit with NEW idempotency key -> rejects due to 0 remaining availability
        let newKey = UUID()
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: newKey,
            targetKind: .invoice,
            targetID: invoice.id,
            source: receipt,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        ))
    }

    func testT08_RestartAndDiskPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("K1StressT08-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var repository: LocalRepository? = try LocalRepository(directory: tempDir)
        let loaded = try repository!.load()

        var (envState, parties) = try createTestEnvironment()
        envState.revision = loaded.revision
        var state = try repository!.commit(envState)

        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, repo: repository, state: &state)
        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repository!.commit(state)
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state)

        let committedState = try repository!.commit(state)
        XCTAssertEqual(committedState.openItemAllocations.count, 1)

        repository = nil

        // Fresh store / reload
        let freshRepo = try LocalRepository(directory: tempDir)
        let loadedState = try freshRepo.load()
        XCTAssertEqual(loadedState.openItemAllocations.count, 1)
        XCTAssertEqual(loadedState.journal.count, committedState.journal.count)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: loadedState), 0)
    }

    func testT09_BackupAndRestoreAccountingEquivalence() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("K1StressT09-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repoDir = tempDir.appendingPathComponent("Data", isDirectory: true)
        let repository = try LocalRepository(directory: repoDir)
        let loaded = try repository.load()

        var (envState, parties) = try createTestEnvironment()
        envState.revision = loaded.revision
        var state = try repository.commit(envState)

        // 3 invoices, 3 receipts: 2 fully allocated, 1 partially allocated, 1 unlinked
        let inv1 = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let inv2 = try createSalesInvoice(customer: parties.customerB, netOre: 100_000, state: &state)
        let inv3 = try createSalesInvoice(customer: parties.customerC, netOre: 100_000, state: &state)

        let (_, rec1) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, reference: "REC-1", repo: repository, state: &state)
        let (_, rec2) = try createUnallocatedReceipt(customer: parties.customerB, amountOre: 125_000, reference: "REC-2", repo: repository, state: &state)
        let (_, rec3) = try createUnallocatedReceipt(customer: parties.customerC, amountOre: 125_000, reference: "REC-3", repo: repository, state: &state)
        let (_, _) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 50_000, reference: "REC-UNALLOC", repo: repository, state: &state)

        // FIX2-C: journals persist first — a settlement event anchors to the ledger as persisted before its own transaction.
        state = try repository.commit(state)
        let a1 = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: inv1.id, source: rec1, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state)
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: inv2.id, source: rec2, amountOre: 50_000, effectiveDate: "2026-06-16", state: &state) // partial
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: inv3.id, source: rec3, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state)

        // Historical unlink on a1
        _ = try LedgerEngine.unlinkAllocation(allocationID: a1.id, effectiveDate: "2026-06-17", reason: "Unlink for test", state: &state)

        // Save repository
        state = try repository.commit(state)

        // Export backup to directory outside Data
        let backupDir = tempDir.appendingPathComponent("Backup", isDirectory: true)
        try repository.backup(to: backupDir)
        try LocalRepository.verifyBackup(at: backupDir)

        // Restore into fresh destination outside Data
        let restoredDir = tempDir.appendingPathComponent("Restored", isDirectory: true)
        try LocalRepository.restoreBackup(at: backupDir, to: restoredDir)
        let restoredRepo = try LocalRepository(directory: restoredDir)
        let restoredState = try restoredRepo.load()

        XCTAssertEqual(restoredState.openItemAllocations.count, state.openItemAllocations.count)
        XCTAssertEqual(restoredState.openItemAllocationUnlinks.count, state.openItemAllocationUnlinks.count)
        XCTAssertEqual(restoredState.postingAttributions.count, state.postingAttributions.count)
        XCTAssertEqual(restoredState.journal.count, state.journal.count)

        // Balances match exactly
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: inv1.id, state: restoredState), 125_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: inv2.id, state: restoredState), 75_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: inv3.id, state: restoredState), 0)
    }

    func testT10_BankReconciliationIndependence() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (receiptEntry, sourceRef) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        // Match receipt to bank statement line
        let bankID = state.company.effectiveBankAccounts.first(where: { $0.accountCode == "1920" })?.id
        let bankLine = BankStatementLine(date: "2026-06-16", description: "Innbetaling kunde", amountOre: 125_000)
        let statement = BankStatement(account: "1920", bankAccountID: bankID, fileName: "bank.csv", lines: [bankLine])
        try state.addBankStatement(statement)
        try state.matchBankLine(statementID: statement.id, lineID: bankLine.id, journalID: receiptEntry.id)

        XCTAssertEqual(state.bankStatements[0].matches.count, 1)
        XCTAssertEqual(state.bankStatements[0].matches[0].journalID, receiptEntry.id)

        // LINK
        let alloc = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: sourceRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state)
        XCTAssertEqual(state.bankStatements[0].matches.count, 1)
        XCTAssertEqual(state.bankStatements[0].matches[0].journalID, receiptEntry.id)

        // UNLINK
        _ = try LedgerEngine.unlinkAllocation(allocationID: alloc.id, effectiveDate: "2026-06-17", reason: "Feil bilag", state: &state)
        XCTAssertEqual(state.bankStatements[0].matches.count, 1)
        XCTAssertEqual(state.bankStatements[0].matches[0].journalID, receiptEntry.id)
    }

    // MARK: - 5. Negative and Adversarial Scenarios (N01 - N18)

    func testN01_WrongCustomerRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state) // For Customer A
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerB, amountOre: 125_000, state: &state) // For Customer B

        let assess = try AllocationEligibilityValidator.assess(source: receipt, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess.status, .manualReview)

        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))
    }

    func testN02_SameDisplayNameDifferentIDsRejection() throws {
        var (state, parties) = try createTestEnvironment()
        // Create another customer with same name "Nordlys Studio AS" but different ID and org
        var cDup = Customer()
        cDup.name = "Nordlys Studio AS"
        cDup.organizationNumber = "912345688"
        cDup.address = "Annen gate 1"
        cDup.postalCode = "0150"
        cDup.city = "Oslo"
        try LedgerEngine.saveCustomer(cDup, state: &state)

        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: cDup, amountOre: 125_000, state: &state)

        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))
    }

    func testN03_AlreadyConsumedLegacyPaymentRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let payment = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2026-06-16", amountOre: 125_000, account: "1920", state: &state)
        let paymentJournal = try XCTUnwrap(state.journal.first { $0.id == payment.journalID })
        let sourceRef = PostingReference(journalID: paymentJournal.id, postingIndex: 1) // Credit 1500

        let assess = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess.status, .legacyConsumed)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: sourceRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))
    }

    func testN04_AlreadyConsumedCreditNoteRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let lineID = try XCTUnwrap(invoice.lines.first?.id)
        let creditDoc = try LedgerEngine.creditInvoice(invoiceID: invoice.id, quantities: [lineID: 1], on: "2026-06-16", reason: "Feillevering", state: &state)
        let creditJournal = try XCTUnwrap(state.journal.first { $0.id == creditDoc.journalID })
        let sourceRef = PostingReference(journalID: creditJournal.id, postingIndex: 0) // 1500 posting

        let assess = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess.status, .legacyConsumed)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: sourceRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))
    }

    func testN05_AlreadyConsumedMotregningRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let supp = Supplier(name: parties.customerA.name, organizationNumber: parties.customerA.organizationNumber)
        state.suppliers.append(supp)
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let purchase = try createPurchase(supplier: supp, grossOre: 125_000, state: &state)

        let settlement = try NonCashSettlementEngine.create(
            id: UUID(),
            kind: .offset,
            purchaseID: purchase.id,
            invoiceID: invoice.id,
            date: "2026-06-16",
            amountOre: 125_000,
            reason: "Motregning avtale",
            attachmentPaths: ["Bilag/offset-agreement.pdf"],
            offsetAgreementConfirmed: true,
            state: &state
        )
        let settlementJournal = try XCTUnwrap(state.journal.first { $0.id == settlement.journalID })
        let sourceRef = PostingReference(journalID: settlementJournal.id, postingIndex: 1)

        let assess = try AllocationEligibilityValidator.assess(source: sourceRef, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state)
        XCTAssertEqual(assess.status, .legacyConsumed)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: sourceRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))
    }

    func testN06_WrongAccountingDirectionRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let purchase = try createPurchase(supplier: parties.supplierA, grossOre: 125_000, state: &state)

        // 1. Sales attempt from Debit 1500 (e.g. invoice's own debit posting)
        let invJournal = try XCTUnwrap(state.journal.first { $0.id == invoice.journalID })
        let debit1500Ref = PostingReference(journalID: invJournal.id, postingIndex: 0)
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(source: debit1500Ref, companyOrganizationNumber: state.company.organizationNumber, targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state))

        // 2. Purchase attempt from Credit 2400 (e.g. purchase's own credit posting)
        let purJournal = try XCTUnwrap(state.journal.first { $0.id == purchase.journalID })
        let credit2400Ref = PostingReference(journalID: purJournal.id, postingIndex: 2) // Credit 2400
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(source: credit2400Ref, companyOrganizationNumber: state.company.organizationNumber, targetKind: .purchase, targetID: purchase.id, effectiveDate: "2026-06-16", state: state))
    }

    func testN07_OverAllocationRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state) // 125,000 øre
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        // Attempt 125,001 øre (1 øre over outstanding)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_001, effectiveDate: "2026-06-16", state: &state))

        // Attempt when source capacity is only 50,000 øre
        let (_, smallReceipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 50_000, reference: "SMALL", state: &state)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: smallReceipt, amountOre: 50_001, effectiveDate: "2026-06-16", state: &state))
    }

    func testN08_MissingOrNonexistentEvidenceRejection() throws {
        var (state, parties) = try createTestEnvironment()
        _ = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16",
            memo: "Innbetaling uten vedlegg",
            reference: "NO-EVID",
            postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
            attachmentPaths: ["Bilag/valid-placeholder.pdf"],
            state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)

        // Attribute with empty evidence paths -> throws
        XCTAssertThrowsError(try LedgerEngine.attributePosting(
            source: sourceRef,
            counterpartyID: parties.customerA.id,
            sourceReference: "NO-EVID",
            evidencePaths: [],
            state: &state
        ))

        // Invalid path (absolute or path traversal) -> throws
        XCTAssertThrowsError(try LedgerEngine.attributePosting(
            source: sourceRef,
            counterpartyID: parties.customerA.id,
            sourceReference: "NO-EVID",
            evidencePaths: ["/etc/passwd"],
            state: &state
        ))
        XCTAssertThrowsError(try LedgerEngine.attributePosting(
            source: sourceRef,
            counterpartyID: parties.customerA.id,
            sourceReference: "NO-EVID",
            evidencePaths: ["../secret.pdf"],
            state: &state
        ))
    }

    func testN09_ForgedClientVerificationFlagCannotBypassValidation() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16",
            memo: "Unverified receipt",
            reference: "UNVERIFIED-1",
            postings: [Posting(account: "1920", amountOre: 125_000), Posting(account: "1500", amountOre: -125_000)],
            attachmentPaths: ["Bilag/valid.pdf"],
            state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)

        // A client payload cannot simply call allocateExistingPosting without verified attribution in state:
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        ))
    }

    func testN10_WrongOrganizationRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        // Assess with foreign company org number
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(
            source: receipt,
            companyOrganizationNumber: "999888772",
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2026-06-16",
            state: state
        ))
    }

    func testN11_ReversedSourceJournalRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (receiptEntry, receiptRef) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        // Reverse receipt entry
        _ = try LedgerEngine.reverseEntry(id: receiptEntry.id, on: "2026-06-17", reason: "Reversering av innbetaling", state: &state)

        // Attempt allocation from reversed journal -> throws
        XCTAssertThrowsError(try AllocationEligibilityValidator.assess(
            source: receiptRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2026-06-18",
            state: state
        ))
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: receiptRef,
            amountOre: 125_000,
            effectiveDate: "2026-06-18",
            state: &state
        ))
    }

    func testN12_SourceReversalAfterAllocationIsSafelyBlocked() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (receiptEntry, receiptRef) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        let alloc = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: receiptRef,
            amountOre: 125_000,
            effectiveDate: "2026-06-16",
            state: &state
        )

        // Reversal of receipt is rejected while active allocation exists!
        XCTAssertThrowsError(try LedgerEngine.reverseEntry(id: receiptEntry.id, on: "2026-06-17", reason: "Forsøk på reversering", state: &state))

        // Once unlinked, reversal succeeds safely:
        _ = try LedgerEngine.unlinkAllocation(allocationID: alloc.id, effectiveDate: "2026-06-17", reason: "Unlinked first", state: &state)
        XCTAssertNoThrow(try LedgerEngine.reverseEntry(id: receiptEntry.id, on: "2026-06-17", reason: "Nå tillatt", state: &state))
    }

    func testN13_StaleRevisionRejection() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("K1StressN13-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var repoA: LocalRepository? = try LocalRepository(directory: tempDir)
        let loaded = try repoA!.load()
        var (envState, parties) = try createTestEnvironment()
        envState.revision = loaded.revision
        var state = try repoA!.commit(envState)

        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, repo: repoA, state: &state)
        state = try repoA!.commit(state)

        // Snapshot of state at revision R
        var staleState = state

        // Close repoA to release lock so repoB can open
        repoA = nil

        let repoB = try LocalRepository(directory: tempDir)
        var stateB = try repoB.load()

        // Commit allocation in repoB (advances disk revision to R+1)
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &stateB)
        _ = try repoB.commit(stateB)

        // Attempting to commit with stale revision R throws
        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &staleState)
        XCTAssertThrowsError(try repoB.commit(staleState))
    }

    func testN14_DuplicateUnlinkRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)
        let alloc = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state)

        _ = try LedgerEngine.unlinkAllocation(allocationID: alloc.id, effectiveDate: "2026-06-17", reason: "Første gang", state: &state)

        // Duplicate unlink attempt -> throws
        XCTAssertThrowsError(try LedgerEngine.unlinkAllocation(allocationID: alloc.id, effectiveDate: "2026-06-17", reason: "Andre gang", state: &state))
    }

    func testN15_ClosedAccountingPeriodRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, date: "2026-01-15", state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, date: "2026-01-16", state: &state)

        // Close period: Term 1 of 2026 (Jan-Feb)
        var settlement = VATSettlement(period: VATPeriod(year: 2026, term: 1))
        settlement.status = .approved
        state.vatSettlements.append(settlement)

        // Attempt allocation in closed period -> throws
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .invoice,
            targetID: invoice.id,
            source: receipt,
            amountOre: 125_000,
            effectiveDate: "2026-01-20",
            state: &state
        ))
    }

    func testN16_InvalidPostingReferenceRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)

        // 1. Unknown journal ID
        let unknownRef = PostingReference(journalID: UUID(), postingIndex: 0)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: unknownRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))

        // 2. Negative posting index
        let negativeRef = PostingReference(journalID: invoice.journalID, postingIndex: -1)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: negativeRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))

        // 3. Index beyond posting count
        let outOfBoundsRef = PostingReference(journalID: invoice.journalID, postingIndex: 999)
        XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: outOfBoundsRef, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state))
    }

    func testN17_TamperedPersistedDataRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        // Tamper: Allocation amount exceeds source posting capacity
        var tamperedExceeding = state
        tamperedExceeding.openItemAllocations.append(OpenItemAllocation(
            id: UUID(),
            idempotencyKey: UUID(),
            companyOrganizationNumber: state.company.organizationNumber,
            openItemKind: .invoice,
            openItemID: invoice.id,
            source: receipt,
            amountOre: 999_999_999,
            effectiveDate: "2026-06-16",
            counterpartyID: parties.customerA.id,
            evidencePaths: ["Bilag/synthetic.pdf"]
        ))
        XCTAssertThrowsError(try LedgerEngine.validate(tamperedExceeding))

        // Tamper: Foreign company organization number
        var tamperedCompany = state
        tamperedCompany.openItemAllocations.append(OpenItemAllocation(
            id: UUID(),
            idempotencyKey: UUID(),
            companyOrganizationNumber: "999888772",
            openItemKind: .invoice,
            openItemID: invoice.id,
            source: receipt,
            amountOre: 10_000,
            effectiveDate: "2026-06-16",
            counterpartyID: parties.customerA.id,
            evidencePaths: ["Bilag/synthetic.pdf"]
        ))
        XCTAssertThrowsError(try LedgerEngine.validate(tamperedCompany))

        // Tamper: Duplicate allocation ID
        let duplicateID = UUID()
        var tamperedDuplicate = state
        let a1 = OpenItemAllocation(id: duplicateID, idempotencyKey: UUID(), companyOrganizationNumber: state.company.organizationNumber, openItemKind: .invoice, openItemID: invoice.id, source: receipt, amountOre: 10_000, effectiveDate: "2026-06-16", counterpartyID: parties.customerA.id, evidencePaths: ["Bilag/synthetic.pdf"])
        let a2 = OpenItemAllocation(id: duplicateID, idempotencyKey: UUID(), companyOrganizationNumber: state.company.organizationNumber, openItemKind: .invoice, openItemID: invoice.id, source: receipt, amountOre: 20_000, effectiveDate: "2026-06-16", counterpartyID: parties.customerA.id, evidencePaths: ["Bilag/synthetic.pdf"])
        tamperedDuplicate.openItemAllocations = [a1, a2]
        XCTAssertThrowsError(try LedgerEngine.validate(tamperedDuplicate))
    }

    func testN18_AttributionModificationsRejection() throws {
        var (state, parties) = try createTestEnvironment()
        let invoice = try createSalesInvoice(customer: parties.customerA, netOre: 100_000, state: &state)
        let (_, receipt) = try createUnallocatedReceipt(customer: parties.customerA, amountOre: 125_000, state: &state)

        _ = try LedgerEngine.allocateExistingPosting(idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id, source: receipt, amountOre: 125_000, effectiveDate: "2026-06-16", state: &state)

        // Attempting to re-attribute the source posting to Customer B while an allocation exists -> throws
        XCTAssertThrowsError(try LedgerEngine.attributePosting(
            source: receipt,
            counterpartyID: parties.customerB.id,
            sourceReference: "REASSIGN",
            evidencePaths: ["Bilag/receipt-evidence.pdf"],
            verified: true,
            state: &state
        ))
    }

    // MARK: - 6. Property-Based / Randomized Accounting Tests (500 Sequences)

    func testPropertyBasedRandomizedAllocationStress() throws {
        for seed in [UInt64(0x4B315354), UInt64(20261027), UInt64(81723), UInt64(42)] {
            // F-09: the same seed must replay identically — same operation
            // stream, same outcomes, same reference-model totals — in two
            // independently initialized runs.
            let first = try runStressTest(seed: seed)
            let second = try runStressTest(seed: seed)
            XCTAssertEqual(first, second, "Seed \(seed) did not replay identically")
        }
    }

    private func runStressTest(seed: UInt64) throws -> String {
        var rng = LCG(seed: seed)

        var (state, parties) = try createTestEnvironment()
        let customers = [parties.customerA, parties.customerB, parties.customerC]

        // Reference model tracking independently with pure integer arithmetic
        struct ReferenceInvoice {
            let id: UUID
            let customerID: UUID
            let totalOre: Int64
            var activeAllocatedOre: Int64 = 0
            var outstandingOre: Int64 { totalOre - activeAllocatedOre }
        }

        struct ReferenceSource {
            let ref: PostingReference
            let customerID: UUID
            let capacityOre: Int64
            var activeAllocatedOre: Int64 = 0
            var availableOre: Int64 { capacityOre - activeAllocatedOre }
        }

        struct ReferenceAllocation {
            let id: UUID
            let idempotencyKey: UUID
            let invoiceID: UUID
            let sourceRef: PostingReference
            let amountOre: Int64
            var isUnlinked: Bool = false
        }

        var refInvoices: [UUID: ReferenceInvoice] = [:]
        var refSources: [PostingReference: ReferenceSource] = [:]
        var refAllocations: [UUID: ReferenceAllocation] = [:]
        var activeAllocationsBySource: [PostingReference: [UUID]] = [:]
        // F-09: creation-order lists. Entity IDs are random UUIDs minted by
        // the engine, so selecting by UUID sort order would pick different
        // entities for the same seed on every run; creation order is stable.
        var invoiceOrder: [UUID] = []
        var sourceOrder: [PostingReference] = []
        var allocationOrder: [UUID] = []
        // Identity-independent operation trace: operation kind, entity
        // ordinals, amount, outcome, and the reference-model totals after
        // the operation. Two runs with the same seed must produce the same
        // trace even though their UUIDs differ.
        var trace = ""

        // Create 3 invoices (one for each customer)
        for customer in customers {
            let net = Int64(rng.next(min: 50_000, max: 200_000))
            let inv = try createSalesInvoice(customer: customer, netOre: net, state: &state)
            let gross = LedgerEngine.outstanding(invoiceID: inv.id, state: state)
            refInvoices[inv.id] = ReferenceInvoice(id: inv.id, customerID: customer.id, totalOre: gross)
            invoiceOrder.append(inv.id)
        }

        // Create 4 unallocated receipts across customers
        for i in 0..<4 {
            let cust = customers[i % customers.count]
            let amt = Int64(rng.next(min: 30_000, max: 150_000))
            let (_, sRef) = try createUnallocatedReceipt(customer: cust, amountOre: amt, reference: "REC-\(i)", state: &state)
            refSources[sRef] = ReferenceSource(ref: sRef, customerID: cust.id, capacityOre: amt)
            activeAllocationsBySource[sRef] = []
            sourceOrder.append(sRef)
        }

        let initial1500 = glBalance(account: "1500", in: state)
        let initial2400 = glBalance(account: "2400", in: state)
        let initialJournalCount = state.journal.count

        let totalOperations = 500
        var operationsAttempted = 0
        var successfulLinks = 0
        var successfulUnlinks = 0
        var expectedRejections = 0
        var idempotentReplays = 0
        var noOps = 0

        for _ in 0..<totalOperations {
            operationsAttempted += 1
            let opType = rng.next(min: 0, max: 4) // 0,1,2 = LINK, 3 = UNLINK, 4 = REPEAT

            if opType <= 2 {
                // Deterministic selection by creation order (see F-09 note at
                // the fixture setup): UUID order is random across runs.
                let invList = invoiceOrder.compactMap { refInvoices[$0] }
                let srcList = sourceOrder.compactMap { refSources[$0] }
                let inv = invList[Int(rng.next(min: 0, max: UInt64(invList.count - 1)))]
                let src = srcList[Int(rng.next(min: 0, max: UInt64(srcList.count - 1)))]

                let isSameCustomer = (inv.customerID == src.customerID)
                let maxPossible = min(inv.outstandingOre, src.availableOre)

                let requestedAmount: Int64
                let isOverAllocation: Bool
                if maxPossible > 0 && rng.next(min: 0, max: 10) > 2 {
                    // Valid amount within bounds
                    requestedAmount = Int64(rng.next(min: 1, max: UInt64(maxPossible)))
                    isOverAllocation = false
                } else {
                    // Adversarial amount (either 0, over capacity, or over outstanding)
                    requestedAmount = maxPossible + Int64(rng.next(min: 1, max: 10_000))
                    isOverAllocation = true
                }

                let idKey = deterministicUUID(rng: &rng)
                let allocID = deterministicUUID(rng: &rng)

                if isSameCustomer && !isOverAllocation && requestedAmount > 0 {
                    // EXPECT SUCCESS
                    let result = try LedgerEngine.allocateExistingPosting(
                        id: allocID,
                        idempotencyKey: idKey,
                        targetKind: .invoice,
                        targetID: inv.id,
                        source: src.ref,
                        amountOre: requestedAmount,
                        effectiveDate: "2026-06-17",
                        state: &state
                    )
                    XCTAssertEqual(result.amountOre, requestedAmount)
                    successfulLinks += 1
                    allocationOrder.append(allocID)
                    trace += "L\(invoiceOrder.firstIndex(of: inv.id)!):\(sourceOrder.firstIndex(of: src.ref)!):\(requestedAmount):ok;"

                    // Update reference model
                    refInvoices[inv.id]?.activeAllocatedOre += requestedAmount
                    refSources[src.ref]?.activeAllocatedOre += requestedAmount
                    refAllocations[allocID] = ReferenceAllocation(id: allocID, idempotencyKey: idKey, invoiceID: inv.id, sourceRef: src.ref, amountOre: requestedAmount)
                    activeAllocationsBySource[src.ref, default: []].append(allocID)
                } else {
                    // EXPECT REJECTION
                    expectedRejections += 1
                    trace += "L\(invoiceOrder.firstIndex(of: inv.id)!):\(sourceOrder.firstIndex(of: src.ref)!):\(requestedAmount):rej;"
                    XCTAssertThrowsError(try LedgerEngine.allocateExistingPosting(
                        id: allocID,
                        idempotencyKey: idKey,
                        targetKind: .invoice,
                        targetID: inv.id,
                        source: src.ref,
                        amountOre: requestedAmount,
                        effectiveDate: "2026-06-17",
                        state: &state
                    ))
                }

            } else if opType == 3 {
                // UNLINK in creation order (deterministic across runs)
                let activeAllocIDs = allocationOrder.filter { refAllocations[$0]?.isUnlinked == false }
                if !activeAllocIDs.isEmpty {
                    let chosenID = activeAllocIDs[Int(rng.next(min: 0, max: UInt64(activeAllocIDs.count - 1)))]
                    let refAlloc = refAllocations[chosenID]!

                    let unlinkResult = try LedgerEngine.unlinkAllocation(
                        allocationID: chosenID,
                        effectiveDate: "2026-06-17",
                        reason: "Stress test unlink",
                        state: &state
                    )
                    XCTAssertEqual(unlinkResult.allocationID, chosenID)
                    successfulUnlinks += 1
                    trace += "U\(allocationOrder.firstIndex(of: chosenID)!):ok;"

                    // Update reference model
                    refAllocations[chosenID]?.isUnlinked = true
                    refInvoices[refAlloc.invoiceID]?.activeAllocatedOre -= refAlloc.amountOre
                    refSources[refAlloc.sourceRef]?.activeAllocatedOre -= refAlloc.amountOre
                    activeAllocationsBySource[refAlloc.sourceRef]?.removeAll(where: { $0 == chosenID })
                } else {
                    // Try unlinking unknown ID -> expects rejection
                    expectedRejections += 1
                    trace += "U:rej;"
                    XCTAssertThrowsError(try LedgerEngine.unlinkAllocation(
                        allocationID: deterministicUUID(rng: &rng),
                        effectiveDate: "2026-06-17",
                        reason: "Nonexistent",
                        state: &state
                    ))
                }

            } else {
                // REPEAT IDEMPOTENT REQUEST OR DUPLICATE UNLINK
                let existingAllocs = allocationOrder.compactMap { refAllocations[$0] }
                if !existingAllocs.isEmpty {
                    let sample = existingAllocs[Int(rng.next(min: 0, max: UInt64(existingAllocs.count - 1)))]
                    if !sample.isUnlinked {
                        // Replay same idempotency key -> returns existing
                        let replayed = try LedgerEngine.allocateExistingPosting(
                            idempotencyKey: sample.idempotencyKey,
                            targetKind: .invoice,
                            targetID: sample.invoiceID,
                            source: sample.sourceRef,
                            amountOre: sample.amountOre,
                            effectiveDate: "2026-06-17",
                            state: &state
                        )
                        XCTAssertEqual(replayed.id, sample.id)
                        idempotentReplays += 1
                        trace += "R\(allocationOrder.firstIndex(of: sample.id)!):replay;"
                    } else {
                        // Attempt duplicate unlink on already unlinked allocation -> REJECT
                        expectedRejections += 1
                        trace += "R\(allocationOrder.firstIndex(of: sample.id)!):rej;"
                        XCTAssertThrowsError(try LedgerEngine.unlinkAllocation(
                            allocationID: sample.id,
                            effectiveDate: "2026-06-17",
                            reason: "Duplicate unlink attempt",
                            state: &state
                        ))
                    }
                } else {
                    noOps += 1
                    trace += "N;"
                }
            }

            // --- INVARIANTS CHECKED AFTER EVERY SINGLE OPERATION ---

            // 1. Debit equals Credit on all journal entries
            for entry in state.journal {
                let sum = entry.postings.map(\.amountOre).reduce(0, +)
                XCTAssertEqual(sum, 0, "Journal entry #\(entry.number) must balance")
            }

            // 2 & 4. No source has negative available, and active allocations sum matches reference model
            for (sRef, refSrc) in refSources {
                let targetInvoiceID = refInvoices.keys.sorted(by: { $0.uuidString < $1.uuidString }).compactMap { refInvoices[$0] }.first(where: { $0.customerID == refSrc.customerID })!.id
                let assess = try AllocationEligibilityValidator.assess(
                    source: sRef,
                    companyOrganizationNumber: state.company.organizationNumber,
                    targetKind: .invoice,
                    targetID: targetInvoiceID,
                    effectiveDate: "2026-06-17",
                    state: state
                )
                XCTAssertGreaterThanOrEqual(assess.availableOre ?? 0, 0, "Available cannot be negative")
                XCTAssertEqual(assess.availableOre ?? 0, refSrc.availableOre, "Available must exactly match reference model")
            }

            // 3. No invoice has negative outstanding, and outstanding matches reference model
            for (invID, refInv) in refInvoices {
                let actualOutstanding = LedgerEngine.outstanding(invoiceID: invID, state: state)
                XCTAssertGreaterThanOrEqual(actualOutstanding, 0, "Outstanding cannot be negative")
                XCTAssertEqual(actualOutstanding, refInv.outstandingOre, "Outstanding must match reference model")
            }

            // 6. LINK/UNLINK does not modify general ledger balances
            XCTAssertEqual(glBalance(account: "1500", in: state), initial1500, "GL 1500 balance must remain untouched")
            XCTAssertEqual(glBalance(account: "2400", in: state), initial2400, "GL 2400 balance must remain untouched")
            XCTAssertEqual(state.journal.count, initialJournalCount, "No journals may be created by allocation operations")

            // 8. Full structural ledger validation passes
            XCTAssertNoThrow(try LedgerEngine.validate(state), "LedgerState must remain structurally valid")

            // F-09: extend the replay trace with the reference-model totals
            // after this operation.
            let totalOutstanding = refInvoices.values.reduce(Int64(0)) { $0 + $1.outstandingOre }
            let totalAvailable = refSources.values.reduce(Int64(0)) { $0 + $1.availableOre }
            trace += "|\(totalOutstanding):\(totalAvailable);"
        }

        // Full classification assertion - ALL operations accounted for
        XCTAssertEqual(successfulLinks + successfulUnlinks + expectedRejections + idempotentReplays + noOps, operationsAttempted)
        XCTAssertEqual(operationsAttempted, totalOperations)

        print("[K1 Stress Test] Seed: \(seed). Completed \(operationsAttempted) operations: \(successfulLinks) links, \(successfulUnlinks) unlinks, \(expectedRejections) rejected, \(idempotentReplays) replays, \(noOps) no-ops. Sum: \(successfulLinks + successfulUnlinks + expectedRejections + idempotentReplays + noOps)/\(totalOperations). All invariants held.")
        return trace
    }
}

private func deterministicUUID(rng: inout LCG) -> UUID {
    let u1 = rng.next()
    let u2 = rng.next()
    var bytes = [UInt8](repeating: 0, count: 16)
    for i in 0..<8 {
        bytes[i] = UInt8(truncatingIfNeeded: u1 >> (i * 8))
        bytes[i + 8] = UInt8(truncatingIfNeeded: u2 >> (i * 8))
    }
    bytes[6] = (bytes[6] & 0x0F) | 0x40
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
}

// Simple deterministic Linear Congruential Generator for reproducible pseudo-random numbers
private struct LCG {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
    mutating func next(min: UInt64, max: UInt64) -> UInt64 {
        guard max > min else { return min }
        return min + (next() % (max - min + 1))
    }
}
