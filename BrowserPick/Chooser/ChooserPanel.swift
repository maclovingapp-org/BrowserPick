import AppKit
import SwiftUI

/// A borderless, non-activating floating panel. It can become key (so it receives keystrokes)
/// without activating BrowserPick, so the source app keeps its active state and the Dock never bounces.
///
/// The whole window is one `NSGlassEffectView` with a continuous corner radius, and the SwiftUI content
/// sits inside it edge to edge. Because nothing transparent surrounds the glass, the window server's
/// shadow follows the rounded shape exactly (no rectangular halo, no second outline).
final class ChooserPanel: NSPanel {
    static let cornerRadius: CGFloat = 26

    /// Returns true when the controller consumed the key event.
    var keyHandler: ((NSEvent) -> Bool)?
    var onResignKey: (() -> Void)?
    var onMove: ((NSPoint) -> Void)?

    private let glass = NSGlassEffectView()
    /// Solid surface used instead of glass when Reduce Transparency is on.
    private let solid = NSVisualEffectView()
    private var host: NSView?
    private var displayOptionsObserver: (any NSObjectProtocol)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 240),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        becomesKeyOnlyIfNeeded = false
        worksWhenModal = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Follow the user to the active Space, float over full-screen apps, stay out of ⌘` and Exposé.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        setAccessibilityRole(.popover)
        setAccessibilityLabel(String(localized: "Choose a browser"))

        glass.cornerRadius = Self.cornerRadius
        glass.style = .regular
        glass.autoresizingMask = [.width, .height]
        solid.material = .windowBackground
        solid.blendingMode = .behindWindow
        solid.state = .active
        solid.maskImage = Self.roundedMask(radius: Self.cornerRadius)
        solid.autoresizingMask = [.width, .height]
        super.contentView = glass
        displayOptionsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applySurface() }
        }
    }

    /// The SwiftUI host. It lives inside the glass so text and symbols get glass-aware vibrancy.
    var hostView: NSView? {
        get { host }
        set {
            host = newValue
            applySurface()
        }
    }

    /// A stretchable rounded-rectangle mask, the supported way to round an `NSVisualEffectView`.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// True when the panel should be solid instead of glass (Reduce Transparency, or `-forceReduceTransparency YES`
    /// for snapshots).
    static var reducesTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            || UserDefaults.standard.bool(forKey: "forceReduceTransparency")
    }

    /// Puts the SwiftUI host on the glass, or on an opaque window-background surface under Reduce Transparency.
    private func applySurface() {
        guard let host else { return }
        let surface: NSView = Self.reducesTransparency ? solid : glass
        if surface === solid {
            glass.contentView = nil
            host.frame = solid.bounds
            host.autoresizingMask = [.width, .height]
            if host.superview !== solid { solid.addSubview(host) }
        } else {
            host.removeFromSuperview()
            host.autoresizingMask = [.width, .height]
            host.frame = glass.bounds
            glass.contentView = host
        }
        if super.contentView !== surface {
            let frame = super.contentView?.frame ?? .zero
            surface.frame = frame
            super.contentView = surface
        }
        refreshShadow()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Keys are intercepted before SwiftUI so shortcuts (1–9, Return, Space, arrows, Tab) are
    /// consistent regardless of which control has focus.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyHandler?(event) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        onMove?(frame.origin)
    }

    /// Shows the panel with a short fade. Alpha is applied by the compositor to the window and its
    /// shadow together, so the shadow is never computed from a half-drawn or scaled frame.
    func present(at frame: NSRect, animated: Bool) {
        setFrame(frame, display: true)
        alphaValue = animated ? 0 : 1
        orderFrontRegardless()
        makeKey()
        refreshShadow()
        guard animated else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    /// Resize keeping the top edge fixed, so expanding sections grow downwards.
    func resize(to size: NSSize) {
        let size = NSSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
        guard size.width > 0, size.height > 0, size != frame.size else { return }
        var newFrame = frame
        newFrame.origin.y = frame.maxY - size.height
        newFrame.origin.x = frame.midX - size.width / 2
        newFrame.size = size
        if let visible = screen?.visibleFrame {
            newFrame.origin.x = min(max(newFrame.origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            newFrame.origin.y = max(newFrame.origin.y, visible.minY + 8)
        }
        setFrame(newFrame, display: true)
        refreshShadow()
    }

    /// Recomputes the shadow now and again after the next display pass, once the glass has drawn
    /// at its new size.
    func refreshShadow() {
        invalidateShadow()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.displayIfNeeded()
                self?.invalidateShadow()
            }
        }
    }
}

/// Hosting view for the chooser. The panel follows the SwiftUI content's size, which the root view
/// reports through `onGeometryChange`.
final class ChooserHostingView<Content: View>: NSHostingView<Content> {
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
}
