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

    private func updateStatus() {
        hover.setEnabled(!paused)
        let symbol = paused ? "pause.circle" : "macwindow.on.rectangle"
        status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Decklet")
            ?? NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Decklet")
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
