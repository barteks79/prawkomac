import Foundation

/// Daty portalu to polski czas ścienny, dlatego trzymamy je jako tekst „yyyy-MM-dd”:
/// porównują się poprawnie jak napisy i nie zależą od strefy czasowej Maca.
public enum Day {
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw") ?? .current
        calendar.locale = Locale(identifier: "pl_PL")
        return calendar
    }()

    private static func formatter(_ format: String, locale: String = "en_US_POSIX", zone: TimeZone? = nil) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: locale)
        formatter.timeZone = zone ?? calendar.timeZone
        formatter.dateFormat = format
        formatter.isLenient = false
        return formatter
    }

    public static func string(_ date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }

    public static func date(_ day: String) -> Date? {
        guard day.count == 10 else { return nil }
        return formatter("yyyy-MM-dd").date(from: day)
    }

    public static func earliestSearch(today: Date) -> String {
        string(calendar.date(byAdding: .day, value: 2, to: today) ?? today)
    }

    public static func latestSearch(today: Date) -> String {
        string(calendar.date(byAdding: .month, value: 6, to: today) ?? today)
    }

    /// Format z portalu: 14/08/2026.
    public static func portal(_ day: String) -> String { day.split(separator: "-").reversed().joined(separator: "/") }

    /// „pt., 14 sie 2026”
    public static func display(_ day: String) -> String {
        date(day).map { formatter("EEE, d MMM yyyy", locale: "pl_PL").string(from: $0) } ?? day
    }

    /// Godzina na zegarze użytkownika, np. „14:35”.
    public static func clock(_ date: Date) -> String { formatter("HH:mm", zone: .current).string(from: date) }

    /// Znacznik czasu z API. Bez podanej strefy oznacza czas polski.
    public static func timestamp(_ value: String) -> Date? {
        guard let match = value.firstMatch(of: #/^\s*(\d{4}-\d{2}-\d{2}T\d{2}:\d{2})(?::(\d{2}))?(?:\.\d+)?\s*(Z|[+-]\d{2}:\d{2})?\s*$/#)
        else { return nil }
        let zone = match.3.map { $0 == "Z" ? "+00:00" : String($0) }
        let text = "\(match.1):\(match.2 ?? "00")\(zone ?? "")"
        return formatter(zone == nil ? "yyyy-MM-dd'T'HH:mm:ss" : "yyyy-MM-dd'T'HH:mm:ssxxx").date(from: text)
    }
}
