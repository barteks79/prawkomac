#if canImport(SQLite3)
import SQLite3
import XCTest
@testable import Core

final class SMSInboxTests: XCTestCase {
    private let sms = "Operacja z dnia 22.12.2026 godz. 18:19:12. Kod: 12345678 Profil Zaufany"
    private var path = ""
    private var database: OpaquePointer?

    override func setUp() {
        path = NSTemporaryDirectory() + UUID().uuidString + " kopia.db"
        sqlite3_open(path, &database)
        run("PRAGMA journal_mode = WAL")
        run("CREATE TABLE message (ROWID INTEGER PRIMARY KEY AUTOINCREMENT, text TEXT, attributedBody BLOB, date INTEGER, is_from_me INTEGER)")
    }

    override func tearDown() {
        sqlite3_close(database)
        try? FileManager.default.removeItem(atPath: path)
    }

    private func run(_ sql: String) { XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK) }

    /// Treść w `attributedBody` jest otoczona bajtami, które nie są tekstem.
    private func receive(_ text: String, inBody: Bool = false, age: TimeInterval = 0, mine: Bool = false) {
        let date = Int64((Date().timeIntervalSinceReferenceDate - age) * 1_000_000_000)
        let body = "x'040bff81" + Data(text.utf8).map { String(format: "%02x", $0) }.joined() + "8684ff'"
        run("INSERT INTO message (text, attributedBody, date, is_from_me) VALUES (\(inBody ? "'', \(body)" : "'\(text)', NULL"), \(date), \(mine ? 1 : 0))")
    }

    func testOnlyTrustedProfileMessagesCarryACode() {
        XCTAssertEqual(SMSInbox.code(in: sms), "12345678")
        XCTAssertEqual(SMSInbox.code(in: "Autoryzacja z dnia 22.12.2026, godz. 18:19:12\nKod: 87654321"), "87654321")
        for other in ["Twój kod BLIK: 123456", "Kod: 12345678", "22.12.2026 godz. 18:19:12 Kod: 123456", "22.12.2026 godz. 18:19:12 Kod: 123456789"] {
            XCTAssertNil(SMSInbox.code(in: other), other)
        }
    }

    func testReadsOnlyTheCodeThatCameAfterTheMark() {
        let inbox = SMSInbox(path: path)
        XCTAssertEqual(inbox.lastID(), 0)
        receive(sms.replacingOccurrences(of: "12345678", with: "11111111"))
        let mark = inbox.lastID()!
        XCTAssertNil(inbox.code(after: mark))
        receive(sms, inBody: true)
        receive("Twój kod BLIK: 123456")
        XCTAssertEqual(inbox.code(after: mark), "12345678")
    }

    /// Mac po wybudzeniu dociąga zaległe wiadomości z nowymi numerami.
    func testIgnoresLateDeliveriesAndOwnMessages() {
        let inbox = SMSInbox(path: path)
        receive(sms, age: 600)
        receive(sms, mine: true)
        XCTAssertNil(inbox.code(after: 0))
    }

    func testNewestCodeWins() {
        receive(sms)
        receive(sms.replacingOccurrences(of: "12345678", with: "22222222"))
        XCTAssertEqual(SMSInbox(path: path).code(after: 0), "22222222")
    }

    func testNoAccessIsNotAnEmptyInbox() {
        XCTAssertNil(SMSInbox(path: path + "-brak").lastID())
        XCTAssertFalse(FileManager.default.fileExists(atPath: path + "-brak"))
    }
}
#endif
