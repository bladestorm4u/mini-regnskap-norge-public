import Foundation

/// Generates Norwegian SAF-T Financial XML (v1.30 or v1.40) from LedgerState.
/// Complies with Skatteetaten standard documentation and XML hierarchy.
public enum SAFTExporter {
    public static func export(
        state: LedgerState,
        year: Int,
        version: String = "1.40",
        createdDate: String = DateOnly.today
    ) -> String {
        let yearPrefix = String(format: "%04d-", year)
        let startDate = String(format: "%04d-01-01", year)
        let endDate = String(format: "%04d-12-31", year)

        let targetJournal = state.journal
            .filter { $0.date.hasPrefix(yearPrefix) }
            .sorted(by: { ($0.date, $0.number) < ($1.date, $1.number) })

        let saldoReport = ReportingEngine.generateSaldobalanse(state: state, year: year, includeEmptyAccounts: true)
        let saldoByCode = Dictionary(uniqueKeysWithValues: saldoReport.rows.map { ($0.accountCode, $0) })

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <AuditFile xmlns="urn:StandardAuditFile-Taxation-Financial:NO">
          <Header>
            <AuditFileVersion>\(version)</AuditFileVersion>
            <AuditFileCountry>NO</AuditFileCountry>
            <AuditFileDateCreated>\(createdDate)</AuditFileDateCreated>
            <SoftwareCompanyName>Mini Regnskap</SoftwareCompanyName>
            <SoftwareID>MiniRegnskap</SoftwareID>
            <SoftwareVersion>1.0</SoftwareVersion>
            <Company>
              <RegistrationNumber>\(escape(state.company.organizationNumber))</RegistrationNumber>
              <Name>\(escape(state.company.name))</Name>
              <Address>
                <StreetName>\(escape(state.company.address))</StreetName>
                <City>\(escape(state.company.city))</City>
                <PostalCode>\(escape(state.company.postalCode))</PostalCode>
                <Country>NO</Country>
              </Address>
              <Contact><ContactPerson><FirstName>NotUsed</FirstName><LastName>\(escape(state.company.name))</LastName></ContactPerson></Contact>
            </Company>
            <DefaultCurrencyCode>NOK</DefaultCurrencyCode>
            <SelectionCriteria>
              <SelectionStartDate>\(startDate)</SelectionStartDate>
              <SelectionEndDate>\(endDate)</SelectionEndDate>
            </SelectionCriteria>
            <TaxAccountingBasis>A</TaxAccountingBasis>
          </Header>
          <MasterFiles>
            <GeneralLedgerAccounts>

        """

        for account in state.accounts.sorted(by: { $0.code < $1.code }) {
            let row = saldoByCode[account.code]
            let inngaende = row?.inngaendeBalanseOre ?? 0
            let utgaende = row?.utgaendeBalanseOre ?? 0

            xml += """
                  <Account>
                    <AccountID>\(escape(account.code))</AccountID>
                    <AccountDescription>\(escape(account.name))</AccountDescription>
                    <GroupingCategory>\(escape(account.saftGroupingCategory ?? groupingCategory(for: account.code)))</GroupingCategory>
                    <GroupingCode>\(escape(account.saftGroupingCode ?? groupingCode(for: account.code)))</GroupingCode>
                    <AccountType>GL</AccountType>
                    \(inngaende >= 0 ? "<OpeningDebitBalance>\(formatOre(inngaende))</OpeningDebitBalance>" : "<OpeningCreditBalance>\(formatOre(-inngaende))</OpeningCreditBalance>")
                    \(utgaende >= 0 ? "<ClosingDebitBalance>\(formatOre(utgaende))</ClosingDebitBalance>" : "<ClosingCreditBalance>\(formatOre(-utgaende))</ClosingCreditBalance>")
                  </Account>

            """
        }

        // FIX-J (SAFT-F07): optional master-file containers are only emitted when
        // they have records — an empty <Customers/> or <Suppliers/> violates the
        // official SAF-T 1.40 XSD (the container requires at least one child).
        // No dummy records are ever invented to satisfy the schema.
        xml += """
            </GeneralLedgerAccounts>

        """
        if !state.customers.isEmpty {
            xml += """
                <Customers>

            """
            for customer in state.customers.sorted(by: { $0.name < $1.name }) {
                xml += """
                      <Customer>
                        \(customer.organizationNumber.isEmpty ? "" : "<RegistrationNumber>\(escape(customer.organizationNumber))</RegistrationNumber>")
                        <Name>\(escape(customer.name))</Name>
                        <Address>
                          <StreetName>\(escape(customer.address))</StreetName>
                          <City>\(escape(customer.city))</City>
                          <PostalCode>\(escape(customer.postalCode))</PostalCode>
                        </Address>
                        <CustomerID>\(customer.id.uuidString.replacingOccurrences(of: "-", with: ""))</CustomerID>
                      </Customer>

                """
            }
            xml += """
                </Customers>

            """
        }

        if !state.suppliers.isEmpty {
            xml += """
                <Suppliers>

            """
            for supplier in state.suppliers.sorted(by: { $0.name < $1.name }) {
                xml += """
                      <Supplier>
                        \(supplier.organizationNumber.isEmpty ? "" : "<RegistrationNumber>\(escape(supplier.organizationNumber))</RegistrationNumber>")
                        <Name>\(escape(supplier.name))</Name>
                        <Address>
                          <StreetName>\(escape(supplier.address))</StreetName>
                          <City>\(escape(supplier.city))</City>
                          <PostalCode>\(escape(supplier.postalCode))</PostalCode>
                        </Address>
                        <SupplierID>\(supplier.id.uuidString.replacingOccurrences(of: "-", with: ""))</SupplierID>
                      </Supplier>

                """
            }
            xml += """
                </Suppliers>

            """
        }

        xml += """
          </MasterFiles>
          <GeneralLedgerEntries>

        """

        let totalDebitOre = targetJournal.reduce(Int64(0)) { total, entry in
            total + entry.postings.filter { $0.amountOre > 0 }.reduce(Int64(0)) { $0 + $1.amountOre }
        }
        let totalCreditOre = targetJournal.reduce(Int64(0)) { total, entry in
            total + entry.postings.filter { $0.amountOre < 0 }.reduce(Int64(0)) { $0 + abs($1.amountOre) }
        }

        xml += """
            <NumberOfEntries>\(targetJournal.count)</NumberOfEntries>
            <TotalDebit>\(formatOre(totalDebitOre))</TotalDebit>
            <TotalCredit>\(formatOre(totalCreditOre))</TotalCredit>
            <Journal>
              <JournalID>1</JournalID>
              <Description>Hoveddagbok</Description>
              <Type>GL</Type>

        """

        for entry in targetJournal {
            let period = String(entry.date.dropFirst(5).prefix(2))
            xml += """
                  <Transaction>
                    <TransactionID>\(entry.number)</TransactionID>
                    <Period>\(period)</Period>
                    <PeriodYear>\(year)</PeriodYear>
                    <TransactionDate>\(entry.date)</TransactionDate>
                    <SourceID>\(escape(entry.source.rawValue))</SourceID>
                    <Description>\(escape(entry.memo))</Description>
                    <SystemEntryDate>\(entry.date)</SystemEntryDate>
                    <GLPostingDate>\(entry.date)</GLPostingDate>

            """

            for (index, posting) in entry.postings.enumerated() {
                xml += """
                          <Line>
                            <RecordID>\(index + 1)</RecordID>
                            <AccountID>\(escape(posting.account))</AccountID>
                            <SourceDocumentID>\(escape(entry.reference))</SourceDocumentID>
                            <Description>\(escape(entry.memo))</Description>
                            \(posting.amountOre >= 0 ? "<DebitAmount><Amount>\(formatOre(posting.amountOre))</Amount></DebitAmount>" : "<CreditAmount><Amount>\(formatOre(-posting.amountOre))</Amount></CreditAmount>")
                          </Line>

                """
            }

            xml += """
                  </Transaction>

            """
        }

        xml += """
            </Journal>
          </GeneralLedgerEntries>
        </AuditFile>
        """

        return xml
    }

    private static func formatOre(_ ore: Int64) -> String {
        let sign = ore < 0 ? "-" : ""
        let absVal = abs(ore)
        let whole = absVal / 100
        let fractional = absVal % 100
        return String(format: "%@%lld.%02lld", sign, whole, fractional)
    }

    private static func groupingCategory(for code: String) -> String {
        let root = String(code.prefix(while: { $0.isNumber }).prefix(4))
        if root == "3900" { return "annenDriftsinntekt" }
        guard let number = Int(code.prefix(while: { $0.isNumber })) else { return "NA" }
        switch number {
        case 1000..<1400: return "balanseverdiForAnleggsmiddel"
        case 1400..<2000: return "balanseverdiForOmloepsmiddel"
        case 2000..<2100: return "egenkapital"
        case 2100..<2400: return "langsiktigGjeld"
        case 2400..<3000: return "kortsiktigGjeld"
        case 3000..<4000: return "salgsinntekt"
        case 4000..<5000: return "varekostnad"
        case 5000..<6000: return "loennskostnad"
        case 6000..<8000: return "annenDriftskostnad"
        case 8000..<8100: return "finansinntekt"
        case 8100..<9000: return "finanskostnad"
        default: return "NA"
        }
    }

    private static func groupingCode(for code: String) -> String {
        let root = String(code.prefix(while: { $0.isNumber }).prefix(4))
        // Næringsspesifikasjon grouping codes are distinct from the business's
        // own general ledger accounts. Preserve explicit imported mappings.
        switch root {
        case "2915": return "2910"
        case "7798": return "7700"
        case "8055": return "8050"
        case "8155": return "8150"
        default: return root
        }
    }

    private static func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
