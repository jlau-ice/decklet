import AppKit

@main @MainActor
final class DeckletApp: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private lazy var setup = SetupWindow()
    private let toggle = NSMenuItem(title: "暂停预览", action: #selector(togglePreview), keyEquivalent: "")
    private let hover = HoverController()
    private var paused = false

    static func main() {
        let app = NSApplication.shared
        let delegate = DeckletApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.addItem(withTitle: "Decklet", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(toggle)
        menu.addItem(withTitle: "使用说明与权限…", action: #selector(showSetup), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Decklet", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items where item.action != nil { item.target = self }
        status.menu = menu
        updateStatus()
        if !AXIsProcessTrusted() || !CGPreflightScreenCaptureAccess() { showSetup() }
    }

    private static let menuIcon: NSImage = {
        let icon = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            let front = NSBezierPath(roundedRect: NSRect(x: 1.4, y: 2.1, width: 12.5, height: 10),
                                     xRadius: 2.1, yRadius: 2.1)
            let back = NSBezierPath(roundedRect: NSRect(x: 5.1, y: 5.8, width: 12.5, height: 10),
                                    xRadius: 2.1, yRadius: 2.1)
            NSColor.black.set()
            back.lineWidth = 1.45
            back.stroke()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setBlendMode(.clear)
            front.fill()
            NSGraphicsContext.restoreGraphicsState()
            front.lineWidth = 1.45
            front.stroke()
            for x in [3.25, 5.5, 7.75] {
                NSBezierPath(ovalIn: NSRect(x: x, y: 8.5, width: 1.4, height: 1.4)).fill()
            }
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Decklet"
        return icon
    }()

    private func updateStatus() {
        hover.setEnabled(!paused)
        status.button?.image = paused ? NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "已暂停")
                                       : Self.menuIcon
        status.button?.toolTip = paused ? "Decklet · 已暂停" : "Decklet"
        toggle.title = paused ? "恢复预览" : "暂停预览"
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSetup()
        return true
    }

    @objc private func togglePreview() {
        paused.toggle()
        updateStatus()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func showSetup() { setup.present() }
}
