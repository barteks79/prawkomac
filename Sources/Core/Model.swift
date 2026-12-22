import Foundation

public enum ExamType: String, Codable, CaseIterable, Sendable {
    case theory = "Theoretical"
    case practice = "Practice"

    /// Etykieta używana przez portal; po niej rozpoznajemy wiersz z terminem.
    public var portalLabel: String { self == .theory ? "Egzamin teoretyczny" : "Egzamin praktyczny" }
    public var short: String { self == .theory ? "teoria" : "praktyka" }
}

public struct Center: Codable, Sendable {
    public let id: Int
    public let name: String
    public let location: String
}

public struct Hit: Codable, Equatable, Sendable {
    public let center: String
    public let centerID: Int
    public let exam: ExamType
    public let date: String
    public let time: String
    public let places: Int?

    public init(center: String, centerID: Int, exam: ExamType, date: String, time: String, places: Int?) {
        self.center = center
        self.centerID = centerID
        self.exam = exam
        self.date = date
        self.time = time
        self.places = places
    }

    /// Zmiana samej liczby miejsc to wciąż ten sam termin, więc nie alarmujemy drugi raz.
    public func isSameSlot(as other: Hit?) -> Bool {
        guard let other else { return false }
        return centerID == other.centerID && exam == other.exam && date == other.date && time == other.time
    }

    public var portalDate: String { Day.portal(date) }

    public var summary: String {
        var text = "\(Day.display(date)), \(time) · \(center) · \(exam.short)"
        if let places { text += " · wolne: \(places)" }
        return text
    }
}

public struct Config: Codable, Equatable, Sendable {
    public static let intervals = [7, 10, 15, 30]
    public static let maxCenters = 5

    public var profileNumber = ""
    public var category = 5
    public var examTypes: [ExamType] = [.theory]
    public var centers: [Int] = []
    /// Wyszukiwarka jednego ośrodka sięga dalej w przyszłość niż wyszukiwarka pięciu.
    public var singleCenter = false
    public var currentSlotDate = ""
    public var searchStartDate: String?
    public var earliestHour = 0
    public var latestHour = 24
    public var intervalMinutes = 7
    public var ntfyTopic = Config.randomTopic()
    public var phoneAlerts = true
    public var loginAlerts = true
    public var openBooking = true
    public var autoSelect = false
    public var autoConfirm = false
    public var keepAwake = false
    /// Zmiana terminu istniejącej rezerwacji zamiast nowej. Opcjonalne, żeby dało się odczytać ustawienia zapisane przez starszą wersję.
    public var changeExisting: Bool?
    /// Automatyczne logowanie Profilem Zaufanym zamiast kodu QR. Opcjonalne z tego samego powodu.
    public var trustedProfile: Bool?

    /// Strona otwierana dla znalezionego terminu.
    public var bookingURL: URL { changeExisting == true ? Portal.cases : Portal.reservation }

    public init() {}

    /// Kto zna temat ntfy, ten czyta powiadomienia, więc musi być nie do zgadnięcia.
    public static func randomTopic() -> String {
        "szybkie-prawko-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// Opis pierwszego błędu w ustawieniach albo nil, gdy można zapisać.
    public func problem(today: Date = Date()) -> String? {
        if profileNumber.isEmpty { return "Podaj numer PKK." }
        if examTypes.isEmpty { return "Wybierz co najmniej jeden rodzaj egzaminu." }
        if centers.isEmpty { return "Wybierz co najmniej jeden ośrodek." }
        if centers.count > Config.maxCenters { return "Portal przyjmuje najwyżej \(Config.maxCenters) ośrodków naraz." }
        if singleCenter && centers.count != 1 { return "Tryb jednego ośrodka wymaga wybrania dokładnie jednego." }
        if Day.date(currentSlotDate) == nil { return "Podaj datę obecnie zarezerwowanego egzaminu." }
        if currentSlotDate <= Day.earliestSearch(today: today) {
            return "Data obecnego egzaminu jest za blisko: portal pokazuje terminy dopiero od pojutrza, więc nic wcześniejszego by się nie znalazło."
        }
        if let start = searchStartDate {
            if Day.date(start) == nil { return "Nieprawidłowa najwcześniejsza data egzaminu." }
            if start < Day.earliestSearch(today: today) { return "Najwcześniejsza data musi wypadać co najmniej 2 dni od dziś." }
            if start > Day.latestSearch(today: today) { return "Najwcześniejsza data może wypadać najdalej 6 miesięcy od dziś." }
            if start >= currentSlotDate { return "Najwcześniejsza data musi być przed datą obecnego egzaminu." }
        }
        if !(0 <= earliestHour && earliestHour < latestHour && latestHour <= 24) { return "Nieprawidłowy przedział godzin." }
        if ntfyTopic.wholeMatch(of: #/[A-Za-z0-9_-]{1,64}/#) == nil {
            return "Temat ntfy może zawierać tylko litery bez polskich znaków, cyfry, „-” i „_” (do 64 znaków)."
        }
        return nil
    }
}
