import AppKit

// AppKit entry point: BrowserPick is a menu bar agent whose windows are created on demand,
// so it owns its lifecycle directly rather than through SwiftUI's `App` (see docs/DECISIONS.md).
LaunchTrace.mark("main")
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
