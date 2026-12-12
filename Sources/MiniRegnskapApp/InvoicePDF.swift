import AppKit
import CoreGraphics
import CoreText
import Foundation
import MiniRegnskapCore

/// Renders only the immutable snapshots in an issued document. It never reads current settings.
enum InvoicePDF {
    static func data(for document: SalesDocument, logoURL: URL? = nil) throws -> Data {
        let renderer = Renderer(document: document, logoURL: logoURL)
        renderer.layout()
        return try renderer.makePDF()
    }

    private enum PDFError: LocalizedError {
        case creationFailed
        var errorDescription: String? { "Kunne ikke opprette PDF-dokumentet." }
    }

    private struct TextRun {
        let line: CTLine
        let top: CGFloat
        let x: CGFloat
        let ascent: CGFloat
        let color: CGColor
    }

    private enum Mark {
        case text(TextRun)
        case rule(CGPoint, CGPoint, CGColor, CGFloat)
        case box(CGRect, CGColor)
        case image(CGImage, CGRect)
    }

    private final class Renderer {
        let document: SalesDocument
        let pageSize = CGSize(width: 595.28, height: 841.89)
        let left: CGFloat = 42
        let right: CGFloat = 553.28
        let bodyBottom: CGFloat = 778
        let ink = NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.27, alpha: 1)
        let gray = NSColor(calibratedWhite: 0.40, alpha: 1)
        let pale = NSColor(calibratedWhite: 0.95, alpha: 1)
        let paymentGreen = NSColor(calibratedRed: 0.08, green: 0.36, blue: 0.25, alpha: 1)
        let separator = NSColor(calibratedWhite: 0.82, alpha: 1)
        var pages: [[Mark]] = []
        var y: CGFloat = 116
        var tableActive = false
        let logo: CGImage?

        init(document: SalesDocument, logoURL: URL?) {
            self.document = document
            if let logoURL, let image = NSImage(contentsOf: logoURL) {
                var rect = CGRect(origin: .zero, size: image.size)
                self.logo = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            } else { self.logo = nil }
        }

