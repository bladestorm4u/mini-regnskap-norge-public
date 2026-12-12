import XCTest
@testable import MiniRegnskapCore

/// Round 9 — Core integrity remediation of the Round 8B audit
/// findings (directive MUSE_ROUND9_CORE_BANK_FINAL_REMEDIATION_
/// DIRECTIVE): P0-C1 (combined assessment+security tamper), P0-C3
/// (reminder evidence), P0-C4 (related-party origin) and P1-C5
/// (security chronology at validate). All fixtures are synthetic
/// TestBed data. Swift execution is Work's Round 9 audit; these
/// tests are delivered NOT_RUN from the implementation side.
/// Round 9 Architecture (§9.8): canonical encoding for this file's
/// state-unchanged assertions — see the note on canonicalEncode in
/// BadDebtTests.swift. The default encoder's key order made raw-byte
/// equality fail on unchanged states (Work's full-suite run);
/// sorted keys make the comparison test what it means.
func canonicalEncodeR9<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(value)
}

final class BadDebtRound9Tests: XCTestCase {

    private func issued(state: inout LedgerState, price: Int64 = 100_000, code: VATCode = .output25,
                        on: String = "2027-01-15") throws -> SalesDocument {
        let draft = try draftInvoice(state: &state, price: price, code: code, date: on)
        return try LedgerEngine.issueInvoice(draftID: draft.id, on: on, state: &state)
    }

    private func accounting(asOf: String = "2027-08-01") -> AccountingLossAssessment {
        BadDebtEngine.evaluateAccountingLoss(evidence: ["Inkassorapport uten dekning"], asOf: asOf)
    }

