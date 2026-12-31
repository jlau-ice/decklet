import AppKit

struct PreviewLayout {
    let frame: CGRect
    let columns: Int
    let rows: Int
    let card: CGSize
    static let padding: CGFloat = 10
    static let gap: CGFloat = 7

    init(count: Int, icon: CGRect, screen: CGRect, visible: CGRect) {
        let width = max(100, min(screen.width - 24, visible.width - 12))
        let bottom = max(visible.minY, icon.maxY) + 9
        let room = max(90, visible.maxY - bottom - 12)
        let cols = max(1, min(count, 5, Int((width - 13) / 218)))
        columns = cols
        rows = max(1, (count + cols - 1) / cols)
        let shown = min(rows, max(1, min(3, Int((room - 13) / 164))))
        let w = min(244, floor((width - 20 - CGFloat(cols - 1) * Self.gap) / CGFloat(cols)))
        let h = min(round(w * 0.69) + 17, floor((room - 20 - CGFloat(shown - 1) * Self.gap) / CGFloat(shown)))
        card = CGSize(width: w, height: h)
        let totalWidth = 20 + CGFloat(cols) * (w + Self.gap) - Self.gap
        let totalHeight = 20 + CGFloat(shown) * (h + Self.gap) - Self.gap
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
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isFloatingPanel = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        let glass = NSVisualEffectView()
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerCurve = .continuous
        glass.layer?.cornerRadius = 21
        glass.layer?.borderWidth = 0.7
        glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.26).cgColor
        glass.layer?.masksToBounds = true
        contentView = glass
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .automatic
        scroll.documentView = grid
        glass.addSubview(scroll)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(_ windows: [WindowRef], icon: NSImage?, layout: PreviewLayout, preserving: Bool = false) {
        let previous = preserving ? cards : [:]
        let position = preserving ? scroll.contentView.bounds.origin : .zero
        grid.subviews.forEach { $0.removeFromSuperview() }
        cards.removeAll()
        setFrame(layout.frame, display: false)
        let inset = PreviewLayout.padding
        scroll.frame = contentView!.bounds.insetBy(dx: inset, dy: inset)
        grid.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width,
                            height: layout.rect(max(0, windows.count - 1)).maxY)
        for (index, ref) in windows.enumerated() {
            let card = PreviewCard(ref, frame: layout.rect(index), icon: icon)
            if let image = previous[ref.key]?.thumbnail { card.setThumbnail(image) }
            card.action = { [weak self] operation in self?.onAction?(operation, ref) }
            cards[ref.key] = card
            grid.addSubview(card)
        }
        grid.scroll(NSPoint(x: 0, y: max(0, min(position.y, grid.bounds.height - scroll.contentSize.height))))
        orderFrontRegardless()
        invalidateShadow()
    }

    func display(_ image: CGImage, for key: WindowKey) {
        cards[key]?.setThumbnail(NSImage(cgImage: image, size: .zero))
    }

    func dismiss() {
        orderOut(nil)
        grid.subviews.forEach { $0.removeFromSuperview() }
        cards.removeAll()
    }
}

private final class PreviewCard: NSView {
    private let picture = NSImageView()
    private let backdrop = NSView()
    private let closeIcon = NSImageView()
    private let canClose: Bool
    private var pressed: WindowAction?
    var action: ((WindowAction) -> Void)?
    private(set) var thumbnail: NSImage?
    private var tracking: NSTrackingArea?

    init(_ ref: WindowRef, frame: CGRect, icon: NSImage?) {
        canClose = ref.closable
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        backdrop.frame = bounds.insetBy(dx: 6, dy: 6)
        backdrop.frame.origin.y = 33
        backdrop.frame.size.height = bounds.height - 39
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.09).cgColor
        backdrop.layer?.cornerRadius = 9
        backdrop.layer?.masksToBounds = true
        addSubview(backdrop)
        picture.frame = NSRect(x: floor((backdrop.bounds.width-52)/2), y: floor((backdrop.bounds.height-52)/2),
                               width: 52, height: 52)
        picture.image = icon
        picture.imageScaling = .scaleProportionallyUpOrDown
        backdrop.addSubview(picture)

        let appIcon = NSImageView(frame: NSRect(x: 9, y: 7, width: 20, height: 20))
        appIcon.image = icon
        addSubview(appIcon)
        let label = NSTextField(labelWithString: ref.title)
        label.frame = NSRect(x: 34, y: 8, width: bounds.width - (ref.minimized ? 68 : 45), height: 18)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
        if ref.minimized {
            let mini = NSImageView(frame: NSRect(x: bounds.width - 26, y: 9, width: 16, height: 16))
            mini.image = NSImage(systemSymbolName: "minus.circle", accessibilityDescription: "已最小化")
            mini.contentTintColor = .secondaryLabelColor
            addSubview(mini)
        }
        if canClose {
            closeIcon.frame = NSRect(x: 12, y: bounds.height-33, width: 21, height: 21)
            closeIcon.wantsLayer = true
            closeIcon.layer?.cornerRadius = 10.5
            closeIcon.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭窗口")
            closeIcon.symbolConfiguration = .init(pointSize: 10, weight: .bold)
            closeIcon.contentTintColor = .white
            closeIcon.setAccessibilityLabel("关闭 \(ref.title)")
            addSubview(closeIcon)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(ref.minimized ? "\(ref.title)，已最小化" : ref.title)
        toolTip = ref.title
        highlight(nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool { action?(.focus); return true }

    func setThumbnail(_ image: NSImage) {
        thumbnail = image
        picture.frame = backdrop.bounds
        picture.image = image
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
        return canClose && closeIcon.frame.insetBy(dx: -3, dy: -3).contains(point) ? .close : .focus
    }
    private func highlight(_ op: WindowAction?) {
        let accent = NSColor.controlAccentColor
        layer?.backgroundColor = (op != nil ? accent.withAlphaComponent(0.14) : NSColor.clear).cgColor
        layer?.borderColor = (op != nil ? accent.withAlphaComponent(0.8) : NSColor.clear).cgColor
        closeIcon.layer?.backgroundColor = (op == .close ? NSColor.systemRed : NSColor.black.withAlphaComponent(0.58)).cgColor
    }
    override func mouseEntered(with event: NSEvent) { highlight(operation(event)) }
    override func mouseMoved(with event: NSEvent) { highlight(operation(event)) }
    override func mouseExited(with event: NSEvent) { highlight(nil) }
    override func mouseDown(with event: NSEvent) { pressed = operation(event) }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        if let pressed, pressed == operation(event) { action?(pressed) }
    }
}
