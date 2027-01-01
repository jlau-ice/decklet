import AppKit

@MainActor
final class HoverController {
    private let panel = PreviewPanel()
    private let history = ThumbnailHistory()
    private lazy var minimize = MinimizeCapture(history: history)
    private var shortcutMonitor: Any?
    private var restoredPreview: Task<Void, Never>?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var timer: Timer?
    private var probe: Task<Void, Never>?
    private var listing: Task<Void, Never>?
    private var images: Task<Void, Never>?
    private var candidate: DockItem?
    private var active: DockItem?
    private var current: [WindowRef] = []
    private var entered: TimeInterval = 0
    private var lastInside: TimeInterval = 0
    private var lastMove: TimeInterval = 0
    private var lastPoint = CGPoint.zero
    private var busy = false
    private var enabled = false
    private var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init() {
        panel.onAction = { [weak self] action, ref in self?.perform(action, ref) }
        NotificationCenter.default.addObserver(self, selector: #selector(reset),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(reset),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.screensDidSleepNotification] {
            workspace.addObserver(self, selector: #selector(clearPreviews), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(appExited(_:)),
                              name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        if !value {
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
            shortcutMonitor = nil
            globalMonitor = nil
            localMonitor = nil
            clearPreviews()
            return
        }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                          .leftMouseDragged, .rightMouseDragged]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            if event.type == .leftMouseDown, let point = event.cgEvent?.location, AXIsProcessTrusted() {
                self?.minimize.mouseDown(at: point)
            }
            self?.handle(event)
        }
        // Observe the standard Command-M gesture without reading text,
        // registering a hot key or intercepting the app's command.
        shortcutMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 46, !event.isARepeat,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
                  AXIsProcessTrusted() else { return }
            self?.minimize.handle(.shortcut)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    @objc private func clearPreviews() {
        reset()
        restoredPreview?.cancel()
        restoredPreview = nil
        minimize.cancel()
        history.clear()
    }

    @objc private func appExited(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        history.remove(pid: app.processIdentifier)
        if app == active?.app || app == candidate?.app ||
           current.contains(where: { $0.key.pid == app.processIdentifier }) { reset() }
    }

    private func handle(_ event: NSEvent) {
        if event.window === panel { return }
        guard event.type == .mouseMoved, NSEvent.pressedMouseButtons == 0 else {
            if timer != nil { reset() }
            return
        }
        guard timer == nil, !busy, let screen = screenAtPointer(),
              NSEvent.mouseLocation.y - screen.frame.minY < 190,
              AXIsProcessTrusted() else { return }
        let now = clock
        lastMove = now
        lastInside = now
        let t = Timer(timeInterval: 0.04, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.006
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func screenAtPointer() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) }
    }

    @objc private func tick() {
        let now = clock
        let point = NSEvent.mouseLocation
        if point != lastPoint { lastPoint = point; lastMove = now }
        if panel.isVisible, let active,
           panel.frame.contains(point) || Self.inGap(point, icon: active.frame, panel: panel.frame) {
            lastInside = now
            candidate = nil
            cancelProbe()
            return
        }
        guard let screen = screenAtPointer(), point.y - screen.frame.minY < 190,
              let top = NSScreen.screens.first?.frame.maxY else {
            candidate = nil
            cancelProbe()
            if now - lastInside > 0.16 { reset() }
            return
        }
        if panel.isVisible, let active, active.frame.contains(point), now - lastMove > 0.3 {
            lastInside = now
            return
        }
        if !panel.isVisible, now - lastMove > 0.8, listing == nil { reset(); return }
        guard probe == nil, !busy else { return }
        probe = Task {
            let item = await Task.detached(priority: .userInitiated) { DockItem.at(point, top: top) }.value
            guard !Task.isCancelled else { return }
            probe = nil
            let latest = NSEvent.mouseLocation
            if let item, !item.frame.insetBy(dx: -3, dy: -3).contains(latest) { return }
            if panel.isVisible && panel.frame.contains(latest) { return }
            observe(item)
        }
    }

    // A short bridge protects diagonal travel from the Dock into the cards.
    static func inGap(_ point: CGPoint, icon: CGRect, panel: CGRect) -> Bool {
        point.y >= icon.maxY - 2 && point.y < panel.minY &&
            point.x >= min(icon.minX, panel.minX) && point.x <= max(icon.maxX, panel.maxX)
    }

