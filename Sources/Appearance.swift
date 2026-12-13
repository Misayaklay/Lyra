import AppKit

private final class Swatch: NSButton {
    var ink = NSColor.white
    var selected = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        ink.setFill()
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4))
        circle.fill()
        NSColor.labelColor.withAlphaComponent(0.16).setStroke()
        circle.lineWidth = 0.8
        circle.stroke()
        if selected {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 2
            ring.stroke()
        }
    }
}

private final class StylePreview: NSView {
    var style = LyricStyle() { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12)
        let darkInk = style.color.brightnessComponent < 0.46
        let colors = darkInk ? [0xE2E9F6, 0xF9E7E1] : [0x252A40, 0x37293F]
        NSGradient(colors: colors.map { LyricStyle(rgb: $0).color })?.draw(in: path, angle: -12)
        let font = NSFont.systemFont(ofSize: 22, weight: .semibold)
        let sample = "晚风穿过半开的窗"
        let size = (sample as NSString).size(withAttributes: [.font: font])
        style.draw(sample, font: font, at: NSPoint(x: round(bounds.midX - size.width / 2),
                   y: round(bounds.midY - size.height / 2)), width: size.width, progress: 0.55)
    }
}

private final class AppearanceBackground: NSVisualEffectView {
    // Let passive labels and the preview share the background's drag gesture.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if hit is StylePreview || hit is SizeControl { return self }
        if let label = hit as? NSTextField, !label.isEditable && !label.isSelectable { return self }
        return hit
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(nil)
        window?.performDrag(with: event)
    }
}

