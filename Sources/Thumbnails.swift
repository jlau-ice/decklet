import ScreenCaptureKit

enum Thumbnails {
    // One catalog per preview or minimize gesture. Never capture a whole display or any other app.
    static func load(keys: [WindowKey], deliver: @escaping @MainActor (WindowKey, CGImage, Bool) -> Void) async {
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
                if let image, let window = windows[key] {
                    await deliver(key, image, window.isOnScreen)
                }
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

// Some off-screen WebKit and Chromium surfaces lose their backing pixels.
// Keep only successful previews, never a stream or a disk copy.
@MainActor
final class ThumbnailHistory {
    private struct Entry {
        let ref: WindowRef
        let image: CGImage
        let expires: TimeInterval
    }
    private var entries: [Entry] = []
    private var expiry: Timer?
    private let lifetime: TimeInterval = 600
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func clear() {
        entries.removeAll()
        expiry?.invalidate()
        expiry = nil
    }

    func remove(pid: pid_t) {
        if pid <= 0 { clear() }
        else { entries.removeAll { $0.ref.key.pid == pid } }
    }

    func discard(_ key: WindowKey) {
        entries.removeAll { $0.ref.key == key }
    }

    private func scheduleExpiry() {
        guard expiry == nil, let first = entries.first else { return }
        expiry = Timer.scheduledTimer(withTimeInterval: max(0.01, first.expires - now), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.expiry = nil
                let time = self.now
                self.entries.removeAll { $0.expires <= time }
                self.scheduleExpiry()
            }
        }
    }

    // Require the same AX object and content title as well as the owner and ID.
    func lastValid(for ref: WindowRef) -> CGImage? {
        guard let previous = entries.first(where: { $0.ref.key == ref.key }),
              previous.expires > now, previous.ref.title == ref.title,
              CFEqual(previous.ref.element, ref.element) else {
            discard(ref.key)
            return nil
        }
        return previous.image
    }

    // A real page can be white. Never replace a live, visible window with history.
    func preview(_ image: CGImage, for ref: WindowRef, onScreen: Bool) -> (image: CGImage, cached: Bool)? {
        let blank = Self.blankBody(image)
        if (!onScreen || ref.minimized) && blank {
            return lastValid(for: ref).map { ($0, true) }
        }
        discard(ref.key)
        if !blank {
            if entries.count >= 12 { entries.removeFirst() }
            entries.append(Entry(ref: ref, image: image, expires: now + lifetime))
            scheduleExpiry()
        }
        return (image, false)
    }

    // Ignore the title bar, toolbars, borders and rounded corners. Safari can
    // keep drawing these while the entire web content area is blank.
    static func blankBody(_ image: CGImage) -> Bool {
        let w = 80, h = 60
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return false }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var low = 255, high = 0
        for y in 14..<56 {
            for x in 4..<76 {
                let i = (y * w + x) * 4
                for channel in 0..<3 {
                    let value = Int(pixels[i + channel])
                    low = min(low, value)
                    high = max(high, value)
                }
                if high - low > 4 { return false }
            }
        }
        return high <= 52 || low >= 245
    }
}
