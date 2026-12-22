import AppKit

/// Pozycja menu i przycisk, które zamiast pary target/selector przyjmują domknięcie.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, key: String = "", enabled: Bool = true, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        isEnabled = enabled
    }

    required init(coder: NSCoder) { fatalError("Menu powstaje tylko w kodzie") }

    @objc private func fire() { run() }
}

final class ActionButton: NSButton {
    private var run: () -> Void = {}

    convenience init(_ title: String, symbol: String? = nil, run: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            imagePosition = .imageLeading
            imageHugsTitle = true
        }
        self.run = run
        bezelStyle = .rounded
        target = self
        action = #selector(fire)
    }

    @objc private func fire() { run() }
}
