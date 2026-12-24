import AppKit
import Core
import WebKit

/// Logowanie kodem QR z aplikacji mObywatel albo automatycznie Profilem Zaufanym.
@MainActor
final class LoginWindow: WebWindow {
    struct Failure {
        let text: String
        /// Ponawiać wolno tylko błędy, które nie przybliżają blokady konta.
        var canRetry = false
    }

    private enum Stage { case form, code(after: Int64), redirect }

    /// Kod QR jest ważny 5 minut; potem okno tylko zużywałoby baterię.
    private static let lifetime: TimeInterval = 6 * 60
    /// SMS przychodzi zwykle w kilka sekund, ale bywa, że po minucie lub dwóch.
    private static let automaticLimit: TimeInterval = 4 * 60

    private let onLogin: () -> Void
    private let onFailure: (Failure) -> Void
    private let inbox = SMSInbox()
    /// Od ostatniego kroku do pierwszego. Klikanie kończy się na wyborze sposobu logowania.
    private let targets: [String]
    private var stage = Stage.form

    init(session: Session, trustedProfile: Bool, onLogin: @escaping () -> Void, onFailure: @escaping (Failure) -> Void,
         onClose: @escaping () -> Void) {
        self.onLogin = onLogin
        self.onFailure = onFailure
        targets = [trustedProfile ? "Profil zaufany" : "Aplikacja mObywatel", "gov.pl", "Zaloguj się"]
        super.init(title: trustedProfile ? "Logowanie Profilem Zaufanym" : "Zeskanuj kod QR w aplikacji mObywatel",
                   session: session, onClose: onClose)
        work = Task { [weak self] in await self?.drive(trustedProfile) }
    }

    private func drive(_ trustedProfile: Bool) async {
        // Bez tego Mac mógłby zasnąć albo spowolnić aplikację bez widocznego okna w połowie logowania.
        let activity = trustedProfile ? ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Logowanie do portalu") : nil
        defer { if let activity { ProcessInfo.processInfo.endActivity(activity) } }
        var automatic = trustedProfile
        var credentials: Credentials?
        if trustedProfile {
            // Osobny wątek, bo macOS może w tym miejscu pytać użytkownika o zgodę.
            credentials = await Task.detached { Credentials.load() }.value
            if credentials == nil {
                automatic = false
                fail(Failure(text: "Nie ma dostępu do hasła Profilu Zaufanego w Pęku kluczy. Wpisz je ponownie w ustawieniach."))
            }
        }

        var deadline = Date().addingTimeInterval(automatic ? LoginWindow.automaticLimit : LoginWindow.lifetime)
        var login: [String: HTTPCookie] = [:]
        var clicking = true
        await open(Portal.login)
        while !isClosed {
            // Po starcie Maca sieci jeszcze nie ma, a WebKit po nieudanym wczytaniu sam nie próbuje ponownie i okno zostaje puste.
            let failed = web.url == nil && !web.isLoading
            if failed { await open(Portal.login) }
            for cookie in await newCookies() { login[cookie.name] = cookie }
            // Sesję podmieniamy dopiero w komplecie: połówka nowej zepsułaby starą, która może jeszcze działać.
            if !isClosed, Portal.sessionCookies.isSubset(of: login.keys) {
                session.clear()
                session.adopt(Array(login.values))
                window.close()
                return onLogin()
            }
            if clicking {
                let result = await run("login", [targets])
                let clickedLast = result?["clicked"] as? Bool == true && result?["requested_label"] as? String == targets[0]
                clicking = !(clickedLast || result?["reason"] as? String == "stopped" || web.url?.host == "login.mobywatel.gov.pl")
            } else if automatic, let credentials, let failure = await advance(credentials) {
                automatic = false
                fail(failure)
                deadline = Date().addingTimeInterval(LoginWindow.lifetime)
            }
            if Date() >= deadline {
                guard automatic else { break }
                automatic = false
                fail(timeout)
                deadline = Date().addingTimeInterval(LoginWindow.lifetime)
            }
            try? await Task.sleep(nanoseconds: clicking && !failed ? 500_000_000 : 1_000_000_000)
        }
        if !isClosed { window.close() }
    }

    /// Po niepowodzeniu okno działa dalej, żeby dało się dokończyć logowanie ręcznie.
    private func fail(_ failure: Failure) {
        if !isClosed { onFailure(failure) }
    }

    private var timeout: Failure {
        switch stage {
        case .form: return Failure(text: "Formularz Profilu Zaufanego się nie otworzył.", canRetry: true)
        case .code: return Failure(text: "Nie przyszedł SMS z kodem Profilu Zaufanego.", canRetry: true)
        case .redirect: return Failure(text: "Po wpisaniu kodu SMS portal nie dokończył logowania.", canRetry: true)
        }
    }

    /// Najwyżej jeden krok. Etap zmienia się przed kliknięciem, więc hasło i kod padają w jednym logowaniu tylko raz.
    private func advance(_ credentials: Credentials) async -> Failure? {
        let status = await run("trustedProfile")
        let rejected = status?["error"] as? Bool == true
        switch (status?["page"] as? String, stage) {
        case ("noProfile", _): return Failure(text: "Konto nie ma ważnego Profilu Zaufanego.")
        case ("expired", _): return Failure(text: "Strona Profilu Zaufanego zgłosiła błąd.", canRetry: true)
        case ("form", .form):
            // Sprawdzamy przed wpisaniem hasła, żeby nie zamawiać SMS-a, którego nie da się odczytać.
            guard let last = inbox.lastID() else {
                return Failure(text: "Aplikacja nie ma dostępu do SMS-ów. Włącz ją w Ustawienia systemowe → Prywatność i ochrona → Pełny dostęp do dysku.")
            }
            stage = .code(after: last)
            _ = await run("credentials", [credentials.login, credentials.password])
        case ("form", .code) where rejected: return Failure(text: "Profil Zaufany odrzucił login lub hasło. Popraw je w ustawieniach.")
        case ("sms", .code(let last)):
            guard let code = inbox.code(after: last) else { break }
            stage = .redirect
            _ = await run("smsCode", [code])
        case ("sms", .redirect) where rejected: return Failure(text: "Profil Zaufany odrzucił kod SMS.")
        default: break
        }
        return nil
    }
}
