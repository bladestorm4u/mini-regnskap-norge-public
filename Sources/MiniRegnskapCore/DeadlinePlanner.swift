import Foundation

/// The calendar is a reminder, not evidence of filing or payment.
public struct ReminderSettings: Codable, Equatable {
    public var startOn = DateOnly.today
    public var filesAMelding = false
    public var paysEmployerContribution = false
    public var enkFilesAnnualAccounts = false
    public init() {}
}

public struct ReminderEvent: Codable, Equatable, Identifiable {
    public let id: UUID
    public let deadlineID: String
    public let handled: Bool
    public let recordedOn: String
    public init(deadlineID: String, handled: Bool, recordedOn: String) {
        self.id = UUID(); self.deadlineID = deadlineID
        self.handled = handled; self.recordedOn = recordedOn
    }
}

public enum DeadlineKind: String, Codable {
    case vat, vatPayment, aMelding, employerContribution, taxReturn, annualAccounts, shareholderRegister
}

public struct BusinessDeadline: Identifiable, Equatable {
    public let id: String
    public let kind: DeadlineKind
    public let title: String
    public let period: String
    public let coverageEnd: String
    public let dueOn: String
    public let sourceURL: String

    public init(id: String, kind: DeadlineKind, title: String, period: String, coverageEnd: String, dueOn: String, sourceURL: String) {
        self.id = id; self.kind = kind; self.title = title; self.period = period
        self.coverageEnd = coverageEnd; self.dueOn = dueOn; self.sourceURL = sourceURL
    }
}

public enum DeadlinePlanner {
    private static let vatSource = "https://www.skatteetaten.no/bedrift-og-organisasjon/avgifter/mva/mva-melding/"
    private static let vatPaymentSource = "https://www.skatteetaten.no/bedrift-og-organisasjon/avgifter/mva/betale-mva/"
    private static let aMeldingSource = "https://www.skatteetaten.no/skjema/direkte-levering-av-a-meldingen/"
    private static let employerSource = "https://www.skatteetaten.no/bedrift-og-organisasjon/arbeidsgiver/arbeidsgiveravgift/betale-forskuddstrekk-arbeidsgiveravgift-og-finansskatt/"
    private static let taxSource = "https://www.skatteetaten.no/bedrift-og-organisasjon/skatt/skattemelding-naringsdrivende/"
    private static let annualSource = "https://www.brreg.no/innsending-av-arsregnskap/"
    private static let shareholderSource = "https://www.skatteetaten.no/skjema/rf-1086-aksjonarregisteroppgaven/"

    public static func isHandled(_ deadline: BusinessDeadline, in state: LedgerState) -> Bool {
        if deadline.kind == .vat,
           state.vatSettlements.contains(where: { "vat-\($0.period.id)" == deadline.id && $0.status == .submittedExternal }) {
            return true
        }
        return state.reminderEvents.last(where: { $0.deadlineID == deadline.id })?.handled ?? false
    }

    public static func record(_ deadline: BusinessDeadline, handled: Bool, on date: String, in state: inout LedgerState) throws {
        guard DateOnly.isValid(date), DateOnly.isValid(deadline.dueOn), DateOnly.isValid(deadline.coverageEnd) else {
            throw LedgerError("Datoen er ugyldig.")
        }
        guard let year = Int(deadline.coverageEnd.prefix(4)), deadlines(for: year, state: state).contains(deadline) else {
            throw LedgerError("Påminnelsen finnes ikke for dette firmaet og denne perioden.")
        }
        state.reminderEvents.append(ReminderEvent(deadlineID: deadline.id, handled: handled, recordedOn: date))
    }

    public static func upcoming(in state: LedgerState, asOf today: String, horizonDays: Int = 180, includeHandled: Bool = false) -> [BusinessDeadline] {
        guard DateOnly.isValid(today), DateOnly.isValid(state.reminderSettings.startOn), horizonDays >= 0,
              let firstYear = Int(state.reminderSettings.startOn.prefix(4)), let currentYear = Int(today.prefix(4)) else { return [] }
        let lastVisibleDay = DateOnly.addDays(horizonDays, to: today)
        let startYear = max(2000, firstYear - 1)
        let endYear = min(2199, currentYear + 1)
        guard startYear <= endYear else { return [] }
        var result: [BusinessDeadline] = []
        for year in startYear...endYear {
            result += deadlines(for: year, state: state)
        }
        return result.filter { deadline in
            deadline.coverageEnd >= state.reminderSettings.startOn && deadline.dueOn <= lastVisibleDay &&
                (includeHandled || !isHandled(deadline, in: state) || deadline.dueOn >= today)
        }.sorted { $0.dueOn == $1.dueOn ? $0.id < $1.id : $0.dueOn < $1.dueOn }
    }

