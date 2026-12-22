#if canImport(SQLite3)
import Foundation
import SQLite3

/// Kody Profilu Zaufanego z aplikacji Wiadomości. Tylko odczyt; wymaga pełnego dostępu do dysku.
public struct SMSInbox: Sendable {
    /// Kod jest ważny kilka minut, a starsze wiadomości mogą dojść na Maca z opóźnieniem.
    private static let maxAge: TimeInterval = 5 * 60

    private let path: String

    public init(path: String = NSHomeDirectory() + "/Library/Messages/chat.db") { self.path = path }

    /// Numer ostatniej wiadomości; nil, gdy nie ma dostępu do Wiadomości.
    public func lastID() -> Int64? {
        query("SELECT coalesce(max(ROWID), 0) FROM message") { sqlite3_column_int64($0, 0) }?.first
    }

    /// Najnowszy kod spośród wiadomości nowszych niż `id`.
    public func code(after id: Int64) -> String? {
        let oldest = Int64((Date().timeIntervalSinceReferenceDate - SMSInbox.maxAge) * 1_000_000_000)
        let texts = query("""
            SELECT coalesce(nullif(text, ''), attributedBody) FROM message
            WHERE ROWID > \(id) AND date > \(oldest) AND is_from_me = 0 ORDER BY ROWID DESC
            """) { row in
            // `attributedBody` to archiwum z treścią zapisaną wprost w UTF-8, więc nie trzeba go rozpakowywać.
            sqlite3_column_blob(row, 0).map { String(decoding: Data(bytes: $0, count: Int(sqlite3_column_bytes(row, 0))), as: UTF8.self) } ?? ""
        }
        return texts?.lazy.compactMap(SMSInbox.code(in:)).first
    }

    /// Wzór z info-kierowca-notifier. Sama „Kod: …” nie wystarczy, bo tak piszą też banki.
    static func code(in text: String) -> String? {
        text.firstMatch(of: #/\d{2}\.\d{2}\.\d{4},?\s*godz\.\s*\d{2}:\d{2}:\d{2}.*?Kod:\s*(\d{8})(?!\d)/#.dotMatchesNewlines().ignoresCase())
            .map { String($0.1) }
    }

    /// nil, gdy bazy nie da się otworzyć lub odczytać.
    private func query<T>(_ sql: String, _ read: (OpaquePointer) -> T) -> [T]? {
        var database: OpaquePointer?, statement: OpaquePointer?
        defer {
            sqlite3_finalize(statement)
            sqlite3_close(database)
        }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(read(statement))
            case SQLITE_DONE: return rows
            default: return nil
            }
        }
    }
}
#endif
