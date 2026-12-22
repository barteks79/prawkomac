import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Core

private let now = Day.timestamp("2026-08-09T12:00:00")!
private let centers = (1...8).map { Center(id: $0, name: "WORD \($0)", location: "") }

private func config(_ edit: (inout Config) -> Void = { _ in }) -> Config {
    var config = Config()
    config.profileNumber = "12345678901234567890"
    config.centers = [1]
    config.currentSlotDate = "2026-09-14"
    edit(&config)
    return config
}

/// Udaje portal i ntfy: zwraca kolejne przygotowane odpowiedzi i zapamiętuje zapytania.
@MainActor
private final class FakeNetwork {
    var search: (Int, String, [String: String]) = (200, "[]", [:])
    var refresh: (Int, [String: String]) = (204, [:])
    var ntfyStatus = 200
    var reservation = [String]()
    var offline = false
    private(set) var requests: [URLRequest] = []

    func count(_ part: String) -> Int { requests.filter { $0.url!.absoluteString.contains(part) }.count }
    func body(_ part: String) -> [String: Any] {
        let request = requests.last { $0.url!.absoluteString.contains(part) }!
        return try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    }

    func respond(_ request: URLRequest) -> (Data, HTTPURLResponse)? {
        requests.append(request)
        if offline { return nil }
        let url = request.url!
        let (status, body, headers): (Int, String, [String: String]) =
            url.host == "ntfy.sh" ? (ntfyStatus, "", [:])
            : url.path.hasSuffix("refresh") ? (refresh.0, "", refresh.1)
            : url.path.contains("Reservations/") ? (200, reservation.count > 1 ? reservation.removeFirst() : reservation[0], [:])
            : search
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}

@MainActor
private func makeMonitor(_ network: FakeNetwork, _ config: Config) -> Monitor {
    var state = SavedState()
    state.config = config
    let session = Session { network.respond($0) }
    session.adopt(Portal.sessionCookies.map {
        HTTPCookie(properties: [.name: $0, .value: "old", .domain: "info-kierowca.pl", .path: "/", .secure: "TRUE"])!
    })
    return Monitor(state: state, centers: centers, session: session, transport: { network.respond($0) }, save: { _ in })
}

private func multi(_ dates: [String], word: Int = 1, places: Int = 2) -> String {
    let exams = dates.map { #"{"examType":"Theoretical","theoryDateTime":"\#($0)","placeTheoryAmount":\#(places)}"# }
    return #"[{"wordId":\#(word),"wordName":"WORD \#(word)","examCollectionForDay":[\#(exams.joined(separator: ","))]}]"#
}

@MainActor
final class MonitorTests: XCTestCase {
    func testUrgentSlotOpensBookingOnceAndPushesOnce() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        var opened: [Hit] = []
        monitor.onUrgentHit = { opened.append($0) }
        network.search.1 = multi(["2026-08-20T10:00:00", "2026-08-19T08:30:00"])
        var outcome = await monitor.check(now: now)
        XCTAssertEqual(outcome, .found(urgent: true))
        network.search.1 = multi(["2026-08-19T08:30:00"], places: 1) // ubyło miejsce, termin ten sam
        outcome = await monitor.check(now: now.addingTimeInterval(420))
        XCTAssertEqual(opened.map(\.date), ["2026-08-19"])
        XCTAssertEqual(network.count("ntfy.sh"), 1)
        XCTAssertEqual(network.body("ntfy.sh")["priority"] as? Int, 5)
        XCTAssertEqual(monitor.state.history.count, 1)
    }

    func testFailedPushIsRetriedWithoutReopeningBooking() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        var opened = 0
        monitor.onUrgentHit = { _ in opened += 1 }
        network.search.1 = multi(["2026-08-19T08:30:00"])
        network.ntfyStatus = 503
        _ = await monitor.check(now: now)
        network.ntfyStatus = 200
        _ = await monitor.check(now: now.addingTimeInterval(420))
        _ = await monitor.check(now: now.addingTimeInterval(840))
        XCTAssertEqual(network.count("ntfy.sh"), 2)
        XCTAssertEqual(opened, 1)
    }

