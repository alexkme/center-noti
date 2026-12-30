import AppKit

@MainActor
enum CenterNotiEntry {
    // Keep a static strong reference because NSApplication.delegate is weak.
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}

CenterNotiEntry.main()
