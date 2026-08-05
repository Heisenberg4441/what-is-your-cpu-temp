// Генератор иконки: swift packaging/MakeIcon.swift packaging/AppIcon.icns
//
// Результат коммитится в репозиторий, так что при обычной сборке это не запускается.
import AppKit

let canvas: CGFloat = 1024
// Иконки macOS не занимают весь квадрат — по краям остаются поля.
let inset = canvas * 0.09
let plate = NSRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)

let icon = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { _ in
    let shape = NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.225, yRadius: plate.width * 0.225)
    NSGradient(colors: [NSColor(srgbRed: 0.16, green: 0.18, blue: 0.24, alpha: 1),
                        NSColor(srgbRed: 0.33, green: 0.36, blue: 0.44, alpha: 1)])?
        .draw(in: shape, angle: -90)

    let configuration = NSImage.SymbolConfiguration(pointSize: canvas * 0.46, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    guard let symbol = NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)?
        .withSymbolConfiguration(configuration) else { return true }

    let size = symbol.size
    symbol.draw(in: NSRect(x: (canvas - size.width) / 2,
                           y: (canvas - size.height) / 2,
                           width: size.width, height: size.height))
    return true
}

let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.icns"
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let target = NSImage(size: NSSize(width: pixels, height: pixels))
        target.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        target.unlockFocus()

        guard let tiff = target.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { continue }

        let suffix = scale == 1 ? "" : "@2x"
        try png.write(to: iconset.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(iconutil.terminationStatus == 0 ? "Готово: \(output)" : "iconutil не справился")
