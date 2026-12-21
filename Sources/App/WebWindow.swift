import AppKit
import Core
import WebKit

/// Okno z portalem. WebKit to jedyna ciężka część aplikacji, dlatego istnieje tylko podczas logowania i rezerwacji;
/// zamknięcie okna zwalnia go w całości.
@MainActor
class WebWindow: NSObject, NSWindowDelegate, WKUIDelegate {
    private static let script = Bundle.main.url(forResource: "page", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    let window: NSWindow
    let web: WKWebView
    let session: Session
    var work: Task<Void, Never>?
    private(set) var isClosed = false
    /// Ciasteczka portalu, które to okno już ma; pozwala odróżnić nowe od tych, które sami tu wstawiliśmy.
    private var known: [String: String] = [:]
    private let onClose: () -> Void
    private var cookieStore: WKHTTPCookieStore { web.configuration.websiteDataStore.httpCookieStore }

    init(title: String, session: Session, onClose: @escaping () -> Void) {
        self.session = session
        self.onClose = onClose
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.applicationNameForUserAgent = Portal.userAgentSuffix
        let frame = NSRect(x: 0, y: 0, width: 1100, height: 850)
        web = WKWebView(frame: frame, configuration: configuration)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = title
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentView = web
        window.delegate = self
        window.center()
        web.uiDelegate = self
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func open(_ url: URL) async {
        // Odmowa zbędnych ciasteczek, żeby baner nie zasłaniał strony przy każdym otwarciu okna.
        let refusal = "{\"bannershown\":1,\"action\":\"reject\",\"consenttime\":\(Int(Date().timeIntervalSince1970)),"
            + "\"categories\":\"[]\",\"key\":\"\(UUID().uuidString.lowercased())\"}"
        if let host = Portal.base.host, let cookie = HTTPCookie(properties: [
            .name: "CookieScriptConsent", .value: refusal, .domain: host, .path: "/", .secure: "TRUE",
        ]) {
            await cookieStore.setCookie(cookie)
        }
        web.load(URLRequest(url: url))
    }

    // MARK: Ciasteczka sesji

    /// Ciasteczka sesji, które portal zmienił w tym oknie od poprzedniego pytania.
    func newCookies() async -> [HTTPCookie] {
        let fresh = await cookieStore.allCookies().filter { Session.belongsToPortal($0) && known[$0.name] != $0.value }
        for cookie in fresh { known[cookie.name] = cookie.value }
        return fresh
    }

    /// Przekazuje oknu bieżącą sesję, bo sprawdzanie w tle też ją odnawia.
    func shareSession() async {
        for cookie in session.cookies.values where known[cookie.name] != cookie.value {
            known[cookie.name] = cookie.value
            await cookieStore.setCookie(cookie)
        }
    }

    // MARK: Kroki z page.js

    /// nil oznacza, że strona przeładowała się w trakcie i nie wiadomo, czy krok się wykonał.
    func run(_ step: String, _ args: [Any] = []) async -> [String: Any]? {
        try? await web.callAsyncJavaScript(WebWindow.script, arguments: ["step": step, "args": args],
                                           in: nil, contentWorld: .page) as? [String: Any]
    }

    /// Powtarza krok, aż się uda. Tylko dla kroków, które wolno wykonać dwa razy.
    func until(_ seconds: Double, _ step: String, _ args: Any...) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !isClosed, Date() < deadline {
            if await run(step, args)?["ok"] as? Bool == true { return true }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return false
    }

    /// Klika dokładnie raz: po nieznanym wyniku (nil) nie ponawia, bo kliknięcie mogło już paść.
    func click(_ seconds: Double, _ step: String, _ args: Any...) async -> Bool? {
        let deadline = Date().addingTimeInterval(seconds)
        while !isClosed, Date() < deadline {
            guard let result = await run(step, args) else { return nil }
            if result["ok"] as? Bool == true { return true }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return false
    }

    // MARK: Delegaty

    /// Odnośniki otwierające nową kartę ładujemy w tym samym oknie.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }

    func windowWillClose(_ notification: Notification) {
        guard !isClosed else { return }
        isClosed = true
        work?.cancel()
        web.stopLoading()
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        // Dopiero po powrocie z zamykania, bo to zwalnia okno.
        Task {
            await willRelease()
            onClose()
        }
    }

    func willRelease() async {}
}
