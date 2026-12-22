import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum Outcome: Equatable, Sendable {
    case found(urgent: Bool)
    case none
    case offline
    case expired
    case limited(until: Date)
    case failed(String)
}

public struct Sighting: Codable, Equatable, Sendable {
    public let seen: Date
    public let hit: Hit?
}

/// To, co musi przetrwać ponowne uruchomienie aplikacji.
public struct SavedState: Codable, Equatable, Sendable {
    public var config: Config?
    public var paused = false
    public var hits: [Hit] = []
    public var history: [Sighting] = []
    var quota = Quota()
    var pushed: Hit?
    var opened: Hit?
    var confirmAttempt: Date?

    public init() {}
}

@MainActor
public final class Monitor {
    static let confirmCooldown: TimeInterval = 15 * 60
    static let historyLimit = 20

    public var state: SavedState { didSet { if state != oldValue { save(state) } } }
    public let session: Session
    /// Wywoływane raz na każdy nowy termin wcześniejszy od obecnego egzaminu.
    public var onUrgentHit: (Hit) -> Void = { _ in }

    private let centers: [Center]
    private let transport: Session.Transport
    private let save: (SavedState) -> Void

    public init(state: SavedState, centers: [Center], session: Session, transport: @escaping Session.Transport,
                save: @escaping (SavedState) -> Void) {
        self.state = state
        self.centers = centers
        self.session = session
        self.transport = transport
        self.save = save
    }

    /// Odnawia token sesji; nil oznacza, że się udało.
    public func keepAlive() async -> Outcome? {
        guard let (_, response) = await session.send(Portal.refresh) else { return .offline }
        switch response.statusCode {
        case 204: return nil
        // Portal odpowiada na wygasłą sesję także kodami 404 i 500.
        case 401, 403, 404, 500: return .expired
        default: return .failed("Odnowienie sesji: HTTP \(response.statusCode)")
        }
    }

    public func check(now: Date = Date()) async -> Outcome {
        guard let config = state.config else { return .failed("Uzupełnij ustawienia") }
        if let problem = await keepAlive() { return problem }
        // Ostatnie zapytanie zostaje dla formularza rezerwacji; po jego odrzuceniu portal pokazuje pustą listę terminów.
        if let until = state.quota.wait(now: now, reserve: 1) { return .limited(until: until) }

        guard let request = try? Portal.search(config, allCenters: centers.map(\.id), today: now) else {
            return .failed("Nie udało się przygotować zapytania")
        }
        guard let (data, response) = await session.send(request) else { return .offline }
        switch response.statusCode {
        case 200: break
        case 401, 403, 500: return .expired
        case 429: return .limited(until: state.quota.refused(response, now: now))
        default: return .failed("Wyszukiwanie: HTTP \(response.statusCode)")
        }
        state.quota.record(now: now)
        state.quota.note(response, now: now)

        guard let hits = Portal.hits(data, config: config, today: now) else {
            return .failed("Portal odpowiedział w nieznanym formacie")
        }
        if state.history.isEmpty || !isSame(hits.first, state.history.last?.hit) {
            state.history = Array((state.history + [Sighting(seen: now, hit: hits.first)]).suffix(Monitor.historyLimit))
        }
        state.hits = hits
        return await announce(hits.first)
    }

    private func isSame(_ a: Hit?, _ b: Hit?) -> Bool { a == nil ? b == nil : a!.isSameSlot(as: b) }

    private func announce(_ fastest: Hit?) async -> Outcome {
        // Inna godzina tego samego dnia nie jest lepszym terminem.
        guard let fastest, beatsCurrentSlot(fastest) else {
            state.pushed = nil
            state.opened = nil
            return fastest == nil ? .none : .found(urgent: false)
        }
        if !fastest.isSameSlot(as: state.opened) {
            state.opened = fastest
            onUrgentHit(fastest) // najpierw okno rezerwacji, bo o termin walczy się w sekundach
        }
        if state.config?.phoneAlerts == true, !fastest.isSameSlot(as: state.pushed) {
            // Nieudane wysłanie ponowi następne sprawdzenie.
            let sent = await push("Wolny wcześniejszy termin!", fastest.summary, priority: 5, click: state.config?.bookingURL)
            state.pushed = sent ? fastest : nil
        }
        return .found(urgent: true)
    }

    public func beatsCurrentSlot(_ hit: Hit) -> Bool {
        guard let current = state.config?.currentSlotDate, Day.date(current) != nil else { return false }
        return hit.date < current
    }

    // MARK: Automatyczna rezerwacja

    /// Formularz rezerwacji sam pyta portal o terminy, więc zużywa ten sam limit co my.
    public func countSearch(now: Date = Date()) { state.quota.record(now: now) }

    /// Chwila, od której formularz może pobrać terminy; nil, gdy może od razu.
    public func formWait(now: Date = Date()) -> Date? { state.quota.wait(now: now) }

    /// Blokada na 15 minut zakładana przed próbą: niepewny wynik nie może pociągnąć kolejnej rezerwacji.
    public func armConfirm(now: Date = Date()) -> Bool {
        guard let config = state.config, config.changeExisting != true, config.openBooking, config.autoSelect, config.autoConfirm else { return false }
        if let last = state.confirmAttempt, abs(now.timeIntervalSince(last)) < Monitor.confirmCooldown { return false }
        state.confirmAttempt = now
        return true
    }

    /// Tylko gdy na pewno niczego nie wysłano.
    public func releaseConfirm() { state.confirmAttempt = nil }

    /// Portal potrafi anulować rezerwację kilka sekund po utworzeniu, więc sprawdzamy ją przez 45 s.
    public func watchReservation(_ created: CreateResponse?, delays: [Double] = [2, 3, 5, 5, 10, 10, 10]) async -> ReservationState {
        var state = created?.state ?? .unknown
        guard let id = created?.id else { return state }
        for delay in delays {
            if case .cancelled = state { return state }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            let current = await reservationState(id)
            if current != .unknown { state = current }
        }
        return state
    }

    public func reservationState(_ id: String) async -> ReservationState {
        guard let (data, response) = await session.send(Portal.reservationStatus(id)), response.statusCode == 200 else { return .unknown }
        return ReservationState(json: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
    }

    public func fetchProfiles() async -> [Profile] {
        guard let (data, response) = await session.send(Portal.profiles), response.statusCode == 200 else { return [] }
        return Portal.profiles(data)
    }

    // MARK: Powiadomienia na telefon

    private struct Push: Encodable {
        let topic, title, message: String
        let priority: Int
        let click: String?
        let delay: String?
    }

    /// Wysyła powiadomienie przez ntfy.sh; true dopiero, gdy serwer je przyjął.
    /// `at` zostawia odczekanie serwerowi, więc zadziała także przy uśpionym Macu.
    @discardableResult
    public func push(_ title: String, _ message: String, priority: Int = 3, click: URL? = nil, at: Date? = nil) async -> Bool {
        guard let topic = state.config?.ntfyTopic else { return false }
        var request = URLRequest(url: URL(string: "https://ntfy.sh")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = try? JSONEncoder().encode(
            Push(topic: topic, title: title, message: message, priority: priority, click: click?.absoluteString,
                 delay: at.map { String(Int($0.timeIntervalSince1970)) }))
        guard let (_, response) = await transport(request) else { return false }
        return (200..<300).contains(response.statusCode)
    }
}
