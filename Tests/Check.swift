import AppKit
import ScreenCaptureKit

@main
struct Check {
    @MainActor static func main() {
        let _ = NSApplication.shared
        precondition(WindowAccess.available)
        verifyLayout()
        print("PASS  placement, grid, edge clamping, safe pointer path")
        if CommandLine.arguments.contains("--desktop") {
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor in
                await testWindows()
                NSApp.stop(nil)
                NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero,
                    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false)
            }
            NSApp.run()
        }
    }

    @MainActor static func verifyLayout() {
        let desktop = CGRect(x: 0, y: 0, width: 1536, height: 1024)
        let item = CGRect(x: 600, y: 0, width: 48, height: 48)
        for size in [CGSize(width: 852, height: 584), CGSize(width: 1920, height: 1080),
                     CGSize(width: 420, height: 760), CGSize(width: 1300, height: 400)] {
            let solo = PreviewLayout(count: 1, icon: item, screen: desktop, visible: desktop, windowSize: size)
            precondition(solo.frame.width <= 228 && solo.frame.height <= 179)
            if size.height > size.width { precondition(solo.frame.width < 145) }
            if size.width == 852 { precondition(solo.card.width == 210 && solo.card.height == 167) }
        }
        for origin in [CGPoint.zero, CGPoint(x: -1440, y: 330), CGPoint(x: 1984, y: 36)] {
            let screen = CGRect(origin: origin, size: CGSize(width: 1440, height: 900))
            let visible = screen.insetBy(dx: 0, dy: 60)
            for dx: CGFloat in [0, 680, 1380] {
                let icon = CGRect(x: origin.x+dx, y: origin.y+4, width: 60, height: 56)
                precondition(DockItem.flip(DockItem.flip(icon, top: 1116), top: 1116) == icon)
                for n in [1, 2, 5, 9, 16, 31] {
                    let layout = PreviewLayout(count: n, icon: icon, screen: screen, visible: visible)
                    precondition(visible.contains(layout.frame))
                    precondition(layout.frame.minY - icon.maxY >= 32)
                    precondition(HoverController.inGap(CGPoint(x: icon.midX, y: icon.maxY+4),
                                                       icon: icon, panel: layout.frame))
                    precondition(!HoverController.inGap(CGPoint(x: icon.midX, y: icon.minY),
                                                        icon: icon, panel: layout.frame))
                    for i in 0..<n {
                        precondition(layout.rect(i).maxX + 2 * PreviewLayout.padding <= layout.frame.width)
                        if i > 0 { precondition(!layout.rect(i-1).intersects(layout.rect(i))) }
                    }
                }
            }
        }
    }

    @MainActor static func testWindows() async {
        guard let screen = NSScreen.main else { fatalError("A desktop session is required") }
        let p = screen.visibleFrame.origin
        let pid = getpid()
        let pair = [NSColor.systemBlue, NSColor.systemOrange].enumerated().map { index, color in
            let frame = NSRect(x: p.x+32+CGFloat(index*240), y: p.y+320, width: 224, height: 128)
            let w = NSWindow(contentRect: frame, styleMask: [.titled,.closable,.miniaturizable,.resizable],
                             backing: .buffered, defer: false)
            w.tabbingMode = .disallowed
            w.title = "Decklet · 同名测试"
            w.isReleasedWhenClosed = false
            w.backgroundColor = color
            w.orderFrontRegardless()
            return w
        }
        let keys = pair.map { WindowKey(pid: pid, number: CGWindowID($0.windowNumber)) }
        precondition(keys[0] != keys[1])
        defer { pair.forEach { $0.close() } }
        try? await Task.sleep(nanoseconds: 300_000_000)
        let refs = WindowAccess.windows(pid: pid, appName: "测试")
        let mapped = keys.compactMap { key in refs.first(where: { $0.key == key }) }
        precondition(mapped.count == 2 && mapped[0].title == mapped[1].title)
        print("PASS  AX lists both independent same-title test windows")
        let panel = PreviewPanel()
        let icon = CGRect(x: screen.frame.midX - 30, y: screen.frame.minY, width: 60, height: 60)
        let layout = PreviewLayout(count: 2, icon: icon, screen: screen.frame, visible: screen.visibleFrame)
        panel.show(mapped, icon: NSApp.applicationIconImage, layout: layout)
        var received = Set<WindowKey>()
        if CGPreflightScreenCaptureAccess() {
            await Thumbnails.load(keys: keys) { key, image in
                precondition(keys.contains(key) && image.width > 48 && image.height > 48)
                var pixel = [UInt8](repeating: 0, count: 4)
                pixel.withUnsafeMutableBytes { bytes in
                    let c = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                     bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.interpolationQuality = .medium
                    c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                }
                if key == keys[0] { precondition(pixel[2] > pixel[0]) }
                else { precondition(pixel[0] > pixel[2]) }
                received.insert(key)
                panel.display(image, for: key)
            }
            precondition(received.count == 2, "Not all fixture thumbnails arrived")
            print("PASS  two real ScreenCaptureKit thumbnails with verified color and process/window IDs")
        } else { print("SKIP  ScreenCaptureKit needs permission") }
        try? await Task.sleep(nanoseconds: 120_000_000)
        let view = panel.scroll.documentView!
        var calls: [(WindowAction,WindowKey)] = []
        panel.onAction = { calls.append(($0, $1.key)) }
        func click(_ x: CGFloat, _ y: CGFloat, index: Int, drag: CGFloat = 0, hover: Bool = true) {
            let rect = layout.rect(index)
            let local = CGPoint(x: rect.minX+x, y: rect.minY+y)
            let point = view.convert(local, to: nil)
            if hover {
                let move = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
                view.subviews[index].mouseMoved(with: move)
            }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: point.x+(type == .leftMouseUp ? drag : 0), y: point.y),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                panel.sendEvent(event)
            }
        }
        click(14, 14, index: 0, hover: false)
        precondition(calls.isEmpty, "An invisible button must not close a window")
        click(100, 80, index: 0)
        click(14, 14, index: 1)
        click(14, 14, index: 0, drag: 75)
        precondition(calls.count == 2 && calls[0].0 == .focus && calls[0].1 == keys[0] &&
                     calls[1].0 == .close && calls[1].1 == keys[1], "Card hit testing mismatch")
        precondition(!panel.isKeyWindow && !panel.canBecomeKey)
        print("PASS  simulated AppKit mouse events, same title, focus A / close B / cancel drag")
        panel.dismiss()
        // Establish a deterministic starting window. An accessory test runner
        // launched from a shell may otherwise remain in the background.
        NSApp.activate()
        pair[1].makeKeyAndOrderFront(nil)
        for _ in 0..<20 where !NSApp.isActive || !pair[1].isKeyWindow {
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        precondition(pair[1].orderedIndex < pair[0].orderedIndex)
        let a = mapped[0], b = mapped[1]
        precondition(a.key.pid == getpid() && b.key.pid == getpid())
        // Same-process AX calls run NSWindow methods synchronously.
        let wrong = WindowRef(key: a.key, element: b.element, title: a.title, minimized: false, closable: true)
        precondition(!WindowAccess.perform(.close, on: wrong))
        precondition(WindowAccess.perform(.focus, on: a))
        try? await Task.sleep(nanoseconds: 110_000_000)
        WindowAccess.confirmFocus(a)
        try? await Task.sleep(nanoseconds: 200_000_000)
        precondition(pair[0].orderedIndex < pair[1].orderedIndex && (!NSApp.isActive || pair[0].isKeyWindow))
        print("PASS  actual AX focus, first window in front")
        precondition(WindowAccess.perform(.close, on: b))
        try? await Task.sleep(nanoseconds: 180_000_000)
        precondition(pair[0].isVisible && !pair[1].isVisible)
        print("PASS  actual AX close of second window only, stale identity refused")
    }
}