    private func observe(_ item: DockItem?) {
        let now = clock
        guard let item else {
            candidate = nil
            if now - lastInside > 0.17, active != nil { reset() }
            return
        }
        lastInside = now
        if active?.app == item.app && active?.frame.intersects(item.frame) == true {
            candidate = nil
            return
        }
        if candidate?.app != item.app || candidate?.frame.intersects(item.frame) != true { entered = now }
        candidate = item
        guard now - entered >= (panel.isVisible ? 0.12 : 0.18) else { return }
        candidate = nil
        active = item
        // Never leave another application's actionable cards under this icon.
        panel.dismiss()
        current = []
        images?.cancel()
        showWindows(item)
    }

    private func showWindows(_ item: DockItem, refresh: Bool = false) {
        listing?.cancel()
        listing = Task {
            let refs = await Task.detached(priority: .userInitiated) {
                WindowAccess.windows(for: item.app, appName: item.name)
            }.value
            guard !Task.isCancelled else { return }
            listing = nil
            let point = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(item.frame.center) }),
                  !refs.isEmpty, !item.app.isTerminated,
                  item.frame.insetBy(dx: -4, dy: -4).contains(point) ||
                    (refresh && (panel.frame.insetBy(dx: -6, dy: -12).contains(point))) else {
                reset()
                return
            }
            let tallest = refs.compactMap(\.size).max { $0.height / $0.width < $1.height / $1.width }
            let labelWidth = (item.name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14)]).width
            let layout = PreviewLayout(count: refs.count, icon: item.frame, screen: screen.frame,
                                       visible: screen.visibleFrame, windowSize: tallest, dockLabelWidth: labelWidth)
            let canCapture = CGPreflightScreenCaptureAccess()
            panel.show(refs, icon: item.app.icon, layout: layout, preserving: refresh && canCapture)
            lastInside = clock
            current = refs
            images?.cancel()
            guard canCapture else { history.clear(); return }
            var requested: [WindowKey] = []
            for ref in refs {
                if ref.minimized, let cached = history.lastValid(for: ref) {
                    panel.display(cached, for: ref.key, cached: true)
                } else {
                    if !ref.minimized { history.didRestore(ref.key) }
                    requested.append(ref.key)
                }
            }
            guard !requested.isEmpty else { return }
            images = Task { [panel, history] in
                await Thumbnails.load(keys: requested) { key, image, onScreen in
                    guard !Task.isCancelled, let ref = refs.first(where: { $0.key == key }),
                          let preview = history.preview(image, for: ref, onScreen: onScreen) else { return }
                    panel.display(preview.image, for: key, cached: preview.cached)
                }
            }
        }
    }

    private func perform(_ action: WindowAction, _ ref: WindowRef) {
        guard !busy, let item = active,
              current.contains(where: { $0.key == ref.key && CFEqual($0.element, ref.element) }) else { return }
        restoredPreview?.cancel()
        if action == .focus { reset() }
        busy = true
        cancelProbe()
        Task {
            let ok = await Task.detached(priority: .userInitiated) {
                WindowAccess.perform(action, on: ref, for: item.app)
            }.value
            if !ok { NSSound.beep() }
            if action == .focus && ok {
                try? await Task.sleep(nanoseconds: 110_000_000)
                await Task.detached(priority: .userInitiated) { WindowAccess.confirmFocus(ref, for: item.app) }.value
                if enabled && ref.minimized { rememberRestoredWindow(ref, app: item.app) }
            } else if action == .close {
                if ok { history.discard(ref.key) }
                try? await Task.sleep(nanoseconds: 190_000_000)
                if active?.app == item.app, panel.isVisible { showWindows(item, refresh: true) }
            }
            busy = false
        }
    }

    // A first hover may have found an already blank minimized window. Give
    // the exact window the user chose time to finish its restore animation.
    private func rememberRestoredWindow(_ ref: WindowRef, app: NSRunningApplication) {
        restoredPreview = Task { [history] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, !app.isTerminated,
                  app.isActive || NSRunningApplication(processIdentifier: ref.key.pid)?.isActive == true else { return }
            let restored = await Task.detached(priority: .utility) {
                WindowAccess.isRestored(ref, for: app)
            }.value
            guard restored, !Task.isCancelled else { return }
            history.didRestore(ref.key)
            var live = ref
            live.minimized = false
            await Thumbnails.load(keys: [ref.key]) { _, image, onScreen in
                guard !Task.isCancelled, onScreen else { return }
                _ = history.preview(image, for: live, onScreen: true)
            }
        }
    }

    private func cancelProbe() {
        probe?.cancel()
        probe = nil
    }

    @objc private func reset() {
        timer?.invalidate()
        timer = nil
        cancelProbe()
        listing?.cancel()
        listing = nil
        images?.cancel()
        images = nil
        current = []
        candidate = nil
        active = nil
        if panel.isVisible { panel.dismiss() }
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
