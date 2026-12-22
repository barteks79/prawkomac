import AppKit
import Core
import WebKit

/// Formularz rezerwacji. Zależnie od ustawień otwiera się na wybranym dniu, zaznacza termin albo sam tworzy rezerwację.
@MainActor
final class BookingWindow: WebWindow, WKScriptMessageHandler {
    enum Goal { case browse, changeDate, openDay, selectSlot, reserve }

    enum Finish {
        /// Automat stanął przed utworzeniem rezerwacji.
        case stuck(String)
        case created(id: String?, deadline: Date, assumed: Bool)
        case cancelled(String)
        case rejected(String)
        /// Kliknięcie padło (albo mogło paść), ale portal nie potwierdził wyniku.
        case unclear(String)
    }

    private static let next = "Zapisz i przejdź dalej"
    /// Podsłuchuje wyłącznie odpowiedź na utworzenie rezerwacji: jej numer i termin płatności.
    private static let observer = """
    (() => {
      const path = '/bknd/exam/api/v1/Reservations/create';
      const report = (status, body) => window.webkit.messageHandlers.created
        .postMessage({status: status, body: String(body || '').slice(0, 16384)});
      const matches = url => { try { return new URL(url, location.href).pathname === path; } catch (e) { return false; } };
      const open = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url) {
        // Status 0 to zerwane połączenie: nie wiemy, czy portal zdążył utworzyć rezerwację.
        if (matches(url)) this.addEventListener('loadend', () => {
          if (!this.status) return;
          const text = this.responseType === '' || this.responseType === 'text';
          report(this.status, text ? this.responseText : JSON.stringify(this.response));
        });
        return open.apply(this, arguments);
      };
      const original = window.fetch;
      window.fetch = function(input) {
        const answer = original.apply(this, arguments);
        if (matches(input && input.url || input)) answer.then(r => r.clone().text().then(t => report(r.status, t)), () => {});
        return answer;
      };
    })();
    """

    let hit: Hit?
    private let monitor: Monitor
    private let onResult: (Finish) -> Void
    private var response: CreateResponse?
    /// Trwa praca automatu albo czekanie na płatność.
    private var inUse = false