    private static func deadlines(for year: Int, state: LedgerState) -> [BusinessDeadline] {
        var items: [BusinessDeadline] = []
        let vat = state.vatSettings
        if vat.enabled && vat.registered && DateOnly.isValid(vat.registrationDate) {
            let terms = vat.annualReportingAllowed ? [0] : Array(1...6)
            for term in terms {
                let period = VATPeriod(year: year, term: term)
                guard period.endDate >= vat.registrationDate else { continue }
                let raw: String
                switch term {
                case 0: raw = day(year + 1, 3, 10)
                case 1: raw = day(year, 4, 10)
                case 2: raw = day(year, 6, 10)
                case 3: raw = day(year, 8, 31)
                case 4: raw = day(year, 10, 10)
                case 5: raw = day(year, 12, 10)
                default: raw = day(year + 1, 2, 10)
                }
                items.append(BusinessDeadline(id: "vat-\(period.id)", kind: .vat,
                    title: "Lever MVA-melding", period: period.label, coverageEnd: period.endDate,
                    dueOn: nextBusinessDay(raw), sourceURL: vatSource))
                items.append(BusinessDeadline(id: "vat-betaling-\(period.id)", kind: .vatPayment,
                    title: "Betal MVA hvis skyldig", period: period.label, coverageEnd: period.endDate,
                    dueOn: nextBusinessDay(raw), sourceURL: vatPaymentSource))
            }
        }
        if state.reminderSettings.filesAMelding {
            for month in 1...12 {
                let end = lastDay(year, month)
                let (dueYear, dueMonth) = month == 12 ? (year + 1, 1) : (year, month + 1)
                items.append(BusinessDeadline(id: "a-melding-\(year)-\(month)", kind: .aMelding,
                    title: "Lever a-melding", period: "\(year)-\(String(format: "%02d", month))",
                    coverageEnd: end, dueOn: nextBusinessDay(day(dueYear, dueMonth, 5)), sourceURL: aMeldingSource))
            }
        }
        if state.reminderSettings.paysEmployerContribution {
            for term in 1...6 {
                let end = VATPeriod(year: year, term: term).endDate
                let (dueYear, dueMonth) = term == 6 ? (year + 1, 1) : (year, term * 2 + 1)
                items.append(BusinessDeadline(id: "arbeidsgiveravgift-\(year)-\(term)", kind: .employerContribution,
                    title: "Betal arbeidsgiveravgift", period: "\(year) · Termin \(term)",
                    coverageEnd: end, dueOn: nextBusinessDay(day(dueYear, dueMonth, 15)), sourceURL: employerSource))
            }
        }
        let yearEnd = day(year, 12, 31)
        items.append(BusinessDeadline(id: "skattemelding-\(year)", kind: .taxReturn,
            title: "Lever skattemelding for næringsdrivende", period: "Inntektsåret \(year)",
            coverageEnd: yearEnd, dueOn: nextBusinessDay(day(year + 1, 5, 31)), sourceURL: taxSource))
        if state.company.selectedBusinessForm == .asCompany || state.reminderSettings.enkFilesAnnualAccounts {
            // Brønnøysundregistrene publish 31 July as the statutory last day; do not infer an extension.
            items.append(BusinessDeadline(id: "arsregnskap-\(year)", kind: .annualAccounts,
                title: "Lever årsregnskap", period: "Regnskapsåret \(year)",
                coverageEnd: yearEnd, dueOn: day(year + 1, 7, 31), sourceURL: annualSource))
        }
        if state.company.selectedBusinessForm == .asCompany {
            items.append(BusinessDeadline(id: "aksjonaerregister-\(year)", kind: .shareholderRegister,
                title: "Lever aksjonærregisteroppgave", period: "Inntektsåret \(year)",
                coverageEnd: yearEnd, dueOn: nextBusinessDay(day(year + 1, 1, 31)), sourceURL: shareholderSource))
        }
        return items
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func lastDay(_ year: Int, _ month: Int) -> String {
        let next = month == 12 ? day(year + 1, 1, 1) : day(year, month + 1, 1)
        return DateOnly.addDays(-1, to: next)
    }

    public static func nextBusinessDay(_ date: String) -> String {
        var result = date
        for _ in 0..<8 {
            guard let parsed = isoFormatter.date(from: result) else { return date }
            let weekday = osloCalendar.component(.weekday, from: parsed)
            if weekday != 1 && weekday != 7 && !isNorwegianHoliday(result) { return result }
            result = DateOnly.addDays(1, to: result)
        }
        return result
    }

    private static var osloCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }
    private static var isoFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = osloCalendar; formatter.timeZone = TimeZone(identifier: "Europe/Oslo")!
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
    private static func isNorwegianHoliday(_ date: String) -> Bool {
        guard let year = Int(date.prefix(4)) else { return false }
        let fixed = ["01-01", "05-01", "05-17", "12-25", "12-26"]
        if fixed.contains(String(date.suffix(5))) { return true }
        let easter = easterSunday(year)
        return [-3, -2, 0, 1, 39, 49, 50].contains { DateOnly.addDays($0, to: easter) == date }
    }
    private static func easterSunday(_ year: Int) -> String {
        let a = year % 19, b = year / 100, c = year % 100, d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let dayOfMonth = (h + l - 7 * m + 114) % 31 + 1
        return day(year, month, dayOfMonth)
    }
}
