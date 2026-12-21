import AppKit
import Core
import WebKit

/// Logowanie kodem QR z aplikacji mObywatel.
@MainActor
final class LoginWindow: WebWindow, WKNavigationDelegate {
    /// Od ostatniego kroku do pierwszego. Klikanie kończy się na wyborze mObywatela.
    private static let targets = ["Aplikacja mObywatel", "gov.pl", "Zaloguj się"]
    /// Kod QR jest ważny 5 minut; potem okno tylko zużywałoby baterię.
    private static let lifetime: TimeInterval = 6 * 60

    private let onLogin: () -> Void

    init(session: Session, onLogin: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onLogin = onLogin
        super.init(title: "Zeskanuj kod QR w aplikacji mObywatel", session: session, onClose: onClose)
        web.navigationDelegate = self
        work = Task { [weak self] in await self?.drive() }
    }

    private func drive() async {
        let deadline = Date().addingTimeInterval(LoginWindow.lifetime)
        var login: [String: HTTPCookie] = [:]
        var clicking = true
        await open(Portal.login)
        while !isClosed, Date() < deadline {
            for cookie in await newCookies() { login[cookie.name] = cookie }
            // Sesję podmieniamy dopiero w komplecie: połówka nowej zepsułaby starą, która może jeszcze działać.
            if !isClosed, Portal.sessionCookies.isSubset(of: login.keys) {
                session.clear()
                session.adopt(Array(login.values))
                window.close()
                return onLogin()
            }
            if clicking {
                let result = await run("login", [LoginWindow.targets])
                let clickedLast = result?["clicked"] as? Bool == true && result?["requested_label"] as? String == LoginWindow.targets[0]
                clicking = !(clickedLast || result?["reason"] as? String == "stopped" || web.url?.host == "login.mobywatel.gov.pl")
            }
            try? await Task.sleep(nanoseconds: clicking ? 500_000_000 : 1_000_000_000)
        }
        if !isClosed { window.close() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let host = navigationAction.request.url?.host ?? ""
        guard host == "pz.gov.pl" || host.hasSuffix(".pz.gov.pl") else { return .allow }
        let alert = NSAlert()
        alert.messageText = "Profil Zaufany nie jest obsługiwany"
        alert.informativeText = "Wybierz logowanie aplikacją mObywatel."
        alert.beginSheetModal(for: window, completionHandler: nil)
        return .cancel
    }
}
