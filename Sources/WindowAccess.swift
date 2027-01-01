import AppKit
import ApplicationServices

struct WindowKey: Hashable {
    let pid: pid_t
    let number: CGWindowID
}

struct WindowRef {
    let key: WindowKey
    let element: AXUIElement
    let title: String
    var minimized: Bool
    let closable: Bool
    var size: CGSize?
}

enum WindowAction { case focus, close }

// Keep AX calls to other processes off the AppKit thread. A hung application
// must not prevent the pointer from moving to the next icon.
enum WindowAccess {
    private typealias WindowNumber = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    // macOS does not expose an AX attribute for the CG window number. Resolve
    // this symbol at runtime and never guess from a title or a list index.
    private static let windowNumber: WindowNumber? = {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(address, to: WindowNumber.self)
    }()
    static var available: Bool { windowNumber != nil }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    static func child(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let raw = attribute(element, name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    static func key(of element: AXUIElement) -> WindowKey? {
        var pid: pid_t = 0
        var number: CGWindowID = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              windowNumber?(element, &number) == .success, number != 0 else { return nil }
        return WindowKey(pid: pid, number: number)
    }

    // A timeout or a busy helper tells us nothing about the window's state.
    static func minimizationEnded(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &value)
        return status == .invalidUIElement || (status == .success && value as? Bool == false)
    }

    static func isRestored(_ ref: WindowRef, for app: NSRunningApplication) -> Bool {
        guard WindowOwners.owns(ref.key.pid, app: app), key(of: ref.element) == ref.key,
              attribute(ref.element, kAXMinimizedAttribute) as? Bool == false,
              let title = attribute(ref.element, kAXTitleAttribute) as? String else { return false }
        return title.trimmingCharacters(in: .whitespacesAndNewlines) == ref.title
    }

    private static func closeButton(_ window: AXUIElement) -> AXUIElement? {
        guard let button = child(window, kAXCloseButtonAttribute),
              attribute(button, kAXEnabledAttribute) as? Bool != false else { return nil }
        return button
    }

    static func windows(for app: NSRunningApplication, appName: String) -> [WindowRef] {
        guard let pid = WindowOwners.processID(for: app), pid != getpid() else { return [] }
        var result = windows(pid: pid, appName: appName)
        guard !Task.isCancelled else { return [] }
        let helpers = WindowOwners.helpers(of: app, pid: pid)
        guard !helpers.isEmpty else { return result }
        let eligible = WindowOwners.helperWindows(pids: Set(helpers))
        for helper in helpers {
            guard !Task.isCancelled else { return [] }
            let refs = windows(pid: helper, appName: appName)
            result += refs.filter { eligible.contains($0.key) || $0.minimized }
        }
        return result
    }

    static func windows(pid: pid_t, appName: String) -> [WindowRef] {
        guard pid > 0 else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let list = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        var result: [WindowRef] = []
        var seen = Set<WindowKey>()
        for window in list {
            if Task.isCancelled { return [] }
            AXUIElementSetMessagingTimeout(window, 0.2)
            guard let key = key(of: window), key.pid == pid, seen.insert(key).inserted else { continue }
            let role = attribute(window, kAXSubroleAttribute) as? String
            let canClose = closeButton(window) != nil
            guard role == kAXStandardWindowSubrole || role == kAXDialogSubrole ||
                    ((role == nil || role == "AXUnknown") && canClose) else { continue }
            let title = (attribute(window, kAXTitleAttribute) as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let minimized = attribute(window, kAXMinimizedAttribute) as? Bool ?? false
            result.append(WindowRef(key: key, element: window,
                                    title: title.isEmpty ? "\(appName) · \(result.count + 1)" : title,
                                    minimized: minimized, closable: canClose))
        }
        result = independentWindows(result)
        for i in result.indices {
            guard let value = attribute(result[i].element, kAXSizeAttribute),
                  CFGetTypeID(value) == AXValueGetTypeID() else { continue }
            var size = CGSize.zero
            if AXValueGetValue(value as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 {
                result[i].size = size
            }
        }
        return result
    }

    // When a native tab group is minimized, AX can expose every tab as a
    // minimized window. Only the selected tab still belongs to a Space.
    // A minimized standalone window keeps its Space, even on another desktop.
    private static func independentWindows(_ windows: [WindowRef]) -> [WindowRef] {
        let minimized = windows.filter(\.minimized)
        guard minimized.count > 1 else { return windows }
        let inactive = inactiveTabs(in: minimized.map { $0.key.number })
        return windows.filter { !$0.minimized || !inactive.contains($0.key.number) }
    }

    private typealias Connection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32, UInt32, CFArray) -> Unmanaged<CFArray>?
    static func hasSpace(_ id: CGWindowID) -> Bool? {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)
        guard let connect = dlsym(handle, "SLSMainConnectionID"),
              let copy = dlsym(handle, "SLSCopySpacesForWindows") else { return nil }
        let connection = unsafeBitCast(connect, to: Connection.self)()
        let spaces = unsafeBitCast(copy, to: CopySpaces.self)
        let allSpaces: UInt32 = 0x7
        guard let list = spaces(connection, allSpaces, [id] as CFArray)?.takeRetainedValue() else { return nil }
        return CFArrayGetCount(list) > 0
    }

    static func inactiveTabs(in ids: [CGWindowID]) -> Set<CGWindowID> {
        var inactive = Set<CGWindowID>()
        for id in ids {
            guard let assigned = hasSpace(id) else { return [] }
            if !assigned { inactive.insert(id) }
        }
        // Fail open while the WindowServer is updating a group, or if the
        // private lookup stops supplying usable membership on a newer OS.
        return inactive.count < ids.count ? inactive : []
    }

    // Revalidate the exact AX object on mouse-up. If the user closed the
    // original window elsewhere, doing nothing is safer than retargeting.
    static func perform(_ action: WindowAction, on ref: WindowRef,
                        for dockApp: NSRunningApplication? = nil) -> Bool {
        if let dockApp, !WindowOwners.owns(ref.key.pid, app: dockApp) { return false }
        let window = ref.element
        guard key(of: window) == ref.key else { return false }
        switch action {
        case .close:
            guard ref.closable, let button = closeButton(window), key(of: window) == ref.key else { return false }
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        case .focus:
            guard let app = dockApp ?? NSRunningApplication(processIdentifier: ref.key.pid), !app.isTerminated else { return false }
            if app.isHidden { app.unhide() }
            if attribute(window, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            app.activate(options: [])
            return raise(ref)
        }
    }

    private static func raise(_ ref: WindowRef) -> Bool {
        guard key(of: ref.element) == ref.key else { return false }
        return AXUIElementPerformAction(ref.element, kAXRaiseAction as CFString) == .success ||
            (attribute(ref.element, kAXMainAttribute) as? Bool == true)
    }

    // During activation AppKit can restore the old key window after the
    // initial raise. Never reactivate an app the user has already left.
    static func confirmFocus(_ ref: WindowRef, for dockApp: NSRunningApplication? = nil) {
        if let dockApp, !WindowOwners.owns(ref.key.pid, app: dockApp) { return }
        guard dockApp?.isActive == true || NSRunningApplication(processIdentifier: ref.key.pid)?.isActive == true,
              key(of: ref.element) == ref.key,
              attribute(ref.element, kAXMainAttribute) as? Bool == false else { return }
        AXUIElementSetAttributeValue(ref.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = raise(ref)
    }
}
