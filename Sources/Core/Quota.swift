import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Portal pozwala na około 10 wyszukiwań na godzinę, a przekroczenie grozi wielogodzinną blokadą.
/// Dlatego sami pilnujemy limitu, zamiast czekać na odmowę.
public struct Quota: Codable, Equatable, Sendable {
    static let limit = 10
    static let window: TimeInterval = 3600
    static let margin: TimeInterval = 5

    private(set) var searches: [Date] = []
    private(set) var blockedUntil: Date?

    /// Chwila, od której znów wolno szukać; nil, gdy wolno od razu. `reserve` to liczba zapytań, których nie wolno zużyć.
    mutating func wait(now: Date, reserve: Int = 0) -> Date? {
        if let until = blockedUntil, until > now { return until }
        blockedUntil = nil
        searches.removeAll { $0 <= now.addingTimeInterval(-Quota.window) || $0 > now }
        let excess = searches.count - (Quota.limit - reserve)
        return excess < 0 ? nil : searches[excess].addingTimeInterval(Quota.window + Quota.margin)
    }

    mutating func record(now: Date) { searches.append(now) }

    /// Po udanym wyszukiwaniu: jeśli portal mówi, że było ostatnie, czekamy do odnowienia limitu.
    mutating func note(_ response: HTTPURLResponse, now: Date) {
        guard response.value(forHTTPHeaderField: "x-ratelimit-remaining")?.trimmingCharacters(in: .whitespaces) == "0",
              let reset = Quota.reset(response), reset > now else { return }
        blockedUntil = reset.addingTimeInterval(Quota.margin)
    }

    /// Po HTTP 429: czas podany przez portal, a gdy go brak, wyliczony z własnej historii.
    mutating func refused(_ response: HTTPURLResponse, now: Date) -> Date {
        let retry = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init).map { now.addingTimeInterval($0) }
        let server = [Quota.reset(response), retry].compactMap { $0 }.filter { $0 > now }.max()
        let oldest = searches.count >= Quota.limit ? searches.first : nil
        let until = (server ?? (oldest ?? now).addingTimeInterval(Quota.window)).addingTimeInterval(Quota.margin)
        blockedUntil = until
        return until
    }

    private static func reset(_ response: HTTPURLResponse) -> Date? {
        guard let value = response.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Double.init), value > 0 else { return nil }
        return Date(timeIntervalSince1970: value > 10_000_000_000 ? value / 1000 : value)
    }
}
