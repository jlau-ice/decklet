import AppKit

@MainActor
final class SetupWindow: NSWindow, NSWindowDelegate {
    private let accessibility = NSButton()
    private let recording = NSButton()
    private let footnote = NSTextField(wrappingLabelWithString: "")
    private var poll: Timer?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 450, height: 400),
                   styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Decklet"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        delegate = self
        let root = contentView!
        let icon = NSImageView(frame: NSRect(x: 22, y: 298, width: 72, height: 72))
        icon.image = NSApp.applicationIconImage
        root.addSubview(icon)
        label("Decklet", 102, 334, 300, 29, .systemFont(ofSize: 24, weight: .bold))
        label("鼠标停在底部 Dock 图标上，查看所有窗口。", 103, 309, 324, 21, .systemFont(ofSize: 13), .secondaryLabelColor)
        let box = NSBox(frame: NSRect(x: 28, y: 144, width: 394, height: 138))
        box.boxType = .custom
        box.cornerRadius = 16
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        root.addSubview(box)
        let separator = NSBox(frame: NSRect(x: 86, y: 212, width: 333, height: 1))
        separator.boxType = .separator
        root.addSubview(separator)
        row("cursorarrow.click.2", "辅助功能", "识别 Dock 图标，切换或关闭窗口", accessibility, 247, #selector(allowAX))
        row("rectangle.dashed.badge.record", "屏幕录制", "生成缩略图，未开启时仅显示标题", recording, 179, #selector(allowScreen))
        footnote.frame = NSRect(x: 32, y: 76, width: 386, height: 51)
        footnote.font = .systemFont(ofSize: 12)
        footnote.textColor = .secondaryLabelColor
        root.addSubview(footnote)
        let done = NSButton(title: "完成", target: self, action: #selector(done))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        done.frame = NSRect(x: 330, y: 22, width: 97, height: 34)
        root.addSubview(done)
        label("缩略图仅保存在本机内存中", 32, 30, 260, 18, .systemFont(ofSize: 12), .tertiaryLabelColor)
        center()
    }

    private func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                       _ font: NSFont, _ color: NSColor = .labelColor) {
        let field = NSTextField(labelWithString: text)
        field.frame = NSRect(x: x, y: y, width: w, height: h)
        field.font = font
        field.textColor = color
        contentView!.addSubview(field)
    }

    private func row(_ symbol: String, _ title: String, _ detail: String, _ button: NSButton,
                     _ y: CGFloat, _ action: Selector) {
        let image = NSImageView(frame: NSRect(x: 44, y: y-13, width: 27, height: 27))
        image.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        image.symbolConfiguration = .init(pointSize: 19, weight: .medium)
        image.contentTintColor = .controlAccentColor
        contentView!.addSubview(image)
        label(title, 86, y+1, 194, 21, .systemFont(ofSize: 14, weight: .semibold))
        label(detail, 86, y-20, 220, 18, .systemFont(ofSize: 12), .secondaryLabelColor)
        button.frame = NSRect(x: 309, y: y-16, width: 102, height: 32)
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        contentView!.addSubview(button)
    }

    func present() {
        refresh()
        poll?.invalidate()
        poll = Timer.scheduledTimer(timeInterval: 1.5, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) { poll?.invalidate(); poll = nil }
    @objc private func done() { close() }

    @objc private func refresh() {
        let ax = AXIsProcessTrusted()
        let screen = CGPreflightScreenCaptureAccess()
        for (button, granted) in [(accessibility, ax), (recording, screen)] {
            button.title = granted ? "已开启" : "去开启"
            button.isEnabled = !granted
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.ethanbills.DockDoor").isEmpty == false {
            footnote.stringValue = "检测到 DockDoor 正在运行。建议先暂停它的 Dock 预览，避免出现两个预览面板。"
        } else if ax && screen {
            footnote.stringValue = "点击缩略图切换窗口，点击左上角的 × 关闭该窗口。可从菜单栏图标暂停或退出 Decklet。"
        } else {
            footnote.stringValue = "在「系统设置 → 隐私与安全性」里允许 Decklet。若已开启但状态未更新，请从菜单栏退出并重新打开 Decklet。"
        }
    }
    @objc private func allowAX() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        openSettings("Privacy_Accessibility")
    }
    @objc private func allowScreen() {
        if !CGRequestScreenCaptureAccess() { openSettings("Privacy_ScreenCapture") }
        refresh()
    }
    private func openSettings(_ section: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(section)") {
            NSWorkspace.shared.open(url)
        }
    }
}
