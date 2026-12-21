import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct Profile: Equatable, Sendable {
    public let number: String
    public let category: String
}

/// Adresy i formaty info-kierowca.pl. API jest nieudokumentowane i może się zmienić.
public enum Portal {
    public static let base = URL(string: "https://info-kierowca.pl")!
    public static let login = base.appendingPathComponent("login")
    public static let reservation = base.appendingPathComponent("reservation")
    public static let cases = base.appendingPathComponent("cases")

    /// Ten sam podpis przeglądarki w oknie logowania i w zapytaniach w tle.
    public static let userAgentSuffix = "Version/18.0 Safari/605.1.15"
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) " + userAgentSuffix

    /// Wszystkie trzy są potrzebne; bez ciasteczka urządzenia portal odrzuca sesję.
    public static let sessionCookies: Set<String> = ["__Secure-PUDOJT", "__Secure-PUDOJTMD", "__Host-Http-PUDO-DeviceId"]

    static let refresh = request("bknd/auth/api/v1/jwt/refresh")
    static let profiles = request("bknd/status/api/v1/pkk/get_profiles")

    static func reservationStatus(_ id: String) -> URLRequest { request("bknd/exam/api/v1/Reservations/\(id)") }

    static func request(_ path: String, body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 25)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue(reservation.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue(base.absoluteString, forHTTPHeaderField: "Origin")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private struct Search: Encodable {
        let startDate: String
        let organizationId: [Int]
        let category: Int
        let profileNumber: String
        let profileType = "Pkk"
    }

    static func search(_ config: Config, allCenters: [Int], today: Date) throws -> URLRequest {
        var ids = config.centers
        if !config.singleCenter {
            // Endpoint wymaga dokładnie pięciu ośrodków; wyniki dobranych losowo są potem odrzucane.
            ids += allCenters.filter { !ids.contains($0) }.shuffled().prefix(max(0, Config.maxCenters - ids.count))
        }
        let body = Search(startDate: startDate(config, today: today), organizationId: ids,
                          category: config.category, profileNumber: config.profileNumber)
        return request("bknd/exam/api/v1/Schedules/user/" + (config.singleCenter ? "OneCenterExam" : "MultipleCentersExams"),
                       body: try JSONEncoder().encode(body))
    }

    static func startDate(_ config: Config, today: Date) -> String {
        max(config.searchStartDate ?? "", Day.earliestSearch(today: today))
    }

    /// Terminy spełniające ustawienia, od najwcześniejszego; nil, gdy odpowiedź ma nieznany kształt.
    static func hits(_ data: Data, config: Config, today: Date) -> [Hit]? {
        typealias Object = [String: Any]
        let json = try? JSONSerialization.jsonObject(with: data)
        var records: [(center: String, id: Int, exam: Object)] = []
        if config.singleCenter {
            guard let result = json as? Object, let id = config.centers.first else { return nil }
            for day in result["examCollectionForDay"] as? [Object] ?? [] {
                for exam in day["examCollections"] as? [Object] ?? [] {
                    records.append((exam["organizationName"] as? String ?? "WORD #\(id)", id, exam))
                }
            }
        } else {
            guard let result = json as? [Object] else { return nil }
            for word in result {
                guard let id = word["wordId"] as? Int, config.centers.contains(id) else { continue }
                for exam in word["examCollectionForDay"] as? [Object] ?? [] {
                    records.append((word["wordName"] as? String ?? "WORD #\(id)", id, exam))
                }
            }
        }

        let start = startDate(config, today: today)
        var hits: [Hit] = []
        for (center, id, record) in records {
            guard let type = (record["examType"] as? String).flatMap(ExamType.init), config.examTypes.contains(type) else { continue }
            let field = type == .theory ? "theoryDateTime" : "practiceDateTime"
            guard let value = record[field] as? String else { continue }
            guard let match = value.prefixMatch(of: #/(\d{4}-\d{2}-\d{2})T((\d{2}):\d{2})/#), let hour = Int(match.3) else { return nil }
            guard String(match.1) >= start, config.earliestHour <= hour, hour < config.latestHour else { continue }
            hits.append(Hit(center: center, centerID: id, exam: type, date: String(match.1), time: String(match.2),
                            places: record[type == .theory ? "placeTheoryAmount" : "placePracticeAmount"] as? Int))
        }
        return hits.sorted { ($0.date, $0.time) < ($1.date, $1.time) }
    }

    static func profiles(_ data: Data) -> [Profile] {
        let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let number = item["pkkNumber"] as? String ?? (item["pkkNumber"] as? Int).map(String.init),
                  let category = item["categoryName"] as? String else { return nil }
            return Profile(number: number, category: category)
        }
    }
}

/// Sesja portalu. Żyje tylko w pamięci: i tak wygasa po około godzinie, więc nie ma po co pisać jej na dysk.
@MainActor
public final class Session {
    public typealias Transport = (URLRequest) async -> (Data, HTTPURLResponse)?

    public private(set) var cookies: [String: HTTPCookie] = [:]
    private let transport: Transport

    public init(transport: @escaping Transport) { self.transport = transport }

    public var isLoggedIn: Bool { Portal.sessionCookies.isSubset(of: cookies.keys) }

    public func clear() { cookies = [:] }

    public static func belongsToPortal(_ cookie: HTTPCookie) -> Bool {
        let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
        return Portal.sessionCookies.contains(cookie.name) && (domain == "info-kierowca.pl" || domain.hasSuffix(".info-kierowca.pl"))
    }

    public func adopt(_ new: [HTTPCookie]) {
        for cookie in new where Session.belongsToPortal(cookie) { cookies[cookie.name] = cookie }
    }

    /// nil oznacza brak połączenia, a nie błąd portalu.
    func send(_ request: URLRequest) async -> (Data, HTTPURLResponse)? {
        var request = request
        for (name, value) in HTTPCookie.requestHeaderFields(with: Array(cookies.values)) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        guard let (data, response) = await transport(request) else { return nil }
        absorb(response)
        return (data, response)
    }

    private func absorb(_ response: HTTPURLResponse) {
        guard let url = response.url, url.host == "info-kierowca.pl",
              let header = response.value(forHTTPHeaderField: "Set-Cookie") else { return }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: url)
        where Session.belongsToPortal(cookie) {
            // Pusta wartość lub data z przeszłości to polecenie usunięcia.
            let deleted = cookie.value.isEmpty || (cookie.expiresDate ?? .distantFuture) <= Date()
            cookies[cookie.name] = deleted ? nil : cookie
        }
    }
}
