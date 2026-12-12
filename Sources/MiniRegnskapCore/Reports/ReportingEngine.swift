import Foundation

public struct SaldobalanseRow: Codable, Equatable, Identifiable {
    public var id: String { accountCode }
    public let accountCode: String
    public let accountName: String
    public let category: AccountCategory
    public let inngaendeBalanseOre: Int64
    public let debetBevegelseOre: Int64
    public let kreditBevegelseOre: Int64
    public let nettoBevegelseOre: Int64
    public let utgaendeBalanseOre: Int64

    public var debetInngaendeOre: Int64 { inngaendeBalanseOre > 0 ? inngaendeBalanseOre : 0 }
    public var kreditInngaendeOre: Int64 { inngaendeBalanseOre < 0 ? -inngaendeBalanseOre : 0 }
    public var debetUtgaendeOre: Int64 { utgaendeBalanseOre > 0 ? utgaendeBalanseOre : 0 }
    public var kreditUtgaendeOre: Int64 { utgaendeBalanseOre < 0 ? -utgaendeBalanseOre : 0 }
}

public struct SaldobalanseReport: Codable, Equatable {
    public let year: Int
    public let cutoffDate: String?
    public let rows: [SaldobalanseRow]
    public let totalInngaendeDebetOre: Int64
    public let totalInngaendeKreditOre: Int64
    public let totalDebetBevegelseOre: Int64
    public let totalKreditBevegelseOre: Int64
    public let totalUtgaendeDebetOre: Int64
    public let totalUtgaendeKreditOre: Int64
    public var isBalanced: Bool {
        totalInngaendeDebetOre == totalInngaendeKreditOre &&
        totalDebetBevegelseOre == totalKreditBevegelseOre &&
        totalUtgaendeDebetOre == totalUtgaendeKreditOre
    }
}

public struct ResultatSection: Codable, Equatable {
    public let title: String
    public let rows: [SaldobalanseRow]
    public let totalOre: Int64
}

public struct ResultatregnskapReport: Codable, Equatable {
    public let year: Int
    public let driftsinntekter: ResultatSection
    public let varekostnad: ResultatSection
    public let lonnskostnad: ResultatSection
    public let andreDriftskostnader: ResultatSection
    public let sumDriftskostnaderOre: Int64
    public let driftsresultatOre: Int64
    public let finansinntekter: ResultatSection
    public let finanskostnader: ResultatSection
    public let nettoFinansOre: Int64
    public let ordinaertResultatOre: Int64
    public let skattekostnad: ResultatSection
    public let ovrigeResultatposter: ResultatSection
    public let aarsresultatOre: Int64
}

public struct BalanseGroup: Codable, Equatable {
    public let title: String
    public let rows: [SaldobalanseRow]
    public let totalOre: Int64
}

public struct BalanserapportReport: Codable, Equatable {
    public let year: Int
    public let anleggsmidler: BalanseGroup
    public let omlopsmidler: BalanseGroup
    public let sumEiendelerOre: Int64
    public let egenkapital: BalanseGroup
    public let aarsresultatTilfortEgenkapitalOre: Int64
    public let totalEgenkapitalOre: Int64
    public let langsiktigGjeld: BalanseGroup
    public let kortsiktigGjeld: BalanseGroup
    public let sumGjeldOre: Int64
    public let sumEgenkapitalGjeldOre: Int64
    public var isBalanced: Bool { sumEiendelerOre == sumEgenkapitalGjeldOre }
}

public struct HovedbokLine: Codable, Equatable, Identifiable {
    public var id: UUID
    public let date: String
    public let voucherNumber: Int
    public let source: String
    public let memo: String
    public let reference: String
    public let debetOre: Int64
    public let kreditOre: Int64
    public let amountOre: Int64
    public let runningBalanceOre: Int64
}

public struct HovedbokAccount: Codable, Equatable, Identifiable {
    public var id: String { accountCode }
    public let accountCode: String
    public let accountName: String
    public let category: AccountCategory
    public let inngaendeBalanseOre: Int64
    public let lines: [HovedbokLine]
    public let utgaendeBalanseOre: Int64
}

public struct HovedbokReport: Codable, Equatable {
    public let year: Int
    public let accounts: [HovedbokAccount]
}

