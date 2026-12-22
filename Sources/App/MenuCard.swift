import AppKit
import Core

/// Karty w menu: zaokrąglone tło, a w nim wiersze „nazwa – wartość”. Szersze pozycje menu rozciągają też karty.
@MainActor
enum MenuCard {
    /// Najmniejsza szerokość menu: mieści w jednej linijce najdłuższy status.
    private static let width: CGFloat = 380
    /// Tyle macOS sam zostawia nad i pod pozycjami menu; ten sam odstęp jest z boków, między kartami i między przyciskami.
    private static let margin: CGFloat = 5
    /// Tekst w kartach zaczyna się równo z tekstem zwykłych pozycji, który macOS odsuwa od krawędzi o 14.
    private static let padding = 14 - margin
    /// Okno menu ma promień 12. Pomniejszony o odstęp daje łuki o wspólnym środku.
    private static let radius = 12 - margin
    private static let spacing: CGFloat = 7
    private static let textSize: CGFloat = 11.55
    /// Zwykłe pozycje menu.
    static let itemFont = NSFont.menuFont(ofSize: 12.6)

    static func status(_ title: String, symbol: String, color: NSColor, rows: [(name: String, value: String)]) -> NSView {
        let icon = image(symbol, size: 15, color: color)
        let label = NSTextField(wrappingLabelWithString: title)
        label.font = .systemFont(ofSize: 13.65, weight: .medium)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width - 2 * (margin + padding) - iconWidth(15) - spacing
        // Wysokość karty liczymy przed poszerzeniem menu, więc tekst musi łamać się potem tak samo.
        label.widthAnchor.constraint(lessThanOrEqualToConstant: label.preferredMaxLayoutWidth).isActive = true
        return card([line([icon, label, NSView()])] + rows.map { line([text($0.name, .secondaryLabelColor), value($0.value)]) }, bottom: margin)
    }

    static func memory(_ rows: [MemoryRow]) -> NSView {
        let total = rows.reduce(0) { $0 + $1.bytes }
        return card([line([text("Zużycie pamięci", .secondaryLabelColor), value(size(total))])] + rows.map {
            line([image($0.symbol, size: 11, color: .systemTeal), text($0.name, .labelColor), value(size($0.bytes), .secondaryLabelColor)])
        }, top: margin)
    }

    static func buttons(_ buttons: [NSButton]) -> NSView {
        let row = NSStackView(views: buttons.map { button in
            button.isBordered = false
            button.font = .systemFont(ofSize: textSize)
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            return box(button, radius: radius)
        })
        row.distribution = .fillEqually
        row.spacing = margin
        return item(row, top: margin)
    }

    // MARK: Części

    private static func card(_ lines: [NSView], top: CGFloat = 0, bottom: CGFloat = 0) -> NSView {
        let stack = NSStackView(views: lines)
        stack.orientation = .vertical
        stack.spacing = spacing
        for line in lines { line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return item(box(stack, sides: padding, vertical: padding, radius: radius), top: top, bottom: bottom)
    }

    /// Tło karty; w tym samym stylu są ramki w ustawieniach.
    static func box(_ content: NSView, sides: CGFloat = 0, vertical: CGFloat = 0, radius: CGFloat) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = radius
        box.borderColor = .separatorColor
        box.fillColor = .quaternaryLabelColor
        pin(content, in: box, sides: sides, top: vertical, bottom: vertical)
        return box
    }

    /// Menu bierze wysokość z ramki widoku, a szerokość dopasowuje samo.
    private static func item(_ content: NSView, top: CGFloat = 0, bottom: CGFloat = 0) -> NSView {
        let view = NSView()
        pin(content, in: view, sides: margin, top: top, bottom: bottom)
        let fitting = view.widthAnchor.constraint(equalToConstant: width)
        fitting.isActive = true
        let height = view.fittingSize.height
        fitting.isActive = false
        view.frame = NSRect(x: 0, y: 0, width: width, height: height)
        view.autoresizingMask = .width
        return view
    }

    static func pin(_ content: NSView, in view: NSView, sides: CGFloat, top: CGFloat, bottom: CGFloat) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: sides),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -sides),
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: top),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -bottom),
        ])
    }

    private static func line(_ views: [NSView]) -> NSView {
        let line = NSStackView(views: views)
        line.distribution = .fill
        line.spacing = spacing
        return line
    }

    private static func text(_ string: String, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: string)
        label.font = .systemFont(ofSize: textSize)
        label.textColor = color
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    private static func value(_ string: String, _ color: NSColor = .labelColor) -> NSTextField {
        let label = text(string, color)
        label.font = .monospacedDigitSystemFont(ofSize: textSize, weight: .regular)
        label.alignment = .right
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        return label
    }

    private static func image(_ symbol: String, size: CGFloat, color: NSColor) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        view.symbolConfiguration = .init(pointSize: size, weight: .medium)
        view.contentTintColor = color
        view.widthAnchor.constraint(equalToConstant: iconWidth(size)).isActive = true
        return view
    }

    /// Najszersza ikona (samochód) dotyka lewej krawędzi, węższe są pod nią wyśrodkowane.
    private static func iconWidth(_ size: CGFloat) -> CGFloat { (size * 1.2).rounded(.up) }

    private static func size(_ bytes: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory) }
}
