import AppKit

let prefs = UserDefaults.standard
let sizeRange = 14...64
var lyricSize: Int { min(sizeRange.upperBound, max(sizeRange.lowerBound, prefs.integer(forKey: "size"))) }

enum LyricTransparency {
    static let key = "lyricTransparency"
    static var percent: Int { min(100, max(0, prefs.integer(forKey: key))) }
    static var alpha: CGFloat { CGFloat(100 - percent) / 100 }

    static func draw(fade: CGFloat = 1, _ render: () -> Void) {
        let level = alpha * fade
        guard level > 0 else { return }
        guard level < 1, let context = NSGraphicsContext.current?.cgContext else { render(); return }
        context.saveGState()
        context.setAlpha(level)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        render()
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

enum FadeDuration: String {
    case fadeIn, fadeOut
    static let limits = 0...1000
    var milliseconds: Int {
        let saved = prefs.object(forKey: rawValue) as? Int ?? (self == .fadeIn ? 140 : 90)
        return min(Self.limits.upperBound, max(0, saved))
    }
    func control() -> SizeControl {
        SizeControl(title: self == .fadeIn ? "淡入" : "淡出", unit: "毫秒", range: Self.limits,
                    initial: milliseconds, step: 10) { prefs.set($0, forKey: self.rawValue) }
    }
}

final class Overlay: NSView {
    var options: (() -> Void)?
    var style = LyricStyle.load() { didSet { needsDisplay = true } }
    private var rtl = false
    private(set) var line = ""
    var showingHeight = false { didSet { needsDisplay = true } }
    var showingWidth = false { didSet { needsDisplay = true } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard !prefs.bool(forKey: "locked") else { return }
        window?.performDrag(with: event)
    }
    override func rightMouseDown(with event: NSEvent) {
        if SettingsGesture.current.matches(event.modifierFlags) { options?() }
    }
    private var progress = 0.0
    private var cachedSize = 0
    func fontChanged() { cachedSize = 0; needsDisplay = true }
    private var extent = NSSize.zero
    private var textFont: NSFont = .systemFont(ofSize: 28, weight: .semibold)

    private var target = ""
    private var fadeStart = 0.0
    private var outgoing = 0.0
    private var inTime = 0.0
    private var outTime = 0.0
    private(set) var fading = false
    private(set) var opacity = 1.0 {
        didSet {
            // Fade the composited window without rasterizing gradient text on each frame.
            if let panel = window as? FloatingPanel {
                if oldValue != opacity { panel.alphaValue = opacity }
            } else { needsDisplay = true }
        }
    }

    // Use real time so a pause or seek cannot leave a half-visible line.
    func transition(to text: String, progress: Double, now: Double = ProcessInfo.processInfo.systemUptime) {
        if text != target {
            target = text
            fadeStart = now
            outgoing = line.isEmpty ? 0 : opacity
            inTime = Double(FadeDuration.fadeIn.milliseconds) / 1000
            outTime = Double(FadeDuration.fadeOut.milliseconds) * outgoing / 1000
            fading = true
        }
        if fading {
            let elapsed = now - fadeStart
            func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
            if elapsed < outTime {
                opacity = outgoing * (1 - ease(elapsed / outTime))
                return
            }
            let t = inTime == 0 ? 1 : min(1, (elapsed - outTime) / inTime)
            fading = !text.isEmpty && t < 1
            opacity = fading ? ease(t) : 1
        }
        display(text, progress: progress)
    }

    func display(_ text: String, progress: Double = 0) {
        let changed = text != line
        if changed {
            line = text
            rtl = line.first(where: { $0.isLetter }).map { ch in
                guard let code = ch.unicodeScalars.first?.value else { return false }
                return (0x0590...0x08ff).contains(code)
            } ?? false
            cachedSize = 0
            updateMouseHandling()
        }
        let position = min(1, max(0, progress))
        let moved = self.progress != position
        self.progress = position
        if changed || (moved && (style.effect == .karaoke || extent.width > bounds.width - 32)) { needsDisplay = true }
    }

    var animatingProgress: Bool {
        !line.isEmpty && progress < 1 && (style.effect == .karaoke || extent.width > bounds.width - 32)
    }

    func updateMouseHandling() {
        window?.ignoresMouseEvents = line.isEmpty
    }

    // Only the horizontal origin changes. Keep the selected font and window fixed.
    func textLayout() -> (font: NSFont, origin: NSPoint, width: CGFloat, viewport: NSRect) {
        let selected = lyricSize
        if cachedSize != selected {
            cachedSize = selected
            textFont = LyricFonts.font(CGFloat(selected))
            extent = (line as NSString).size(withAttributes: [.font: textFont])
        }
        let viewport = bounds.insetBy(dx: 16, dy: 0)
        let overflow = extent.width - viewport.width
        let x = overflow > 0 ? viewport.minX - overflow * (rtl ? 1 - progress : progress)
                             : round((bounds.width - extent.width) / 2)
        return (textFont, NSPoint(x: x, y: round((bounds.height - extent.height) / 2)), extent.width, viewport)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        if showingWidth || showingHeight {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = .zero
            shadow.shadowBlurRadius = 3
            shadow.shadowColor = .black
            shadow.set()
            NSColor.white.withAlphaComponent(0.9).setFill()
            let length = min(48, bounds.height - 8)
            let edges = showingHeight
                ? [CGFloat(3), bounds.height - 5].map { NSRect(x: bounds.midX - 36, y: $0, width: 72, height: 2) }
                : [CGFloat(3), bounds.width - 5].map { NSRect(x: $0, y: bounds.midY - length / 2, width: 2, height: length) }
            for edge in edges {
                NSBezierPath(roundedRect: edge, xRadius: 1, yRadius: 1).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        guard !line.isEmpty else { return }
        let layout = textLayout()
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: layout.viewport).addClip()
        LyricTransparency.draw(fade: window is FloatingPanel ? 1 : opacity) {
            style.draw(line, font: layout.font, at: layout.origin, width: layout.width, progress: progress, rtl: rtl)
        }
    }
}

final class FloatingPanel: NSPanel, NSWindowDelegate {
    static let defaultCanvas = NSSize(width: 800, height: 100)
    private static let minWidth = 200
    private static func widthRange(on screen: NSScreen) -> ClosedRange<Int> {
        let maximum = Int(screen.visibleFrame.width.rounded(.down))
        return min(minWidth, maximum)...maximum
    }
    private static func heightRange(on screen: NSScreen) -> ClosedRange<Int> {
        let maximum = Int(screen.visibleFrame.height.rounded(.down))
        return min(20, maximum)...maximum
    }
    private var currentScreen: NSScreen? {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? screen ?? NSScreen.main
    }
    private var restoring = false
    let lyrics = Overlay()
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        contentView = lyrics
        restorePosition()
        delegate = self
        lyrics.updateMouseHandling()
    }

    // performDrag returns before the Window Server has moved the panel.
    // Save the real position from AppKit, never from the initiating mouseDown.
    func windowDidMove(_ notification: Notification) {
        guard !restoring else { return }
        let center = NSPoint(x: frame.midX, y: frame.midY)
        prefs.set(NSStringFromPoint(center), forKey: "center")
    }

    // Width is user-controlled. Rendering a new line never calls setFrame.
    func widthControl() -> SizeControl {
        let range = currentScreen.map { Self.widthRange(on: $0) } ?? (Self.minWidth...Int(Self.defaultCanvas.width))
        return SizeControl(title: "框宽", unit: "点", range: range, initial: Int(frame.width.rounded()), step: 10,
                           tracking: { [weak self] in self?.lyrics.showingWidth = $0 }) { [weak self] width in
            guard let self else { return }
            prefs.set(width, forKey: "panelWidth")
            let center = NSPoint(x: self.frame.midX, y: self.frame.midY)
            self.applyFrame(center: center, width: CGFloat(width), height: self.frame.height)
        }
    }

    func heightControl() -> SizeControl {
        let range = currentScreen.map { Self.heightRange(on: $0) } ?? (20...Int(Self.defaultCanvas.height))
        return SizeControl(title: "框高", unit: "点", range: range, initial: Int(frame.height.rounded()),
                           tracking: { [weak self] in self?.lyrics.showingHeight = $0 }) { [weak self] height in
            guard let self else { return }
            prefs.set(height, forKey: "panelHeight")
            let center = NSPoint(x: self.frame.midX, y: self.frame.midY)
            self.applyFrame(center: center, width: self.frame.width, height: CGFloat(height))
        }
    }

    func centerHorizontally() {
        guard let display = currentScreen else { return }
        let center = NSPoint(x: display.frame.midX, y: frame.midY)
        applyFrame(center: center, width: frame.width, height: frame.height)
        prefs.set(NSStringFromPoint(center), forKey: "center")
    }

    func restorePosition() {
        let saved = prefs.string(forKey: "center").map { NSPointFromString($0) }
        let display = NSScreen.screens.first { screen in saved.map { screen.frame.contains($0) } ?? false }
        guard let screen = display ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let range = Self.widthRange(on: screen)
        let preferred = prefs.object(forKey: "panelWidth") as? Int ?? Int(Self.defaultCanvas.width)
        let width = CGFloat(min(range.upperBound, max(range.lowerBound, preferred)))
        let heights = Self.heightRange(on: screen)
        let preferredHeight = prefs.object(forKey: "panelHeight") as? Int ?? Int(Self.defaultCanvas.height)
        let height = CGFloat(min(heights.upperBound, max(heights.lowerBound, preferredHeight)))
        let fallback = NSPoint(x: visible.midX, y: visible.minY + 76)
        let center = display == nil ? fallback : saved ?? fallback
        applyFrame(center: center, width: width, height: height)
    }

    private func applyFrame(center: NSPoint, width: CGFloat, height: CGFloat) {
        let rect = NSRect(x: center.x - width / 2, y: center.y - height / 2,
                          width: width, height: height)
        guard rect != frame else { return }
        restoring = true
        defer { restoring = false }
        setFrame(rect, display: true)
        lyrics.needsDisplay = true
    }
}

private final class TrackingSlider: NSSlider {
    var trackingChanged: ((Bool) -> Void)?
    override func mouseDown(with event: NSEvent) {
        trackingChanged?(true)
        defer { trackingChanged?(false) }
        super.mouseDown(with: event)
    }
}

final class SizeControl: NSView, NSTextFieldDelegate {
    let value = NSTextField()
    private let slider = TrackingSlider()
    private let range: ClosedRange<Int>
    private let resized: (Int) -> Void
    private let step: Int
    private var current: Int

    convenience init(resized: @escaping () -> Void) {
        self.init(title: "字号", unit: "磅", range: sizeRange, initial: lyricSize) { size in
            prefs.set(size, forKey: "size")
            resized()
        }
    }

    init(title: String, unit: String, range: ClosedRange<Int>, initial: Int, step: Int = 1,
         tracking: ((Bool) -> Void)? = nil, resized: @escaping (Int) -> Void) {
        self.resized = resized
        self.step = step
        self.range = range
        current = min(range.upperBound, max(range.lowerBound, initial))
        super.init(frame: NSRect(x: 0, y: 0, width: 322, height: 38))
        autoresizingMask = [.width]
        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 0, y: 10, width: 43, height: 18)
        addSubview(label)
        value.frame = NSRect(x: 229, y: 6, width: 56, height: 26)
        value.alignment = .center
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        value.bezelStyle = .roundedBezel
        value.autoresizingMask = [.minXMargin]
        value.stringValue = String(current)
        value.toolTip = "\(range.lowerBound)–\(range.upperBound) \(unit)"
        value.setAccessibilityLabel("歌词" + title + "数值")
        value.delegate = self
        value.target = self
        value.action = #selector(confirm)
        addSubview(value)
        let suffix = NSTextField(labelWithString: unit)
        suffix.frame = NSRect(x: 291, y: 10, width: 35, height: 18)
        suffix.textColor = .labelColor
        suffix.autoresizingMask = [.minXMargin]
        addSubview(suffix)
        slider.frame = NSRect(x: 48, y: 8, width: 170, height: 22)
        slider.minValue = Double(range.lowerBound)
        slider.maxValue = Double(range.upperBound)
        slider.doubleValue = Double(current)
        slider.target = self
        slider.action = #selector(resize(_:))
        slider.trackingChanged = tracking
        slider.autoresizingMask = [.width]
        slider.isContinuous = true
        slider.setAccessibilityLabel("歌词" + title)
        addSubview(slider)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func resize(_ sender: NSSlider) {
        let rounded = Int((sender.doubleValue / Double(step)).rounded()) * step
        let maxValue = Int(sender.maxValue)
        let result = sender.doubleValue == sender.maxValue ? maxValue : min(maxValue, max(Int(sender.minValue), rounded))
        apply(result)
    }

    private func apply(_ number: Int) {
        let clamped = min(range.upperBound, max(range.lowerBound, number))
        value.stringValue = String(clamped)
        slider.doubleValue = Double(clamped)
        guard clamped != current else { return }
        current = clamped
        resized(current)
    }

    func commit() {
        let text = value.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .widthInsensitive, locale: nil)
        apply(Int(text) ?? current)
    }

    @objc private func confirm() {
        commit()
        window?.makeFirstResponder(nil)
    }
    func controlTextDidEndEditing(_ notification: Notification) { commit() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        value.abortEditing()
        value.stringValue = String(current)
        window?.makeFirstResponder(nil)
        return true
    }
}