public enum ReportingEngine {
    public static func generateSaldobalanse(
        state: LedgerState,
        year: Int,
        cutoffDate: String? = nil,
        includeEmptyAccounts: Bool = false
    ) -> SaldobalanseReport {
        let effectiveCutoff = cutoffDate ?? String(format: "%04d-12-31", year)
        let yearStart = String(format: "%04d-01-01", year)

        let journalPrior = state.journal.filter { $0.date < yearStart }
        let journalPeriod = state.journal.filter { $0.date >= yearStart && $0.date <= effectiveCutoff }

        var postingsPriorByAccount: [String: [Posting]] = [:]
        for entry in journalPrior {
            for posting in entry.postings {
                postingsPriorByAccount[posting.account, default: []].append(posting)
            }
        }

        var postingsPeriodByAccount: [String: [Posting]] = [:]
        for entry in journalPeriod {
            for posting in entry.postings {
                postingsPeriodByAccount[posting.account, default: []].append(posting)
            }
        }

        var rows: [SaldobalanseRow] = []

        for account in state.accounts.sorted(by: { $0.code < $1.code }) {
            let isBalanceSheet = account.code.hasPrefix("1") || account.code.hasPrefix("2") ||
                account.category == .asset || account.category == .liability || account.category == .equity

            let inngaendeOre: Int64
            if isBalanceSheet {
                let initialMigrated = state.openingBalances
                    .filter { $0.account == account.code && ($0.date <= yearStart || $0.date <= effectiveCutoff) }
                    .reduce(Int64(0)) { $0 + $1.amountOre }
                let priorJournalMovements = (postingsPriorByAccount[account.code] ?? [])
                    .reduce(Int64(0)) { $0 + $1.amountOre }
                inngaendeOre = initialMigrated + priorJournalMovements
            } else {
                inngaendeOre = 0
            }

            let periodPostings = postingsPeriodByAccount[account.code] ?? []
            let debetBevegelse = periodPostings.filter { $0.amountOre > 0 }.reduce(Int64(0)) { $0 + $1.amountOre }
            let kreditBevegelse = periodPostings.filter { $0.amountOre < 0 }.reduce(Int64(0)) { $0 + abs($1.amountOre) }
            let nettoBevegelse = debetBevegelse - kreditBevegelse
            let utgaendeOre = inngaendeOre + nettoBevegelse

            if !includeEmptyAccounts && inngaendeOre == 0 && debetBevegelse == 0 && kreditBevegelse == 0 {
                continue
            }

            rows.append(SaldobalanseRow(
                accountCode: account.code,
                accountName: account.name,
                category: account.category,
                inngaendeBalanseOre: inngaendeOre,
                debetBevegelseOre: debetBevegelse,
                kreditBevegelseOre: kreditBevegelse,
                nettoBevegelseOre: nettoBevegelse,
                utgaendeBalanseOre: utgaendeOre
            ))
        }

        let totalInngaendeDebet = rows.reduce(Int64(0)) { $0 + $1.debetInngaendeOre }
        let totalInngaendeKredit = rows.reduce(Int64(0)) { $0 + $1.kreditInngaendeOre }
        let totalDebetBevegelse = rows.reduce(Int64(0)) { $0 + $1.debetBevegelseOre }
        let totalKreditBevegelse = rows.reduce(Int64(0)) { $0 + $1.kreditBevegelseOre }
        let totalUtgaendeDebet = rows.reduce(Int64(0)) { $0 + $1.debetUtgaendeOre }
        let totalUtgaendeKredit = rows.reduce(Int64(0)) { $0 + $1.kreditUtgaendeOre }

        return SaldobalanseReport(
            year: year,
            cutoffDate: effectiveCutoff,
            rows: rows,
            totalInngaendeDebetOre: totalInngaendeDebet,
            totalInngaendeKreditOre: totalInngaendeKredit,
            totalDebetBevegelseOre: totalDebetBevegelse,
            totalKreditBevegelseOre: totalKreditBevegelse,
            totalUtgaendeDebetOre: totalUtgaendeDebet,
            totalUtgaendeKreditOre: totalUtgaendeKredit
        )
    }