// A key-capable panel gives the numeric fields a normal AppKit field editor.
final class AppearancePanel: NSPanel, NSWindowDelegate {
    private let overlay: FloatingPanel
    private let performAction: (String) -> Void
    private let settings: () -> NSMenu
    private let preview = StylePreview()
    private let colorLabel = NSTextField(labelWithString: "字体颜色")
    private let endpoints = NSSegmentedControl()
    private let direction = NSPopUpButton(frame: .zero, pullsDown: false)
    private let pickerButton = NSButton()
    private var editingEnd: Bool { style.effect == .gradient && endpoints.selectedSegment == 1 }
    private var selectedRGB: Int { editingEnd ? style.resolvedEndRGB : style.rgb }
    private var swatches: [Swatch] = []
    private let effects = NSSegmentedControl()
    private let visibility = NSButton()
    private let shortcut: String
    private let sizeControl: SizeControl
    private let widthControl: SizeControl
    private var picking = false
    private var inSettings = false
    private var style: LyricStyle { overlay.lyrics.style }
    override var canBecomeKey: Bool { true }
    init(overlay: FloatingPanel, shortcut: String, settings: @escaping () -> NSMenu,
         performAction: @escaping (String) -> Void) {
        self.overlay = overlay
        self.shortcut = shortcut
        self.settings = settings
        self.performAction = performAction
        sizeControl = SizeControl { [weak overlay] in overlay?.lyrics.needsDisplay = true }
        widthControl = overlay.widthControl()
        super.init(contentRect: NSRect(x: 0, y: 0, width: 362, height: 498),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        title = "Lyra · 歌词外观"
        isMovable = true
        isReleasedWhenClosed = false
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
        level = .floating
        hidesOnDeactivate = false
        delegate = self
        let background = AppearanceBackground(frame: NSRect(origin: .zero, size: frame.size))
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 19
        background.layer?.masksToBounds = true
        contentView = background
        func button(_ control: NSButton, _ key: String, _ symbol: String, _ hint: String,
                    _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
            control.title = ""
            control.identifier = NSUserInterfaceItemIdentifier(key)
            control.isBordered = false
            control.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)
            control.imagePosition = .imageOnly
            control.contentTintColor = .labelColor
            control.toolTip = hint
            control.setAccessibilityLabel(hint)
            control.font = .systemFont(ofSize: 13, weight: .medium)
            control.target = self
            control.action = #selector(tap(_:))
            control.frame = NSRect(x: x, y: y, width: width, height: 30)
            background.addSubview(control)
        }
        let titleLabel = NSTextField(labelWithString: "Lyra")
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.frame = NSRect(x: 19, y: 459, width: 76, height: 24)
        background.addSubview(titleLabel)
        button(visibility, "visible", "eye", "显示或隐藏歌词", 146, 457, 126)
        updateVisibility()
        button(NSButton(), "resetStyle", "arrow.counterclockwise", "恢复默认颜色与特效", 274, 457, 32)
        button(NSButton(), "settings", "gearshape", "歌词与通用设置", 314, 457, 32)
        preview.frame = NSRect(x: 20, y: 366, width: 322, height: 80)
        background.addSubview(preview)
        let rows = [sizeControl, widthControl, overlay.heightControl(), FadeDuration.fadeIn.control(), FadeDuration.fadeOut.control()]
        for (i, row) in rows.enumerated() {
            let y = 316 - i * 38
            row.value.nextKeyView = rows[(i + 1) % rows.count].value
            row.setFrameOrigin(NSPoint(x: 20, y: y))
            background.addSubview(row)
        }
        let separator = NSBox(frame: NSRect(x: 20, y: 154, width: 322, height: 1))
        separator.boxType = .separator
        background.addSubview(separator)
        colorLabel.frame = NSRect(x: 20, y: 76, width: 120, height: 20)
        colorLabel.font = .systemFont(ofSize: 13, weight: .medium)
        background.addSubview(colorLabel)
        endpoints.segmentCount = 2
        endpoints.trackingMode = .selectOne
        endpoints.segmentStyle = .rounded
        endpoints.frame = NSRect(x: 17, y: 70, width: 161, height: 31)
        endpoints.setLabel("起点", forSegment: 0)
        endpoints.setLabel("终点", forSegment: 1)
        endpoints.setAccessibilityLabel("编辑渐变颜色")
        endpoints.selectedSegment = 0
        endpoints.target = self
        endpoints.action = #selector(changeEndpoint)
        background.addSubview(endpoints)
        direction.frame = NSRect(x: 184, y: 70, width: 58, height: 31)
        direction.setAccessibilityLabel("渐变方向")
        for choice in GradientDirection.allCases {
            direction.addItem(withTitle: choice.arrow)
            direction.lastItem?.toolTip = choice.name
        }
        direction.target = self
        direction.action = #selector(changeDirection)
        background.addSubview(direction)
        button(pickerButton, "picker", "eyedropper", "自定义选色", 221, 71, 125)
        pickerButton.imagePosition = .imageLeft
        pickerButton.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        for (i, preset) in LyricStyle.presets.enumerated() {
            let control = Swatch(frame: NSRect(x: 19 + CGFloat(i * 41), y: 19, width: 36, height: 36))
            control.ink = LyricStyle(rgb: preset.1).color
            control.isBordered = false
            control.title = ""
            control.tag = i
            control.target = self
            control.action = #selector(choosePreset(_:))
            control.toolTip = preset.0
            control.setAccessibilityLabel(preset.0)
            background.addSubview(control)
            swatches.append(control)
        }
        effects.segmentCount = LyricEffect.allCases.count
        effects.trackingMode = .selectOne
        effects.segmentStyle = .rounded
        effects.frame = NSRect(x: 17, y: 108, width: 328, height: 31)
        effects.target = self
        effects.action = #selector(chooseEffect(_:))
        for (i, effect) in LyricEffect.allCases.enumerated() {
            effects.setLabel(effect.rawValue, forSegment: i)
        }
        effects.setAccessibilityLabel("文字特效")
        background.addSubview(effects)
        refreshStyle()
    }

