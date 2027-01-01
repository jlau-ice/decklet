import AppKit

// The app shown in the Dock and the process that owns a window can differ.
// Resolve them once per preview, never on every mouse-move probe.
enum WindowOwners {
    static func processID(for app: NSRunningApplication) -> pid_t? {
        guard !app.isTerminated else { return nil }
        let pid = app.processIdentifier
        if pid > 0 { return pid }
        return uniqueOwner(of: app, among: windowList().compactMap {
            $0[kCGWindowOwnerPID as String] as? pid_t
        })
    }

    // Some AppKit versions report -1 even on an app looked up by its real PID.
    // Keep the window server's ID and compare the application objects instead.
    static func uniqueOwner(of app: NSRunningApplication, among pids: [pid_t]) -> pid_t? {
        var match: pid_t?
        for pid in Set(pids) where pid > 0 {
            guard let owner = NSRunningApplication(processIdentifier: pid),
                  !owner.isTerminated, owner.isEqual(app) else { continue }
            guard match == nil else { return nil }
            match = pid
        }
        return match
    }

    private static func windowList() -> [[String: Any]] {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[String: Any]] ?? []).filter { $0[kCGWindowLayer as String] as? Int == 0 }
    }

    private static func parent(of pid: pid_t) -> pid_t? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let length = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, length) == length else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private static func embedded(_ child: NSRunningApplication, in app: NSRunningApplication) -> Bool {
        guard child.activationPolicy == .accessory, !child.isTerminated,
              let appID = app.bundleIdentifier, let childID = child.bundleIdentifier,
              childID.hasPrefix(appID + "."), let root = app.bundleURL, let url = child.bundleURL else { return false }
        return url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/Contents/")
    }

    // Recheck the live relationship before an action. Never trust a matching
    // title, bundle identifier or parent PID alone.
    static func owns(_ pid: pid_t, app: NSRunningApplication) -> Bool {
        guard pid > 0, !app.isTerminated,
              let owner = NSRunningApplication(processIdentifier: pid), !owner.isTerminated else { return false }
        if owner.isEqual(app) { return true }
        guard embedded(owner, in: app), let parentPID = parent(of: pid), parentPID > 0,
              let parentApp = NSRunningApplication(processIdentifier: parentPID) else { return false }
        return parentApp.isEqual(app)
    }

    static func helpers(of app: NSRunningApplication, pid: pid_t) -> [pid_t] {
        NSWorkspace.shared.runningApplications.compactMap { child in
            guard embedded(child, in: app), let childPID = processID(for: child),
                  parent(of: childPID) == pid else { return nil }
            return childPID
        }
    }

    // Embedded UI processes can also own hidden menus and utility surfaces.
    // Only accept ordinary windows on screen or with a desktop assignment.
    static func helperWindows(pids: Set<pid_t>) -> Set<WindowKey> {
        var keys = Set<WindowKey>()
        for w in windowList() {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let id = w[kCGWindowNumber as String] as? CGWindowID, id != 0 else { continue }
            let visible = w[kCGWindowIsOnscreen as String] as? Bool == true
            let named = (w[kCGWindowName as String] as? String)?.isEmpty == false
            if visible || (named && WindowAccess.hasSpace(id) == true) {
                keys.insert(WindowKey(pid: pid, number: id))
            }
        }
        return keys
    }
}
