import Foundation

/// UTF-8 with BOM, semicolon-separated fields and Norwegian decimal commas.
/// Free text is protected against spreadsheet formula execution when opened in Excel.
public enum CSVExporter {
    public static func journal(state: LedgerState, year: Int) -> String {
        let names = Dictionary(uniqueKeysWithValues: state.accounts.map { ($0.code, $0.name) })
        var rows = [["Radtype", "Dato", "Bilagsnummer", "Kilde", "Konto", "Kontonavn", "Tekst", "Referanse", "Debet NOK", "Kredit NOK", "Netto NOK", "Bilagsfiler", "MVA-kode", "MVA-grunnlag NOK", "MVA NOK"]]
        for entry in state.journal.filter({ $0.date.hasPrefix("\(year)-") }).sorted(by: { $0.number < $1.number }) {
            for posting in entry.postings {
                rows.append([
                    "Postering", entry.date, String(entry.number), entry.source.rawValue,
                    posting.account, names[posting.account] ?? "", entry.memo, entry.reference,
                    posting.amountOre > 0 ? number(posting.amountOre) : "",
                    posting.amountOre < 0 ? numberMagnitude(posting.amountOre) : "",
                    number(posting.amountOre), entry.attachmentPaths.joined(separator: " | "), "", "", ""
                ])
            }
            // Separate metadata rows prevent counting the same VAT once for each posting.
            for vat in entry.vat {
                rows.append(["MVA-spesifikasjon", entry.date, String(entry.number), entry.source.rawValue,
                             "", "", entry.memo, entry.reference, "", "", "", "", vat.code.rawValue,
                             number(vat.baseOre), number(vat.taxOre)])
            }
        }
        return render(rows, numericColumns: [2, 8, 9, 10, 13, 14])
    }

    /// Movement during this year. Opening balances are not inferred.
    public static func summary(state: LedgerState, year: Int) -> String {
        let postings = state.journal.filter { $0.date.hasPrefix("\(year)-") }.flatMap(\.postings)
        var rows = [["År", "Konto", "Kontonavn", "Kategori", "Debet NOK", "Kredit NOK", "Netto bevegelse NOK"]]
        for account in state.accounts.sorted(by: { $0.code < $1.code }) {
            let values = postings.filter { $0.account == account.code }.map(\.amountOre)
            guard !values.isEmpty else { continue }
            rows.append([String(year), account.code, account.name, account.category.rawValue,
                         decimalSum(values.filter { $0 > 0 }), decimalSum(values.filter { $0 < 0 }.map { -Decimal($0) }),
                         decimalSum(values)])
        }
        return render(rows, numericColumns: [0, 4, 5, 6])
    }

    /// Receivables at December 31, using only documents and payments dated by that day.
    /// Historical customer names come from the frozen original invoices.
    public static func customers(state: LedgerState, year: Int) -> String {
        let cutoff = String(format: "%04d-12-31", year)
        let invoices = state.documents.filter { $0.kind == .invoice && $0.issuedOn <= cutoff }
        var rows = [["Per dato", "Kunde-ID", "Kunde ved utstedelse", "Organisasjonsnummer", "Telefon", "Fakturanummer", "Utstedt", "Forfall", "Fakturert NOK", "Kreditert NOK", "Betalt inkl. refusjon NOK", "Rest NOK"]]
        for invoice in invoices.sorted(by: { $0.number < $1.number }) {
            let credits = state.documents.filter { $0.kind == .creditNote && $0.originalInvoiceID == invoice.id && $0.issuedOn <= cutoff }
            let payments = state.payments.filter {
                $0.invoiceID == invoice.id && $0.date <= cutoff && !LedgerEngine.isPaymentReversed($0, in: state, through: cutoff)
            }
            let credited = credits.reduce(Decimal(0)) { $0 + Decimal($1.totalOre) }
            let paid = payments.reduce(Decimal(0)) { $0 + Decimal($1.amountOre) }
            let outstanding = Decimal(invoice.totalOre) - credited - paid
            rows.append([cutoff, invoice.buyer.id.uuidString, invoice.buyer.name, invoice.buyer.organizationNumber, invoice.buyer.phone,
                         String(invoice.number), invoice.issuedOn, invoice.dueOn, number(invoice.totalOre),
                         decimalNumber(credited), decimalNumber(paid), decimalNumber(outstanding)])
        }
        return render(rows, numericColumns: [5, 8, 9, 10, 11])
    }

    private static func render(_ rows: [[String]], numericColumns: Set<Int>) -> String {
        "\u{FEFF}" + rows.enumerated().map { rowIndex, row in
            row.enumerated().map { columnIndex, value in
                let trustedNumber = rowIndex > 0 && numericColumns.contains(columnIndex)
                return quote(trustedNumber ? value : protectFormula(value))
            }.joined(separator: ";")
        }.joined(separator: "\r\n") + "\r\n"
    }

    private static func quote(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    private static func protectFormula(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        if let first = trimmed.first, "=+-@".contains(first) { return "'" + text }
        return text
    }
    private static func number(_ ore: Int64) -> String { Money.csv(ore) }
    private static func numberMagnitude(_ ore: Int64) -> String { decimalNumber(abs(Decimal(ore))) }
    private static func decimalSum(_ values: [Int64]) -> String { decimalNumber(values.reduce(Decimal(0)) { $0 + Decimal($1) }) }
    private static func decimalSum(_ values: [Decimal]) -> String { decimalNumber(values.reduce(Decimal(0), +)) }
    private static func decimalNumber(_ ore: Decimal) -> String {
        let value = NSDecimalNumber(decimal: ore / 100)
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "nb_NO"); formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false; formatter.minimumFractionDigits = 2; formatter.maximumFractionDigits = 2
        return formatter.string(from: value) ?? value.stringValue.replacingOccurrences(of: ".", with: ",")
    }
}
