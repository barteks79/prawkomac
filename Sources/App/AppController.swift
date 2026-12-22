import AppKit
import Core
import IOKit.pwr_mgt
import os
import UserNotifications

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    /// Co otworzyć po kliknięciu powiadomienia.
    private enum Target: String { case login, booking, cases }

    private struct Booked {
        let id: String
        let previousDate: String
        let watchUntil: Date
    }

    private static let stateKey = "state"
    /// Kilka nieudanych logowań z rzędu może zablokować Profil Zaufany, więc po trzecim czekamy na człowieka.
    private static let maxFailedLogins = 3
    private static let loginRetryDelay: TimeInterval = 5 * 60
    /// Portal w czasie awarii odrzuca też świeżą sesję; bez tej przerwy logowalibyśmy się w kółko, za każdym razem z nowym SMS-em.
    private static let minLoginInterval: TimeInterval = 15 * 60
    /// Token portalu wygasa 15 minut po ostatnim odnowieniu, a przerwa między wyszukiwaniami bywa dłuższa.
    private static let keepAliveInterval: TimeInterval = 10 * 60
    private static let log = Logger(subsystem: "local.szybkie-prawko-macos", category: "monitor")

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let centers: [Center]
    private let monitor: Monitor
    private var timer: DispatchSourceTimer?
    private var awake: IOPMAssertionID?
    private var nextCheck: Date?
    private var lastCheck: Date?
    private var status = "Jeszcze nie sprawdzano"
    private var checking = false
    private var urgent = false
    private var loggedInAt: Date?
    private var failedLogins = 0
    private var booked: Booked?
    private var login: LoginWindow?
    private var booking: BookingWindow?
    private var settings: SettingsWindow?
    private var memoryItem = NSMenuItem()
    private var memoryTimer: Timer?

    override init() {
        let transport = AppController.transport()
        let resource = Bundle.main.url(forResource: "centers", withExtension: "json")
        centers = resource.flatMap { try? JSONDecoder().decode([Center].self, from: Data(contentsOf: $0)) } ?? []
        let saved = UserDefaults.standard.data(forKey: AppController.stateKey)
            .flatMap { try? JSONDecoder().decode(SavedState.self, from: $0) }
        monitor = Monitor(state: saved ?? SavedState(), centers: centers, session: Session(transport: transport), transport: transport) {
            UserDefaults.standard.set(try? JSONEncoder().encode($0), forKey: AppController.stateKey)
        }
        super.init()
    }

    /// Bez pamięci podręcznej, wspólnych ciasteczek i przekierowań: ciasteczka sesji idą tylko tam, gdzie je wysłaliśmy.
    private static func transport() -> Session.Transport {
        final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
            func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
                completionHandler(nil)
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForResource = 60
        let session = URLSession(configuration: configuration, delegate: RefuseRedirects(), delegateQueue: nil)
        return { request in
            guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return nil }
            return (data, http)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.font = .menuFont(ofSize: 12)
        menu.delegate = self
        statusItem.menu = menu
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        monitor.onUrgentHit = { [weak self] hit in self?.found(hit) }
        refreshIcon()
        if !monitor.state.paused { openLogin(quietly: logsInAlone) }
    }

    /// Ikona bywa schowana pod wcięciem ekranu, więc ponowne otwarcie aplikacji pokazuje ustawienia.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openSettings() }
        return false
    }

    // MARK: Sprawdzanie

    private var logsInAlone: Bool { monitor.state.config?.trustedProfile == true }

    /// Między sprawdzeniami nie działa nic poza tym jednym zegarem. Po uśpieniu Maca odpala zaraz po wybudzeniu.
    /// Ten sam zegar podtrzymuje sesję w dłuższych przerwach, a bez sesji ponawia automatyczne logowanie.
    private func schedule(at date: Date?) {
        timer?.cancel()
        timer = nil
        nextCheck = monitor.session.isLoggedIn ? date : nil
        let active = date != nil && !monitor.state.paused && (monitor.session.isLoggedIn || logsInAlone && failedLogins < AppController.maxFailedLogins)
        keepAwake(active && monitor.state.config?.keepAwake == true)
        guard active, let date else { return }
        let delay = min(date.timeIntervalSinceNow, monitor.session.isLoggedIn ? AppController.keepAliveInterval : .infinity)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // Zapas 30 s pozwala systemowi połączyć wybudzenie procesora z innymi zadaniami.
        timer.schedule(wallDeadline: .now() + max(0, delay), leeway: .seconds(30))
        timer.setEventHandler { [weak self] in Task { @MainActor in await self?.tick() } }
        timer.activate()
        self.timer = timer
    }

    private func tick() async {
        guard monitor.session.isLoggedIn else { return openLogin(quietly: true) }
        guard let nextCheck, nextCheck > Date() else { return await check() }
        guard !checking else { return }

        if let booking { monitor.session.adopt(await booking.newCookies()) }
        let login = loggedInAt
        let problem = await monitor.keepAlive()
        // W trakcie zapytania sesję zakończono albo odnowiono i zegar jest już ustawiony na nowo.
        guard loggedInAt == login else { return }
        await booking?.shareSession()
        if let problem { AppController.log.notice("Podtrzymanie sesji: \(String(describing: problem), privacy: .public)") }
        if problem == .expired || !monitor.session.isLoggedIn { expired() } else { schedule(at: self.nextCheck) }
        refreshIcon()
    }

    /// Ten rodzaj blokady macOS uwzględnia tylko na zasilaczu; na baterii Mac zasypia jak zwykle. Ekran może zgasnąć.
    private func keepAwake(_ on: Bool) {
        if on, awake == nil {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "Szukanie terminów egzaminu" as CFString, &id)
            if result == kIOReturnSuccess { awake = id }
        } else if !on, let id = awake {
            IOPMAssertionRelease(id)
            awake = nil
        }
    }

    private func check() async {
        guard !checking, !monitor.state.paused, monitor.session.isLoggedIn, let config = monitor.state.config else { return }
        checking = true
        defer { checking = false }
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Sprawdzanie terminów")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        if let booking { monitor.session.adopt(await booking.newCookies()) }
        let login = loggedInAt
        let outcome = await monitor.check()
        // W trakcie zapytania odnowiono sesję, więc wynik dotyczy starej.
        if loggedInAt != login {
            Task { await check() }
            return
        }
        await followBooking()
        await booking?.shareSession()

        AppController.log.notice("Wynik: \(String(describing: outcome), privacy: .public)")
        lastCheck = Date()
        urgent = false
        var next = Date().addingTimeInterval(Double(config.intervalMinutes) * 60)
        switch outcome {
        case .found(let better):
            urgent = better
            status = better ? "Jest wcześniejszy termin!" : "Brak wcześniejszych terminów"
        case .none: status = "Brak pasujących terminów"
        case .offline: status = "Brak połączenia z portalem"
        case .failed(let reason): status = reason
        case .limited(let until):
            status = "Limit portalu, przerwa do \(Day.clock(until))"
            next = until
        case .expired: break
        }
        if outcome == .expired || !monitor.session.isLoggedIn { expired() } else { schedule(at: next) }
        refreshIcon()
    }

    private func expired() {
        status = "Zaloguj się, by szukać terminów"
        let next = loggedInAt?.addingTimeInterval(AppController.minLoginInterval) ?? Date()
        monitor.session.clear()
        loggedInAt = nil
        if logsInAlone {
            if next > Date() { status = "Portal odrzucił świeżą sesję, zaloguję się o \(Day.clock(next))" }
            return schedule(at: next)
        }
        schedule(at: nil)
        notify("Sesja wygasła", "Zeskanuj kod QR w aplikacji mObywatel, żeby dalej szukać terminów.", opens: .login,
               phone: monitor.state.config?.loginAlerts == true ? 4 : nil)
        openLogin()
    }

    private func found(_ hit: Hit) {
        NSSound(named: "Sosumi")?.play()
        // Telefon powiadamia sam Monitor, bo ponawia nieudane wysłanie.
        notify("Wolny wcześniejszy termin!", hit.summary, opens: .booking)
        if monitor.state.config?.openBooking == true { Task { await book(hit, automatic: true) } }
    }

    // MARK: Okna

    /// `quietly` nie pokazuje okna; pojawi się dopiero, gdy automat sobie nie poradzi.
    private func openLogin(quietly: Bool = false) {
        if let login, !login.isClosed { return quietly ? () : login.show() }
        let window = LoginWindow(session: monitor.session, trustedProfile: logsInAlone, onLogin: { [weak self] in self?.loggedIn() },
                                 onFailure: { [weak self] in self?.loginFailed($0) }, onClose: { [weak self] in
            if self?.login?.isClosed == true { self?.login = nil }
        })
        login = window
        if !quietly { window.show() }
    }

    private func loginFailed(_ failure: LoginWindow.Failure) {
        AppController.log.notice("Logowanie: \(failure.text, privacy: .public)")
        let loggedIn = monitor.session.isLoggedIn
        // Nieudane ręczne odnowienie przy działającej sesji nie może wyłączyć automatu.
        if !loggedIn { failedLogins = failure.canRetry ? failedLogins + 1 : AppController.maxFailedLogins }
        // Okna, na które ktoś patrzy, nie zamykamy: może dokańcza logowanie ręcznie.
        if failedLogins < AppController.maxFailedLogins, let login, !login.window.isVisible {
            login.window.close()
            let next = Date().addingTimeInterval(AppController.loginRetryDelay)
            status = "Ponowię logowanie o \(Day.clock(next))"
            schedule(at: next)
        } else {
            if !loggedIn { status = "Zaloguj się, by szukać terminów" }
            notify("Automatyczne logowanie nie działa", failure.text + (loggedIn ? "" : " Do zalogowania nie sprawdzam terminów."), opens: .login,
                   phone: monitor.state.config?.loginAlerts == true ? 4 : nil)
            login?.show()
        }
        refreshIcon()
    }

    private func loggedIn() {
        loggedInAt = Date()
        failedLogins = 0
        status = "Zalogowano"
        refreshIcon()
        if monitor.state.config == nil { openSettings() } else { Task { await check() } }
    }

    private func openSettings() {
        if let settings { return settings.show() }
        let window = SettingsWindow(config: monitor.state.config ?? Config(), centers: centers, onSave: { [weak self] config in
            guard let self else { return }
            let automatic = self.logsInAlone || config.trustedProfile == true
            // Rozpoczęte logowanie używa poprzedniego sposobu lub hasła.
            if automatic { self.login?.window.close() }
            self.monitor.state.config = config
            self.monitor.state.hits = []
            self.failedLogins = 0
            if self.monitor.session.isLoggedIn {
                Task { await self.check() }
            } else if automatic, !self.monitor.state.paused {
                self.openLogin(quietly: self.logsInAlone)
            }
        }, onClose: { [weak self] in self?.settings = nil })
        settings = window
        window.show()
        if monitor.session.isLoggedIn {
            Task { [weak window] in
                let profiles = await monitor.fetchProfiles()
                window?.suggest(profiles)
            }
        }
    }

    private func book(_ hit: Hit?, automatic: Bool = false, url: URL? = nil) async {
        guard monitor.session.isLoggedIn else { return openLogin() }
        let changing = monitor.state.config?.changeExisting == true
        if let open = booking, !open.isClosed {
            // Ponowne otwarcie tego samego terminu niepotrzebnie zużyłoby limit zapytań portalu.
            let same = hit?.isSameSlot(as: open.hit) == true && open.web.url?.path != "/login"
            guard hit != nil, !same, await open.isReplaceable(byUser: !automatic) else { return open.show() }
            open.window.close()
        }
        let autoSelect = monitor.state.config?.autoSelect == true
        let goal: BookingWindow.Goal = hit == nil ? .browse : changing ? .changeDate : automatic && monitor.armConfirm() ? .reserve : autoSelect ? .selectSlot : .openDay
        let window = BookingWindow(hit: hit, goal: goal, url: url ?? monitor.state.config?.bookingURL ?? Portal.reservation, monitor: monitor, centers: centers.map(\.name),
                                   onResult: { [weak self] finish in
            guard let self, let hit else { return }
            self.finished(finish, hit, goal)
        }, onClose: { [weak self] in
            // Zamknięte okno mogło już zostać zastąpione nowym.
            if self?.booking?.isClosed == true { self?.booking = nil }
        })
        booking = window
        window.show()
    }

    // MARK: Wynik automatu

    private func finished(_ finish: BookingWindow.Finish, _ hit: Hit, _ goal: BookingWindow.Goal) {
        let phone = goal == .reserve ? bookingPriority : nil
        switch finish {
        case .stuck(let step):
            AppController.log.notice("Automat stanął: \(step, privacy: .public)")
            notify(goal == .changeDate ? "Dokończ zmianę terminu w oknie" : "Dokończ rezerwację w oknie", "\(hit.summary). Automat stanął: \(step).", opens: .booking, phone: phone)
        case .rejected(let message):
            notify("Portal odrzucił rezerwację", "\(hit.summary). \(message)", opens: .booking, phone: phone)
        case .cancelled(let reason):
            notify("Portal od razu anulował rezerwację", "\(hit.summary). \(reason)", opens: .cases, phone: phone)
        case .unclear(let message):
            notify("Sprawdź, czy rezerwacja powstała", "\(hit.summary). Portal nie potwierdził wyniku, zajrzyj do „Moje sprawy”. \(message)",
                   opens: .cases, phone: phone)
        case .created(let id, let deadline, let assumed):
            if let id, let previous = monitor.state.config?.currentSlotDate {
                booked = Booked(id: id, previousDate: previous, watchUntil: deadline.addingTimeInterval(3600))
            }
            monitor.state.config?.currentSlotDate = hit.date
            urgent = false
            refreshIcon()
            notify("Zarezerwowano! Opłać do \(Day.clock(deadline))\(assumed ? " (czas przybliżony)" : "")",
                   "\(hit.summary). Poprzedni egzamin nie został odwołany.", opens: .cases, phone: phone)
            notify("Rezerwacja przepadnie o \(Day.clock(deadline))", "Jeśli jeszcze nie zapłacono: \(hit.summary).", opens: .cases,
                   phone: phone, at: deadline.addingTimeInterval(-Payment.reminder))
        }
    }

    /// Nieopłacona rezerwacja przepada; wtedy znów liczy się poprzednia data egzaminu.
    private func followBooking() async {
        guard let current = booked else { return }
        if case .cancelled = await monitor.reservationState(current.id) {
            monitor.state.config?.currentSlotDate = current.previousDate
            booked = nil
            notify("Rezerwacja anulowana", "Znów szukam terminów przed \(Day.display(current.previousDate)).", opens: .cases, phone: bookingPriority)
        } else if Date() > current.watchUntil {
            booked = nil
        }
    }

    // MARK: Powiadomienia

    /// Priorytet powiadomień o rezerwacji; nil, gdy telefon jest wyłączony w ustawieniach.
    private var bookingPriority: Int? { monitor.state.config?.phoneAlerts == true ? 5 : nil }

    /// `phone` to priorytet w ntfy; nil oznacza tylko powiadomienie na Macu.
    private func notify(_ title: String, _ text: String, opens target: Target, phone: Int? = nil, at date: Date? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.sound = .default
        content.userInfo = ["target": target.rawValue]
        let delay = date?.timeIntervalSinceNow ?? 0
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger),
                                               withCompletionHandler: nil)
        if let phone {
            let links: [Target: URL] = [.booking: monitor.state.config?.bookingURL ?? Portal.reservation, .cases: Portal.cases]
            Task { await monitor.push(title, text, priority: phone, click: links[target], at: delay > 0 ? date : nil) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let target = (response.notification.request.content.userInfo["target"] as? String).flatMap(Target.init)
        Task { @MainActor in
            switch target {
            case .booking: await book(urgent ? monitor.state.hits.first : nil)
            case .cases: await book(nil, url: Portal.cases)
            case .login, nil: openLogin()
            }
        }
        completionHandler()
    }

    // MARK: Pasek menu

    private var symbol: String {
        monitor.state.paused ? "pause.circle" : monitor.session.isLoggedIn ? "car.fill" : "person.crop.circle.badge.exclamationmark"
    }

    private func refreshIcon() {
        let state = monitor.state
        let highlight = urgent && !state.paused && monitor.session.isLoggedIn
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Szybkie Prawko macOS: \(status)")
        if highlight {
            // `contentTintColor` pasek menu rysuje na czarno, dlatego kolor mają sam obraz i tekst.
            image = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed]))
            image?.isTemplate = false
        }
        statusItem.button?.image = image
        statusItem.button?.imagePosition = .imageLeading
        let date = highlight ? state.hits.first.map { " " + Day.display($0.date) } ?? "" : ""
        statusItem.button?.attributedTitle = NSAttributedString(string: date, attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuBarFont(ofSize: 0)])
    }

    /// Menu powstaje dopiero przy otwarciu, więc nic nie trzeba w nim odświeżać w tle.
    func menuNeedsUpdate(_ menu: NSMenu) {
        func card(_ view: NSView) -> NSMenuItem {
            let item = NSMenuItem()
            item.view = view
            return item
        }
        let state = monitor.state, loggedIn = monitor.session.isLoggedIn
        menu.removeAllItems()
        let loggingIn = logsInAlone && login != nil && failedLogins < AppController.maxFailedLogins
        var rows: [(name: String, value: String)] = []
        if let lastCheck {
            rows.append(("Sprawdzono", Day.clock(lastCheck)))
            if !state.paused, let nextCheck { rows.append(("Następne sprawdzenie", Day.clock(nextCheck))) }
        }
        if let loggedInAt { rows.append(("Sesja", "do ok. \(Day.clock(loggedInAt.addingTimeInterval(3600)))")) }
        if let current = state.config?.currentSlotDate { rows.append(("Twój egzamin", Day.display(current))) }
        menu.addItem(card(MenuCard.status(state.paused ? "Wstrzymano" : checking ? "Sprawdzam…" : loggingIn ? "Loguję się Profilem Zaufanym…" : status,
                                          symbol: symbol, color: state.paused || !loggedIn ? .systemOrange : urgent ? .systemRed : .systemGreen, rows: rows)))

        for hit in state.hits.prefix(3) {
            menu.addItem(ActionItem((monitor.beatsCurrentSlot(hit) ? "★ " : "") + hit.summary) { [weak self] in
                Task { await self?.book(hit) }
            })
        }
        if !state.hits.isEmpty { menu.addItem(.separator()) }

        let canCheck = loggedIn && !state.paused && !checking && state.config != nil
        menu.addItem(ActionItem("Sprawdź teraz", enabled: canCheck) { [weak self] in Task { await self?.check() } })
        menu.addItem(ActionItem((loggedIn ? "Odnów sesję" : "Zaloguj się") + (logsInAlone ? " (Profil Zaufany)…" : " (mObywatel)…")) { [weak self] in
            self?.openLogin()
        })
        menu.addItem(ActionItem("Otwórz rezerwację…", enabled: loggedIn) { [weak self] in Task { await self?.book(nil) } })
        menu.addItem(ActionItem(state.paused ? "Wznów" : "Wstrzymaj") { [weak self] in self?.togglePause() })
        if !state.history.isEmpty { menu.addItem(ActionItem("Historia zmian…") { [weak self] in self?.showHistory() }) }

        memoryItem = card(MenuCard.memory(AppMemory.read()))
        menu.addItem(memoryItem)
        menu.addItem(card(MenuCard.buttons([
            ActionButton("Ustawienia", symbol: "gearshape") { [weak self, weak menu] in
                menu?.cancelTracking()
                self?.openSettings()
            },
            ActionButton("Zakończ", symbol: "power") { NSApp.terminate(nil) },
        ])))
        // Przyciski w widoku nie obsługują skrótów menu, a widoczny skrót poszerza całe menu, więc trzymają je ukryte pozycje.
        for item in [
            ActionItem("Sprawdź teraz", key: "r", enabled: canCheck) { [weak self] in Task { await self?.check() } },
            ActionItem("Ustawienia…", key: ",") { [weak self] in self?.openSettings() },
            ActionItem("Zakończ", key: "q") { NSApp.terminate(nil) },
        ] {
            item.isHidden = true
            item.allowsKeyEquivalentWhenHidden = true
            menu.addItem(item)
        }
    }

    /// Osobne menu zamiast podmenu, bo miejsce na jego strzałkę poszerzałoby całe menu.
    private func showHistory() {
        let history = NSMenu()
        history.font = .menuFont(ofSize: 12)
        for sighting in monitor.state.history.reversed() {
            let line = "\(Day.display(Day.string(sighting.seen))) \(Day.clock(sighting.seen)): \(sighting.hit?.summary ?? "brak terminów")"
            history.addItem(withTitle: line, action: nil, keyEquivalent: "")
        }
        let menu = statusItem.menu
        statusItem.menu = history
        statusItem.button?.performClick(nil)
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        // Zwykły tryb pętli zdarzeń stoi, gdy menu jest otwarte, stąd `.common`.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.memoryItem.view = MenuCard.memory(AppMemory.read()) }
        }
        RunLoop.main.add(timer, forMode: .common)
        memoryTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        memoryTimer?.invalidate()
        memoryTimer = nil
    }

    private func togglePause() {
        monitor.state.paused.toggle()
        schedule(at: monitor.state.paused ? nextCheck : max(nextCheck ?? Date(), Date()))
        refreshIcon()
    }
}
