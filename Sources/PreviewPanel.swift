import AppKit

struct PreviewLayout {
    let frame: CGRect
    let columns: Int
    let rows: Int
    let card: CGSize
    static let padding: CGFloat = 6
    static let gap: CGFloat = 8
    static let caption: CGFloat = 23

    init(count: Int, icon: CGRect, screen: CGRect, visible: CGRect,
         windowSize: CGSize? = nil, dockLabelWidth: CGFloat = 0) {
        let edge = 2 * Self.padding
        let width = max(100, min(screen.width - 24, visible.width - 12))
        // AX includes padding above the painted Dock tile. Cover the name
        // bubble, including its tail, without touching the Dock's click area.
        let tilePadding = min(8, round(icon.height * 0.15))
        let bottom = max(visible.minY + 3, icon.maxY - tilePadding)
        let room = max(90, visible.maxY - bottom - 12)
        let cols = max(1, min(count, 5, Int((width - edge + Self.gap) / 196)))
        columns = cols
        rows = max(1, (count + cols - 1) / cols)
        let shown = min(rows, max(1, min(3, Int((room - edge + Self.gap) / 150))))
        let maxWidth = floor((width - edge - CGFloat(cols - 1) * Self.gap) / CGFloat(cols))
        let maxHeight = floor((room - edge - CGFloat(shown - 1) * Self.gap) / CGFloat(shown)) - Self.caption
        var w = min(216, maxWidth)
        var h = min(round(w * 0.63), maxHeight)
        // Measure before showing the panel so the first capture doesn't move click targets.
        if let size = windowSize, size.width > 0, size.height > 0 {
            let aspect = size.width / size.height
            h = min(maxHeight, min(144, max(84, round(w / aspect))))
            if count == 1 { w = min(w, max(121, round(h * aspect))) }
        }
        // A narrow portrait preview must still span the Dock's name label.
        if count == 1 { w = min(maxWidth, max(w, ceil(dockLabelWidth) + 36)) }
        card = CGSize(width: w, height: h + Self.caption)
        let totalWidth = edge + CGFloat(cols) * (w + Self.gap) - Self.gap
        let totalHeight = edge + CGFloat(shown) * (card.height + Self.gap) - Self.gap
        let left = max(visible.minX + 6, min(icon.midX - totalWidth / 2, visible.maxX - totalWidth - 6))
        frame = CGRect(x: round(left), y: round(bottom), width: totalWidth, height: totalHeight)
    }

    func rect(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index % columns) * (card.width + Self.gap),
               y: CGFloat(index / columns) * (card.height + Self.gap),
               width: card.width, height: card.height)
    }
}

private final class GridView: NSView {
    override var isFlipped: Bool { true }
}

// The panel never becomes key. In particular, hovering over a preview cannot
// pull another application forward or take focus away from a text field.
@MainActor
final class PreviewPanel: NSPanel {
    let scroll = NSScrollView()
    private let grid = GridView()
    private var cards: [WindowKey: PreviewCard] = [:]
    var onAction: ((WindowAction, WindowRef) -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isFloatingPanel = true
        // isFloatingPanel resets level to .floating. Set it first, then place
        // this preview immediately above the Dock, below system menus.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        let surface = NSView()
        let radius: CGFloat = 16
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = radius
            surface.wantsLayer = true
            surface.layer?.cornerRadius = radius
            surface.layer?.cornerCurve = .continuous
            surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.23).cgColor
            surface.layer?.borderWidth = 0.5
            glass.contentView = surface
            contentView = glass
        } else {
            contentView = Self.frostedBackground(surface, radius: radius)
        }
        #else
        contentView = Self.frostedBackground(surface, radius: radius)
        #endif
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .automatic
        scroll.documentView = grid
        surface.addSubview(scroll)
    }

    private static func frostedBackground(_ surface: NSView, radius: CGFloat) -> NSView {
        let frost = NSVisualEffectView()
        frost.material = .menu
        frost.blendingMode = .behindWindow
        frost.state = .active
        frost.wantsLayer = true
        frost.layer?.cornerCurve = .continuous
        frost.layer?.cornerRadius = radius
        frost.layer?.borderWidth = 0.5
        frost.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        frost.layer?.masksToBounds = true
        surface.autoresizingMask = [.width, .height]
        frost.addSubview(surface)
        return frost
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(_ windows: [WindowRef], icon: NSImage?, layout: PreviewLayout, preserving: Bool = false) {
        let previous = preserving ? cards : [:]
        let position = preserving ? scroll.contentView.bounds.origin : .zero
        grid.subviews.forEach { $0.removeFromSuperview() }
        cards.removeAll()
        setFrame(layout.frame, display: false)
        contentView?.layoutSubtreeIfNeeded()
        let inset = PreviewLayout.padding
        scroll.frame = contentView!.bounds.insetBy(dx: inset, dy: inset)
        grid.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width,
                            height: layout.rect(max(0, windows.count - 1)).maxY)
        for (index, ref) in windows.enumerated() {
            let card = PreviewCard(ref, frame: layout.rect(index), icon: icon)
            if let old = previous[ref.key], let image = old.thumbnail,
               old.ref.title == ref.title, CFEqual(old.ref.element, ref.element) {
                card.setThumbnail(image, cached: old.cached)
            }
            card.action = { [weak self] operation in self?.onAction?(operation, ref) }
            cards[ref.key] = card
            grid.addSubview(card)
        }
        grid.scroll(NSPoint(x: 0, y: max(0, min(position.y, grid.bounds.height - scroll.contentSize.height))))
        orderFrontRegardless()
        invalidateShadow()
    }

    func display(_ image: CGImage, for key: WindowKey, cached: Bool = false) {
        cards[key]?.setThumbnail(NSImage(cgImage: image, size: .zero), cached: cached)
    }

    func dismiss() {
        orderOut(nil)
        grid.subviews.forEach { $0.removeFromSuperview() }
        cards.removeAll()
    }
}

