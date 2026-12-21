import Foundation

public enum ReservationState: Equatable, Sendable {
    case active
    case cancelled(reason: String)
    case unknown

    init(json: [String: Any]) {
        let status = json["status"].map { $0 is NSNull ? "" : "\($0)" } ?? ""
        let reason = json["cancellationReason"] as? String ?? ""
        if !reason.isEmpty || status.contains(#/cancel|anul|reject|odrzu|expir|wygas/#.ignoresCase()) {
            self = .cancelled(reason: redact(reason))
        } else if !status.isEmpty || !((json["statusEnum"] ?? NSNull()) is NSNull) {
            self = .active
        } else {
            self = .unknown
        }
    }
}

/// Usuwa z komunikatów portalu długie numery (PKK, PESEL), zanim trafią do powiadomień i dziennika.
public func redact(_ text: String) -> String {
    String(text.replacing(#/\d{10,}/#, with: "…").prefix(600))
}

/// Odpowiedź portalu na utworzenie rezerwacji.
public struct CreateResponse: Equatable, Sendable {
    public let status: Int
    public let id: String?
    public let message: String
    public let state: ReservationState
    public let deadline: Date?

    public var accepted: Bool { (200..<300).contains(status) }

    public init(status: Int, body: String, now: Date = Date()) {
        let any = try? JSONSerialization.jsonObject(with: Data(body.utf8), options: .fragmentsAllowed)
        let json = any as? [String: Any] ?? [:]
        self.status = status
        id = json["id"].map { "\($0)" }.flatMap { $0.wholeMatch(of: #/[0-9A-Za-z-]{1,64}/#) == nil ? nil : $0 }
        message = redact(json["message"] as? String ?? "")
        state = (200..<300).contains(status) ? ReservationState(json: json) : .unknown
        deadline = Payment.deadline(in: any, now: now)
    }
}

/// Utworzona rezerwacja przepada, jeśli nie zostanie szybko opłacona.
public enum Payment {
    static let assumedWindow: TimeInterval = 30 * 60
    public static let reminder: TimeInterval = 10 * 60

    /// Termin z odpowiedzi API, ze strony albo zwyczajowe 30 minut.
    public static func deadline(api: Date?, page: [String], now: Date) -> (date: Date, assumed: Bool) {
        if let date = api ?? deadline(onPage: page, now: now) { return (date, false) }
        return (now.addingTimeInterval(assumedWindow), true)
    }

    private static func plausible(_ date: Date?, now: Date) -> Date? {
        guard let date, date > now, date <= now.addingTimeInterval(24 * 3600) else { return nil }
        return date
    }

    static func deadline(in json: Any?, now: Date, depth: Int = 0) -> Date? {
        guard depth <= 3 else { return nil }
        if let list = json as? [Any] { return list.lazy.compactMap { deadline(in: $0, now: now, depth: depth + 1) }.first }
        guard let object = json as? [String: Any] else { return nil }
        for (key, value) in object.sorted(by: { $0.key < $1.key }) {
            if key.contains(#/pay|płat|plat|expir|deadline|valid|until|due/#.ignoresCase()), let text = value as? String,
               let date = plausible(Day.timestamp(text), now: now) { return date }
            if let date = deadline(in: value, now: now, depth: depth + 1) { return date }
        }
        return nil
    }

    static func deadline(onPage snippets: [String], now: Date) -> Date? {
        for text in snippets {
            if let m = text.firstMatch(of: #/(\d{1,2})[.\/-](\d{1,2})[.\/-](\d{4})\D{0,15}?(\d{1,2}):(\d{2})/#),
               let date = plausible(date(m.3, m.2, m.1, m.4, m.5), now: now) { return date }
            if let m = text.firstMatch(of: #/(\d{1,4})\s*min/#.ignoresCase()), let minutes = Int(m.1), (1...1440).contains(minutes) {
                return now.addingTimeInterval(Double(minutes) * 60)
            }
            if let m = text.firstMatch(of: #/\b(?:do|przed)\s+(?:godz(?:iny)?\.?\s*)?(\d{1,2}):(\d{2})/#.ignoresCase()) {
                let day = Day.string(now).split(separator: "-")
                if let today = date(day[0], day[1], day[2], m.1, m.2) {
                    let next = today > now ? today : today.addingTimeInterval(24 * 3600)
                    if let date = plausible(next, now: now) { return date }
                }
            }
        }
        return nil
    }

    private static func date(_ y: Substring, _ m: Substring, _ d: Substring, _ h: Substring, _ min: Substring) -> Date? {
        func pad(_ s: Substring) -> String { s.count == 1 ? "0\(s)" : String(s) }
        return Day.timestamp("\(y)-\(pad(m))-\(pad(d))T\(pad(h)):\(min)")
    }
}
