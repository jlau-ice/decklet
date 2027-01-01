import AppKit
import ScreenCaptureKit

@main
struct Check {
    @MainActor static func main() {
        let _ = NSApplication.shared
        precondition(WindowAccess.available)
        precondition(WindowAccess.windows(pid: -1, appName: "invalid").isEmpty)
        verifyHistory()
        verifyLayout()
        print("PASS  placement, grid, edge clamping, safe pointer path")
        if CommandLine.arguments.contains("--steam") {
            verifySteam()
        }
        if CommandLine.arguments.contains("--desktop") {
            verifyOwners()
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor in
                await testTabGroups()
                await testMinimizeCapture()
                await testWindows()
                NSApp.stop(nil)
                NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero,
                    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false)
            }
            NSApp.run()
        }
    }

    @MainActor static func verifyOwners() {
        let app = NSRunningApplication.current
        let pid = getpid()
        precondition(WindowOwners.processID(for: app) == pid)
        precondition(WindowOwners.uniqueOwner(of: app, among: [-1, 0]) == nil)
        precondition(WindowOwners.uniqueOwner(of: app, among: [-1, 0, pid, pid]) == pid)
        precondition(WindowOwners.owns(pid, app: app))
        precondition(!WindowOwners.owns(-1, app: app))
        if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            precondition(!WindowOwners.owns(pid, app: dock))
            precondition(WindowOwners.uniqueOwner(of: dock, among: [pid]) == nil)
        }
        print("PASS  PID recovery, duplicate owners, invalid and unrelated processes")
    }

    // Read-only integration check. No activation, closing, or screenshot output.
    @MainActor static func verifySteam() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.valvesoftware.steam")
        guard running.count == 1, let app = running.first, let pid = WindowOwners.processID(for: app) else {
            fatalError("Start Steam and open its main window first")
        }
        let helpers = WindowOwners.helpers(of: app, pid: pid)
        precondition(pid > 0 && !helpers.isEmpty)
        precondition(WindowOwners.uniqueOwner(of: app, among: helpers + [pid, pid]) == pid)
        let keys = WindowOwners.helperWindows(pids: Set(helpers))
        precondition(!keys.isEmpty, "No eligible Steam helper window")
        for key in keys {
            precondition(key.pid != pid && WindowOwners.owns(key.pid, app: app))
            if let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, key.number) as? [[String: Any]])?.first,
               info[kCGWindowIsOnscreen as String] as? Bool == true,
               let bounds = info[kCGWindowBounds as String] as? NSDictionary,
               let frame = CGRect(dictionaryRepresentation: bounds) {
                let yellow = CGPoint(x: frame.minX + 38, y: frame.minY + 16)
                precondition(MinimizeCapture.steamWindow(at: yellow, number: key.number) == key)
            }
            if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
                precondition(!WindowOwners.owns(key.pid, app: finder))
            }
        }
        print("PASS  verified Steam process and embedded window owners, candidate count", keys.count)
        if AXIsProcessTrusted() {
            let refs = WindowAccess.windows(for: app, appName: "Steam")
            precondition(refs.contains { keys.contains($0.key) })
            print("PASS  matched Steam AX windows to their actual owner")
        } else {
            print("SKIP  Steam AX enumeration needs accessibility permission for the test runner")
        }
    }

    @MainActor static func verifyHistory() {
        // Synthetic frames mimic a suspended Steam window and a Safari window
        // with a valid toolbar above a completely blank page.
        func frame(_ gray: CGFloat, text: Bool = false, tinted: Bool = false) -> CGImage {
            let c = CGContext(data: nil, width: 240, height: 120, bitsPerComponent: 8,
                              bytesPerRow: 960, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            if tinted {
                // Flat web view background from the minimized Clash Verge window.
                c.setFillColor(red: 46/255, green: 48/255, blue: 61/255, alpha: 1)
            } else {
                c.setFillColor(gray: gray, alpha: 1)
            }
            c.fill(CGRect(x: 0, y: 0, width: 240, height: 120))
            c.setFillColor(gray: 0.2, alpha: 1)
            if gray > 0 { c.fill(CGRect(x: 0, y: 102, width: 240, height: 18)) }
            if text {
                if tinted { c.setFillColor(gray: 0.7, alpha: 1) }
                c.fill(CGRect(x: 40, y: 40, width: 24, height: 3))
            }
            return c.makeImage()!
        }
        let black = frame(0), white = frame(1), dark = frame(0.14)
        let first = frame(1, text: true), second = frame(0.76, text: true)
        let ax = AXUIElementCreateApplication(getpid())
        func ref(_ number: CGWindowID = 1, title: String = "A", element: AXUIElement? = nil,
                 mini: Bool = true) -> WindowRef {
            WindowRef(key: WindowKey(pid: getpid(), number: number), element: element ?? ax, title: title,
                      minimized: mini, closable: false)
        }
        var time: TimeInterval = 0
        let history = ThumbnailHistory(now: { time })
        let one = ref()
        func remember(_ image: CGImage = first, _ number: CGWindowID = 1) {
            let result = history.preview(image, for: ref(number, mini: false), onScreen: true)
            precondition(result?.cached == false && result?.image === image)
        }
        precondition(history.preview(black, for: one, onScreen: false) == nil)
        remember()
        for empty in [black, white, dark, black] {
            let p = history.preview(empty, for: one, onScreen: false)
            precondition(p?.cached == true && p?.image === first)
        }
        remember(second)
        precondition(history.preview(white, for: one, onScreen: false)?.image === second)
        precondition(history.preview(black, for: ref(2), onScreen: false) == nil)
        precondition(history.preview(black, for: ref(title: "B"), onScreen: false) == nil)
        remember()
        let other = AXUIElementCreateSystemWide()
        precondition(history.preview(black, for: ref(element: other), onScreen: false) == nil)
        remember()
        let live = history.preview(white, for: ref(mini: false), onScreen: true)
        precondition(live?.cached == false && live?.image === white)
        for id in 1...13 { remember(first, CGWindowID(id)) }
        precondition(history.preview(black, for: one, onScreen: false) == nil)
        precondition(history.preview(black, for: ref(13), onScreen: false)?.cached == true)
        history.remove(pid: getpid())
        precondition(history.preview(black, for: ref(13), onScreen: false) == nil)
        history.clear()
        print("PASS  blank body fallback, newest frame, live white page, identity, eviction and cleanup")

        let tinted = frame(0, tinted: true)
        let content = frame(0, text: true, tinted: true)
        precondition(ThumbnailHistory.blankBody(tinted) && !ThumbnailHistory.blankBody(content))
        precondition(history.preview(tinted, for: one, onScreen: false) == nil)
        _ = history.preview(content, for: one, onScreen: false)
        let fallback = history.preview(tinted, for: one, onScreen: false)
        precondition(fallback?.cached == true && fallback?.image === content)
        precondition(history.lastValid(for: one) === content)
        let visible = history.preview(tinted, for: ref(mini: false), onScreen: true)
        precondition(visible?.cached == false && visible?.image === tinted)
        history.clear()
        print("PASS  tinted blank, dark content, protected previous snapshot and visible solid window")

        // Steam has a minimize frame. Safari falls back to its last live
        // preview when WebKit has already stopped drawing at minimize time.
        let steam = ref(21), safari = ref(22)
        _ = history.preview(first, for: steam, onScreen: false)
        remember(second, 22)
        precondition(history.lastValid(for: safari) === second)
        for id in 30...45 { remember(first, CGWindowID(id)) }
        history.remove(pid: -1)
        history.remove(pid: 0)
        history.remove(pid: getpid() + 1)
        precondition(history.lastValid(for: ref(45, mini: false)) === first)
        time += 86_400
        precondition(history.lastValid(for: ref(45, mini: false)) == nil)
        precondition(history.preview(black, for: steam, onScreen: false)?.image === first)
        precondition(history.preview(white, for: safari, onScreen: false)?.image === second)
        history.didRestore(steam.key)
        precondition(history.lastValid(for: steam) == nil)
        _ = history.preview(second, for: steam, onScreen: false)
        precondition(history.lastValid(for: steam) === second)
        history.discard(steam.key)
        precondition(history.lastValid(for: steam) == nil && history.lastValid(for: safari) === second)
        remember()
        history.clear()
        precondition(history.lastValid(for: one) == nil && history.lastValid(for: safari) == nil)
        print("PASS  simulated 24 hours, 16 other previews, invalid PIDs, restore, close and pause")
    }

    @MainActor static func verifyLayout() {
        for origin in [CGPoint(x: 247, y: 93), CGPoint(x: -1830, y: -144)] {
            let frame = CGRect(origin: origin, size: CGSize(width: 1673, height: 914))
            for x in [18, 38, 58] {
                let p = CGPoint(x: origin.x + CGFloat(x), y: origin.y + 16)
                precondition(MinimizeCapture.steamMinimizeButton(at: p, in: frame) == (x == 38))
            }
        }
        let desktop = CGRect(x: 0, y: 0, width: 1536, height: 1024)
        let item = CGRect(x: 600, y: 0, width: 48, height: 48)
        for size in [CGSize(width: 852, height: 584), CGSize(width: 1920, height: 1080),
                     CGSize(width: 420, height: 760), CGSize(width: 1300, height: 400)] {
            let solo = PreviewLayout(count: 1, icon: item, screen: desktop, visible: desktop, windowSize: size)
            precondition(solo.frame.width <= 228 && solo.frame.height <= 179)
            if size.height > size.width { precondition(solo.frame.width < 145) }
            if size.width == 852 { precondition(solo.card.width == 210 && solo.card.height == 167) }
        }
        // Magnification enabled, 43 pt tiles enlarged to 57, Dock depth 63.
        let largeIcon = CGRect(x: 720, y: 19, width: 57, height: 57)
        let workArea = CGRect(x: 0, y: 63, width: 1536, height: 930)
        let bubble = CGRect(x: largeIcon.midX - 45, y: 70, width: 90, height: 31)
        for count in [1, 3, 11] {
            let layout = PreviewLayout(count: count, icon: largeIcon, screen: desktop, visible: workArea)
            precondition(layout.frame.minY == 68 && layout.frame.contains(bubble))
        }
        let portrait = PreviewLayout(count: 1, icon: largeIcon, screen: desktop, visible: workArea,
                                     windowSize: CGSize(width: 420, height: 760), dockLabelWidth: 155)
        precondition(portrait.frame.width >= 191)
        for origin in [CGPoint.zero, CGPoint(x: -1440, y: 330), CGPoint(x: 1984, y: 36)] {
            let screen = CGRect(origin: origin, size: CGSize(width: 1440, height: 900))
            let visible = screen.insetBy(dx: 0, dy: 60)
            for dx: CGFloat in [0, 680, 1380] {
                let icon = CGRect(x: origin.x+dx, y: origin.y+4, width: 60, height: 56)
                precondition(DockItem.flip(DockItem.flip(icon, top: 1116), top: 1116) == icon)
                for n in [1, 2, 5, 9, 16, 31] {
                    let layout = PreviewLayout(count: n, icon: icon, screen: screen, visible: visible)
                    precondition(visible.contains(layout.frame))
                    precondition(layout.frame.minY == visible.minY + 3)
                    precondition(HoverController.inGap(CGPoint(x: icon.midX, y: icon.maxY+1),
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

    @MainActor static func testTabGroups() async {
        guard let origin = NSScreen.main?.visibleFrame.origin else { fatalError("No screen") }
        let items = (0..<4).map { _ in
            let w = NSWindow(contentRect: NSRect(x: origin.x + 60, y: origin.y + 80, width: 400, height: 230),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Decklet · 分组测试"
            w.tabbingMode = .disallowed
            w.isReleasedWhenClosed = false
            w.orderFrontRegardless()
            w.tabbingMode = .automatic
            return w
        }
        defer { items.forEach { $0.close() } }
        let ids = items.map { CGWindowID($0.windowNumber) }
        func check(_ expected: [Int], minimized: Bool = false) async {
            try? await Task.sleep(nanoseconds: 450_000_000)
            let refs = WindowAccess.windows(pid: getpid(), appName: "测试").filter { ids.contains($0.key.number) }
            precondition(Set(refs.map { $0.key.number }) == Set(expected.map { ids[$0] }))
            precondition(refs.allSatisfy { $0.minimized == minimized })
        }
        await check([0,1,2,3])
        items[0].addTabbedWindow(items[1], ordered: .above)
        items[0].addTabbedWindow(items[2], ordered: .above)
        items[0].tabGroup?.selectedWindow = items[2]
        await check([2,3])
        items[2].miniaturize(nil)
        items[3].miniaturize(nil)
        await check([2,3], minimized: true)
        precondition(WindowAccess.inactiveTabs(in: ids) == Set([ids[0], ids[1]]))
        items[2].deminiaturize(nil)
        items[3].deminiaturize(nil)
        items[0].tabGroup?.removeWindow(items[0])
        items[0].orderFrontRegardless()
        await check([0,2,3])
        print("PASS  native tabs, same-frame independent windows, minimize, restore and detach")
    }

    @MainActor static func testMinimizeCapture() async {
        guard CGPreflightScreenCaptureAccess() else { print("SKIP  minimize capture needs screen access"); return }
        let w = NSWindow(contentRect: NSRect(x: 120, y: 100, width: 460, height: 240),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Decklet · 最小化测试"
        w.isReleasedWhenClosed = false
        w.backgroundColor = .systemBlue
        w.orderFrontRegardless()
        defer { w.close() }
        let key = WindowKey(pid: getpid(), number: CGWindowID(w.windowNumber))
        func current() -> WindowRef {
            WindowAccess.windows(pid: key.pid, appName: "测试").first { $0.key == key }!
        }
        let history = ThumbnailHistory()
        let capture = MinimizeCapture(history: history)
        defer { capture.cancel() }
        try? await Task.sleep(nanoseconds: 250_000_000)
        let ref = current()
        // A press released outside the yellow button never minimizes.
        capture.capture(key, element: ref.element)
        try? await Task.sleep(nanoseconds: 2_300_000_000)
        precondition(history.lastValid(for: ref) == nil)
        capture.capture(key, element: ref.element)
        try? await Task.sleep(nanoseconds: 180_000_000)
        capture.cancel()
        w.miniaturize(nil)
        try? await Task.sleep(nanoseconds: 850_000_000)
        precondition(current().minimized && history.lastValid(for: current()) == nil)
        w.deminiaturize(nil)
        try? await Task.sleep(nanoseconds: 750_000_000)
        // Start the same single-window capture as the gesture, with no hover.
        capture.capture(key, element: current().element)
        try? await Task.sleep(nanoseconds: 100_000_000)
        w.miniaturize(nil)
        try? await Task.sleep(nanoseconds: 1_400_000_000)
        let mini = current()
        precondition(mini.minimized)
        let snapshot = history.lastValid(for: mini)!
        await history.pruneMinimized()
        precondition(history.lastValid(for: mini) != nil)
        w.deminiaturize(nil)
        try? await Task.sleep(nanoseconds: 750_000_000)
        await history.pruneMinimized()
        precondition(history.lastValid(for: mini) == nil)
        print("PASS  no-hover minimize capture, cancelled press, pause during capture and external restore")
        w.miniaturize(nil)
        try? await Task.sleep(nanoseconds: 750_000_000)
        let closing = current()
        precondition(closing.minimized)
        _ = history.preview(snapshot, for: closing, onScreen: false)
        precondition(history.lastValid(for: closing) != nil)
        w.close()
        try? await Task.sleep(nanoseconds: 250_000_000)
        await history.pruneMinimized()
        precondition(history.lastValid(for: closing) == nil)
        print("PASS  external close releases the minimized snapshot")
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
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        precondition(panel.level.rawValue == dockLevel + 1)
        precondition(panel.level.rawValue < Int(CGWindowLevelForKey(.mainMenuWindow)))
        print("PASS  preview above Dock and below system menus")
        var received = Set<WindowKey>()
        if CGPreflightScreenCaptureAccess() {
            await Thumbnails.load(keys: keys) { key, image, _ in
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
            let move = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            let card = view.subviews.first { $0.frame == rect }!
            if hover { card.mouseMoved(with: move) } else { card.mouseExited(with: move) }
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
        // Select the actual back window. The OS can choose either fixture
        // as the front window when it activates an accessory process.
        NSApp.activate()
        try? await Task.sleep(nanoseconds: 250_000_000)
        let back = pair[0].orderedIndex > pair[1].orderedIndex ? 0 : 1
        let front = 1 - back
        precondition(pair[front].orderedIndex < pair[back].orderedIndex)
        let a = mapped[back], b = mapped[front]
        precondition(a.key.pid == getpid() && b.key.pid == getpid())
        // Same-process AX calls run NSWindow methods synchronously.
        let wrong = WindowRef(key: a.key, element: b.element, title: a.title, minimized: false, closable: true)
        precondition(!WindowAccess.perform(.close, on: wrong))
        precondition(!WindowAccess.isRestored(wrong, for: .current))
        precondition(WindowAccess.isRestored(a, for: .current))
        if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            precondition(!WindowAccess.perform(.close, on: b, for: dock))
            precondition(pair[front].isVisible)
        }
        precondition(WindowAccess.perform(.focus, on: a, for: .current))
        try? await Task.sleep(nanoseconds: 110_000_000)
        WindowAccess.confirmFocus(a, for: .current)
        try? await Task.sleep(nanoseconds: 200_000_000)
        precondition(pair[back].orderedIndex < pair[front].orderedIndex && (!NSApp.isActive || pair[back].isKeyWindow))
        print("PASS  actual AX focus brought the back window to front")
        precondition(WindowAccess.perform(.close, on: b, for: .current))
        try? await Task.sleep(nanoseconds: 180_000_000)
        precondition(pair[back].isVisible && !pair[front].isVisible)
        print("PASS  actual AX close of nonfocused window only, stale identity refused")
    }
}
