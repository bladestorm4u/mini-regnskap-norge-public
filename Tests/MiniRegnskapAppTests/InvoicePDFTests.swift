import XCTest
import PDFKit
import MiniRegnskapCore
@testable import MiniRegnskapApp

final class InvoicePDFTests: XCTestCase {
    private func document(count: Int = 2, vat: Bool = true, credit: Bool = false) -> SalesDocument {
        var seller = Company(); seller.name = "Eksempel ENK"; seller.organizationNumber = "123456785"
        seller.address = "Eksempelveien 1"; seller.postalCode = "0150"; seller.city = "Oslo"; seller.bankAccount = "12345678903"
        var buyer = Customer(); buyer.name = "Eksempelkunde"; buyer.address = "Kundegaten 2"; buyer.postalCode = "5000"; buyer.city = "Bergen"
        let lines: [InvoiceLine] = (1...count).map { index in
            var line = InvoiceLine(); line.description = "Tjeneste \(index) – æøå med beskrivelse som skal brytes trygt over flere linjer " + String(repeating: "detalj ", count: index == 1 ? 50 : 2)
            line.quantity = 2; line.unitPriceOre = 125_050; line.taxCode = vat ? .output25 : .none
            return line
        }
        return SalesDocument(number: credit ? 2 : 1, kind: credit ? .creditNote : .invoice, issuedOn: "2027-03-02", dueOn: "2027-03-16", deliveryDate: "2027-03-01", deliveryPlace: "Oslo", seller: seller, buyer: buyer, lines: lines, originalInvoiceID: credit ? UUID() : nil, originalInvoiceNumber: credit ? 1 : nil, vatRegistered: vat, reason: credit ? "Delvis kreditering" : "", note: "SLUTTMERKNAD æøå")
    }

    func testVATAndFrozenIdentityAreRendered() throws {
        let sample = document()
        let bytes = try InvoicePDF.data(for: sample)
        let pdf = try XCTUnwrap(PDFDocument(data: bytes))
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Fakturadato:"))
        XCTAssertTrue(text.contains("123456785 MVA"))
        XCTAssertTrue(text.contains("MVA 25 %"))
        XCTAssertTrue(text.contains(Money.format(sample.totalOre)))
        XCTAssertTrue(text.contains("SLUTTMERKNAD æøå"))
        XCTAssertFalse(text.contains("Ikke registrert"))
    }
    func testInvoiceSummaryShowsAmountDueBankAndPaymentReference() throws {
        let pdf = try XCTUnwrap(PDFDocument(data: InvoicePDF.data(for: document())))
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("BELØP INKL. MVA"))
        XCTAssertTrue(text.contains("BETALINGSFRIST"))
        XCTAssertTrue(text.contains("KONTONUMMER"))
        XCTAssertTrue(text.contains("BETALINGSREFERANSE"))
        XCTAssertTrue(text.contains("Beløp å betale NOK"))
    }
    func testManyLongRowsPaginateAndKeepLastRowAndNote() throws {
        let bytes = try InvoicePDF.data(for: document(count: 120))
        let pdf = try XCTUnwrap(PDFDocument(data: bytes))
        XCTAssertGreaterThan(pdf.pageCount, 4)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Tjeneste 120"))
        XCTAssertTrue(text.contains("SLUTTMERKNAD æøå"))
        for index in 0..<pdf.pageCount {
            let page = try XCTUnwrap(pdf.page(at: index)); let pageText = try XCTUnwrap(page.string)
            XCTAssertTrue(pageText.contains("Side \(index + 1) av \(pdf.pageCount)"))
            XCTAssertNotNil(page.thumbnail(of: CGSize(width: 500, height: 700), for: .mediaBox).tiffRepresentation)
        }
    }
    func testCreditNoteHasOriginalReferenceAndNegativePresentation() throws {
        let pdf = try XCTUnwrap(PDFDocument(data: InvoicePDF.data(for: document(credit: true))))
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("KREDITNOTA"))
        XCTAssertTrue(text.contains("opprinnelig faktura nr. 1"))
        XCTAssertTrue(text.contains("Delvis kreditering"))
        XCTAssertTrue(text.contains("−"))
    }
    func testNonRegisteredInvoiceDoesNotPrintMVASuffix() throws {
        let pdf = try XCTUnwrap(PDFDocument(data: InvoicePDF.data(for: document(vat: false))))
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Ikke registrert i Merverdiavgiftsregisteret"))
        XCTAssertFalse(text.contains("123456785 MVA"))
    }
    func testASInvoicePrintsForetaksregisteretLabel() throws {
        var sample = document(vat: false)
        var company = sample.seller
        company.businessForm = .asCompany
        sample = SalesDocument(id: sample.id, number: sample.number, kind: sample.kind, issuedOn: sample.issuedOn, dueOn: sample.dueOn,
                               deliveryDate: sample.deliveryDate, deliveryPlace: sample.deliveryPlace,
                               seller: company,
                               buyer: sample.buyer, lines: sample.lines, vatRegistered: false)
        let pdf = try XCTUnwrap(PDFDocument(data: InvoicePDF.data(for: sample)))
        XCTAssertTrue(try XCTUnwrap(pdf.string).contains("Foretaksregisteret"))
    }
}
