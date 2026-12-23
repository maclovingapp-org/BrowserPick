import AppKit
import MaclovingKit

/// A standard main menu. Even as a menu bar agent BrowserPick needs one: key equivalents such as
/// ⌘C/⌘V in text fields are dispatched through it, and it is visible whenever the Dock icon is on.
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "About BrowserPick"), action: #selector(MenuActions.showAbout(_:)), keyEquivalent: "")
            .target = MenuActions.shared
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(MenuActions.showSettings(_:)), keyEquivalent: ",")
            .target = MenuActions.shared
        appMenu.addItem(withTitle: String(localized: "Check for Updates…"), action: #selector(MenuActions.checkForUpdates(_:)), keyEquivalent: "")
            .target = MenuActions.shared
        appMenu.addItem(.separator())
        let services = NSMenuItem(title: String(localized: "Services"), action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu()
        services.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(services)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Hide BrowserPick"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: String(localized: "Quit BrowserPick"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: String(localized: "File"))
        fileMenu.addItem(withTitle: String(localized: "Open Copied Link…"), action: #selector(MenuActions.openClipboard(_:)), keyEquivalent: "V")
            .target = MenuActions.shared
        fileMenu.addItem(withTitle: String(localized: "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: String(localized: "Edit"))
        editMenu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: String(localized: "Help"))
        helpMenu.addItem(withTitle: String(localized: "Welcome to BrowserPick"), action: #selector(MenuActions.showWelcome(_:)), keyEquivalent: "")
            .target = MenuActions.shared
        helpItem.submenu = helpMenu
        main.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        return main
    }
}

final class MenuActions: NSObject {
    static let shared = MenuActions()

    @objc func showAbout(_ sender: Any?) { MaclovingAbout.show() }
    @objc func showSettings(_ sender: Any?) { AppModel.shared.windows.showSettings() }
    @objc func showWelcome(_ sender: Any?) { AppModel.shared.windows.showOnboarding() }
    @objc func checkForUpdates(_ sender: Any?) { AppModel.shared.updater.checkForUpdates() }
    @objc func openClipboard(_ sender: Any?) {
        AppModel.shared.router.showChooser(for: DropSupport.urls(from: .general))
    }
}
