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
        case button(CGPoint)
        case shortcut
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

    nonisolated private static func target(_ gesture: Gesture) -> (WindowKey, AXUIElement)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.12)
        let window: AXUIElement?
        switch gesture {
        case .button(let point):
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

    func capture(_ key: WindowKey, element: AXUIElement) {
        guard pending[key] == nil, CGPreflightScreenCaptureAccess() else { return }
        pending[key] = Task { [history] in
            defer { if !Task.isCancelled { pending[key] = nil } }
            guard !Task.isCancelled else { return }
            let title = await Task.detached(priority: .userInitiated) {
                (WindowAccess.attribute(element, kAXTitleAttribute) as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }.value
            guard !Task.isCancelled else { return }
            var frame: CGImage?
            await Thumbnails.load(keys: [key]) { _, image, _ in
                if !ThumbnailHistory.blankBody(image) { frame = image }
            }
            guard !Task.isCancelled else { return }
            guard let frame else {
                log.info("No usable minimize frame for window \(key.number, privacy: .public)")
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
                _ = history.preview(frame, for: ref, onScreen: false)
                log.info("Stored minimized window \(key.number, privacy: .public)")
                return
            }
            log.info("Minimize not confirmed for window \(key.number, privacy: .public)")
        }
    }
}
