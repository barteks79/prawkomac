import AppKit

@main
enum EntryPoint {
    @MainActor static func main() {
        // page.js szuka na stronie polskich napisów, a WebKit prosi o język aplikacji.
        UserDefaults.standard.set(["pl-PL"], forKey: "AppleLanguages")
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.mainMenu = editMenu()
        let controller = AppController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    /// Niewidoczne w aplikacji z paska menu, ale bez niego nie działają skróty ⌘C i ⌘V w polach tekstowych.
    @MainActor private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edycja")
        edit.addItem(withTitle: "Wytnij", action: Selector(("cut:")), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopiuj", action: Selector(("copy:")), keyEquivalent: "c")
        edit.addItem(withTitle: "Wklej", action: Selector(("paste:")), keyEquivalent: "v")
        edit.addItem(withTitle: "Zaznacz wszystko", action: Selector(("selectAll:")), keyEquivalent: "a")
        edit.addItem(withTitle: "Zamknij okno", action: Selector(("performClose:")), keyEquivalent: "w")
        let item = NSMenuItem()
        item.submenu = edit
        let bar = NSMenu()
        bar.addItem(item)
        return bar
    }
}