        func layout() {
            newPage(firstPage: true)
            identities()
            metadata()
            paymentSummary()
            tableActive = true
            tableHeader()
            for (index, line) in document.lines.enumerated() { item(line, index: index + 1) }
            tableActive = false
            y += 14
            totals()
            if !document.vatRegistered {
                textBlock("Ikke registrert i Merverdiavgiftsregisteret – ingen merverdiavgift beregnet.", font: font(9), color: gray, spacingAfter: 12)
            }
            if document.kind == .creditNote {
                textBlock("Kreditnotaen reduserer kravet på opprinnelig faktura. Eventuell tilbakebetaling registreres separat. Dokumentet er ikke en bekreftelse på at beløpet er utbetalt.", font: font(9.5), spacingAfter: 12)
            } else {
                textBlock("Fakturaen viser opprinnelig beløp. Registrerte betalinger vises separat i regnskapet.", font: font(9.5), spacingAfter: 12)
            }
            if !document.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                textBlock("Merknad", font: font(10, bold: true), spacingAfter: 3)
                textBlock(document.note, font: font(9.5), spacingAfter: 10)
            }
        }

        func makePDF() throws -> Data {
            let data = NSMutableData()
            guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw PDFError.creationFailed }
            var mediaBox = CGRect(origin: .zero, size: pageSize)
            let title = "\(document.kind == .invoice ? "Faktura" : "Kreditnota") \(document.displayNumber)"
            let info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextAuthor: document.seller.name,
                                         kCGPDFContextCreator: "Mini Regnskap · Mac Offline"]
            guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else { throw PDFError.creationFailed }
            for (index, marks) in pages.enumerated() {
                context.beginPDFPage(nil)
                for mark in marks { draw(mark, in: context) }
                let footer = "\(title)  ·  Side \(index + 1) av \(pages.count)"
                draw(.text(run(footer, x: left, top: 804, font: font(8), color: gray)), in: context)
                context.endPDFPage()
            }
            context.closePDF()
            return data as Data
        }

        func draw(_ mark: Mark, in context: CGContext) {
            switch mark {
            case .text(let run):
                context.saveGState()
                context.textMatrix = .identity
                context.setFillColor(run.color)
                context.textPosition = CGPoint(x: run.x, y: pageSize.height - run.top - run.ascent)
                CTLineDraw(run.line, context)
                context.restoreGState()
            case .rule(let start, let end, let color, let width):
                context.setStrokeColor(color)
                context.setLineWidth(width)
                context.move(to: CGPoint(x: start.x, y: pageSize.height - start.y))
                context.addLine(to: CGPoint(x: end.x, y: pageSize.height - end.y))
                context.strokePath()
            case .box(let rect, let color):
                context.setFillColor(color)
                context.fill(CGRect(x: rect.minX, y: pageSize.height - rect.maxY, width: rect.width, height: rect.height))
            case .image(let image, let rect):
                context.saveGState()
                context.translateBy(x: 0, y: pageSize.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: rect)
                context.restoreGState()
            }
        }

        func newPage(firstPage: Bool = false) {
            pages.append([])
            y = firstPage ? 28 : 116
            guard !firstPage else { return }
            let title = document.kind == .invoice ? "FAKTURA" : "KREDITNOTA"
            add(title, x: left, top: 39, font: font(25, bold: true))
            add("Nr. \(document.displayNumber)", x: left, top: 73, font: font(11, bold: true))
            add("Fakturadato: \(date(document.issuedOn))", x: right, top: 76, font: font(9.5), color: gray, alignRight: true)
            rule(at: 99, color: ink, width: 1.4)
            if tableActive { tableHeader() }
        }

        func require(_ height: CGFloat) {
            if y + height > bodyBottom { newPage() }
        }

        func identities() {
            let company = document.seller
            let customer = document.buyer
            let panelX: CGFloat = 342
            let panelWidth = right - panelX
            var seller: [(String, NSFont)] = [("\(document.kind == .invoice ? "FAKTURA" : "KREDITNOTA") fra \(company.name)", font(10, bold: true))]
            if !company.address.isEmpty { seller.append((company.address, font(8.5))) }
            let locality = "\(company.postalCode) \(company.city)".trimmingCharacters(in: .whitespaces)
            if !locality.isEmpty { seller.append((locality, font(8.5))) }
            if !company.organizationNumber.isEmpty {
                seller.append(("Org.nr. \(company.organizationNumber)\(document.vatRegistered ? " MVA" : "")", font(8.5)))
            }
            if company.selectedBusinessForm == .asCompany || company.registeredInForetaksregisteret {
                seller.append(("Foretaksregisteret", font(8.5)))
            }
            if !company.email.isEmpty { seller.append((company.email, font(8.5))) }
            seller.append(("Fakturanummer: \(document.displayNumber)", font(8.5)))
            seller.append(("Fakturadato: \(date(document.issuedOn))", font(8.5)))
            if !customer.organizationNumber.isEmpty { seller.append(("Kunde org.nr.: \(customer.organizationNumber)", font(8.5))) }
            let sellerLines = seller.flatMap { text, font in wrapped(text, font: font, width: panelWidth - 20).map { ($0, font) } }
            let sellerHeight = CGFloat(sellerLines.count) * 12 + 20
            pages[pages.count - 1].append(.box(CGRect(x: panelX, y: 20, width: panelWidth, height: sellerHeight), pale.cgColor))
            var sellerY: CGFloat = 31
            for (line, lineFont) in sellerLines {
                add(line, x: panelX + 10, top: sellerY, font: lineFont)
                sellerY += 12
            }

            if let logo {
                let scale = min(220 / CGFloat(logo.width), 76 / CGFloat(logo.height))
                let size = CGSize(width: CGFloat(logo.width) * scale, height: CGFloat(logo.height) * scale)
                pages[pages.count - 1].append(.image(logo, CGRect(x: left, y: 28, width: size.width, height: size.height)))
            } else {
                add(company.name, x: left, top: 42, font: font(19, bold: true))
            }
            add("FAKTURAMOTTAKER", x: left, top: 116, font: font(8, bold: true), color: gray)
            var buyer: [(String, NSFont)] = [(customer.name, font(11, bold: true))]
            if !customer.address.isEmpty { buyer.append((customer.address, font(9.5))) }
            let buyerLocality = "\(customer.postalCode) \(customer.city)".trimmingCharacters(in: .whitespaces)
            if !buyerLocality.isEmpty { buyer.append((buyerLocality, font(9.5))) }
            if !customer.organizationNumber.isEmpty { buyer.append(("Org.nr. \(customer.organizationNumber)", font(9))) }
            if !customer.email.isEmpty { buyer.append((customer.email, font(9))) }
            if !customer.phone.isEmpty { buyer.append(("Telefon: \(customer.phone)", font(9))) }
            var buyerY: CGFloat = 131
            for (text, lineFont) in buyer {
                for line in wrapped(text, font: lineFont, width: 275) {
                    add(line, x: left, top: buyerY, font: lineFont)
                    buyerY += 14
                }
            }
            y = max(buyerY, 20 + sellerHeight) + 10
        }

        func metadata() {
            if !document.deliveryPlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                textBlock("Leveringssted: \(document.deliveryPlace)", font: font(9), spacingAfter: 2)
            }
            if document.kind == .creditNote {
                let original = document.originalInvoiceNumber.map(String.init) ?? document.originalInvoiceID?.uuidString ?? "Mangler referanse"
                textBlock("Gjelder opprinnelig faktura nr. \(original)", font: font(10, bold: true), spacingAfter: 4)
                textBlock("Årsak til kreditering: \(document.reason)", font: font(9.5), spacingAfter: 3)
            }
            if !document.reference.isEmpty { textBlock("Deres referanse: \(document.reference)", font: font(9), spacingAfter: 2) }
            if DateOnly.isValid(document.deliveryDate), document.deliveryDate != document.issuedOn {
                textBlock("Leveringsdato: \(date(document.deliveryDate))", font: font(9), spacingAfter: 2)
            }
            if !document.deliveryPlace.isEmpty || !document.reference.isEmpty || document.kind == .creditNote { y += 5 }
        }

        func paymentSummary() {
            let height: CGFloat = 92
            require(height + 12)
            let top = y
            pages[pages.count - 1].append(.box(CGRect(x: left, y: top, width: right - left, height: height), paymentGreen.cgColor))
            let labelColor = NSColor(calibratedWhite: 0.87, alpha: 1)
            let white = NSColor.white
            if document.kind == .invoice {
                add("BELØP INKL. MVA", x: left + 18, top: top + 14, font: font(8.5, bold: true), color: labelColor)
                add(signedMoney(document.totalOre), x: left + 18, top: top + 29, font: font(18, bold: true), color: white)
                add("BETALINGSFRIST", x: left + 285, top: top + 14, font: font(8.5, bold: true), color: labelColor)
                add(date(document.dueOn), x: left + 285, top: top + 31, font: font(15, bold: true), color: white)
                add("KONTONUMMER", x: left + 18, top: top + 62, font: font(8, bold: true), color: labelColor)
                add(document.seller.bankAccount, x: left + 18, top: top + 73, font: font(9.5), color: white)
                add("BETALINGSREFERANSE", x: left + 285, top: top + 62, font: font(8, bold: true), color: labelColor)
                add(document.displayNumber, x: left + 285, top: top + 73, font: font(9.5), color: white)
            } else {
                add("KREDITERT BELØP", x: left + 18, top: top + 14, font: font(8.5, bold: true), color: labelColor)
                add(signedMoney(document.totalOre), x: left + 18, top: top + 29, font: font(18, bold: true), color: white)
                add("OPPRINNELIG FAKTURA", x: left + 285, top: top + 14, font: font(8.5, bold: true), color: labelColor)
                add(document.originalInvoiceNumber.map(String.init) ?? "—", x: left + 285, top: top + 31, font: font(15, bold: true), color: white)
                add("KREDITNOTADATO", x: left + 18, top: top + 62, font: font(8, bold: true), color: labelColor)
                add(date(document.issuedOn), x: left + 18, top: top + 73, font: font(9.5), color: white)
            }
            y = top + height + 17
        }

        func tableHeader() {
            // Called directly by newPage; the fixed header always fits in a fresh page.
            if y + 30 > bodyBottom { newPage(); return }
            add("Beskrivelse", x: left + 6, top: y + 7, font: font(8, bold: true), color: gray)
            add("Antall", x: 331, top: y + 7, font: font(8, bold: true), color: gray, alignRight: true)
            add("Enhet", x: 341, top: y + 7, font: font(8, bold: true), color: gray)
            add("Enhetspris", x: 426, top: y + 7, font: font(8, bold: true), color: gray, alignRight: true)
            add("MVA", x: 467, top: y + 7, font: font(8, bold: true), color: gray, alignRight: true)
            add("Beløp", x: right - 6, top: y + 7, font: font(8, bold: true), color: gray, alignRight: true)
            rule(at: y + 23, color: gray, width: 0.6)
            y += 30
        }

        func item(_ item: InvoiceLine, index: Int) {
            let discount = item.discountBasisPoints > 0 ? " · Rabatt \(NSDecimalNumber(decimal: Decimal(item.discountBasisPoints) / 100).stringValue.replacingOccurrences(of: ".", with: ",")) %" : ""
            let description = wrapped("\(index). \(item.description)\(discount)", font: font(9.5), width: 240)
            let quantity = wrapped(quantityText(item.quantity), font: font(9), width: 40)
            let unit = wrapped(item.unit, font: font(9), width: 40)
            let price = wrapped(Money.format(item.unitPriceOre), font: font(9), width: 72)
            let tax = item.taxCode == .none ? "—" : "\(item.taxCode.ratePercent) %"
            let amount = wrapped(signedMoney(item.totalOre), font: font(9), width: 76)
            let rowCount = max(description.count, quantity.count, unit.count, price.count, amount.count, 1)
            for row in 0..<rowCount {
                require(18)
                if row < description.count { add(description[row], x: left + 6, top: y, font: font(9.5)) }
                if row < quantity.count { add(quantity[row], x: 331, top: y, font: font(9), alignRight: true) }
                if row < unit.count { add(unit[row], x: 341, top: y, font: font(9)) }
                if row < price.count { add(price[row], x: 426, top: y, font: font(9), alignRight: true) }
                add(tax, x: 467, top: y, font: font(9), alignRight: true)
                if row < amount.count { add(amount[row], x: right - 6, top: y, font: font(9), alignRight: true) }
                y += 17
            }
            require(9)
            rule(at: y + 3, color: separator, width: 0.45)
            y += 9
        }

        func totals() {
            require(90)
            add("Sum eks. MVA", x: right - 155, top: y, font: font(9.5), alignRight: true)
            add(signedMoney(document.netTotalOre), x: right - 6, top: y, font: font(9.5), alignRight: true)
            y += 17
            let codes = VATCode.allCases.filter { code in code.isOutput && document.lines.contains(where: { $0.taxCode == code }) }
            if codes.isEmpty {
                add("MVA", x: right - 155, top: y, font: font(9), alignRight: true)
                add("0,00 kr", x: right - 6, top: y, font: font(9), alignRight: true)
                y += 16
            } else {
                for code in codes {
                    require(24)
                    let lines = document.lines.filter { $0.taxCode == code }
                    let base = lines.reduce(Int64(0)) { $0 + $1.netTotalOre }
                    let tax = lines.reduce(Int64(0)) { $0 + $1.vatTotalOre }
                    add("MVA \(code.ratePercent) % av \(signedMoney(base))", x: right - 155, top: y, font: font(9))
                    add(signedMoney(tax), x: right - 6, top: y, font: font(9), alignRight: true)
                    y += 16
                }
            }
            require(35)
            rule(at: y, color: ink, width: 0.8)
            y += 8
            add(document.kind == .invoice ? "Beløp å betale NOK" : "Kreditert beløp NOK", x: right - 180, top: y, font: font(12, bold: true))
            add(signedMoney(document.totalOre), x: right - 6, top: y, font: font(12, bold: true), alignRight: true)
            y += 26
        }

        func textBlock(_ text: String, font: NSFont, color: NSColor? = nil, spacingAfter: CGFloat = 0) {
            let lines = wrapped(text, font: font, width: right - left)
            let step = ceil(font.ascender - font.descender + font.leading) + 3
            for line in lines {
                require(step)
                add(line, x: left, top: y, font: font, color: color)
                y += step
            }
            y += spacingAfter
        }

        func add(_ text: String, x: CGFloat, top: CGFloat, font: NSFont, color: NSColor? = nil, alignRight: Bool = false) {
            let textRun = run(text, x: x, top: top, font: font, color: color ?? ink, alignRight: alignRight)
            pages[pages.count - 1].append(.text(textRun))
        }

        func run(_ text: String, x: CGFloat, top: CGFloat, font: NSFont, color: NSColor, alignRight: Bool = false) -> TextRun {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            return TextRun(line: line, top: top, x: alignRight ? x - width : x, ascent: font.ascender, color: color.cgColor)
        }

        /// Uses CoreText's UTF-16 ranges so non-ASCII text and very long unbroken words wrap safely.
        func wrapped(_ text: String, font: NSFont, width: CGFloat) -> [String] {
            var result: [String] = []
            for paragraph in text.components(separatedBy: .newlines) {
                if paragraph.isEmpty { result.append(""); continue }
                let string = paragraph as NSString
                let attributed = NSAttributedString(string: paragraph, attributes: [.font: font])
                let typesetter = CTTypesetterCreateWithAttributedString(attributed)
                var start = 0
                while start < string.length {
                    var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
                    if count == 0 { count = string.rangeOfComposedCharacterSequence(at: start).length }
                    result.append(string.substring(with: NSRange(location: start, length: count)))
                    start += count
                }
            }
            return result.isEmpty ? [""] : result
        }

        func rule(at top: CGFloat, color: NSColor, width: CGFloat) {
            pages[pages.count - 1].append(.rule(CGPoint(x: left, y: top), CGPoint(x: right, y: top), color.cgColor, width))
        }

        func font(_ size: CGFloat, bold: Bool = false) -> NSFont { .systemFont(ofSize: size, weight: bold ? .semibold : .regular) }
        func signedMoney(_ ore: Int64) -> String { document.kind == .creditNote ? "−\(Money.format(ore))" : Money.format(ore) }
        func quantityText(_ value: Decimal) -> String {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "nb_NO")
            formatter.numberStyle = .decimal
            formatter.maximumFractionDigits = 12
            formatter.usesGroupingSeparator = false
            let text = formatter.string(from: NSDecimalNumber(decimal: value)) ?? NSDecimalNumber(decimal: value).stringValue
            return document.kind == .creditNote ? "−\(text)" : text
        }
        func date(_ value: String) -> String {
            let components = value.split(separator: "-")
            return components.count == 3 ? "\(components[2]).\(components[1]).\(components[0])" : value
        }
    }
}
