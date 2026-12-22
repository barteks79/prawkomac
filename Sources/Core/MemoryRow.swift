/// Pamięć procesów aplikacji zebrana pod zrozumiałą nazwą. Strona portalu działa w osobnych procesach WebKit.
public struct MemoryRow: Equatable, Sendable {
    public let name: String
    /// Nazwa ikony SF Symbols.
    public let symbol: String
    public let bytes: UInt64

    private static let kinds = [
        (process: "SzybkiePrawko", name: "Szybkie Prawko", symbol: "car.fill"),
        (process: "com.apple.WebKit.WebContent", name: "Strona portalu", symbol: "globe"),
        (process: "com.apple.WebKit.Networking", name: "Sieć", symbol: "network"),
        (process: "com.apple.WebKit.GPU", name: "Grafika", symbol: "display"),
        (process: "", name: "Pozostałe", symbol: "ellipsis.circle"),
    ]

    /// Największe na górze.
    public static func grouped(_ processes: [(name: String, bytes: UInt64)]) -> [MemoryRow] {
        // Początek nazwy wystarcza, bo macOS ucina długie; pusty pasuje do każdej, więc „Pozostałe” zbiera resztę.
        let byKind = Dictionary(grouping: processes) { process in kinds.firstIndex { process.name.hasPrefix($0.process) } ?? kinds.count - 1 }
        return byKind.map { MemoryRow(name: kinds[$0].name, symbol: kinds[$0].symbol, bytes: $1.reduce(0) { $0 + $1.bytes }) }
            .sorted { $0.bytes > $1.bytes }
    }
}
