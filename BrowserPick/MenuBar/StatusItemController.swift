import AppKit
import SwiftUI

/// The menu bar icon. An `NSStatusItem` (rather than SwiftUI's `MenuBarExtra`) so that links can be
/// dropped on the icon and so its template image can reflect normal / paused / attention states.
final class StatusItemController: NSObject, NSPopoverDelegate {
    private unowned let app: AppModel
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var dropView: StatusDropView?

    init(app: AppModel) {
        self.app = app
        super.init()
        HUD.shared.anchorProvider = { [weak self] in
            guard let button = self?.statusItem?.button, let window = button.window, self?.statusItem?.isVisible == true else { return nil }
            return window.convertToScreen(button.convert(button.bounds, to: nil))
        }
        observeState()
    }

    // MARK: - Visibility & activation policy

    private func observeState() {
        withObservationTracking {
            _ = app.settings.showMenuBarIcon
            _ = app.settings.showDockIcon
            _ = app.settings.routingMode
            _ = app.settings.pausedUntil
            _ = app.defaultBrowser.isDefault
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.update()
                    self?.observeState()
                }
            }
        }
    }

    func update() {
        if app.settings.showMenuBarIcon {
            let item = statusItem ?? makeStatusItem()
            item.isVisible = true
            item.button?.image = MenuBarIcon.image(for: iconState)
            item.button?.setAccessibilityLabel(accessibilityLabel)
            item.button?.toolTip = accessibilityLabel
        } else if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
            dropView = nil
        }
        applyActivationPolicy()
    }

    /// Menu bar agent by default; a regular app while the user wants a Dock icon.
    func applyActivationPolicy() {
        let wanted: NSApplication.ActivationPolicy = app.settings.showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != wanted {
            NSApp.setActivationPolicy(wanted)
        }
    }

    private var iconState: MenuBarIcon.State {
        if !app.defaultBrowser.isDefault { return .attention }
        if app.settings.effectiveMode == .paused { return .paused }
        return .normal
    }

    private var accessibilityLabel: String {
        switch iconState {
        case .normal: String(localized: "BrowserPick")
        case .paused: String(localized: "BrowserPick — paused")
        case .attention: String(localized: "BrowserPick — not the default browser")
        }
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "BrowserPickStatusItem"
        item.behavior = []
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            let drop = StatusDropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.onDrop = { [weak self] urls in self?.app.router.handleDropped(urls) }
            button.addSubview(drop)
            dropView = drop
        }
        statusItem = item
        return item
    }

    // MARK: - Popover

    @objc private func togglePopover(_ sender: Any?) {
        if let popover, popover.isShown {
            popover.performClose(sender)
            return
        }
        showPopover()
    }

    func showPopover() {
        guard let button = statusItem?.button else {
            app.windows.showSettings()
            return
        }
        app.defaultBrowser.refresh()
        app.history.loadIfNeeded()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = self
        let controller = NSHostingController(rootView: MenuBarView(app: app) { [weak popover] in popover?.performClose(nil) })
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        self.popover = popover
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        // Release the SwiftUI hierarchy; the popover is rebuilt on demand.
        popover?.contentViewController = nil
        popover = nil
    }
}

/// Transparent overlay on the status button that accepts dropped links without intercepting clicks.
final class StatusDropView: NSView {
    var onDrop: (([URL]) -> Void)?
    private var highlighted = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes(DropSupport.pasteboardTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Clicks fall through to the status bar button underneath. Drag destinations are resolved
    /// from registered dragged types, not `hitTest`, so drops still arrive here.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !DropSupport.urls(from: sender.draggingPasteboard).isEmpty else { return [] }
        highlighted = true
        return .link
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        highlighted = false
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        highlighted = false
        let urls = DropSupport.urls(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard highlighted else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 5, yRadius: 5).fill()
    }
}
