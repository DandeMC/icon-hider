import AppKit

/// Schwarz-weiße Pfeile für die Menüleiste. Alle Bilder sind Template-Bilder:
/// macOS färbt sie selbst schwarz oder weiß, passend zur hellen oder dunklen Leiste.
enum ArrowStyle: String, CaseIterable, Identifiable, Sendable {
    case chevron
    case edge
    case circle
    case circleFilled

    static let standard: ArrowStyle = .chevron

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chevron: return "Pfeil"
        case .edge: return "Pfeil mit Kante"
        case .circle: return "Kreis"
        case .circleFilled: return "Kreis gefüllt"
        }
    }

    /// `collapsed`: Icons sind versteckt, der Pfeil zeigt nach links („aufklappen“).
    /// Ausgeklappt zeigt er nach rechts („wieder einklappen“).
    func image(collapsed: Bool) -> NSImage {
        let pointsLeft = collapsed
        let image: NSImage
        switch self {
        case .chevron:
            image = Self.drawnChevron(pointsLeft: pointsLeft, withEdge: false)
        case .edge:
            image = Self.drawnChevron(pointsLeft: pointsLeft, withEdge: true)
        case .circle:
            image = Self.symbol(pointsLeft ? "chevron.left.circle" : "chevron.right.circle")
        case .circleFilled:
            image = Self.symbol(pointsLeft ? "chevron.left.circle.fill" : "chevron.right.circle.fill")
        }
        image.isTemplate = true
        image.accessibilityDescription = collapsed
            ? "Icons versteckt – klicken zum Zeigen"
            : "Icons sichtbar – klicken zum Verstecken"
        return image
    }

    /// Im Präsentationsmodus: der Pfeil „versteckt“ mit einem kleinen Punkt oben rechts.
    func presentationImage() -> NSImage {
        let base = image(collapsed: true)
        let size = NSSize(width: base.size.width + 5, height: base.size.height)
        let result = NSImage(size: size, flipped: false) { rect in
            base.draw(in: NSRect(origin: .zero, size: base.size))
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.maxX - 5, y: rect.maxY - 7, width: 5, height: 5)).fill()
            return true
        }
        result.isTemplate = true
        result.accessibilityDescription = "Präsentationsmodus – alle fremden Icons versteckt"
        return result
    }

    private static func symbol(_ name: String) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) ?? NSImage()
    }

    /// Ein schlanker Pfeil mit runden Enden. Als Vektor gezeichnet, also auf
    /// jedem Bildschirm scharf. Mit Kante: eine feine senkrechte Linie rechts,
    /// hinter der die Icons „verschwinden“.
    private static func drawnChevron(pointsLeft: Bool, withEdge: Bool) -> NSImage {
        let size = NSSize(width: withEdge ? 20 : 14, height: 18)
        return NSImage(size: size, flipped: false) { rect in
            NSColor.black.set()
            let height: CGFloat = 10
            let depth: CGFloat = 5
            let centerX: CGFloat = withEdge ? 7 : rect.midX
            let tipX = pointsLeft ? centerX - depth / 2 : centerX + depth / 2
            let tailX = pointsLeft ? centerX + depth / 2 : centerX - depth / 2

            let chevron = NSBezierPath()
            chevron.move(to: NSPoint(x: tailX, y: rect.midY + height / 2))
            chevron.line(to: NSPoint(x: tipX, y: rect.midY))
            chevron.line(to: NSPoint(x: tailX, y: rect.midY - height / 2))
            chevron.lineWidth = 1.8
            chevron.lineCapStyle = .round
            chevron.lineJoinStyle = .round
            chevron.stroke()

            if withEdge {
                let edge = NSBezierPath()
                edge.move(to: NSPoint(x: 16, y: rect.midY + 6))
                edge.line(to: NSPoint(x: 16, y: rect.midY - 6))
                edge.lineWidth = 1.5
                edge.lineCapStyle = .round
                edge.stroke()
            }
            return true
        }
    }
}
