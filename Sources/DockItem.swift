import AppKit

struct DockItem {
    let app: NSRunningApplication
    let name: String
    let frame: CGRect

    // The Accessibility screen origin is the upper left of the primary
    // display, even when the Dock is on a secondary monitor.
    static func flip(_ rect: CGRect, top: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }

    static func at(_ point: CGPoint, top: CGFloat) -> DockItem? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.12)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(top - point.y), &element) == .success,
              let icon = element else { return nil }
        var owner: pid_t = 0
        guard AXUIElementGetPid(icon, &owner) == .success, owner == dock.processIdentifier else { return nil }
        AXUIElementSetMessagingTimeout(icon, 0.1)
        guard WindowAccess.attribute(icon, kAXSubroleAttribute) as? String == "AXApplicationDockItem",
              let rect = frame(of: icon), rect.width > 0, rect.height > 0 else { return nil }
        let title = WindowAccess.attribute(icon, kAXTitleAttribute) as? String
        let url = WindowAccess.attribute(icon, kAXURLAttribute) as? URL
        guard let app = runningApp(url: url, title: title), !app.isTerminated,
              !app.isEqual(NSRunningApplication.current) else { return nil }
        return DockItem(app: app, name: app.localizedName ?? title ?? "应用",
                        frame: flip(rect, top: top))
    }

    private static func runningApp(url: URL?, title: String?) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        if let url {
            let path = url.standardizedFileURL.path
            let exact = running.filter { $0.bundleURL?.standardizedFileURL.path == path }
            if exact.count == 1 { return exact.first }
            if let identifier = Bundle(url: url)?.bundleIdentifier {
                let matches = running.filter { $0.bundleIdentifier == identifier }
                return matches.count == 1 ? matches.first : nil
            }
        }
        guard let title, !title.isEmpty else { return nil }
        let matches = running.filter { $0.localizedName == title }
        return matches.count == 1 ? matches.first : nil
    }

    private static func frame(of icon: AXUIElement) -> CGRect? {
        guard let p = WindowAccess.attribute(icon, kAXPositionAttribute),
              let s = WindowAccess.attribute(icon, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
