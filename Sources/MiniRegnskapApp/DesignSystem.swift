import AppKit
import SwiftUI

enum AppAppearance {
    static func nativeAppearanceName(for value: String) -> NSAppearance.Name? {
        switch value {
        case "light": .aqua
        case "dark": .darkAqua
        default: nil
        }
    }

    static func preferredColorScheme(for value: String) -> ColorScheme? {
        switch value {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }

    static func applyNativeAppearance(_ value: String) {
        let nativeName = nativeAppearanceName(for: value)
        DispatchQueue.main.async {
            let resolvedAppearance = nativeName.flatMap(NSAppearance.init(named:))
            NSApplication.shared.appearance = resolvedAppearance
            for window in NSApplication.shared.windows {
                window.appearance = resolvedAppearance
                window.contentView?.needsLayout = true
                window.contentView?.needsDisplay = true
            }
        }
    }
}

enum AppTypography {
    static let body = Font.system(size: 14)
    static let caption = Font.system(size: 12)
    static let rowTitle = Font.system(size: 14, weight: .medium)
    static let sectionTitle = Font.system(size: 16, weight: .semibold)
    static let pageTitle = Font.system(size: 28, weight: .semibold)
}

enum AppSpacing {
    static let page: CGFloat = 24
    static let section: CGFloat = 18
    static let card: CGFloat = 16
    static let row: CGFloat = 12
}

enum AppPalette {
    static let accent = Color(red: 0.15, green: 0.39, blue: 0.92)
}

enum AppSurface {
    static let card = Color(nsColor: .controlBackgroundColor)
    static let quiet = Color(nsColor: .underPageBackgroundColor)
    static let border = Color.primary.opacity(0.08)
}

enum AppDateFormat {
    static func display(_ isoDate: String, locale: Locale) -> String {
        let source = DateFormatter()
        source.locale = Locale(identifier: "en_US_POSIX")
        source.calendar = Calendar(identifier: .gregorian)
        source.timeZone = TimeZone(identifier: "Europe/Oslo")
        source.dateFormat = "yyyy-MM-dd"
        source.isLenient = false
        guard let date = source.date(from: isoDate) else { return isoDate }

        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Europe/Oslo")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

struct AppDateText: View {
    @Environment(\.locale) private var locale
    let value: String

    var body: some View {
        Text(AppDateFormat.display(value, locale: locale)).monospacedDigit()
    }
}

struct AppDateRangeText: View {
    @Environment(\.locale) private var locale
    let start: String
    let end: String

    var body: some View {
        HStack(spacing: 8) {
            Text(AppDateFormat.display(start, locale: locale))
            Text("Til")
            Text(AppDateFormat.display(end, locale: locale))
        }.monospacedDigit()
    }
}
