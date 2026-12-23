import AppKit

/// Monochrome 22 pt template glyph for the menu bar: a plug above three sockets, with distinct
/// normal / paused / attention states. Drawn as vectors so it is crisp at any scale.
///
/// Coordinates are those of the 220 × 220 icon artwork (a 10× drawing with a top-left origin).
enum MenuBarIcon {
    nonisolated enum State {
        case normal
        case paused
        case attention
    }

    private static var cache: [State: NSImage] = [:]

    static func image(for state: State) -> NSImage {
        if let cached = cache[state] { return cached }
        let size = NSSize(width: 22, height: 22)
        let image = NSImage(size: size, flipped: true) { rect in
            draw(state, in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "BrowserPick"
        cache[state] = image
        return image
    }

    /// Expects a flipped (top-left origin) context.
    nonisolated static func draw(_ state: State, in rect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: rect.width / 220, y: rect.height / 220)
        NSColor.black.setStroke()
        NSColor.black.setFill()

        // A layer so overlapping parts dim as one shape.
        context.setAlpha(state == .paused ? 0.45 : 1)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        drawPlug()
        drawSockets(filledThird: state == .normal)
        context.endTransparencyLayer()
        context.setAlpha(1)

        // State marks sit in the free space left of the plug.
        switch state {
        case .normal:
            break
        case .paused:
            NSBezierPath(roundedRect: NSRect(x: 54, y: 72, width: 18, height: 56), xRadius: 8, yRadius: 8).fill()
            NSBezierPath(roundedRect: NSRect(x: 84, y: 72, width: 18, height: 56), xRadius: 8, yRadius: 8).fill()
        case .attention:
            NSBezierPath(ovalIn: NSRect(x: 52, y: 74, width: 52, height: 52)).fill()
        }
    }

    nonisolated private static func drawPlug() {
        let cable = NSBezierPath()
        cable.lineWidth = 15
        cable.lineCapStyle = .round
        cable.move(to: NSPoint(x: 60, y: 10))
        cable.curve(to: NSPoint(x: 174, y: 65), controlPoint1: NSPoint(x: 60, y: 50), controlPoint2: NSPoint(x: 174, y: 35))
        cable.stroke()

        NSBezierPath(roundedRect: NSRect(x: 152, y: 60, width: 44, height: 52), xRadius: 14, yRadius: 14).fill()

        let pin = NSBezierPath()
        pin.lineWidth = 14
        pin.lineCapStyle = .round
        pin.move(to: NSPoint(x: 174, y: 110))
        pin.line(to: NSPoint(x: 174, y: 126))
        pin.stroke()
    }

    nonisolated private static func drawSockets(filledThird: Bool) {
        for centerX in [46.0, 110.0] {
            strokedSocket(centerX: centerX)
        }
        if filledThird {
            NSBezierPath(ovalIn: NSRect(x: 148, y: 140, width: 52, height: 52)).fill()
        } else {
            strokedSocket(centerX: 174)
        }
    }

    nonisolated private static func strokedSocket(centerX: Double) {
        let socket = NSBezierPath(ovalIn: NSRect(x: centerX - 24, y: 142, width: 48, height: 48))
        socket.lineWidth = 13
        socket.stroke()
    }
}
