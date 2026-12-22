// Rysuje ikonę aplikacji: MacBook z wcięciem, a na ekranie „L” z tablicy nauki jazdy.
// Smugi prędkości mają kolory przycisków okna macOS i zarazem świateł drogowych.
// Po zmianie rysunku uruchom „swift icon.swift”; zapisze Resources/AppIcon.icns.
import SwiftUI

func draw(_ context: CGContext, scale: CGFloat) {
    func color(_ hex: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    func fill(_ path: CGPath, _ hex: Int) {
        context.setFillColor(color(hex))
        context.addPath(path)
        context.fillPath()
    }
    func fill(_ path: CGPath, from top: Int, to bottom: Int) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(top), color(bottom)] as CFArray, locations: nil)!
        let frame = path.boundingBox
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: frame.maxY), end: CGPoint(x: 0, y: frame.minY), options: [])
        context.restoreGState()
    }
    context.scaleBy(x: scale, y: scale)

    // Tło na siatce ikon macOS: kwadrat 824 na środku pola 1024.
    let plate = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: CGRect(x: 100, y: 100, width: 824, height: 824)).cgPath
    context.saveGState()
    // Cień nie skaluje się razem z rysunkiem.
    context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale, color: CGColor(gray: 0, alpha: 0.3))
    fill(plate, 0x0B45C9)
    context.restoreGState()
    fill(plate, from: 0x3D8BFF, to: 0x0B45C9)

    // MacBook: obudowa, ramka ekranu, ekran, wcięcie, podstawa i wycięcie na palec.
    fill(box(212, 318, 600, 456, radius: 50), 0xDDE4F0)
    fill(box(224, 318, 576, 444, radius: 40), 0x0B0F1C)
    fill(box(250, 350, 524, 386, radius: 20), from: 0x1C3F9E, to: 0x0A1E52)
    fill(box(452, 700, 120, 60, radius: 16), 0x0B0F1C)
    fill(box(146, 262, 732, 68, radius: 30), 0xF1F4FA)
    fill(box(446, 300, 132, 30, radius: 14), 0xAEB9CE)

    // Pochylone są punkty, a nie cały rysunek, żeby końce linii zostały okrągłe.
    func line(_ points: [(CGFloat, CGFloat)], width: CGFloat, _ hex: Int) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(width)
        context.setStrokeColor(color(hex))
        context.addLines(between: points.map { x, y in CGPoint(x: x + 0.2 * (y - 350), y: y) })
        context.strokePath()
    }
    line([(400, 584), (448, 584)], width: 29, 0xFF5F57)
    line([(364, 506), (448, 506)], width: 29, 0xFEBC2E)
    line([(400, 428), (448, 428)], width: 29, 0x28C840)
    line([(518, 638), (518, 411), (655, 411)], width: 67, 0xFFFFFF)
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
// Bez 16 i 32: tak małego kształtu macOS nie rozpoznaje i dokłada szarą ramkę, a z większego zmniejsza go poprawnie.
for size in [128, 256, 512] {
    for (pixels, suffix) in [(size, ""), (2 * size, "@2x")] {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(context, scale: CGFloat(pixels) / 1024)
        let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", folder.path, "-o", "Resources/AppIcon.icns"])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: folder)
exit(iconutil.terminationStatus)
