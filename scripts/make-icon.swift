// Zeichnet die Ebenen des App-Symbols für Icon Composer (Resources/AppIcon.icon).
//
//   swift scripts/make-icon.swift            Ebenen neu zeichnen
//   swift scripts/make-icon.swift preview X  zusätzlich eine flache Vorschau nach X (PNG)
//
// Motiv: der Pfeil mit Kante aus der Menüleiste („‹|“), hinter der Kante lugt ein
// halb verdecktes App-Symbol hervor – ein Icon, das sich versteckt. Die Ebenen sind
// weiß auf transparentem Grund; Farbe, Glas und Schatten setzt macOS nach icon.json.
import AppKit

let canvas: CGFloat = 1024
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let assets = root.appendingPathComponent("Resources/AppIcon.icon/Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

// Alles leicht nach links, damit die Gruppe als Ganzes mittig sitzt.
let shiftX: CGFloat = -22

/// Das Icon hinter der Kante: ein abgerundetes Quadrat.
func drawHiddenIcon(_ rect: CGRect) {
    let size: CGFloat = 330
    let square = CGRect(x: 676 + shiftX - size / 2, y: rect.midY - size / 2, width: size, height: size)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: square, xRadius: 86, yRadius: 86).fill()
}

/// Vorne: der Pfeil „‹“ und die Kante „|“, mit runden Enden.
func drawArrowAndEdge(_ rect: CGRect) {
    NSColor.white.setStroke()
    let chevron = NSBezierPath()
    let centerX: CGFloat = 340 + shiftX
    let height: CGFloat = 370
    let depth: CGFloat = 190
    chevron.move(to: NSPoint(x: centerX + depth / 2, y: rect.midY + height / 2))
    chevron.line(to: NSPoint(x: centerX - depth / 2, y: rect.midY))
    chevron.line(to: NSPoint(x: centerX + depth / 2, y: rect.midY - height / 2))
    chevron.lineWidth = 104
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    chevron.stroke()

    let edge = NSBezierPath()
    let edgeX: CGFloat = 552 + shiftX
    edge.move(to: NSPoint(x: edgeX, y: rect.midY + 250))
    edge.line(to: NSPoint(x: edgeX, y: rect.midY - 250))
    edge.lineWidth = 82
    edge.lineCapStyle = .round
    edge.stroke()
}

func render(_ draw: (CGRect) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(CGRect(x: 0, y: 0, width: canvas, height: canvas))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func save(_ rep: NSBitmapImageRep, _ name: String) throws {
    try rep.representation(using: .png, properties: [:])!.write(to: assets.appendingPathComponent(name))
}

try save(render(drawHiddenIcon), "hidden-icon.png")
try save(render(drawArrowAndEdge), "arrow-edge.png")
print("Ebenen geschrieben nach \(assets.path)")

// Flache Vorschau (ohne Glas): Squircle mit Verlauf, dahinter das Icon halb transparent.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "preview" {
    let preview = render { rect in
        let body = rect.insetBy(dx: 100, dy: 100)
        let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(srgbRed: 0.42, green: 0.47, blue: 1.0, alpha: 1),
                   ending: NSColor(srgbRed: 0.24, green: 0.22, blue: 0.86, alpha: 1))!.draw(in: shape, angle: -90)
        NSGraphicsContext.current?.saveGraphicsState()
        shape.addClip()
        NSGraphicsContext.current?.cgContext.setAlpha(0.5)
        drawHiddenIcon(rect)
        NSGraphicsContext.current?.cgContext.setAlpha(1)
        drawArrowAndEdge(rect)
        NSGraphicsContext.current?.restoreGraphicsState()
    }
    try preview.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    print("Vorschau: \(CommandLine.arguments[2])")
}
