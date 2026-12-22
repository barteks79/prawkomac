import AppKit
import Core
import ServiceManagement

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate, NSComboBoxDelegate {
    /// Kolejność odpowiada numerom kategorii w portalu, od 1.
    private static let categories = ["A", "A1", "A2", "AM", "B", "B1", "B+E", "C", "C1", "C+E", "C1+E", "D", "D1", "D+E", "D1+E", "T", "PT"]

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 700), styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
    private var config: Config
    private var profiles: [Profile] = []
    private let onSave: (Config) -> Void
    private let onClose: () -> Void

    private let profile = NSComboBox()
    private let category = NSPopUpButton()
    private let theory = checkbox("teoria")
    private let practice = checkbox("praktyka")
    private let mode = NSPopUpButton()
    private let words = (0..<Config.maxCenters).map { _ in NSPopUpButton() }
    private let current = datePicker()
    private let limitStart = checkbox("nie wcześniej niż")
    private let start = datePicker()
    private let from = NSPopUpButton()
    private let to = NSPopUpButton()
    private let interval = NSPopUpButton()
    private let phone = checkbox("o wolnym terminie i rezerwacji")
    private let phoneLogin = checkbox("gdy trzeba się zalogować")
    private let topic = NSTextField()
    private let action = NSPopUpButton()
    private let method = NSPopUpButton()
    private let login = NSTextField()
    private let password = NSSecureTextField()
    private let atLogin = checkbox("uruchamiaj przy starcie Maca")
    private let keepAwake = checkbox("nie usypiaj Maca podczas szukania (tylko na zasilaczu)")

    init(config: Config, centers: [Center], onSave: @escaping (Config) -> Void, onClose: @escaping () -> Void) {
        self.config = config
        self.onSave = onSave
        self.onClose = onClose
        super.init()
        fill(centers)
        layout()
        window.title = "Ustawienia: Szybkie Prawko macOS"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Podpowiada numery PKK pobrane z portalu; wpisanego już numeru nie zmienia.
    func suggest(_ found: [Profile]) {
        profiles = found
        profile.addItems(withObjectValues: found.map(\.number))
        if profile.stringValue.isEmpty, let first = found.first {
            profile.stringValue = first.number
            select(category: first.category)
        }
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        let index = profile.indexOfSelectedItem
        if profiles.indices.contains(index) { select(category: profiles[index].category) }
    }

    private func select(category code: String) {
        if let index = SettingsWindow.categories.firstIndex(of: code) { category.selectItem(withTag: index + 1) }
    }

    func windowWillClose(_ notification: Notification) { Task { onClose() } }

    // MARK: Formularz

    private func fill(_ centers: [Center]) {
        for (index, code) in SettingsWindow.categories.enumerated() { add(code, index + 1, to: category) }
        add("do 5 ośrodków naraz", 0, to: mode)
        add("jeden ośrodek, dalsze terminy", 1, to: mode)
        for (index, popup) in words.enumerated() {
            add("—", 0, to: popup)
            for center in centers { add(center.name, center.id, to: popup) }
            popup.selectItem(withTag: config.centers.indices.contains(index) ? config.centers[index] : 0)
        }
        for hour in 0...24 {
            if hour < 24 { add("\(hour):00", hour, to: from) }
            if hour > 0 { add("\(hour):00", hour, to: to) }
        }
        for minutes in Config.intervals { add("co \(minutes) min", minutes, to: interval) }

        for (tag, title) in ["tylko powiadom", "zmień istniejącą rezerwację: otwórz wolne terminy", "nowa rezerwacja: otwórz formularz na tym dniu",
                             "nowa rezerwacja: zaznacz termin i dojdź do podsumowania", "nowa rezerwacja: utwórz bez pytania"].enumerated() {
            add(title, tag, to: action)
        }

        add("mObywatel: kod QR skanowany co godzinę", 0, to: method)
        add("Profil Zaufany: automatycznie, z kodem SMS", 1, to: method)
        method.selectItem(withTag: config.trustedProfile == true ? 1 : 0)
        login.stringValue = Credentials.savedLogin ?? ""
        login.placeholderString = "tylko dla Profilu Zaufanego"
        password.placeholderString = login.stringValue.isEmpty ? "trafi do Pęku kluczy" : "zapisane; wpisz, aby zmienić"

        profile.stringValue = config.profileNumber
        profile.delegate = self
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
        func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
        func row(_ views: NSView...) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.spacing = 8
            return stack
        }
        let copy = ActionButton("Kopiuj link") { [weak self] in
            guard let self else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("https://ntfy.sh/" + self.topic.stringValue, forType: .string)
        }
        let save = ActionButton("Zapisz") { [weak self] in self?.save() }
        save.keyEquivalent = "\r"

        var rows: [[NSView]] = [
            [label("Numer PKK:"), profile],
            [label("Kategoria:"), category],
            [label("Egzamin:"), row(theory, practice)],
            [label("Data obecnego egzaminu:"), current],
            [label("Szukaj:"), mode],
        ]
        rows += words.enumerated().map { [label($0.offset == 0 ? "Ośrodki:" : ""), $0.element] }
        rows += [
            [label("Termin:"), row(limitStart, start)],
            [label("Godzina rozpoczęcia:"), row(from, label("do"), to)],
            [label("Sprawdzaj:"), interval],
            [label("Powiadom telefon (ntfy):"), phone],
            [label(""), phoneLogin],
            [label("Temat ntfy:"), row(topic, copy)],
            [label("Po znalezieniu terminu:"), action],
            [label("Logowanie:"), method],
            [label("Nazwa użytkownika lub e-mail:"), login],
            [label("Hasło:"), password],
            [label("Program:"), atLogin],
            [label(""), keepAwake],
            [label(""), save],
        ]
        let grid = NSGridView(views: rows)
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        profile.widthAnchor.constraint(equalToConstant: 240).isActive = true
        topic.widthAnchor.constraint(equalToConstant: 230).isActive = true
        login.widthAnchor.constraint(equalToConstant: 240).isActive = true
        password.widthAnchor.constraint(equalToConstant: 240).isActive = true

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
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
        alert.informativeText = "W otwartym oknie ustawień włącz „Szybkie Prawko macOS” (jeśli nie ma jej na liście, dodaj ją przyciskiem +), "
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
