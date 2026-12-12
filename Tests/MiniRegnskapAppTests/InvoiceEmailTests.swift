import XCTest
import MiniRegnskapCore
@testable import MiniRegnskapApp

final class InvoiceEmailTests: XCTestCase {
    func testOutlookTemplatePreservesUnicodeAndDoesNotClaimAnAttachment() throws {
        let bytes=Data("%PDF-1.4\nSynthetic invoice bytes\n%%EOF".utf8)
        let subject="Faktura 42 fra Ærlig Bedrift AS – rådgivning og tjenester"
        let body="Hei Testkunde,\n\nVedlagt finner du faktura 42.\nBeløp: 1 250,00 kr\n\nMed vennlig hilsen\nÆrlig Bedrift AS"
        let draft=try InvoiceEmailDraft(recipient:"customer@example.invalid",subject:subject,body:body,attachment:bytes,filename:"Faktura-42.pdf")
        let data=draft.outlookTemplate()
        let text=try XCTUnwrap(String(data:data,encoding:.utf8))
        XCTAssertFalse(text.contains("X-Unsent:"))
        XCTAssertFalse(text.contains("X-MS-Has-Attach:"))
        XCTAssertTrue(text.contains("Content-Type: multipart/alternative;"))
        XCTAssertTrue(text.contains("Content-Type: text/html; charset=UTF-8"))
        XCTAssertTrue(text.contains("To: customer@example.invalid\r\n"))
        XCTAssertFalse(text.contains("Content-Disposition: attachment"))
        let encodedWords=text.components(separatedBy:"=?UTF-8?B?").dropFirst().compactMap{$0.components(separatedBy:"?=").first}
        let decodedSubject=encodedWords.compactMap{Data(base64Encoded:$0)}.reduce(into:Data()){$0.append($1)}
        XCTAssertEqual(String(data:decodedSubject,encoding:.utf8),subject)
        XCTAssertFalse(text.contains("Content-Transfer-Encoding: base64"))
        XCTAssertTrue(text.contains("Content-Transfer-Encoding: quoted-printable"))
        XCTAssertFalse(text.contains("Bcc:"))
    }
    func testRejectsHeaderInjectionAndArbitraryAttachmentNames() throws {
        let pdf=Data("%PDF synthetic".utf8)
        for address in ["bad@example.invalid\r\nBcc: other@example.invalid","two@example.invalid,other@example.invalid","not-an-address"] {
            XCTAssertThrowsError(try InvoiceEmailDraft(recipient:address,subject:"Invoice",body:"Attached",attachment:pdf,filename:"Faktura-1.pdf"))
        }
        XCTAssertThrowsError(try InvoiceEmailDraft(recipient:"ok@example.invalid",subject:"Invoice\nBcc: other@example.invalid",body:"Attached",attachment:pdf,filename:"Faktura-1.pdf"))
        XCTAssertThrowsError(try InvoiceEmailDraft(recipient:"ok@example.invalid",subject:"Invoice",body:"Attached",attachment:pdf,filename:"../other.pdf"))
    }
}
