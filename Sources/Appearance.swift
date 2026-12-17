import AppKit
import UniformTypeIdentifiers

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
        let font = LyricFonts.font(22)
        let sample = "Lyra · 故事的小黄花"
        let size = (sample as NSString).size(withAttributes: [.font: font])
        LyricTransparency.draw {
            style.draw(sample, font: font, at: NSPoint(x: round(bounds.midX - size.width / 2),
                   y: round(bounds.midY - size.height / 2)), width: size.width, progress: 0.55)
        }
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
    private let shortcuts: () -> NSMenu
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
    private var shortcut: String
    private let fonts = NSPopUpButton(frame: .zero, pullsDown: false)
    private var outside: Any?
    private var localClick: Any?
    private let sourceHeader = NSButton()
    private let sourceDetails = NSView(frame: NSRect(x: 20, y: 391, width: 322, height: 136))
    private let sourceStatus = NSTextField(labelWithString: "")
    private var sourceControls: [NSButton] = []
    private let disclosure = NSButton()
    private let centerButton = NSButton()
    private var rows: [SizeControl] = []
    private let sizeControl: SizeControl
    private let widthControl: SizeControl
    private var picking = false
    private var inSettings = false
    private var style: LyricStyle { overlay.lyrics.style }
    override var canBecomeKey: Bool { true }
    init(overlay: FloatingPanel, shortcut: String, settings: @escaping () -> NSMenu,
         shortcuts: @escaping () -> NSMenu, performAction: @escaping (String) -> Void) {
        self.overlay = overlay
        self.shortcut = shortcut
        self.shortcuts = shortcuts
        self.settings = settings
        self.performAction = performAction
        sizeControl = SizeControl { [weak overlay] in overlay?.lyrics.needsDisplay = true }
        widthControl = overlay.widthControl()
        super.init(contentRect: NSRect(x: 0, y: 0, width: 362, height: 602),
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
        titleLabel.frame = NSRect(x: 19, y: 529, width: 48, height: 24)
        background.addSubview(titleLabel)
        let keys = NSButton()
        button(keys, "shortcuts", "keyboard", "快捷键与分应用播放控制", 67, 527, 77)
        keys.title = "  快捷键"
        keys.imagePosition = .imageLeft
        button(centerButton, "horizontalCenter", "align.horizontal.center", "在歌词所在屏幕水平居中，保留垂直位置", 148, 527, 88)
        centerButton.title = "  水平居中"
        centerButton.imagePosition = .imageLeft
        button(visibility, "visible", "eye", "显示或隐藏歌词", 146, 527, 126)
        updateVisibility()
        button(NSButton(), "settings", "gearshape", "歌词与通用设置", 314, 527, 32)
        preview.frame = NSRect(x: 20, y: 436, width: 322, height: 80)
        background.addSubview(preview)
        let caption = NSTextField(labelWithString: "字体")
        caption.frame = NSRect(x: 22,y: 402,width: 40,height: 20)
        background.addSubview(caption)
        fonts.identifier = NSUserInterfaceItemIdentifier("lyricFont")
        fonts.frame = NSRect(x: 60,y: 397,width: 204,height: 28)
        fonts.setAccessibilityLabel("歌词字体")
        fonts.target = self
        fonts.action = #selector(selectFont)
        LyricFonts.populate(fonts)
        background.addSubview(fonts)
        let load = NSButton(title: "导入…", target: self, action: #selector(importFonts))
        load.frame = NSRect(x: 270,y: 395,width: 72,height: 32)
        load.identifier = NSUserInterfaceItemIdentifier("importFonts")
        background.addSubview(load)
        for view in background.subviews { view.frame.origin.y += 34 }
        button(sourceHeader, "sources", "chevron.right", "歌词来源", 20, 392, 322)
        sourceHeader.imagePosition = .imageLeft
        sourceHeader.alignment = .left
        sourceHeader.cell?.lineBreakMode = .byTruncatingTail
        sourceHeader.title = "  歌词来源"
        sourceDetails.isHidden = true
        background.addSubview(sourceDetails)
        sourceStatus.font = .systemFont(ofSize: 12)
        sourceStatus.textColor = .secondaryLabelColor
        sourceStatus.lineBreakMode = .byTruncatingTail
        sourceStatus.frame = NSRect(x: 17, y: 111, width: 304, height: 20)
        sourceDetails.addSubview(sourceStatus)
        let options = [("platformOnline", "向 QQ 音乐和酷狗查询各自歌词"),
                       ("panelLyrics", "读取 Spotify 和汽水歌词面板"),
                       ("neteaseOnline", "为网易云曲目查询网易云歌词"),
                       ("online", "官方歌词缺失时使用 LRCLIB")]
        for (index, option) in options.enumerated() {
            let toggle = NSButton(checkboxWithTitle: option.1, target: self, action: #selector(tap(_:)))
            toggle.identifier = NSUserInterfaceItemIdentifier(option.0)
            toggle.frame = NSRect(x: 15, y: 84 - index * 27, width: 307, height: 24)
            sourceDetails.addSubview(toggle)
            sourceControls.append(toggle)
        }
        button(disclosure, "dimensions", "chevron.down", "显示", 20, 358, 322)
        disclosure.imagePosition = .imageLeft
        disclosure.alignment = .left
        for view in background.subviews { view.autoresizingMask = [.minYMargin] }

        let transparency = SizeControl(title: "透明度", unit: "%", range: 0...100, initial: LyricTransparency.percent) { [weak self] percent in
            prefs.set(percent, forKey: LyricTransparency.key)
            self?.overlay.lyrics.needsDisplay = true
            self?.preview.needsDisplay = true
        }
        rows = [sizeControl, widthControl, overlay.heightControl(), FadeDuration.fadeIn.control(), FadeDuration.fadeOut.control(), transparency]
        resizeSection(transparency.frame.height)
        for (i, row) in rows.enumerated() {
            let y = 164 + (rows.count - 1 - i) * 38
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
            // AppKit interprets standalone arrow text as menu key glyphs.
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: choice.symbol, accessibilityDescription: choice.name)
            if item.image == nil { item.title = choice.name }
            item.setAccessibilityLabel(choice.name)
            item.toolTip = choice.name
            direction.menu?.addItem(item)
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
        setCollapsed(true)
        setSourcesCollapsed(true)
    }

    func updateSources(player: String?, status: String, hint: String?, enabled: Set<String>) {
        let following = player.map { "正在跟随 " + $0 } ?? "未播放"
        let summary = sourceDetails.isHidden && player != nil ? status : following
        let title = NSMutableAttributedString(string: "  歌词来源", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor])
        title.append(NSAttributedString(string: "     " + summary, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]))
        sourceHeader.attributedTitle = title
        sourceHeader.toolTip = following + " · " + status
        sourceHeader.setAccessibilityLabel("歌词来源，" + following + "，" + status)
        sourceStatus.stringValue = [status, hint].compactMap { $0 }.joined(separator: " · ")
        sourceStatus.toolTip = sourceStatus.stringValue
        for control in sourceControls {
            let key = control.identifier!.rawValue
            control.state = enabled.contains(key) ? .on : .off
            control.isEnabled = key == "online" || NetEaseMedia.executable != nil
        }
    }

    private func setSourcesCollapsed(_ collapsed: Bool) {
        sourceHeader.image = NSImage(systemSymbolName: collapsed ? "chevron.right" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        guard sourceDetails.isHidden != collapsed else { return }
        sourceDetails.isHidden = collapsed
        // Keep the lower section in place within the content view as the header moves.
        disclosure.autoresizingMask = []
        sourceDetails.autoresizingMask = []
        resizeSection(sourceDetails.frame.height * (collapsed ? -1 : 1))
        disclosure.autoresizingMask = [.minYMargin]
        sourceDetails.autoresizingMask = [.minYMargin]
    }

    private func setCollapsed(_ collapsed: Bool) {
        let symbol = collapsed ? "chevron.right" : "chevron.down"
        disclosure.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        disclosure.title = "  显示"
        disclosure.toolTip = collapsed ? "展开显示设置，调节尺寸、淡入淡出和透明度" : "收起显示设置"
        disclosure.setAccessibilityLabel(disclosure.toolTip)
        guard rows.first?.isHidden != collapsed else { return }
        let delta = rows.reduce(CGFloat.zero) { $0 + $1.frame.height } * (collapsed ? -1 : 1)
        for row in rows { row.isHidden = collapsed }
        resizeSection(delta)
    }

    private func resizeSection(_ delta: CGFloat) {
        var rect = frame
        rect.origin.y -= delta
        rect.size.height += delta
        if isVisible, delta > 0, let visible = screen?.visibleFrame {
            rect.origin.y = max(visible.minY + 6, rect.origin.y)
        }
        setFrame(rect, display: isVisible)
    }

    private func fitButton(_ button: NSButton, trailing: CGFloat) {
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [
            .font: button.font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor
        ])
        let width = ceil(button.intrinsicContentSize.width) + 8
        button.frame = NSRect(x: trailing - width, y: button.frame.minY, width: width, height: 30)
    }

    @objc private func selectFont() {
        LyricFonts.selected = fonts.selectedItem?.representedObject as? String ?? ""
        preview.needsDisplay = true
        overlay.lyrics.fontChanged()
    }

    @objc private func importFonts() {
        let panel = NSOpenPanel()
        panel.title = "导入 Lyra 字体"
        panel.allowedContentTypes = LyricFonts.formats.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: self) { [weak self] response in
            guard let self, response == .OK else { return }
            var first: String?
            var failed = [String]()
            for file in panel.urls {
                do {
                    let name = try LyricFonts.add(file)
                    if first == nil { first = name }
                } catch { failed.append(file.lastPathComponent) }
            }
            if let first {
                LyricFonts.selected = first
                LyricFonts.populate(self.fonts)
                self.selectFont()
            }
            if !failed.isEmpty {
                let alert = NSAlert()
                alert.messageText = "部分字体无法导入"
                alert.informativeText = "请检查字体格式和文件完整性（单文件上限 128 MB）。\n" + failed.joined(separator: "、")
                alert.beginSheetModal(for: self)
            }
        }
    }

    func resetStyle() {
        fonts.selectItem(at: 0)
        selectFont()
        apply(LyricStyle())
    }

    func updateVisibility(shortcut newValue: String? = nil) {
        if let newValue { shortcut = newValue }
        let hint = overlay.isVisible ? "隐藏歌词" : "显示歌词"
        visibility.image = NSImage(systemSymbolName: overlay.isVisible ? "eye" : "eye.slash", accessibilityDescription: hint)
        visibility.title = "  " + (shortcut.isEmpty ? hint : shortcut)
        visibility.imagePosition = .imageLeft
        fitButton(visibility, trailing: 310)
        if visibility.frame.minX < centerButton.frame.maxX + 4 {
            visibility.title = ""
            visibility.imagePosition = .imageOnly
            visibility.frame = NSRect(x: 253, y: visibility.frame.minY, width: 40, height: 30)
        }
        visibility.toolTip = shortcut.isEmpty ? hint : hint + "  " + shortcut
        visibility.setAccessibilityLabel(hint)
    }

    func present(near point: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame.insetBy(dx: 6, dy: 6) else { return }
        if !isVisible { setCollapsed(true); setSourcesCollapsed(true) }
        let x = min(max(visible.minX, point.x - frame.width / 2), visible.maxX - frame.width)
        let proposedY = point.y - frame.height - 6
        let y = proposedY < visible.minY ? min(point.y + 6, visible.maxY - frame.height) : proposedY
        setFrameOrigin(NSPoint(x: x, y: max(visible.minY, min(visible.maxY - frame.height, y))))
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(nil)
        if outside == nil {
            localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] event in
                if let self, event.window === self.overlay, !self.inSettings, self.attachedSheet == nil,
                   NSApp.modalWindow == nil, !(event.type == .rightMouseDown && SettingsGesture.current.matches(event.modifierFlags)) {
                    self.dismiss()
                }
                return event
            }
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
                guard let self, !self.inSettings, self.attachedSheet == nil, NSApp.modalWindow == nil else { return }
                self.dismiss()
            }
        }
    }

    func dismiss() {
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        if let localClick { NSEvent.removeMonitor(localClick); self.localClick = nil }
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
    deinit {
        if let outside { NSEvent.removeMonitor(outside) }
        if let localClick { NSEvent.removeMonitor(localClick) }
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
        case "sources":
            let collapse = !sourceDetails.isHidden
            if !collapse, let visible = screen?.visibleFrame, frame.height + sourceDetails.frame.height > visible.height - 12 {
                setCollapsed(true)
            }
            setSourcesCollapsed(collapse)
            performAction("sources")
        case "horizontalCenter": overlay.centerHorizontally()
        case "dimensions":
            let collapse = !rows[0].isHidden
            if !collapse, let visible = screen?.visibleFrame, frame.height + rows.reduce(CGFloat.zero, { $0 + $1.frame.height }) > visible.height - 12 {
                setSourcesCollapsed(true)
                performAction("sources")
            }
            setCollapsed(collapse)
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
        case "settings", "shortcuts":
            inSettings = true
            let menu = key == "shortcuts" ? shortcuts() : settings()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.maxY : sender.bounds.minY), in: sender)
            inSettings = false
        default:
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