    public static func generateResultatregnskap(
        state: LedgerState,
        year: Int,
        cutoffDate: String? = nil
    ) -> ResultatregnskapReport {
        let saldobalanse = generateSaldobalanse(state: state, year: year, cutoffDate: cutoffDate, includeEmptyAccounts: false)

        let revenueRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("3") }
        let cogsRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("4") }
        let payrollRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("5") }
        let otherOpexRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("6") || $0.accountCode.hasPrefix("7") }

        let financialIncomeRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("80") }
        let financialExpenseRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("81") }

        // In standard Norwegian accounting, credit balance on income is positive revenue.
        let driftsinntekterOre = revenueRows.reduce(Int64(0)) { $0 - $1.nettoBevegelseOre }
        let varekostnadOre = cogsRows.reduce(Int64(0)) { $0 + $1.nettoBevegelseOre }
        let lonnskostnadOre = payrollRows.reduce(Int64(0)) { $0 + $1.nettoBevegelseOre }
        let andreDriftskostnaderOre = otherOpexRows.reduce(Int64(0)) { $0 + $1.nettoBevegelseOre }
        let sumDriftskostnaderOre = varekostnadOre + lonnskostnadOre + andreDriftskostnaderOre
        let driftsresultatOre = driftsinntekterOre - sumDriftskostnaderOre

        let finansinntekterOre = financialIncomeRows.reduce(Int64(0)) { $0 - $1.nettoBevegelseOre }
        let finanskostnaderOre = financialExpenseRows.reduce(Int64(0)) { $0 + $1.nettoBevegelseOre }
        let nettoFinansOre = finansinntekterOre - finanskostnaderOre

        let ordinaertResultatOre = driftsresultatOre + nettoFinansOre
        let taxRows = saldobalanse.rows.filter { $0.accountCode.hasPrefix("83") }
        let skattekostnadOre = taxRows.reduce(Int64(0)) { $0 + $1.nettoBevegelseOre }
        // Show every remaining class-8 posting, including closing and appropriation
        // accounts, so the presented result reconciles to the balance sheet.
        let otherResultRows = saldobalanse.rows.filter {
            $0.accountCode.hasPrefix("8") &&
            !$0.accountCode.hasPrefix("80") &&
            !$0.accountCode.hasPrefix("81") &&
            !$0.accountCode.hasPrefix("83")
        }
        let otherResultOre = otherResultRows.reduce(Int64(0)) { $0 - $1.nettoBevegelseOre }
        let aarsresultatOre = ordinaertResultatOre - skattekostnadOre + otherResultOre

        return ResultatregnskapReport(
            year: year,
            driftsinntekter: ResultatSection(title: "Driftsinntekter", rows: revenueRows, totalOre: driftsinntekterOre),
            varekostnad: ResultatSection(title: "Varekostnad", rows: cogsRows, totalOre: varekostnadOre),
            lonnskostnad: ResultatSection(title: "Lønnskostnad", rows: payrollRows, totalOre: lonnskostnadOre),
            andreDriftskostnader: ResultatSection(title: "Andre driftskostnader", rows: otherOpexRows, totalOre: andreDriftskostnaderOre),
            sumDriftskostnaderOre: sumDriftskostnaderOre,
            driftsresultatOre: driftsresultatOre,
            finansinntekter: ResultatSection(title: "Finansinntekter", rows: financialIncomeRows, totalOre: finansinntekterOre),
            finanskostnader: ResultatSection(title: "Finanskostnader", rows: financialExpenseRows, totalOre: finanskostnaderOre),
            nettoFinansOre: nettoFinansOre,
            ordinaertResultatOre: ordinaertResultatOre,
            skattekostnad: ResultatSection(title: "Skattekostnad", rows: taxRows, totalOre: skattekostnadOre),
            ovrigeResultatposter: ResultatSection(title: "Øvrige resultat- og disponeringskontoer", rows: otherResultRows, totalOre: otherResultOre),
            aarsresultatOre: aarsresultatOre
        )
    }

    public static func generateBalanserapport(
        state: LedgerState,
        year: Int,
        cutoffDate: String? = nil
    ) -> BalanserapportReport {
        let saldobalanse = generateSaldobalanse(state: state, year: year, cutoffDate: cutoffDate, includeEmptyAccounts: false)
        let resultat = generateResultatregnskap(state: state, year: year, cutoffDate: cutoffDate)

        let anleggsmidlerRows = saldobalanse.rows.filter {
            let codeNum = Int($0.accountCode.prefix(while: { $0.isNumber })) ?? 0
            return codeNum >= 1000 && codeNum < 1400
        }
        let omlopsmidlerRows = saldobalanse.rows.filter {
            let codeNum = Int($0.accountCode.prefix(while: { $0.isNumber })) ?? 0
            return codeNum >= 1400 && codeNum < 2000
        }

        let anleggsmidlerOre = anleggsmidlerRows.reduce(Int64(0)) { $0 + $1.utgaendeBalanseOre }
        let omlopsmidlerOre = omlopsmidlerRows.reduce(Int64(0)) { $0 + $1.utgaendeBalanseOre }
        let sumEiendelerOre = anleggsmidlerOre + omlopsmidlerOre

        let egenkapitalRows = saldobalanse.rows.filter {
            let codeNum = Int($0.accountCode.prefix(while: { $0.isNumber })) ?? 0
            return codeNum >= 2000 && codeNum < 2100
        }
        let langsiktigGjeldRows = saldobalanse.rows.filter {
            let codeNum = Int($0.accountCode.prefix(while: { $0.isNumber })) ?? 0
            return codeNum >= 2100 && codeNum < 2300
        }
        let kortsiktigGjeldRows = saldobalanse.rows.filter {
            let codeNum = Int($0.accountCode.prefix(while: { $0.isNumber })) ?? 0
            return codeNum >= 2300 && codeNum < 3000
        }

        // Positive presentation for equity & liabilities in standard balance reports
        let baseEgenkapitalOre = egenkapitalRows.reduce(Int64(0)) { $0 - $1.utgaendeBalanseOre }
        let aarsresultatOre = resultat.aarsresultatOre
        let totalEgenkapitalOre = baseEgenkapitalOre + aarsresultatOre

        let langsiktigGjeldOre = langsiktigGjeldRows.reduce(Int64(0)) { $0 - $1.utgaendeBalanseOre }
        let kortsiktigGjeldOre = kortsiktigGjeldRows.reduce(Int64(0)) { $0 - $1.utgaendeBalanseOre }
        let sumGjeldOre = langsiktigGjeldOre + kortsiktigGjeldOre
        let sumEgenkapitalGjeldOre = totalEgenkapitalOre + sumGjeldOre

        return BalanserapportReport(
            year: year,
            anleggsmidler: BalanseGroup(title: "Anleggsmidler", rows: anleggsmidlerRows, totalOre: anleggsmidlerOre),
            omlopsmidler: BalanseGroup(title: "Omløpsmidler", rows: omlopsmidlerRows, totalOre: omlopsmidlerOre),
            sumEiendelerOre: sumEiendelerOre,
            egenkapital: BalanseGroup(title: "Egenkapital", rows: egenkapitalRows, totalOre: baseEgenkapitalOre),
            aarsresultatTilfortEgenkapitalOre: aarsresultatOre,
            totalEgenkapitalOre: totalEgenkapitalOre,
            langsiktigGjeld: BalanseGroup(title: "Langsiktig gjeld", rows: langsiktigGjeldRows, totalOre: langsiktigGjeldOre),
            kortsiktigGjeld: BalanseGroup(title: "Kortsiktig gjeld", rows: kortsiktigGjeldRows, totalOre: kortsiktigGjeldOre),
            sumGjeldOre: sumGjeldOre,
            sumEgenkapitalGjeldOre: sumEgenkapitalGjeldOre
        )
    }

    public static func generateHovedbok(
        state: LedgerState,
        year: Int,
        accountCode: String? = nil,
        cutoffDate: String? = nil
    ) -> HovedbokReport {
        let saldobalanse = generateSaldobalanse(state: state, year: year, cutoffDate: cutoffDate, includeEmptyAccounts: false)
        let effectiveCutoff = cutoffDate ?? String(format: "%04d-12-31", year)
        let yearStart = String(format: "%04d-01-01", year)

        let journalYear = state.journal
            .filter { $0.date >= yearStart && $0.date <= effectiveCutoff }
            .sorted(by: { ($0.date, $0.number) < ($1.date, $1.number) })

        let targetAccounts = state.accounts.filter { acct in
            accountCode == nil || acct.code == accountCode
        }.sorted(by: { $0.code < $1.code })

        var accountReports: [HovedbokAccount] = []

        for acct in targetAccounts {
            let saldoRow = saldobalanse.rows.first { $0.accountCode == acct.code }
            let inngaendeOre = saldoRow?.inngaendeBalanseOre ?? 0

            var lines: [HovedbokLine] = []
            var currentBalance = inngaendeOre

            for entry in journalYear {
                for posting in entry.postings where posting.account == acct.code {
                    currentBalance += posting.amountOre
                    let debetOre = posting.amountOre > 0 ? posting.amountOre : 0
                    let kreditOre = posting.amountOre < 0 ? abs(posting.amountOre) : 0
                    lines.append(HovedbokLine(
                        id: UUID(),
                        date: entry.date,
                        voucherNumber: entry.number,
                        source: entry.source.rawValue,
                        memo: entry.memo,
                        reference: entry.reference,
                        debetOre: debetOre,
                        kreditOre: kreditOre,
                        amountOre: posting.amountOre,
                        runningBalanceOre: currentBalance
                    ))
                }
            }

            if inngaendeOre != 0 || !lines.isEmpty {
                accountReports.append(HovedbokAccount(
                    accountCode: acct.code,
                    accountName: acct.name,
                    category: acct.category,
                    inngaendeBalanseOre: inngaendeOre,
                    lines: lines,
                    utgaendeBalanseOre: currentBalance
                ))
            }
        }

        return HovedbokReport(year: year, accounts: accountReports)
    }

    public enum ReportExportKind: String, CaseIterable, Codable {
        case saldobalanse = "saldobalanse"
        case resultat = "resultat"
        case balanse = "balanse"
        case hovedbok = "hovedbok"
        case bilagsjournal = "bilagsjournal"
    }

    public static func exportToCSV(kind: ReportExportKind, state: LedgerState, year: Int) -> String {
        switch kind {
        case .saldobalanse:
            return exportToCSV(saldobalanse: generateSaldobalanse(state: state, year: year))
        case .resultat:
            return exportToCSV(resultat: generateResultatregnskap(state: state, year: year))
        case .balanse:
            return exportToCSV(balanse: generateBalanserapport(state: state, year: year))
        case .hovedbok:
            return exportToCSV(hovedbok: generateHovedbok(state: state, year: year))
        case .bilagsjournal:
            return CSVExporter.journal(state: state, year: year)
        }
    }

    public static func exportToCSV(saldobalanse: SaldobalanseReport) -> String {
        var rows = [["Konto", "Kontonavn", "Kategori", "Inngående debet", "Inngående kredit", "Debet bevegelse", "Kredit bevegelse", "Netto bevegelse", "Utgående debet", "Utgående kredit"]]
        for row in saldobalanse.rows {
            rows.append([
                row.accountCode, row.accountName, row.category.rawValue,
                csvAmount(row.debetInngaendeOre), csvAmount(row.kreditInngaendeOre),
                csvAmount(row.debetBevegelseOre), csvAmount(row.kreditBevegelseOre),
                csvAmount(row.nettoBevegelseOre),
                csvAmount(row.debetUtgaendeOre), csvAmount(row.kreditUtgaendeOre)
            ])
        }
        rows.append([
            "Sum", "", "",
            csvAmount(saldobalanse.totalInngaendeDebetOre), csvAmount(saldobalanse.totalInngaendeKreditOre),
            csvAmount(saldobalanse.totalDebetBevegelseOre), csvAmount(saldobalanse.totalKreditBevegelseOre),
            csvAmount(saldobalanse.totalDebetBevegelseOre - saldobalanse.totalKreditBevegelseOre),
            csvAmount(saldobalanse.totalUtgaendeDebetOre), csvAmount(saldobalanse.totalUtgaendeKreditOre)
        ])
        return renderCSV(rows)
    }

    public static func exportToCSV(resultat: ResultatregnskapReport) -> String {
        var rows = [["Seksjon", "Konto", "Kontonavn", "Beløp NOK"]]
        func addSection(_ section: ResultatSection) {
            for row in section.rows {
                rows.append([section.title, row.accountCode, row.accountName, csvAmount(abs(row.nettoBevegelseOre))])
            }
            rows.append(["Sum " + section.title, "", "", csvAmount(section.totalOre)])
        }
        addSection(resultat.driftsinntekter)
        addSection(resultat.varekostnad)
        addSection(resultat.lonnskostnad)
        addSection(resultat.andreDriftskostnader)
        rows.append(["Driftsresultat", "", "", csvAmount(resultat.driftsresultatOre)])
        addSection(resultat.finansinntekter)
        addSection(resultat.finanskostnader)
        addSection(resultat.skattekostnad)
        addSection(resultat.ovrigeResultatposter)
        rows.append(["Netto finans", "", "", csvAmount(resultat.nettoFinansOre)])
        rows.append(["Ordinært resultat før skatt", "", "", csvAmount(resultat.ordinaertResultatOre)])
        rows.append(["Årsresultat", "", "", csvAmount(resultat.aarsresultatOre)])
        return renderCSV(rows)
    }

    public static func exportToCSV(balanse: BalanserapportReport) -> String {
        var rows = [["Gruppe", "Konto", "Kontonavn", "Beløp NOK"]]
        func addGroup(_ group: BalanseGroup, invertSign: Bool = false) {
            for row in group.rows {
                let amount = invertSign ? -row.utgaendeBalanseOre : row.utgaendeBalanseOre
                rows.append([group.title, row.accountCode, row.accountName, csvAmount(amount)])
            }
            rows.append(["Sum " + group.title, "", "", csvAmount(group.totalOre)])
        }
        addGroup(balanse.anleggsmidler)
        addGroup(balanse.omlopsmidler)
        rows.append(["Sum eiendeler", "", "", csvAmount(balanse.sumEiendelerOre)])
        addGroup(balanse.egenkapital, invertSign: true)
        rows.append(["Årsresultat tilført egenkapital", "", "", csvAmount(balanse.aarsresultatTilfortEgenkapitalOre)])
        rows.append(["Sum egenkapital", "", "", csvAmount(balanse.totalEgenkapitalOre)])
        addGroup(balanse.langsiktigGjeld, invertSign: true)
        addGroup(balanse.kortsiktigGjeld, invertSign: true)
        rows.append(["Sum gjeld", "", "", csvAmount(balanse.sumGjeldOre)])
        rows.append(["Sum egenkapital og gjeld", "", "", csvAmount(balanse.sumEgenkapitalGjeldOre)])
        return renderCSV(rows)
    }

    public static func exportToCSV(hovedbok: HovedbokReport) -> String {
        var rows = [["Konto", "Kontonavn", "Dato", "Bilagsnummer", "Kilde", "Tekst", "Referanse", "Debet NOK", "Kredit NOK", "Beløp NOK", "Saldo NOK"]]
        for account in hovedbok.accounts {
            rows.append([account.accountCode, account.accountName, String(format: "%04d-01-01", hovedbok.year), "", "IB", "Inngående balanse", "", "", "", "", csvAmount(account.inngaendeBalanseOre)])
            for line in account.lines {
                rows.append([
                    account.accountCode, account.accountName, line.date, String(line.voucherNumber), line.source, line.memo, line.reference,
                    line.debetOre > 0 ? csvAmount(line.debetOre) : "",
                    line.kreditOre > 0 ? csvAmount(line.kreditOre) : "",
                    csvAmount(line.amountOre),
                    csvAmount(line.runningBalanceOre)
                ])
            }
            rows.append([account.accountCode, account.accountName, String(format: "%04d-12-31", hovedbok.year), "", "UB", "Utgående balanse", "", "", "", "", csvAmount(account.utgaendeBalanseOre)])
        }
        return renderCSV(rows)
    }

    private static func csvAmount(_ ore: Int64) -> String {
        let sign = ore < 0 ? "-" : ""
        let absVal = abs(ore)
        let whole = absVal / 100
        let fractional = absVal % 100
        return String(format: "%@%lld,%02lld", sign, whole, fractional)
    }

    private static func renderCSV(_ rows: [[String]]) -> String {
        "\u{FEFF}" + rows.map { row in
            row.map { value in
                let clean = value.replacingOccurrences(of: "\"", with: "\"\"")
                if clean.contains(";") || clean.contains("\"") || clean.contains("\n") || clean.contains("\r") {
                    return "\"\(clean)\""
                }
                return clean
            }.joined(separator: ";")
        }.joined(separator: "\r\n") + "\r\n"
    }
}