    func testSlotOnTheSameDayAsCurrentIsNotUrgent() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        network.search.1 = multi(["2026-09-14T07:00:00"])
        let outcome = await monitor.check(now: now)
        XCTAssertEqual(outcome, .found(urgent: false))
        XCTAssertEqual(network.count("ntfy.sh"), 0)
    }

    func testMultiSearchSendsExactlyFiveCentersAndIgnoresPadding() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config { $0.centers = [1, 3] })
        network.search.1 = multi(["2026-08-19T08:30:00"], word: 5)
        let outcome = await monitor.check(now: now)
        let ids = network.body("MultipleCentersExams")["organizationId"] as! [Int]
        XCTAssertEqual(ids.count, 5)
        XCTAssertEqual(Set(ids).count, 5)
        XCTAssertEqual(Array(ids.prefix(2)), [1, 3])
        XCTAssertEqual(network.body("MultipleCentersExams")["startDate"] as? String, "2026-08-11")
        XCTAssertEqual(outcome, .none)
    }

    func testSingleCenterSearch() async {
        let network = FakeNetwork()
        let monitor = makeMonitor(network, config { $0.singleCenter = true; $0.examTypes = [.practice] })
        network.search.1 = """
        {"examCollectionForDay":[{"examCollections":[
          {"organizationName":"WORD A","examType":"Theoretical","theoryDateTime":"2026-08-12T08:00:00"},
          {"organizationName":"WORD A","examType":"Practice","theoryDateTime":"2026-08-12T08:00:00",
           "practiceDateTime":"2026-08-13T09:15:00","placePracticeAmount":3}]}]}
        """
        let outcome = await monitor.check(now: now)
        XCTAssertEqual(outcome, .found(urgent: true))
        XCTAssertEqual(monitor.state.hits, [Hit(center: "WORD A", centerID: 1, exam: .practice, date: "2026-08-13", time: "09:15", places: 3)])
        XCTAssertEqual(network.body("OneCenterExam")["organizationId"] as? [Int], [1])
        XCTAssertEqual(monitor.state.hits[0].portalDate, "13/08/2026")
    }

    func testHourWindowAndStartDateFilterSlots() async {
        let network = FakeNetwork()
        let monitor = makeMonitor(network, config { $0.earliestHour = 8; $0.latestHour = 10; $0.searchStartDate = "2026-08-15" })
        network.search.1 = multi(["2026-08-14T09:00:00", "2026-08-16T07:59:00", "2026-08-16T10:00:00", "2026-08-16T09:59:00"])
        _ = await monitor.check(now: now)
        XCTAssertEqual(monitor.state.hits.map(\.time), ["09:59"])
        XCTAssertEqual(network.body("MultipleCentersExams")["startDate"] as? String, "2026-08-15")
    }

    /// Portal pozwala na 10 wyszukiwań na godzinę; bez dziesiątego formularz rezerwacji pokazałby pustą listę.
    func testLeavesTheTenthSearchForTheBookingForm() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        for i in 0..<9 { _ = await monitor.check(now: now.addingTimeInterval(Double(i) * 60)) }
        let outcome = await monitor.check(now: now.addingTimeInterval(600))
        XCTAssertEqual(outcome, .limited(until: now.addingTimeInterval(3605)))
        XCTAssertEqual(network.count("Schedules"), 9)
        XCTAssertNil(monitor.formWait(now: now.addingTimeInterval(600)))
        monitor.countSearch(now: now.addingTimeInterval(600))
        XCTAssertEqual(monitor.formWait(now: now.addingTimeInterval(601)), now.addingTimeInterval(3605))
        let afterForm = await monitor.check(now: now.addingTimeInterval(3606))
        XCTAssertEqual(afterForm, .limited(until: now.addingTimeInterval(3665)), "zwolniło się jedno zapytanie i należy do formularza")
        let later = await monitor.check(now: now.addingTimeInterval(3666))
        XCTAssertEqual(later, .none)
    }

    func testShortestIntervalNeverHitsTheLimit() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        for i in 0..<30 {
            let outcome = await monitor.check(now: now.addingTimeInterval(Double(i * Config.intervals[0]) * 60))
            XCTAssertEqual(outcome, .none, "sprawdzenie \(i)")
        }
    }

    func test429WaitsForTheLaterServerTime() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        let reset = now.addingTimeInterval(900)
        network.search = (429, "", ["Retry-After": "60", "x-ratelimit-reset": "\(Int(reset.timeIntervalSince1970))"])
        let outcome = await monitor.check(now: now)
        XCTAssertEqual(outcome, .limited(until: reset.addingTimeInterval(5)))
        _ = await monitor.check(now: now.addingTimeInterval(420))
        XCTAssertEqual(network.count("Schedules"), 1, "w trakcie blokady nie szukamy")
    }

    func testLastAllowedSearchBlocksUntilReset() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        let reset = now.addingTimeInterval(1200)
        network.search.2 = ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "\(Int(reset.timeIntervalSince1970))"]
        let first = await monitor.check(now: now), second = await monitor.check(now: now.addingTimeInterval(420))
        XCTAssertEqual(first, .none)
        XCTAssertEqual(second, .limited(until: reset.addingTimeInterval(5)))
    }

    func testStatusesOfRefreshAndSearch() async {
        for (refresh, search, expected) in [(401, 200, Outcome.expired), (500, 200, .expired), (204, 403, .expired),
                                            (503, 200, .failed("Odnowienie sesji: HTTP 503")), (204, 502, .failed("Wyszukiwanie: HTTP 502"))] {
            let network = FakeNetwork(), monitor = makeMonitor(network, config())
            network.refresh.0 = refresh
            network.search.0 = search
            let outcome = await monitor.check(now: now)
            XCTAssertEqual(outcome, expected)
        }
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        network.offline = true
        let offline = await monitor.check(now: now)
        XCTAssertEqual(offline, .offline)
        network.offline = false
        network.search.1 = "<html>"
        let html = await monitor.check(now: now)
        XCTAssertEqual(html, .failed("Portal odpowiedział w nieznanym formacie"))
    }

    func testCookiesAreSentRotatedDeletedAndNeverLeaveThePortal() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        network.refresh.1 = ["Set-Cookie": "__Secure-PUDOJT=new; Path=/; Secure; HttpOnly; SameSite=Strict"]
        network.search.1 = multi(["2026-08-19T08:30:00"])
        _ = await monitor.check(now: now)
        let sent = network.requests.map { ($0.url!.host!, $0.value(forHTTPHeaderField: "Cookie") ?? "") }
        XCTAssertTrue(sent[0].1.contains("__Secure-PUDOJT=old"))
        XCTAssertTrue(sent[1].1.contains("__Secure-PUDOJT=new"))
        XCTAssertTrue(sent[1].1.contains("__Host-Http-PUDO-DeviceId=old"))
        XCTAssertEqual(sent[2].0, "ntfy.sh")
        XCTAssertEqual(sent[2].1, "")
        XCTAssertTrue(monitor.session.isLoggedIn)
        network.refresh.1 = ["Set-Cookie": "__Secure-PUDOJT=; Path=/; Secure; Expires=Thu, 01 Jan 1970 00:00:00 GMT"]
        _ = await monitor.check(now: now.addingTimeInterval(420))
        XCTAssertFalse(monitor.session.isLoggedIn)
    }

    func testConfirmNeedsBothSwitchesAndCoolsDown() {
        let monitor = makeMonitor(FakeNetwork(), config { $0.autoConfirm = true })
        XCTAssertFalse(monitor.armConfirm(now: now))
        monitor.state.config?.autoSelect = true
        XCTAssertTrue(monitor.armConfirm(now: now))
        XCTAssertFalse(monitor.armConfirm(now: now.addingTimeInterval(899)))
        XCTAssertTrue(monitor.armConfirm(now: now.addingTimeInterval(901)))
        monitor.releaseConfirm()
        XCTAssertTrue(monitor.armConfirm(now: now.addingTimeInterval(902)))
    }

    func testChangingAnExistingBookingNeverCreatesANewOne() async {
        let network = FakeNetwork()
        let monitor = makeMonitor(network, config { $0.autoSelect = true; $0.autoConfirm = true; $0.changeExisting = true })
        XCTAssertFalse(monitor.armConfirm(now: now))
        network.search.1 = multi(["2026-08-19T08:30:00"])
        _ = await monitor.check(now: now)
        XCTAssertEqual(network.body("ntfy.sh")["click"] as? String, "https://info-kierowca.pl/cases")
    }

    func testPaymentReminderIsDelayedByTheServer() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        await monitor.push("Opłać", "", at: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(network.body("ntfy.sh")["delay"] as? String, "1800000000")
        await monitor.push("Teraz", "")
        XCTAssertNil(network.body("ntfy.sh")["delay"])
    }

    func testSearchMadeByTheBookingFormCountsTowardsTheLimit() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        for _ in 0..<10 { monitor.countSearch(now: now) }
        let outcome = await monitor.check(now: now)
        XCTAssertEqual(outcome, .limited(until: now.addingTimeInterval(3605)))
        XCTAssertEqual(network.count("Schedules"), 0)
    }

    /// Token portalu żyje 15 minut, a limit wyszukiwań potrafi trwać dłużej.
    func testSessionIsKeptAliveWhileSearchingIsNotAllowed() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        for _ in 0..<10 { monitor.countSearch(now: now) }
        _ = await monitor.check(now: now)
        XCTAssertEqual(network.count("jwt/refresh"), 1)
        network.refresh.0 = 401
        let outcome = await monitor.check(now: now)
        XCTAssertEqual(outcome, .expired)
    }

    func testReservationCancelledSecondsAfterCreationIsNoticed() async {
        let network = FakeNetwork(), monitor = makeMonitor(network, config())
        network.reservation = [#"{"status":"Created"}"#, #"{"status":"Cancelled","cancellationReason":"Brak miejsc"}"#]
        let created = CreateResponse(status: 200, body: #"{"id":"ab-12","status":"Created"}"#, now: now)
        let state = await monitor.watchReservation(created, delays: [0, 0, 0])
        XCTAssertEqual(state, .cancelled(reason: "Brak miejsc"))
        XCTAssertEqual(network.count("Reservations/ab-12"), 2)
    }
}

final class ParsingTests: XCTestCase {
    func testDefaultConfigNeedsCompletingAndGoodOneIsAccepted() {
        XCTAssertNotNil(Config().problem(today: now))
        XCTAssertNil(config().problem(today: now))
        XCTAssertNotNil(config { $0.centers = [1, 2, 3, 4, 5, 6] }.problem(today: now))
        XCTAssertNotNil(config { $0.centers = [1, 2]; $0.singleCenter = true }.problem(today: now))
        XCTAssertNotNil(config { $0.currentSlotDate = "2026-02-30" }.problem(today: now))
        XCTAssertNotNil(config { $0.currentSlotDate = "2026-08-11" }.problem(today: now))
        XCTAssertNil(config { $0.currentSlotDate = "2026-08-12" }.problem(today: now))
        XCTAssertNotNil(config { $0.searchStartDate = "2026-08-10" }.problem(today: now))
        XCTAssertNil(config { $0.searchStartDate = "2026-08-11" }.problem(today: now))
        XCTAssertNotNil(config { $0.searchStartDate = "2026-09-14" }.problem(today: now))
        XCTAssertNotNil(config { $0.earliestHour = 10; $0.latestHour = 10 }.problem(today: now))
        XCTAssertNotNil(config { $0.ntfyTopic = "zły temat" }.problem(today: now))
    }

    func testSavedStateSurvivesARoundTrip() throws {
        var state = SavedState()
        state.config = config()
        state.quota.record(now: now)
        XCTAssertEqual(try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(state)), state)
    }

    func testDeadlineFromApi() {
        let at = Day.timestamp("2026-12-10T14:05:00")!
        func deadline(_ body: String) -> Date? { CreateResponse(status: 200, body: body, now: at).deadline }
        XCTAssertEqual(deadline(#"{"id":7,"reservation":{"paymentDeadline":"2026-12-10T14:35:00"}}"#), Day.timestamp("2026-12-10T14:35:00"))
        XCTAssertEqual(deadline(#"{"expirationDate":"2026-12-10T13:35:00.1234567Z"}"#), Day.timestamp("2026-12-10T14:35:00"))
        XCTAssertNil(deadline(#"{"validFrom":"2026-12-01T00:00:00","examDate":"2026-12-10T15:00:00","paymentDue":"2027-01-10T10:00:00"}"#))
    }

    func testDeadlineFromPage() {
        let at = Day.timestamp("2026-12-10T14:05:00")!, half = Day.timestamp("2026-12-10T14:35:00")!
        for text in ["Opłać rezerwację do 10.12.2026 godz. 14:35.", "Płatność należy wykonać w ciągu 30 minut", "Opłać do godz. 14:35"] {
            XCTAssertEqual(Payment.deadline(onPage: [text], now: at), half, text)
        }
        XCTAssertNil(Payment.deadline(onPage: ["Opłata 50 zł"], now: at))
        XCTAssertTrue(Payment.deadline(api: nil, page: [], now: at) == (half, true))
        XCTAssertTrue(Payment.deadline(api: half.addingTimeInterval(-300), page: ["w ciągu 20 minut"], now: at) == (half.addingTimeInterval(-300), false))
    }

    func testCreateResponseKeepsLongNumbersOut() {
        let refused = CreateResponse(status: 409, body: #"{"id":"NO_PLACES","message":"PKK 12345678901234567890 bez miejsc"}"#, now: now)
        XCTAssertFalse(refused.accepted)
        XCTAssertEqual(refused.message, "PKK … bez miejsc")
        XCTAssertEqual(CreateResponse(status: 200, body: "", now: now).state, .unknown)
        XCTAssertNil(CreateResponse(status: 200, body: #"{"id":"../../x"}"#, now: now).id)
        XCTAssertEqual(CreateResponse(status: 200, body: #"{"id":5,"status":"Anulowana"}"#, now: now).state, .cancelled(reason: ""))
    }

    func testMemoryIsGroupedByPurposeAndSortedBySize() {
        // Nazwy procesów macOS ucina do 32 znaków.
        let rows = MemoryRow.grouped([
            ("SzybkiePrawko", 30), ("com.apple.WebKit.WebContent.Enha", 40), ("com.apple.WebKit.WebContent", 16),
            ("com.apple.WebKit.GPU", 20), ("com.apple.WebKit.Networking", 25), ("SetStoreUpdateService", 2), ("com.apple.audio.SandboxHelper", 5),
        ])
        XCTAssertEqual(rows.map(\.name), ["Strona portalu", "Szybkie Prawko", "Sieć", "Grafika", "Pozostałe"])
        XCTAssertEqual(rows.map(\.bytes), [56, 30, 25, 20, 7])
        XCTAssertEqual(MemoryRow.grouped([("SzybkiePrawko", 30)]).map(\.name), ["Szybkie Prawko"])
    }

    func testBundledCentersAreUsable() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/centers.json")
        let list = try JSONDecoder().decode([Center].self, from: Data(contentsOf: file))
        XCTAssertEqual(Set(list.map(\.id)).count, list.count)
        XCTAssertGreaterThan(list.count, Config.maxCenters)
    }
}
