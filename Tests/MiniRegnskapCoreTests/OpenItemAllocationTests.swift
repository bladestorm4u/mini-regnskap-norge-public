import XCTest
@testable import MiniRegnskapCore

final class OpenItemAllocationTests: XCTestCase {

    private func createTestBed() throws -> (LedgerState, Customer, Supplier) {
        var state = LedgerState()
        var company = Company()
        company.name = "TestBed AS"
        company.organizationNumber = "123456785"
        company.address = "Storgata 1"
        company.postalCode = "0150"
        company.city = "Oslo"
        company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)

        var customer = Customer()
        customer.name = "Synthetic Customer A"
        customer.organizationNumber = "987654325"
        customer.address = "Kundegata 10"
        customer.postalCode = "0160"
        customer.city = "Oslo"
        try LedgerEngine.saveCustomer(customer, state: &state)

        var supplier = Supplier()
        supplier.name = "Synthetic Supplier S"
        supplier.organizationNumber = "876543214"
        supplier.address = "Leverandørveien 5"
        supplier.postalCode = "5000"
        supplier.city = "Bergen"
        state.suppliers.append(supplier)

        return (state, customer, supplier)
    }

    func testScenarioA_SalesLinkExistingAndUnlink_AccountingIntegrity() throws {
        var (state, customer, _) = try createTestBed()

        // 1. Issue Sales Invoice for 1,000 NOK (100,000 øre)
        var line = InvoiceLine()
        line.description = "Konsulentbistand K1"
        line.quantity = 1
        line.unitPriceOre = 100_000
        line.taxCode = .none
        var draft = InvoiceDraft()
        draft.customerID = customer.id
        draft.invoiceDate = "2026-06-15"
        draft.deliveryDate = "2026-06-15"
        draft.dueDate = "2026-06-29"
        draft.lines = [line]
        draft.attachmentPaths = ["Bilag/invoice-doc.pdf"]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 100_000)

        // 2. Post separate unallocated receipt: Debit 1920 1,000 NOK, Credit 1500 -1,000 NOK
        let receiptEntry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16",
            memo: "Innbetaling fra kunde A",
            reference: "BANK-REC-01",
            postings: [
                Posting(account: "1920", amountOre: 100_000),
                Posting(account: "1500", amountOre: -100_000)
            ],
            attachmentPaths: ["Bilag/synthetic-receipt-evidence.pdf"],
            state: &state
        )

        let sourceRef = PostingReference(journalID: receiptEntry.id, postingIndex: 1)

        // Before attribution: manualReview
        let preAssess = try AllocationEligibilityValidator.assess(
            source: sourceRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2026-06-16",
            state: state
        )
        XCTAssertEqual(preAssess.status, .manualReview)
        XCTAssertNil(preAssess.availableOre)

        // Attribute posting to customer A with verified evidence
        let attribution = try LedgerEngine.attributePosting(
            source: sourceRef,
            counterpartyID: customer.id,
            sourceReference: "BANK-REC-01",
            eventType: "receipt",
            provenance: "userVerified",
            evidencePaths: ["Bilag/synthetic-receipt-evidence.pdf"],
            verified: true,
            state: &state
        )
        XCTAssertEqual(attribution.counterpartyID, customer.id)

        // Assess positive eligibility
        let assessment = try AllocationEligibilityValidator.assess(
            source: sourceRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2026-06-16",
            state: state
        )
        XCTAssertEqual(assessment.status, .eligible)
        XCTAssertEqual(assessment.availableOre, 100_000)
        XCTAssertEqual(assessment.legacyConsumedOre, 0)

        // Snapshot before linking
        let journalCountBefore = state.journal.count
        let gl1500Before = state.journal.flatMap(\.postings).filter { $0.account == "1500" }.map(\.amountOre).reduce(0, +)
        XCTAssertEqual(gl1500Before, 0) // Debit 100_000 from invoice + Credit -100_000 from receipt = 0
        XCTAssertEqual(state.openItemAllocations.count, 0)

        // 3. Execute LINK_EXISTING
        let allocKey = UUID()
        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: allocKey,
            targetKind: .invoice,
            targetID: invoice.id,
            source: sourceRef,
            amountOre: 100_000,
            effectiveDate: "2026-06-16",
            evidencePaths: ["Bilag/synthetic-receipt-evidence.pdf"],
            state: &state
        )

        // Verify Expected Results table
        XCTAssertEqual(allocation.amountOre, 100_000)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0) // 1,000 NOK -> 0 NOK
        let postLinkAssess = try AllocationEligibilityValidator.assess(
            source: sourceRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2026-06-16",
            state: state
        )
        XCTAssertEqual(postLinkAssess.availableOre, 0) // 1,000 NOK -> 0 NOK
        XCTAssertEqual(postLinkAssess.status, .legacyConsumed) // fully consumed
        XCTAssertEqual(state.journal.count, journalCountBefore) // 0 new journals created!
        let gl1500After = state.journal.flatMap(\.postings).filter { $0.account == "1500" }.map(\.amountOre).reduce(0, +)
        XCTAssertEqual(gl1500After, gl1500Before) // 0 NOK change to account 1500
        XCTAssertEqual(state.openItemAllocations.count, 1) // 1 active allocation

        // Original journals remain completely untouched
        XCTAssertEqual(state.journal[0].id, invoice.journalID)
        XCTAssertEqual(state.journal[1].id, receiptEntry.id)

        // 4. Execute UNLINK
        let unlink = try LedgerEngine.unlinkAllocation(
            allocationID: allocation.id,
            effectiveDate: "2026-06-17",
            reason: "Feilfordelt bilag - skal kobles til annet bilag",
            evidencePaths: ["Bilag/unlink-evidence.pdf"],
            state: &state
        )
        XCTAssertEqual(unlink.allocationID, allocation.id)

        // Expected results after unlink:
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 100_000) // returns to 1,000 NOK
        let postUnlinkAssess = try AllocationEligibilityValidator.assess(
            source: sourceRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice,
            targetID: invoice.id,
            effectiveDate: "2026-06-17",
            state: state
        )
        XCTAssertEqual(postUnlinkAssess.status, .eligible)
        XCTAssertEqual(postUnlinkAssess.availableOre, 100_000) // returns to 1,000 NOK
        XCTAssertEqual(state.journal.count, journalCountBefore) // journal count unchanged
        let gl1500AfterUnlink = state.journal.flatMap(\.postings).filter { $0.account == "1500" }.map(\.amountOre).reduce(0, +)
        XCTAssertEqual(gl1500AfterUnlink, gl1500Before) // account 1500 unchanged
        XCTAssertEqual(state.openItemAllocations.count, 1)
        XCTAssertEqual(state.openItemAllocationUnlinks.count, 1)
    }

    func testScenarioB_PurchaseLinkExistingAndUnlink_AccountingIntegrity() throws {
        var (state, _, supplier) = try createTestBed()

        // 1. Post Purchase Invoice for 1,000 NOK (100,000 øre)
        var line = PurchaseLine()
        line.description = "Varekjøp K1"
        line.expenseAccount = "4000"
        line.grossOre = 100_000
        var draft = PurchaseDraft()
        draft.supplierName = supplier.name
        draft.supplierOrganizationNumber = supplier.organizationNumber
        draft.invoiceNumber = "PUR-2026-01"
        draft.invoiceDate = "2026-06-15"
        draft.dueDate = "2026-06-29"
        draft.lines = [line]
        draft.attachmentPaths = ["Bilag/purchase-invoice.pdf"]
        let purchase = try PurchaseEngine.post(draft, in: &state)

        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 100_000)

        // 2. Post separate unallocated supplier disbursement: Debit 2400 1,000 NOK, Credit 1920 -1,000 NOK
        let paymentEntry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16",
            memo: "Utbetaling til leverandør S",
            reference: "BANK-PAY-01",
            postings: [
                Posting(account: "2400", amountOre: 100_000),
                Posting(account: "1920", amountOre: -100_000)
            ],
            attachmentPaths: ["Bilag/supplier-payment.pdf"],
            state: &state
        )

        let sourceRef = PostingReference(journalID: paymentEntry.id, postingIndex: 0)

        // Attribute posting to supplier S
        _ = try LedgerEngine.attributePosting(
            source: sourceRef,
            counterpartyID: supplier.id,
            sourceReference: "BANK-PAY-01",
            eventType: "disbursement",
            provenance: "userVerified",
            evidencePaths: ["Bilag/supplier-payment.pdf"],
            verified: true,
            state: &state
        )

        // Positive eligibility check
        let assessment = try AllocationEligibilityValidator.assess(
            source: sourceRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .purchase,
            targetID: purchase.id,
            effectiveDate: "2026-06-16",
            state: state
        )
        XCTAssertEqual(assessment.status, .eligible)
        XCTAssertEqual(assessment.availableOre, 100_000)

        let journalCountBefore = state.journal.count
        let gl2400Before = state.journal.flatMap(\.postings).filter { $0.account == "2400" }.map(\.amountOre).reduce(0, +)
        XCTAssertEqual(gl2400Before, 0) // Credit -100,000 from purchase + Debit 100,000 from payment = 0

        // 3. Execute LINK_EXISTING for purchase
        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(),
            targetKind: .purchase,
            targetID: purchase.id,
            source: sourceRef,
            amountOre: 100_000,
            effectiveDate: "2026-06-16",
            evidencePaths: ["Bilag/supplier-payment.pdf"],
            state: &state
        )

        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 0)
        XCTAssertEqual(state.journal.count, journalCountBefore)
        let gl2400After = state.journal.flatMap(\.postings).filter { $0.account == "2400" }.map(\.amountOre).reduce(0, +)
        XCTAssertEqual(gl2400After, gl2400Before)

        // 4. Unlink
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: allocation.id,
            effectiveDate: "2026-06-17",
            reason: "Feil allokering kjøp",
            evidencePaths: ["Bilag/unlink-purchase.pdf"],
            state: &state
        )

        XCTAssertEqual(PurchaseEngine.outstanding(purchaseID: purchase.id, in: state), 100_000)
        let postUnlinkAssess = try AllocationEligibilityValidator.assess(
            source: sourceRef,
            companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .purchase,
            targetID: purchase.id,
            effectiveDate: "2026-06-17",
            state: state
        )
        XCTAssertEqual(postUnlinkAssess.availableOre, 100_000)
        XCTAssertEqual(state.journal.count, journalCountBefore)
    }

    func testPartialAllocationAndOverAllocationRejection() throws {
        var (state, customer, _) = try createTestBed()

        var line = InvoiceLine(); line.description = "Deltjeneste"; line.quantity = 1; line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = "2026-06-15"; draft.deliveryDate = "2026-06-15"; draft.dueDate = "2026-06-29"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/inv.pdf"]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Delvis betaling", reference: "DEL-01",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: ["Bilag/part.pdf"], state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: sourceRef, counterpartyID: customer.id, evidencePaths: ["Bilag/part.pdf"], state: &state)

        // Allocate 400 NOK (40,000 øre)
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: sourceRef, amountOre: 40_000, effectiveDate: "2026-06-16", state: &state
        )

        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 60_000)

        let assess = try AllocationEligibilityValidator.assess(
            source: sourceRef, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice, targetID: invoice.id, effectiveDate: "2026-06-16", state: state
        )
        XCTAssertEqual(assess.availableOre, 60_000)
        XCTAssertEqual(assess.status, .eligible)

        // Attempting to allocate 70,000 øre (> available 60,000 øre) must throw
        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
                source: sourceRef, amountOre: 70_000, effectiveDate: "2026-06-16", state: &state
            )
        )
    }

    func testOneSourceAllocatedAcrossMultipleInvoices() throws {
        var (state, customer, _) = try createTestBed()

        // Invoice 1: 60,000 øre
        var line1 = InvoiceLine(); line1.description = "Faktura 1"; line1.quantity = 1; line1.unitPriceOre = 60_000; line1.taxCode = .none
        var draft1 = InvoiceDraft(); draft1.customerID = customer.id; draft1.invoiceDate = "2026-06-15"; draft1.deliveryDate = "2026-06-15"; draft1.dueDate = "2026-06-29"; draft1.lines = [line1]
        draft1.attachmentPaths = ["Bilag/inv1.pdf"]
        try LedgerEngine.saveDraft(draft1, state: &state)
        let inv1 = try LedgerEngine.issueInvoice(draftID: draft1.id, on: "2026-06-15", state: &state)

        // Invoice 2: 40,000 øre
        var line2 = InvoiceLine(); line2.description = "Faktura 2"; line2.quantity = 1; line2.unitPriceOre = 40_000; line2.taxCode = .none
        var draft2 = InvoiceDraft(); draft2.customerID = customer.id; draft2.invoiceDate = "2026-06-15"; draft2.deliveryDate = "2026-06-15"; draft2.dueDate = "2026-06-29"; draft2.lines = [line2]
        draft2.attachmentPaths = ["Bilag/inv2.pdf"]
        try LedgerEngine.saveDraft(draft2, state: &state)
        let inv2 = try LedgerEngine.issueInvoice(draftID: draft2.id, on: "2026-06-15", state: &state)

        // Single receipt of 100,000 øre
        let receipt = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Samlet innbetaling", reference: "SAMLE-01",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: ["Bilag/samle.pdf"], state: &state
        )
        let sourceRef = PostingReference(journalID: receipt.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: sourceRef, counterpartyID: customer.id, evidencePaths: ["Bilag/samle.pdf"], state: &state)

        // Allocate 60,000 øre to inv1
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: inv1.id,
            source: sourceRef, amountOre: 60_000, effectiveDate: "2026-06-16", state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: inv1.id, state: state), 0)

        // Allocate 40,000 øre to inv2
        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: inv2.id,
            source: sourceRef, amountOre: 40_000, effectiveDate: "2026-06-16", state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: inv2.id, state: state), 0)

        let finalAssess = try AllocationEligibilityValidator.assess(
            source: sourceRef, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice, targetID: inv1.id, effectiveDate: "2026-06-16", state: state
        )
        XCTAssertEqual(finalAssess.availableOre, 0)
        XCTAssertEqual(finalAssess.status, .legacyConsumed)
    }

    func testMultipleSourcesAllocatedToOneInvoice() throws {
        var (state, customer, _) = try createTestBed()

        var line = InvoiceLine(); line.description = "Stor faktura"; line.quantity = 1; line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = "2026-06-15"; draft.deliveryDate = "2026-06-15"; draft.dueDate = "2026-06-29"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/big.pdf"]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        let r1 = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Innbetaling 1", reference: "R1",
            postings: [Posting(account: "1920", amountOre: 60_000), Posting(account: "1500", amountOre: -60_000)],
            attachmentPaths: ["Bilag/r1.pdf"], state: &state
        )
        let ref1 = PostingReference(journalID: r1.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: ref1, counterpartyID: customer.id, evidencePaths: ["Bilag/r1.pdf"], state: &state)

        let r2 = try LedgerEngine.postFreeEntry(
            date: "2026-06-17", memo: "Innbetaling 2", reference: "R2",
            postings: [Posting(account: "1920", amountOre: 40_000), Posting(account: "1500", amountOre: -40_000)],
            attachmentPaths: ["Bilag/r2.pdf"], state: &state
        )
        let ref2 = PostingReference(journalID: r2.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: ref2, counterpartyID: customer.id, evidencePaths: ["Bilag/r2.pdf"], state: &state)

        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref1, amountOre: 60_000, effectiveDate: "2026-06-16", state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 40_000)

        _ = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: ref2, amountOre: 40_000, effectiveDate: "2026-06-17", state: &state
        )
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: state), 0)
    }

    func testWrongCounterpartyRejected() throws {
        var (state, customer1, _) = try createTestBed()

        var customer2 = Customer()
        customer2.name = "Annen Kunde B"
        customer2.organizationNumber = "912345688"
        customer2.address = "Annenveien 1"
        customer2.postalCode = "0250"
        customer2.city = "Oslo"
        try LedgerEngine.saveCustomer(customer2, state: &state)

        var line = InvoiceLine(); line.description = "Kunde 2 faktura"; line.quantity = 1; line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer2.id; draft.invoiceDate = "2026-06-15"; draft.deliveryDate = "2026-06-15"; draft.dueDate = "2026-06-29"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/c2.pdf"]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice2 = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        // Receipt attributed to customer 1
        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Kunde 1 betaling", reference: "C1-PAY",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: ["Bilag/c1.pdf"], state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: sourceRef, counterpartyID: customer1.id, evidencePaths: ["Bilag/c1.pdf"], state: &state)

        // Assessing against customer 2's invoice must return manualReview
        let assess = try AllocationEligibilityValidator.assess(
            source: sourceRef, companyOrganizationNumber: state.company.organizationNumber,
            targetKind: .invoice, targetID: invoice2.id, effectiveDate: "2026-06-16", state: state
        )
        XCTAssertEqual(assess.status, .manualReview)
        XCTAssertNil(assess.availableOre)

        // Trying to allocate must throw
        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice2.id,
                source: sourceRef, amountOre: 100_000, effectiveDate: "2026-06-16", state: &state
            )
        )
    }

    func testIdempotencyReturnsIdenticalAllocation() throws {
        var (state, customer, _) = try createTestBed()

        var line = InvoiceLine(); line.description = "Idempotens"; line.quantity = 1; line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = "2026-06-15"; draft.deliveryDate = "2026-06-15"; draft.dueDate = "2026-06-29"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/idemp.pdf"]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Innbetaling", reference: "IDEMP",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: ["Bilag/idemp.pdf"], state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: sourceRef, counterpartyID: customer.id, evidencePaths: ["Bilag/idemp.pdf"], state: &state)

        let key = UUID()
        let first = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: key, targetKind: .invoice, targetID: invoice.id,
            source: sourceRef, amountOre: 50_000, effectiveDate: "2026-06-16", state: &state
        )
        XCTAssertEqual(state.openItemAllocations.count, 1)

        // Repeating with identical key and arguments returns first without creating a second allocation
        let second = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: key, targetKind: .invoice, targetID: invoice.id,
            source: sourceRef, amountOre: 50_000, effectiveDate: "2026-06-16", state: &state
        )
        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(state.openItemAllocations.count, 1)

        // Repeating with same key but different amount throws error
        XCTAssertThrowsError(
            try LedgerEngine.allocateExistingPosting(
                idempotencyKey: key, targetKind: .invoice, targetID: invoice.id,
                source: sourceRef, amountOre: 20_000, effectiveDate: "2026-06-16", state: &state
            )
        )
    }

    func testLocalRepositoryPersistenceAndStaleRevisionConflict() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("K1-Repo-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repository = try LocalRepository(directory: dir)
        var state = try repository.load()

        var company = Company()
        company.name = "TestBed AS"
        company.organizationNumber = "123456785"
        company.address = "Storgata 1"
        company.postalCode = "0150"
        company.city = "Oslo"
        company.bankAccount = "12345678903"
        try LedgerEngine.saveCompany(company, state: &state)
        var customer = Customer()
        customer.name = "Testkunde"
        customer.organizationNumber = "987654325"
        customer.address = "Kundegata 10"
        customer.postalCode = "0160"
        customer.city = "Oslo"
        try LedgerEngine.saveCustomer(customer, state: &state)

        let pdfData = Data("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF".utf8)
        let docFile = dir.appendingPathComponent("doc.pdf")
        try pdfData.write(to: docFile)
        let docAttachment = try repository.importAttachment(from: docFile)

        var line = InvoiceLine(); line.description = "Test"; line.quantity = 1; line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = "2026-06-15"; draft.deliveryDate = "2026-06-15"; draft.dueDate = "2026-06-29"; draft.lines = [line]
        draft.attachmentPaths = [docAttachment]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        let persistFile = dir.appendingPathComponent("persist.pdf")
        try pdfData.write(to: persistFile)
        let persistAttachment = try repository.importAttachment(from: persistFile)

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Innbetaling", reference: "PERSIST",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: [persistAttachment], state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: sourceRef, counterpartyID: customer.id, evidencePaths: [persistAttachment], state: &state)

        // FIX2-C: journals persist first — a settlement event anchors to the
        // ledger as persisted before its own transaction.
        state = try repository.commit(state)
        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: sourceRef, amountOre: 100_000, effectiveDate: "2026-06-16",
            evidencePaths: [persistAttachment], state: &state
        )

        // Commit to repository
        state = try repository.commit(state)
        XCTAssertEqual(state.openItemAllocations.count, 1)

        // Reload from disk
        let reloaded = try repository.load()
        XCTAssertEqual(reloaded.openItemAllocations.count, 1)
        XCTAssertEqual(reloaded.openItemAllocations[0].id, allocation.id)
        XCTAssertEqual(LedgerEngine.outstanding(invoiceID: invoice.id, state: reloaded), 0)

        // Stale revision test: try to commit an outdated state
        var staleState = state
        staleState.revision = state.revision - 1
        XCTAssertThrowsError(try repository.commit(staleState))
    }

    func testBankMatchingRemainsIndependentOfAllocationAndUnlink() throws {
        var (state, customer, _) = try createTestBed()

        var line = InvoiceLine(); line.description = "Bank test"; line.quantity = 1; line.unitPriceOre = 100_000; line.taxCode = .none
        var draft = InvoiceDraft(); draft.customerID = customer.id; draft.invoiceDate = "2026-06-15"; draft.deliveryDate = "2026-06-15"; draft.dueDate = "2026-06-29"; draft.lines = [line]
        draft.attachmentPaths = ["Bilag/bank-test.pdf"]
        try LedgerEngine.saveDraft(draft, state: &state)
        let invoice = try LedgerEngine.issueInvoice(draftID: draft.id, on: "2026-06-15", state: &state)

        let entry = try LedgerEngine.postFreeEntry(
            date: "2026-06-16", memo: "Bank match receipt", reference: "BM-01",
            postings: [Posting(account: "1920", amountOre: 100_000), Posting(account: "1500", amountOre: -100_000)],
            attachmentPaths: ["Bilag/bm.pdf"], state: &state
        )
        let sourceRef = PostingReference(journalID: entry.id, postingIndex: 1)
        try LedgerEngine.attributePosting(source: sourceRef, counterpartyID: customer.id, evidencePaths: ["Bilag/bm.pdf"], state: &state)

        // Import a bank statement and match the receipt journal
        let bankID = try XCTUnwrap(state.company.effectiveBankAccounts.first?.id)
        let statementLine = BankStatementLine(id: UUID(), date: "2026-06-16", description: "Kunde A", amountOre: 100_000, reference: "BM-01")
        let statement = BankStatement(id: UUID(), account: "1920", bankAccountID: bankID, fileName: "test.csv", importedAt: "2026-06-16T10:00:00Z", lines: [statementLine])
        try state.addBankStatement(statement)
        try state.matchBankLine(statementID: statement.id, lineID: statementLine.id, journalID: entry.id)

        XCTAssertTrue(state.bankStatements[0].activeMatches.contains(where: { $0.journalID == entry.id }))

        // Allocate
        let allocation = try LedgerEngine.allocateExistingPosting(
            idempotencyKey: UUID(), targetKind: .invoice, targetID: invoice.id,
            source: sourceRef, amountOre: 100_000, effectiveDate: "2026-06-16", state: &state
        )
        // Bank match is untouched!
        XCTAssertTrue(state.bankStatements[0].activeMatches.contains(where: { $0.journalID == entry.id }))

        // Unlink
        _ = try LedgerEngine.unlinkAllocation(
            allocationID: allocation.id, effectiveDate: "2026-06-17", reason: "Bank test unlink", state: &state
        )
        // Bank match is STILL untouched!
        XCTAssertTrue(state.bankStatements[0].activeMatches.contains(where: { $0.journalID == entry.id }))
    }
}
