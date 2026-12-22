import AppKit
import Core
import ServiceManagement

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    /// Kolejność odpowiada numerom kategorii w portalu, od 1.
    private static let categories = ["A", "A1", "A2", "AM", "B", "B1", "B+E", "C", "C1", "C+E", "C1+E", "D", "D1", "D+E", "D1+E", "T", "PT"]

    /// Zwykły margines okna w macOS. Wcięcia, odstępy i wysokość wierszy są jego częścią lub wielokrotnością.
    private static let margin: CGFloat = 20
    private static let width: CGFloat = 580

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400), styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
    private struct Tab {
        let button: NSButton
        let icon: NSImageView
        let label: NSTextField
        let box: NSBox
        let page: NSView
    }

    private var config: Config
    private let onSave: (Config) -> Void
    private let onClose: () -> Void

    private let profile = NSTextField()
    private let category = NSPopUpButton()
    private let theory = checkbox("Teoria")
    private let practice = checkbox("Praktyka")
    private let mode = NSPopUpButton()
    private let words = (0..<Config.maxCenters).map { _ in NSPopUpButton() }
    private let current = datePicker()
    private let limitStart = toggle()
    private let start = datePicker()
    private let from = NSPopUpButton()
    private let to = NSPopUpButton()
    private let interval = NSPopUpButton()
    private let phone = toggle()
    private let phoneLogin = toggle()
    private let topic = NSTextField()
    private let action = NSPopUpButton()
    private let method = NSPopUpButton()
    private let login = NSTextField()
    private let password = NSSecureTextField()
    /// Wiersze ośrodków oraz loginu i hasła, widoczne tylko wtedy, gdy są potrzebne.
    private var wordRows: [NSView] = []
    private var credentialRows: [NSView] = []
    private var tabs: [Tab] = []
    private let atLogin = toggle()
    private let keepAwake = toggle()

    init(config: Config, centers: [Center], onSave: @escaping (Config) -> Void, onClose: @escaping () -> Void) {
        self.config = config
        self.onSave = onSave
        self.onClose = onClose
        super.init()
        fill(centers)
        layout()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Wstawia numer PKK i kategorię pobrane z portalu; wpisanego już numeru nie zmienia.
    func suggest(_ found: [Profile]) {
        guard profile.stringValue.isEmpty, let first = found.first else { return }
        profile.stringValue = first.number
        if let index = SettingsWindow.categories.firstIndex(of: first.category) { category.selectItem(withTag: index + 1) }
    }

    func windowWillClose(_ notification: Notification) { Task { onClose() } }

    // MARK: Formularz

    private func fill(_ centers: [Center]) {
        for (index, code) in SettingsWindow.categories.enumerated() { add(code, index + 1, to: category) }
        add("Do 5 ośrodków naraz", 0, to: mode)
        add("Jeden ośrodek, dalsze terminy", 1, to: mode)
        for (index, popup) in words.enumerated() {
            add("—", 0, to: popup)
            for center in centers { add(center.name, center.id, to: popup) }
            popup.selectItem(withTag: config.centers.indices.contains(index) ? config.centers[index] : 0)
        }
        for hour in 0...24 {
            if hour < 24 { add("\(hour):00", hour, to: from) }
            if hour > 0 { add("\(hour):00", hour, to: to) }
        }
        for minutes in Config.intervals { add("Co \(minutes) min", minutes, to: interval) }

        for (tag, title) in ["Tylko powiadom", "Zmień istniejącą rezerwację: otwórz wolne terminy", "Nowa rezerwacja: otwórz formularz na tym dniu",
                             "Nowa rezerwacja: zaznacz termin i dojdź do podsumowania", "Nowa rezerwacja: utwórz bez pytania"].enumerated() {
            add(title, tag, to: action)
        }

        add("mObywatel: kod QR skanowany co godzinę", 0, to: method)
        add("Profil Zaufany: automatycznie, z kodem SMS", 1, to: method)
        method.selectItem(withTag: config.trustedProfile == true ? 1 : 0)
        login.stringValue = Credentials.savedLogin ?? ""
        login.placeholderString = "nazwa użytkownika lub e-mail"
        password.placeholderString = login.stringValue.isEmpty ? "trafi do Pęku kluczy" : "zapisane; wpisz, aby zmienić"

        profile.stringValue = config.profileNumber
        category.selectItem(withTag: config.category)
        theory.isOn = config.examTypes.contains(.theory)
        practice.isOn = config.examTypes.contains(.practice)
        mode.selectItem(withTag: config.singleCenter ? 1 : 0)
        current.dateValue = Day.date(config.currentSlotDate) ?? Date()
        let earliest = Day.earliestSearch(today: Date())
        // Zapisana data, która już minęła, niczego nie ogranicza.
        let saved = config.searchStartDate.flatMap { $0 > earliest ? Day.date($0) : nil }
        limitStart.isOn = saved != nil
        start.dateValue = saved ?? Day.date(earliest) ?? Date()
        from.selectItem(withTag: config.earliestHour)
        to.selectItem(withTag: config.latestHour)
        interval.selectItem(withTag: config.intervalMinutes)
        phone.isOn = config.phoneAlerts
        phoneLogin.isOn = config.loginAlerts
        topic.stringValue = config.ntfyTopic
        action.selectItem(withTag: !config.openBooking ? 0 : config.changeExisting == true ? 1 : config.autoConfirm ? 4 : config.autoSelect ? 3 : 2)
        keepAwake.isOn = config.keepAwake
        atLogin.isOn = SMAppService.mainApp.status == .enabled
    }

    private func layout() {
        let copy = ActionButton("Kopiuj") { [weak self] in
            guard let self else { return }
            NSPasteboard.general.clearContents()
            // Sam temat: aplikacja ntfy dopisuje adres serwera za użytkownika.
            NSPasteboard.general.setString(self.topic.stringValue, forType: .string)
        }
        for field in [profile, login, password] { field.widthAnchor.constraint(equalToConstant: 240).isActive = true }
        // Inaczej temat zawija się na myślniku i widać tylko jego początek.
        topic.cell?.isScrollable = true
        // Mieści cały wylosowany temat.
        topic.widthAnchor.constraint(equalToConstant: 380).isActive = true
        wordRows = words.enumerated().map { row("Ośrodek \($0.offset + 1)", $0.element) }
        credentialRows = [row("Login", login), row("Hasło", password)]

        tabs = [
            tab("Egzamin", symbol: "car", [
                section("Twój egzamin", [
                    row("Numer PKK", profile), row("Kategoria", category), row("Rodzaj egzaminu", theory, practice),
                    row("Data obecnego egzaminu", current),
                ]),
                section("Ośrodki", [row("Szukaj", mode)] + wordRows),
            ]),
            tab("Szukanie", symbol: "magnifyingglass", [
                section("Jakich terminów szukać", [
                    row("Nie wcześniej niż", start, limitStart),
                    row("Godzina rozpoczęcia", from, NSTextField(labelWithString: "do"), to),
                    row("Sprawdzaj", interval),
                ]),
                section("Po znalezieniu terminu", [row("Działanie", action)]),
            ]),
            tab("Logowanie", symbol: "person.badge.key", [
                section("Logowanie do portalu", [row("Sposób", method)] + credentialRows),
            ]),
            tab("Ogólne", symbol: "gearshape", [
                section("Powiadomienia na telefon (ntfy)", [
                    row("O wolnym terminie i rezerwacji", phone), row("Gdy trzeba się zalogować", phoneLogin), row("Temat", topic, copy),
                ]),
                section("Program", [
                    row("Uruchamiaj przy starcie Maca", atLogin), row("Nie usypiaj Maca podczas szukania (tylko na zasilaczu)", keepAwake),
                ]),
            ]),
        ]
        for control in words + [mode, method, limitStart] as [NSControl] {
            control.target = self
            control.action = #selector(refresh)
        }
        let save = ActionButton("Zapisz") { [weak self] in self?.save() }
        save.keyEquivalent = "\r"
        let margin = SettingsWindow.margin
        let bar = NSStackView(views: tabs.map(\.box))
        bar.spacing = margin / 4
        bar.setHuggingPriority(.required, for: .horizontal)
        let pages = tabs.map(\.page)
        let stack = NSStackView(views: [bar] + pages + [save])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = margin
        for page in pages { page.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        bar.centerXAnchor.constraint(equalTo: stack.centerXAnchor).isActive = true
        let content = NSView()
        content.widthAnchor.constraint(equalToConstant: SettingsWindow.width).isActive = true
        MenuCard.pin(stack, in: content, sides: margin, top: margin / 2, bottom: margin)
        window.contentView = content
        window.title = "Ustawienia"
        select(tabs[0].button)
        refresh()
    }

    /// Pokazuje wybrane ośrodki i jedno puste miejsce na następny, a login i hasło tylko dla Profilu Zaufanego.
    @objc private func refresh() {
        let chosen = words.map { $0.selectedTag() > 0 }
        let next = mode.selectedTag() == 0 || !chosen.contains(true) ? chosen.firstIndex(of: false) : nil
        for (index, row) in wordRows.enumerated() { row.isHidden = !chosen[index] && index != next }
        for row in credentialRows { row.isHidden = method.selectedTag() == 0 }
        start.isEnabled = limitStart.isOn
        fit()
    }

    @objc private func select(_ chosen: NSButton) {
        for tab in tabs {
            let selected = tab.button === chosen
            tab.button.state = selected ? .on : .off
            tab.icon.contentTintColor = selected ? .controlAccentColor : .secondaryLabelColor
            tab.label.textColor = selected ? .controlAccentColor : .secondaryLabelColor
            tab.box.fillColor = selected ? .quaternaryLabelColor : .clear
            tab.page.isHidden = !selected
        }
        fit()
    }

    /// Wysokość okna zależy od karty i widocznych wierszy; górna krawędź zostaje na miejscu.
    private func fit() {
        guard let content = window.contentView else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: content.fittingSize))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private func tab(_ title: String, symbol: String, _ sections: [NSView]) -> Tab {
        let margin = SettingsWindow.margin
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 17, weight: .regular)
        icon.heightAnchor.constraint(equalToConstant: margin).isActive = true
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let face = NSStackView(views: [icon, label])
        face.orientation = .vertical
        face.spacing = margin / 5
        let box = MenuCard.box(face, sides: margin / 2, vertical: margin / 4, radius: margin / 2)
        box.widthAnchor.constraint(equalToConstant: 4 * margin).isActive = true
        // NSButton sam nakłada ikonę na tekst, więc jest przezroczysty: daje tylko klikanie, klawiaturę i VoiceOver.
        let button = NSButton(title: title, target: self, action: #selector(select))
        button.setButtonType(.toggle)
        button.isTransparent = true
        MenuCard.pin(button, in: box, sides: 0, top: 0, bottom: 0)
        let page = NSStackView(views: sections)
        page.orientation = .vertical
        page.spacing = margin
        for section in sections { section.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true }
        return Tab(button: button, icon: icon, label: label, box: box, page: page)
    }

    private func section(_ title: String, _ rows: [NSView]) -> NSView {
        let margin = SettingsWindow.margin
        // Kreska należy do wiersza pod nią, więc znika razem z nim. Pierwszy wiersz jest zawsze widoczny.
        (rows[0] as? NSStackView)?.arrangedSubviews.first?.isHidden = true
        let list = NSStackView(views: rows)
        list.orientation = .vertical
        list.spacing = 0
        for row in rows { row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true }
        let header = NSTextField(labelWithString: title)
        header.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        header.textColor = .secondaryLabelColor
        let box = MenuCard.box(list, sides: margin / 2, radius: margin / 2)
        let stack = NSStackView(views: [header, box])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = margin / 4
        box.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func row(_ title: String, _ controls: NSView...) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for control in controls where !(control is NSButton) { control.setAccessibilityLabel(title) }
        let line = NSStackView(views: [label] + controls)
        line.distribution = .fill
        line.spacing = SettingsWindow.margin / 2
        line.heightAnchor.constraint(equalToConstant: 2 * SettingsWindow.margin).isActive = true
        let separator = NSBox()
        separator.boxType = .separator
        let row = NSStackView(views: [separator, line])
        row.orientation = .vertical
        row.spacing = 0
        for view in [separator, line] { view.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true }
        return row
    }

    // MARK: Zapis

    private func save() {
        var new = config
        new.profileNumber = profile.stringValue.trimmingCharacters(in: .whitespaces)
        new.category = category.selectedTag()
        new.examTypes = (theory.isOn ? [.theory] : []) + (practice.isOn ? [.practice] : [])
        new.singleCenter = mode.selectedTag() == 1
        new.centers = words.map { $0.selectedTag() }.reduce(into: []) { if $1 > 0, !$0.contains($1) { $0.append($1) } }
        new.currentSlotDate = Day.string(current.dateValue)
        new.searchStartDate = limitStart.isOn ? Day.string(start.dateValue) : nil
        new.earliestHour = from.selectedTag()
        new.latestHour = to.selectedTag()
        new.intervalMinutes = interval.selectedTag()
        new.phoneAlerts = phone.isOn
        new.loginAlerts = phoneLogin.isOn
        new.keepAwake = keepAwake.isOn
        new.ntfyTopic = topic.stringValue.trimmingCharacters(in: .whitespaces)
        let chosen = action.selectedTag()
        new.openBooking = chosen > 0
        new.changeExisting = chosen == 1
        new.autoSelect = chosen >= 3
        new.autoConfirm = chosen == 4
        new.trustedProfile = method.selectedTag() == 1

        if let problem = new.problem() { return complain("Popraw ustawienia", problem) }
        if new.autoConfirm, !config.autoConfirm, !confirmsAutomaticBooking() { return }
        if new.trustedProfile == true { guard saveCredentials() else { return } } else { Credentials.delete() }
        do {
            let service = SMAppService.mainApp
            if atLogin.isOn != (service.status == .enabled) { try atLogin.isOn ? service.register() : service.unregister() }
        } catch {
            complain("Nie udało się zmienić uruchamiania przy starcie", error.localizedDescription)
        }
        config = new
        onSave(new)
        window.close()
        if new.trustedProfile == true, SMSInbox().lastID() == nil { askForMessages() }
    }

    /// Puste pole hasła zostawia zapisane, o ile login się nie zmienił.
    private func saveCredentials() -> Bool {
        let name = login.stringValue.trimmingCharacters(in: .whitespaces)
        if password.stringValue.isEmpty, !name.isEmpty, name == Credentials.savedLogin { return true }
        if name.isEmpty || password.stringValue.isEmpty {
            complain("Popraw ustawienia", "Podaj login i hasło Profilu Zaufanego albo wybierz logowanie przez mObywatel.")
            return false
        }
        let status = Credentials(login: name, password: password.stringValue).save()
        if status == errSecSuccess { return true }
        complain("Nie udało się zapisać hasła w Pęku kluczy", SecCopyErrorMessageString(status, nil) as String? ?? "Błąd \(status)")
        return false
    }

    private func askForMessages() {
        let alert = NSAlert()
        alert.messageText = "Zezwól na odczyt kodów SMS"
        alert.informativeText = "W otwartym oknie ustawień włącz „PrawkoMac” (jeśli nie ma jej na liście, dodaj ją przyciskiem +), "
            + "a potem uruchom aplikację ponownie. macOS nie pozwala udostępnić samych SMS-ów, więc to zgoda na odczyt wszystkich plików. "
            + "Aplikacja czyta tylko Wiadomości i szuka w nich kodu Profilu Zaufanego."
        alert.addButton(withTitle: "Otwórz ustawienia")
        alert.addButton(withTitle: "Później")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
    }

    private func complain(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    private func confirmsAutomaticBooking() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Włączyć rezerwowanie bez pytania?"
        alert.informativeText = "Aplikacja sama utworzy prawdziwą rezerwację na wcześniejszy termin. Trzeba ją szybko opłacić, "
            + "a dotychczasowego egzaminu nikt za Ciebie nie odwoła."
        alert.addButton(withTitle: "Nie włączaj")
        alert.addButton(withTitle: "Włącz")
        return alert.runModal() == .alertSecondButtonReturn
    }
}

private extension NSButton {
    var isOn: Bool {
        get { state == .on }
        set { state = newValue ? .on : .off }
    }
}

private extension NSSwitch {
    var isOn: Bool {
        get { state == .on }
        set { state = newValue ? .on : .off }
    }
}

@MainActor private func toggle() -> NSSwitch {
    let toggle = NSSwitch()
    toggle.controlSize = .small
    return toggle
}

@MainActor private func checkbox(_ title: String) -> NSButton { NSButton(checkboxWithTitle: title, target: nil, action: nil) }

@MainActor private func datePicker() -> NSDatePicker {
    let picker = NSDatePicker()
    picker.datePickerElements = .yearMonthDay
    picker.calendar = Day.calendar
    picker.timeZone = Day.calendar.timeZone
    picker.locale = Day.calendar.locale
    return picker
}

@MainActor private func add(_ title: String, _ tag: Int, to popup: NSPopUpButton) {
    popup.addItem(withTitle: title)
    popup.lastItem?.tag = tag
}