    private func eligibleVAT(_ invoice: SalesDocument, outstanding: Int64? = nil, secured: Int64 = 0,
                             asOf: String = "2027-08-01") -> VATAdjustmentAssessment {
        BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: outstanding ?? invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true, securedAmountOre: secured,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: asOf)
    }

    /// Round 9 Architecture (§4) fixture rule — see the note on
    /// recordSecurity in BadDebtTests: eligible bookings record the
    /// verified security position explicitly first.
    private func recordSecurity(state: inout LedgerState, invoice: SalesDocument, amount: Int64 = 0,
                                on: String = "2027-01-20") throws {
        _ = try BadDebtEngine.recordSecurityEvent(invoiceID: invoice.id, kind: .established,
            recoverableAmountOre: amount, effectiveOn: on, recordedOn: on,
            evidence: ["Sikkerhetsposisjon gjennomgått (dok. S-1)"], reviewer: "TestBed regnskapsfører",
            reviewerRole: "Regnskapsfører", attestationStatement: "Verifisert sikkerhetsposisjon",
            state: &state)
    }

    private func recordReminders(state: inout LedgerState, invoice: SalesDocument, dates: [String]) throws {
        for date in dates {
            _ = try BadDebtEngine.recordCollectionReminder(invoiceID: invoice.id, sentOn: date,
                recordedOn: date, evidence: ["Purring sendt (dok. P-\(date))"],
                reviewer: "TestBed regnskapsfører",
                reviewerRole: "Regnskapsfører",
                attestationStatement: "Purring bekreftet sendt",
                state: &state)
        }
    }

    // MARK: P0-C1 — combined tamper (Work Round 8B probe C1)

    /// Work's probe, both layers. The probe's helper fed the
    /// evaluator the invoice TOTAL (125 000) as "outstanding" after
    /// 50 000 was already paid, then edited BOTH assessment fields
    /// consistently (secured 50 000 → 0, eligible 75 000 → 125 000)
    /// and persisted a 75 000 write-off with a 15 000 correction.
    /// Round 9: (a) even the UNTAMPERED probe assessment is refused,
    /// because its stamped evaluated outstanding (125 000) does not
    /// equal the ledger's derived outstanding at the assessment
    /// date (75 000); (b) an honestly evaluated assessment whose two
    /// fields are then edited together is refused by the issuance
    /// registry, before any mutation; (c) the honest booking of
    /// 25 000 still succeeds afterwards with its 5 000 correction.
    func testR9CombinedTamperRejectedAtBothLayersAndHonestBookingSurvives() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        _ = try LedgerEngine.recordPayment(invoiceID: invoice.id, on: "2027-02-01",
                                           amountOre: 50_000, account: "1920", state: &state)

        // (a) The probe's own input error, untampered.
        let probeVat = eligibleVAT(invoice, outstanding: 125_000, secured: 50_000)
        XCTAssertEqual(probeVat.eligibleAmountOre, 75_000)
        let beforeA = try canonicalEncodeR9(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: probeVat, state: &state))
        XCTAssertEqual(try canonicalEncodeR9(state), beforeA)

        // (b) Honest evaluation, then the combined edit.
        let vat = eligibleVAT(invoice, outstanding: 75_000, secured: 50_000)
        XCTAssertEqual(vat.eligibleAmountOre, 25_000)
        var tampered = vat
        tampered.securedAmountOre = 0
        tampered.eligibleAmountOre = 125_000
        let beforeB = try canonicalEncodeR9(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: tampered, state: &state))
        XCTAssertEqual(try canonicalEncodeR9(state), beforeB)
        XCTAssertTrue(state.badDebtCases.isEmpty)
        XCTAssertTrue(state.securityEvents.isEmpty)

        // (c) The honest assessment still books — against the
        // recorded, verified security position (Round 9
        // Architecture §4: the Round 9 version established the
        // position at this booking; that path is removed, so the
        // fixture records the 50 000 øre position first).
        try recordSecurity(state: &state, invoice: invoice, amount: 50_000)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 25_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 5_000)
        try LedgerEngine.validate(state)
    }

    /// Single-field variation: raising ONLY the eligible amount of
    /// an issued assessment (the Round 8B arithmetic identity caught
    /// this one; the registry must too, unchanged).
    func testR9SingleFieldTamperRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = eligibleVAT(invoice, secured: 50_000)
        XCTAssertEqual(vat.eligibleAmountOre, 75_000)
        var inflated = vat
        inflated.eligibleAmountOre = invoice.totalOre
        let before = try canonicalEncodeR9(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: inflated, state: &state))
        XCTAssertEqual(try canonicalEncodeR9(state), before)
        XCTAssertTrue(state.badDebtCases.isEmpty)
    }

    /// A persisted case whose stored assessment claims eligibility
    /// beyond the receivable that existed at its write-off date is
    /// invalid at validate (commit/load depth), not only at the
    /// booking boundary.
    func testR9PersistedCaseEligibleBeyondReceivableRejectedAtValidate() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = eligibleVAT(invoice, secured: 50_000)
        try recordSecurity(state: &state, invoice: invoice, amount: 50_000)
        _ = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: 75_000,
            on: "2027-08-01", accounting: accounting(), incomeTax: IncomeTaxDeductionAssessment(),
            vat: vat, state: &state)
        try LedgerEngine.validate(state)
        var forged = state
        forged.badDebtCases[0].vat.eligibleAmountOre = 200_000 // more than the 125 000 receivable ever was
        XCTAssertThrowsError(try LedgerEngine.validate(forged))
    }

    // MARK: P0-C3 — reminder evidence (Work Round 8B probe C3)

    /// Work's Round 9 probe shape, one level deeper: three distinct
    /// TEXT references plus a fully structured interval review —
    /// everything Round 9 required — still booked nothing lawful,
    /// because the reminders existed only as strings on the
    /// assessment. Round 9 Architecture (§4.2) moves the facts into
    /// the ledger: without recorded CollectionReminderEvents the
    /// booking is refused even with distinct references and a real
    /// review; with the events recorded, the structured review is
    /// still required (a missing review is refused); and the fully
    /// documented ground then books with its 25 000 correction.
    /// The Round 9 pairwise-distinct-references rule is REMOVED by
    /// the same directive (several events may share one evidence
    /// file), so the successful booking below deliberately reuses
    /// one reference for all three reminders — the recorded events,
    /// not the strings, are the facts. (This test replaces
    /// testR9DuplicateReminderRefsAndBooleanOnlyReviewRejected;
    /// the rename and the changed premise are recorded in the
    /// remediation report's fixture diff.)
    func testR9ArchReminderFactsMustBeRecordedEvents() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        func groundB(refs: [String], review: ReminderIntervalReview?, eventIDs: [UUID]? = nil) -> VATAdjustmentAssessment {
            BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
                ground: .sixMonthsThreeReminders,
                reminderDates: ["2027-02-01", "2027-03-01", "2027-04-01"],
                reminderDocumentRefs: refs, normalIntervalsReviewed: true,
                intervalReview: review,
                collectionActivityDocumented: true,
                vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
                collectionReminderEventIDs: eventIDs,
                evidence: ["Purringer og inkassovarsel dokumentert"], asOf: "2027-09-01")
        }
        let review = ReminderIntervalReview(reviewer: "TestBed regnskapsfører", reviewedOn: "2027-08-15",
            rationale: "Purringsintervallene og inkassovarselet er gjennomgått mot fordringens historikk.")
        try recordSecurity(state: &state, invoice: invoice)

        // No recorded reminder events: refused despite distinct
        // references and a structured review.
        let unrecorded = groundB(refs: ["Purring 1 (dok. P-1)", "Purring 2 (dok. P-2)", "Inkassovarsel (dok. P-3)"], review: review)
        XCTAssertEqual(unrecorded.decision, .eligible)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: unrecorded, state: &state))

        // Events recorded; the structured review is still required.
        try recordReminders(state: &state, invoice: invoice, dates: ["2027-02-01", "2027-03-01", "2027-04-01"])
        let booleanOnly = groundB(refs: ["Purring 1 (dok. P-1)", "Purring 2 (dok. P-2)", "Inkassovarsel (dok. P-3)"], review: nil)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: booleanOnly, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)

        // Fully documented: one shared reference for all three
        // reminders is lawful now — the events are the facts.
        let reminderIDs = state.collectionReminderEvents.filter { $0.invoiceID == invoice.id }.map(\.id)
        let documented = groundB(refs: ["Purringer samlet (dok. P-1)", "Purringer samlet (dok. P-1)", "Purringer samlet (dok. P-1)"], review: review, eventIDs: reminderIDs)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-09-01", accounting: accounting(asOf: "2027-09-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: documented, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
        try LedgerEngine.validate(state)
    }

    // MARK: P1-C5 — security chronology at validate (Work probe C5)

    /// The recording API rejected effectiveOn after recordedOn in
    /// Round 8B, but a directly appended event bypassed it and
    /// committed. The invariant now lives in validate: the same
    /// hand-appended event fails LedgerEngine.validate outright.
    func testR9FutureEffectiveSecurityEventRejectedAtValidate() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let forged = SecurityEvent(recordedOn: "2027-01-20", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .established, recoverableAmountOre: 10_000,
            effectiveOn: "2027-08-01", evidence: ["Pant registrert (dok. S-1)"])
        var candidate = state
        candidate.securityEvents.append(forged)
        XCTAssertThrowsError(try LedgerEngine.validate(candidate))
        // The same event with lawful chronology validates.
        let lawful = SecurityEvent(recordedOn: "2027-08-01", companyOrganizationNumber: "123456785",
            invoiceID: invoice.id, kind: .established, recoverableAmountOre: 10_000,
            effectiveOn: "2027-08-01", evidence: ["Pant registrert (dok. S-1)"])
        candidate.securityEvents = [lawful]
        XCTAssertNoThrow(try LedgerEngine.validate(candidate))
    }

    // MARK: P0-C4 — related-party origin (Work Round 8B probe C4)

    /// Work's probe: a related-party invoice issued 15 Jan 2027 was
    /// assessed on 1 Mar 2029 — past the 24-month deadline — by
    /// claiming the VAT term was 2025, which selected the pre-2026
    /// law. Round 9 derives the origin from the original VAT
    /// posting: (a) an assessment ISSUED with the false claim is
    /// refused at booking (registry-clean, origin mismatch);
    /// (b) the same false claim edited into an honestly issued
    /// assessment is refused as well (registry).
    func testR9RelatedPartySpoofedOriginRejected() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let spoofed = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2025-01-15", vatPeriodYear: 2025,
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-03-01")
        XCTAssertEqual(spoofed.decision, .eligible) // the spoof still fools the decision layer alone
        XCTAssertTrue(spoofed.relatedParty)
        let before = try canonicalEncodeR9(state)
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2029-03-01", accounting: accounting(asOf: "2029-03-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: spoofed, state: &state))
        XCTAssertEqual(try canonicalEncodeR9(state), before)

        let honest = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2027-08-01")
        var edited = honest
        edited.vatInvoicedDate = "2025-01-15"; edited.vatPeriodYear = 2025
        XCTAssertThrowsError(try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2027-08-01", accounting: accounting(),
            incomeTax: IncomeTaxDeductionAssessment(), vat: edited, state: &state))
        XCTAssertTrue(state.badDebtCases.isEmpty)
    }

    /// The genuine transition case must keep working: VAT actually
    /// invoiced in a 2025 term keeps the pre-2026 § 4-7 (LOV-2025-
    /// 12-22-121 part III), so a related-party write-off in 2029 —
    /// more than 24 months later — still books.
    func testR9Genuine2025OriginStillBooksIn2029() throws {
        var state = try preparedLedger(vat: true)
        state.vatSettings.registrationDate = "2025-01-01"
        let invoice = try issued(state: &state, on: "2025-01-15")
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2025-01-15", vatPeriodYear: 2025,
            evidence: ["Konkursåpning dokumentert"], asOf: "2029-03-01")
        XCTAssertEqual(vat.decision, .eligible)
        try recordSecurity(state: &state, invoice: invoice, on: "2025-02-01")
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2029-03-01", accounting: accounting(asOf: "2029-03-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
        try LedgerEngine.validate(state)
    }

    /// And the derived 2026+ deadline binds in both directions: a
    /// related-party assessment inside the 24 months books; the
    /// evaluator itself already refuses outside it (decision layer
    /// unchanged), so no eligible object exists to present.
    func testR9RelatedPartyInsideDerivedDeadlineBooks() throws {
        var state = try preparedLedger(vat: true)
        let invoice = try issued(state: &state)
        let vat = BadDebtEngine.evaluateVATAdjustment(invoice: invoice, outstandingOre: invoice.totalOre,
            ground: .insolvencyProceedings, insolvencyDocumented: true,
            directBasisPoints: 9_500,
            vatInvoicedDate: "2027-01-15", vatPeriodYear: 2027,
            evidence: ["Konkursåpning dokumentert"], asOf: "2028-06-01")
        XCTAssertEqual(vat.decision, .eligible)
        XCTAssertEqual(vat.deadlineDate, "2029-01-15")
        try recordSecurity(state: &state, invoice: invoice)
        let badCase = try BadDebtEngine.writeOff(invoiceID: invoice.id, amountOre: invoice.totalOre,
            on: "2028-06-01", accounting: accounting(asOf: "2028-06-01"),
            incomeTax: IncomeTaxDeductionAssessment(), vat: vat, state: &state)
        XCTAssertEqual(badCase.vatCorrectionOre, 25_000)
    }
}