    private func fitButton(_ button: NSButton, trailing: CGFloat) {
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [
            .font: button.font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor
        ])
        let width = ceil(button.intrinsicContentSize.width) + 8
        button.frame = NSRect(x: trailing - width, y: button.frame.minY, width: width, height: 30)
    }

    func updateVisibility() {
        let hint = overlay.isVisible ? "隐藏歌词" : "显示歌词"
        visibility.image = NSImage(systemSymbolName: overlay.isVisible ? "eye" : "eye.slash", accessibilityDescription: hint)
        visibility.title = "  " + (shortcut.isEmpty ? hint : shortcut)
        visibility.imagePosition = .imageLeft
        fitButton(visibility, trailing: 258)
        visibility.toolTip = hint
        visibility.setAccessibilityLabel(hint)
    }

    func present(near point: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame.insetBy(dx: 6, dy: 6) else { return }
        let x = min(max(visible.minX, point.x - frame.width / 2), visible.maxX - frame.width)
        let proposedY = point.y - frame.height - 6
        let y = proposedY < visible.minY ? min(point.y + 6, visible.maxY - frame.height) : proposedY
        setFrameOrigin(NSPoint(x: x, y: max(visible.minY, min(visible.maxY - frame.height, y))))
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(nil)
    }

    func dismiss() {
        makeFirstResponder(nil)
        if picking {
            let picker = NSColorPanel.shared
            picking = false
            picker.setTarget(nil)
            picker.setAction(nil)
            picker.orderOut(nil)
        }
        orderOut(nil)
    }
    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow, self.isVisible, !self.inSettings else { return }
            if self.picking && NSColorPanel.shared.isVisible && NSApp.isActive { return }
            self.dismiss()
        }
    }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let field = firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": field.selectAll(nil)
            case "c": field.copy(nil)
            case "x": field.cut(nil)
            case "v": field.pasteAsPlainText(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc private func tap(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        makeFirstResponder(nil)
        switch key {
        case "picker":
            let picker = NSColorPanel.shared
            picking = true
            picker.showsAlpha = false
            picker.isContinuous = true
            picker.setTarget(nil)
            picker.color = LyricStyle(rgb: selectedRGB).color
            picker.setTarget(self)
            picker.setAction(#selector(chooseColor(_:)))
            picker.makeKeyAndOrderFront(nil)
        case "resetStyle":
            apply(LyricStyle())
        case "settings":
            inSettings = true
            settings().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
            inSettings = false
        default:
            dismiss()
            performAction(key)
        }
    }

    @objc private func choosePreset(_ sender: NSButton) {
        makeFirstResponder(nil)
        selectColor(LyricStyle.presets[sender.tag].1)
    }
    @objc private func chooseColor(_ sender: NSColorPanel) {
        var selection = LyricStyle()
        selection.setColor(sender.color)
        if selection.rgb != selectedRGB { selectColor(selection.rgb, syncPicker: false) }
    }
    private func selectColor(_ rgb: Int, syncPicker: Bool = true) {
        var new = style
        if editingEnd {
            new.endRGB = rgb
        } else {
            if new.effect == .gradient && new.endRGB == nil { new.endRGB = new.resolvedEndRGB }
            new.rgb = rgb
        }
        apply(new, syncPicker: syncPicker)
    }
    @objc private func changeDirection() {
        guard let choice = GradientDirection(rawValue: direction.indexOfSelectedItem) else { return }
        makeFirstResponder(nil)
        var new = style
        new.direction = choice
        apply(new, syncPicker: false)
    }
    @objc private func changeEndpoint() {
        makeFirstResponder(nil)
        refreshStyle()
        syncColorPanel()
    }
    private func syncColorPanel() {
        guard picking && NSColorPanel.shared.isVisible else { return }
        NSColorPanel.shared.color = LyricStyle(rgb: selectedRGB).color
    }
    @objc private func chooseEffect(_ sender: NSSegmentedControl) {
        guard LyricEffect.allCases.indices.contains(sender.selectedSegment) else { return }
        makeFirstResponder(nil)
        var new = style
        new.effect = LyricEffect.allCases[sender.selectedSegment]
        apply(new)
    }
    private func apply(_ new: LyricStyle, syncPicker: Bool = true) {
        overlay.lyrics.style = new
        new.save()
        refreshStyle()
        if syncPicker { syncColorPanel() }
    }
    private func refreshStyle() {
        preview.style = style
        let gradient = style.effect == .gradient
        colorLabel.isHidden = gradient
        endpoints.isHidden = !gradient
        direction.isHidden = !gradient
        direction.selectItem(at: style.direction.rawValue)
        direction.toolTip = "渐变方向 · " + style.direction.name
        if !gradient { endpoints.selectedSegment = 0 }
        if gradient {
            for (i, color) in [style.color, style.gradientEnd].enumerated() {
                let dot = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
                    let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                    color.setFill()
                    circle.fill()
                    NSColor.gray.withAlphaComponent(0.5).setStroke()
                    circle.stroke()
                    return true
                }
                endpoints.setImage(dot, forSegment: i)
            }
        }
        pickerButton.title = String(format: "  #%06X", selectedRGB)
        fitButton(pickerButton, trailing: 345)
        for control in swatches { control.selected = LyricStyle.presets[control.tag].1 == selectedRGB }
        effects.selectedSegment = LyricEffect.allCases.firstIndex(of: style.effect) ?? 0
    }
}