    init(hit: Hit?, goal: Goal, url: URL = Portal.reservation, monitor: Monitor, centers: [String],
         onResult: @escaping (Finish) -> Void, onClose: @escaping () -> Void) {
        self.hit = hit
        self.monitor = monitor
        self.onResult = onResult
        super.init(title: hit.map { (goal == .changeDate ? "Zmień termin na: " : "Rezerwacja: ") + $0.summary } ?? "info-kierowca.pl", session: monitor.session, onClose: onClose)
        if goal == .reserve {
            web.configuration.userContentController.add(self, name: "created")
            web.configuration.userContentController.addUserScript(
                WKUserScript(source: BookingWindow.observer, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        inUse = hit != nil && goal != .browse
        work = Task { [weak self] in
            await self?.shareSession()
            await self?.open(url)
            if let hit, goal != .browse { await self?.automate(hit, goal, centers) }
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.securityOrigin.host == Portal.base.host, let body = message.body as? [String: Any],
              let status = body["status"] as? Int else { return }
        response = CreateResponse(status: status, body: body["body"] as? String ?? "")
    }

    /// Czy wolno zastąpić to okno nowym terminem. Okna, w którym ktoś właśnie pracuje albo płaci, nie ruszamy.
    func isReplaceable(byUser: Bool) async -> Bool {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard byUser || !window.isKeyWindow || idle > 120 else { return false }
        guard !inUse, let path = web.url?.path, ["/reservation", "/cases", "/login"].contains(path),
              let page = await run("createStatus") else { return false }
        return page["status"] as? String != "step5_reached"
    }

    override func willRelease() async { session.adopt(await newCookies()) }

    // MARK: Automat

    private func automate(_ hit: Hit, _ goal: Goal, _ centers: [String]) async {
        // Bez tego system mógłby spowolnić okno przykryte innym.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Rezerwacja terminu")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        if let step = goal == .changeDate ? await openChange(hit) : await fill(hit, goal, centers) {
            inUse = false
            if goal == .reserve { monitor.releaseConfirm() }
            return onResult(.stuck(isClosed ? "okno zostało zamknięte" : step))
        }
        guard goal == .reserve else {
            inUse = false
            return
        }
        let result = await reserve(hit)
        if case .created = result {} else { inUse = false }
        onResult(result)
    }

    /// Otwiera wolne terminy dla istniejącej rezerwacji. Wybór i potwierdzenie nowego należą do użytkownika.
    private func openChange(_ hit: Hit) async -> String? {
        guard let config = monitor.state.config else { return "brak ustawień" }
        let current = Day.portal(config.currentSlotDate)
        guard await click(25, "changeBooking", current, hit.exam.portalLabel) == true else {
            return "na liście nie ma dokładnie jednej rezerwacji z dnia \(current) (\(hit.exam.short)), której termin można zmienić"
        }
        if let limit { return limit }
        guard await click(15, "confirmChange", current, hit.exam.portalLabel) == true else { return "potwierdzenie „Zmień termin rezerwacji”" }
        monitor.countSearch()
        return await until(20, "contains", ["Wybierz datę początkową dla nowego terminu"]) ? nil : "lista wolnych terminów się nie otworzyła"
    }

    /// Wypełnia formularz; zwraca opis kroku, na którym utknął, albo nil po dojściu do celu.
    private func fill(_ hit: Hit, _ goal: Goal, _ centers: [String]) async -> String? {
        guard let config = monitor.state.config else { return "brak ustawień" }
        guard await until(25, "contains", ["Rezerwacja egzaminu"]) else { return "formularz się nie otworzył" }
        guard await until(12, "radio", "requestType", "SingleWord") else { return "wybór rodzaju wyszukiwania" }
        guard await until(18, "word", hit.center, centers) else { return "wybór ośrodka" }
        guard await until(12, "radio", "documentType", "Pkk") else { return "wybór dokumentu" }
        guard await until(18, "profile", config.profileNumber) else { return "wybór numeru PKK" }
        if let limit { return limit }
        guard await submitStep1() else { return "przejście do listy terminów" }
        guard await until(20, "examType", hit.exam.rawValue) else { return "wybór rodzaju egzaminu" }
        guard await until(20, "openDate", hit.portalDate), await until(10, "dateOpen", hit.portalDate) else {
            return "dnia \(hit.portalDate) nie ma na liście: termin zniknął albo portal odmówił wyszukiwania z powodu limitu"
        }
        guard goal != .openDay else { return nil }

        guard await click(20, "selectSlot", hit.portalDate, hit.exam.portalLabel, hit.time, hit.center) == true else {
            return "terminu nie ma już na liście"
        }
        guard await click(15, "clickButton", "Potwierdź i przejdź dalej") == true,
              await click(15, "clickButton", BookingWindow.next) == true,
              await until(15, "contains", ["Wybór języka egzaminu"]),
              await until(8, "radio", "language", "Polish"),
              await click(15, "clickButton", BookingWindow.next) == true else { return "potwierdzenie terminu" }
        let expected = ["Podsumowanie wstępnej rezerwacji", hit.portalDate, hit.time, hit.exam.portalLabel]
        return await until(20, "summary", expected, hit.center, centers) ? nil : "podsumowanie nie zgadza się ze znalezionym terminem"
    }

    /// Zapytanie ponad limit portal odrzuca i pokazuje pustą listę, więc lepiej zatrzymać się krok wcześniej.
    private var limit: String? {
        monitor.formWait().map { "limit wyszukiwań portalu jest wyczerpany, przejdź dalej po \(Day.clock($0))" }
    }

    private func submitStep1() async -> Bool {
        for _ in 0..<3 {
            guard await click(20, "submitStep1") == true else { return false }
            monitor.countSearch()
            if await until(4, "onStep2") { return true }
        }
        return false
    }

    /// Jedyne miejsce, które tworzy prawdziwą rezerwację.
    private func reserve(_ hit: Hit) async -> Finish {
        guard monitor.beatsCurrentSlot(hit) else {
            monitor.releaseConfirm()
            return .stuck("masz już wcześniejszy termin")
        }
        if await click(10, "createReservation", BookingWindow.next) == false {
            monitor.releaseConfirm()
            return .stuck("przycisk rezerwacji był niedostępny")
        }
        // Od tej chwili rezerwacja mogła powstać, więc żaden błąd nie zwalnia już blokady ponownej próby.
        for _ in 0..<50 where response == nil && !isClosed { try? await Task.sleep(nanoseconds: 200_000_000) }
        if let response, (400..<500).contains(response.status) {
            return .rejected(response.message.isEmpty ? "HTTP \(response.status)" : response.message)
        }
        var page: [String: Any]?
        for _ in 0..<50 where page?["status"] as? String != "step5_reached" && !isClosed {
            page = await run("createStatus")
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard response?.accepted == true || page?["status"] as? String == "step5_reached" else {
            return .unclear(response?.message ?? redact(page?["message"] as? String ?? ""))
        }
        let text = await run("paymentText")?["items"] as? [String] ?? []
        let payment = Payment.deadline(api: response?.deadline, page: text, now: Date())
        if case .cancelled(let reason) = await monitor.watchReservation(response) { return .cancelled(reason) }
        return .created(id: response?.id, deadline: payment.date, assumed: payment.assumed)
    }
}
