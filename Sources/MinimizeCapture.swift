import AppKit
import OSLog

// By the end of the Dock animation a web view may already be blank. Start
// one capture on the minimize gesture, but commit only a confirmed minimize.
@MainActor
final class MinimizeCapture {
    private let history: ThumbnailHistory
    private let log = Logger(subsystem: "com.jlauice.Decklet", category: "Minimize")
    private var pending: [WindowKey: Task<Void, Never>] = [:]
    private var generation = 0

    init(history: ThumbnailHistory) { self.history = history }

    func cancel() {
        generation &+= 1
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
    }

    enum Gesture {
        case button(CGPoint, CGWindowID)
        case shortcut
    }

    func mouseDown(at point: CGPoint) {
        guard let top = NSScreen.screens.first?.frame.maxY else { return }
        let screenPoint = CGPoint(x: point.x, y: top - point.y)
        let number = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        handle(.button(point, CGWindowID(exactly: number) ?? 0))
    }

    func handle(_ gesture: Gesture) {
        let token = generation
        Task {
            let window = await Task.detached(priority: .userInitiated) {
                Self.target(gesture)
            }.value
            guard generation == token, let (key, element) = window else { return }
            capture(key, element: element)
        }
    }

    nonisolated private static func target(_ gesture: Gesture) -> (WindowKey, AXUIElement?)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.12)
        let window: AXUIElement?
        switch gesture {
        case .button(let point, let number):
            if let key = steamWindow(at: point, number: number) { return (key, nil) }
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
                  let hit else { return nil }
            AXUIElementSetMessagingTimeout(hit, 0.12)
            guard WindowAccess.attribute(hit, kAXSubroleAttribute) as? String == kAXMinimizeButtonSubrole,
                  WindowAccess.attribute(hit, kAXEnabledAttribute) as? Bool != false else { return nil }
            window = WindowAccess.child(hit, kAXWindowAttribute) ?? WindowAccess.child(hit, kAXParentAttribute)
        case .shortcut:
            guard let app = WindowAccess.child(system, kAXFocusedApplicationAttribute) else { return nil }
            AXUIElementSetMessagingTimeout(app, 0.12)
            window = WindowAccess.child(app, kAXFocusedWindowAttribute)
        }
        guard let window else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.12)
        guard let key = WindowAccess.key(of: window), key.pid > 0, key.pid != getpid(),
              WindowAccess.attribute(window, kAXRoleAttribute) as? String == kAXWindowRole,
              WindowAccess.attribute(window, kAXMinimizedAttribute) as? Bool == false else { return nil }
        return (key, window)
    }

    // Steam paints its own traffic lights. Hit testing returns the window,
    // not an AXMinimizeButton. Coordinates are in points relative to its frame.
    nonisolated static func steamMinimizeButton(at point: CGPoint, in frame: CGRect) -> Bool {
        let offset = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        return CGRect(x: 28, y: 6, width: 20, height: 20).contains(offset)
    }

    nonisolated static func steamWindow(at point: CGPoint, number: CGWindowID) -> WindowKey? {
        guard number > 0,
              let steam = NSRunningApplication.runningApplications(withBundleIdentifier: "com.valvesoftware.steam").first,
              let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String: Any]],
              let item = list.first, item[kCGWindowNumber as String] as? CGWindowID == number,
              item[kCGWindowLayer as String] as? Int == 0,
              item[kCGWindowIsOnscreen as String] as? Bool == true,
              let bounds = item[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds), steamMinimizeButton(at: point, in: frame),
              let pid = item[kCGWindowOwnerPID as String] as? pid_t,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.valvesoftware.steam.helper",
              WindowOwners.owns(pid, app: steam) else { return nil }
        return WindowKey(pid: pid, number: number)
    }

    func capture(_ key: WindowKey, element initial: AXUIElement?) {
        guard pending[key] == nil, CGPreflightScreenCaptureAccess() else { return }
        pending[key] = Task { [history] in
            defer { if !Task.isCancelled { pending[key] = nil } }
            guard !Task.isCancelled else { return }
            // Steam can keep its AX thread busy during mouse tracking. Start
            // the single-window capture without waiting for that thread.
            let identity = Task.detached(priority: .userInitiated) { () -> (AXUIElement, String?)? in
                if let initial {
                    let title = (WindowAccess.attribute(initial, kAXTitleAttribute) as? String)?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return (initial, title)
                }
                guard let ref = WindowAccess.windows(pid: key.pid, appName: "Steam")
                        .first(where: { $0.key == key }) else { return nil }
                return (ref.element, ref.title)
            }
            defer { identity.cancel() }
            var frame: CGImage?
            await Thumbnails.load(keys: [key]) { _, image, _ in
                if !ThumbnailHistory.blankBody(image) { frame = image }
            }
            guard !Task.isCancelled else { return }
            guard let (element, title) = await identity.value, !Task.isCancelled else {
                log.info("Window identity unavailable for minimize \(key.number, privacy: .public)")
                return
            }
            // The button press can be cancelled. Match the same AX window
            // again after the animation, not whichever window now has focus.
            for delay in [650, 500, 800] {
                do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000) }
                catch { return }
                let ref = await Task.detached(priority: .utility) { () -> WindowRef? in
                    guard WindowAccess.key(of: element) == key,
                          WindowAccess.attribute(element, kAXMinimizedAttribute) as? Bool == true,
                          let app = NSRunningApplication(processIdentifier: key.pid) else { return nil }
                    return WindowAccess.windows(pid: key.pid, appName: app.localizedName ?? "应用")
                        .first { $0.key == key && $0.minimized && CFEqual($0.element, element) }
                }.value
                guard !Task.isCancelled else { return }
                guard let ref else { continue }
                guard title?.isEmpty != false || title == ref.title, CGPreflightScreenCaptureAccess() else { return }
                if let frame {
                    _ = history.preview(frame, for: ref, onScreen: false)
                    log.info("Stored minimized window \(key.number, privacy: .public)")
                } else if history.lastValid(for: ref) != nil {
                    log.info("Kept previous preview for minimized window \(key.number, privacy: .public)")
                } else {
                    log.info("No usable minimize frame for window \(key.number, privacy: .public)")
                }
                return
            }
            log.info("Minimize not confirmed for window \(key.number, privacy: .public)")
        }
    }
}
