import ScreenCaptureKit

enum Thumbnails {
    // One catalog per hover. Never capture a whole display or any other app.
    static func load(keys: [WindowKey], deliver: @escaping @MainActor (WindowKey, CGImage) -> Void) async {
        guard !keys.isEmpty, CGPreflightScreenCaptureAccess(),
              let catalog = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false),
              !Task.isCancelled else { return }
        let requested = Set(keys)
        var windows: [WindowKey: SCWindow] = [:]
        for window in catalog.windows {
            guard let pid = window.owningApplication?.processID else { continue }
            let key = WindowKey(pid: pid, number: window.windowID)
            if requested.contains(key) { windows[key] = window }
        }
        await withTaskGroup(of: (WindowKey, CGImage?).self) { group in
            var pending = keys.makeIterator()
            func next() {
                while let key = pending.next() {
                    guard let window = windows[key] else { continue }
                    group.addTask { (key, await image(window)) }
                    return
                }
            }
            for _ in 0..<3 { next() }
            for await (key, image) in group {
                if Task.isCancelled { group.cancelAll(); return }
                if let image { await deliver(key, image) }
                next()
            }
        }
    }

    static func image(_ window: SCWindow) async -> CGImage? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let size = filter.contentRect.size
        guard size.width >= 1, size.height >= 1, !Task.isCancelled else { return nil }
        let scale = min(2, 560 / size.width, 360 / size.height)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        config.showsCursor = false
        config.scalesToFit = true
        config.preservesAspectRatio = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