private final class PreviewCard: NSView {
    private let picture = NSImageView()
    private let outline = NSView()
    private let closeIcon = NSImageView()
    let ref: WindowRef
    private let label = NSTextField(labelWithString: "")
    private(set) var cached = false
    private var pressed: WindowAction?
    var action: ((WindowAction) -> Void)?
    private(set) var thumbnail: NSImage?
    private var tracking: NSTrackingArea?

    init(_ ref: WindowRef, frame: CGRect, icon: NSImage?) {
        self.ref = ref
        super.init(frame: frame)
        wantsLayer = true
        let caption = PreviewLayout.caption
        let pictRect = NSRect(x: 0, y: caption, width: bounds.width, height: bounds.height - caption)
        picture.image = icon
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.layer?.cornerRadius = 10
        picture.layer?.cornerCurve = .continuous
        picture.layer?.masksToBounds = true
        addSubview(picture)
        picture.frame = NSRect(x: floor(pictRect.midX - 24), y: floor(pictRect.midY - 24), width: 48, height: 48)
        outline.frame = pictRect
        outline.wantsLayer = true
        outline.layer?.cornerRadius = 10
        outline.layer?.cornerCurve = .continuous
        addSubview(outline)

        let appIcon = NSImageView(frame: NSRect(x: 3, y: 1, width: 18, height: 18))
        appIcon.image = icon
        addSubview(appIcon)
        label.stringValue = ref.title
        label.frame = NSRect(x: 25, y: 2, width: bounds.width - (ref.minimized ? 47 : 30), height: 16)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
        if ref.minimized {
            let mini = NSImageView(frame: NSRect(x: bounds.width - 19, y: 3, width: 14, height: 14))
            mini.image = NSImage(systemSymbolName: "minus.circle", accessibilityDescription: "已最小化")
            mini.contentTintColor = .secondaryLabelColor
            addSubview(mini)
        }
        if ref.closable {
            closeIcon.frame = NSRect(x: 5, y: bounds.height - 24, width: 19, height: 19)
            closeIcon.wantsLayer = true
            closeIcon.layer?.cornerRadius = 9.5
            closeIcon.layer?.borderWidth = 0.5
            closeIcon.layer?.borderColor = NSColor.white.withAlphaComponent(0.26).cgColor
            closeIcon.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭窗口")
            closeIcon.symbolConfiguration = .init(pointSize: 9, weight: .bold)
            closeIcon.contentTintColor = .white
            closeIcon.setAccessibilityLabel("关闭 \(ref.title)")
            addSubview(closeIcon)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(ref.minimized ? "\(ref.title)，已最小化" : ref.title)
        if label.intrinsicContentSize.width > label.frame.width { toolTip = ref.title }
        highlight(nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool { action?(.focus); return true }

    func setThumbnail(_ image: NSImage, cached: Bool) {
        thumbnail = image
        self.cached = cached
        label.stringValue = cached ? "快照 · " + ref.title : ref.title
        toolTip = cached || label.intrinsicContentSize.width > label.frame.width ? label.stringValue : nil
        let area = NSRect(x: 0, y: PreviewLayout.caption, width: bounds.width,
                          height: bounds.height - PreviewLayout.caption)
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(area.width / size.width, area.height / size.height)
        let w = round(size.width * scale), h = round(size.height * scale)
        let fit = NSRect(x: floor(area.midX - w/2), y: floor(area.midY - h/2), width: w, height: h)
        picture.frame = fit
        picture.image = image
        outline.frame = fit
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func operation(_ event: NSEvent) -> WindowAction? {
        let point = convert(event.locationInWindow, from: nil)
        guard visibleRect.contains(point) else { return nil }
        return ref.closable && closeIcon.frame.insetBy(dx: -3, dy: -3).contains(point) ? .close : .focus
    }
    private func highlight(_ op: WindowAction?) {
        outline.layer?.borderWidth = op == nil ? 0.5 : 1.5
        outline.layer?.borderColor = (op == nil ? NSColor.white.withAlphaComponent(0.15) : NSColor.controlAccentColor).cgColor
        closeIcon.isHidden = op == nil
        closeIcon.layer?.backgroundColor = (op == .close ? NSColor.systemRed : NSColor.black.withAlphaComponent(0.58)).cgColor
    }
    override func mouseEntered(with event: NSEvent) { highlight(operation(event)) }
    override func mouseMoved(with event: NSEvent) { highlight(operation(event)) }
    override func mouseExited(with event: NSEvent) { highlight(nil) }
    override func mouseDown(with event: NSEvent) {
        let target = operation(event)
        // A card can replace another one under a stationary pointer. Never
        // send a close action until the user has seen the close button.
        pressed = target == .close && closeIcon.isHidden ? nil : target
        highlight(target)
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        if let pressed, pressed == operation(event) { action?(pressed) }
    }
}
