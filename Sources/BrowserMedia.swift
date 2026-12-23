import AppKit

// Run only in response to a user command on PlayerBridge.queue.
// Never activate a tab, send a space key, or press an arbitrary page button.
enum BrowserMedia {
    static let ids: Set<String> = ["com.apple.Safari", "com.microsoft.edgemac", "com.google.Chrome",
        "com.brave.Browser", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox"]

    static func titleMatches(_ page: String, _ media: String) -> Bool {
        func clean(_ value: String) -> String {
            value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"^\(\d+\)\s*"#, with: "", options: .regularExpression)
        }
        let a = clean(page), b = clean(media)
        guard !b.isEmpty, b != "正在播放" else { return false }
        return a == b || [" - ", " — ", " | ", "_", "｜"].contains { a.hasPrefix(b + $0) }
    }

    static func button(_ text: String, playing: Bool) -> Bool {
        let clean = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s*[(（](?:k|space|空格|空格键)[)）]$"#, with: "", options: .regularExpression)
        return (playing ? ["pause","pause video","暂停","暂停视频","暫停"] :
            ["play","play video","resume","播放","播放视频","继续播放","繼續播放"]).contains(clean)
    }

    static func target(_ sessions: [CardPlayback], source: CardSource?, song: Song?) -> CardPlayback? {
        let candidates = sessions.filter { item in
            guard let title = item.song?.title, title != "正在播放" else { return false }
            if let source { return item.source == source && title == song?.title }
            return true
        }
        let active = candidates.filter { $0.playing }
        if active.count == 1 { return active[0] }
        return candidates.count == 1 ? candidates[0] : nil
    }

    static func toggle(_ id: String, source: CardSource?, song: Song?) -> String? {
        let items = PlayerBridge.sessions(for: id).compactMap { CardPlayback($0) }.filter { $0.source.bundle == id }
        guard let selected = target(items, source: source, song: song), let title = selected.song?.title else {
            return "请先在目标网页播放"
        }
        let routes = routes(for:id, scripts:prefs.bool(forKey:"controlBrowserTabs"),
                            allowPanel:prefs.bool(forKey:"allowEdgeMediaPanel"))
        var failure: String?
        for route in routes {
            switch route {
            case .page:
                failure = pressButton(id,title,selected.playing)
            case .script:
                failure = controlTab(id,selected)
            case .existingPanel, .openPanel:
                let result = sessionPanel(id,title:title,playing:selected.playing,open:route == .openPanel)
                if route == .existingPanel && result != nil { continue }
                failure = result
            }
            if failure == nil {
                guard id == "com.microsoft.edgemac" else { return nil }
                // A delayed acknowledgement must never trigger a second toggle.
                for delay in [0.12,0.32] {
                    Thread.sleep(forTimeInterval:delay)
                    let live = PlayerBridge.sessions(for:id).compactMap { CardPlayback($0) }
                        .filter { $0.source.bundle == id && $0.song?.title == title }
                    if live.count == 1 && live[0].playing != selected.playing { return nil }
                }
                return "未确认视频状态，请检查 Edge"
            }
        }
        return failure
    }

    enum Route { case page, existingPanel, script, openPanel }

    static func routes(for id:String, scripts:Bool, allowPanel:Bool) -> [Route] {
        let edge = id == "com.microsoft.edgemac"
        var steps: [Route] = [.page]
        if edge { steps.append(.existingPanel) }
        if scripts && (edge || id == "com.apple.Safari" || id == "com.google.Chrome") { steps.append(.script) }
        if edge && allowPanel { steps.append(.openPanel) }
        return steps
    }

    private static func pressButton(_ id: String, _ title: String, _ playing: Bool) -> String? {
        guard AXIsProcessTrusted() else { return "请允许 \(productName) 使用辅助功能" }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return "浏览器未运行" }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.12)
        var windows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &windows) == .success,
              var list = windows as? [AXUIElement] else { return "无法读取浏览器窗口" }
        // Edge sometimes omits its inactive window from AXWindows while
        // AXMainWindow still exposes the selected page without activation.
        if list.isEmpty && id == "com.microsoft.edgemac" {
            var main: CFTypeRef?
            if AXUIElementCopyAttributeValue(root,kAXMainWindowAttribute as CFString,&main) == .success,
               let main, CFGetTypeID(main) == AXUIElementGetTypeID() { list.append(main as! AXUIElement) }
        }
        guard !list.isEmpty else { return "请打开视频标签页" }
        let keys = ["AXRole", "AXTitle", "AXDescription", "AXChildren", "AXEnabled", "AXHelp"] as CFArray
        var stack = list.map { ($0, false) }
        var controls: [AXUIElement] = []
        let deadline = ProcessInfo.processInfo.systemUptime + 0.75
        var remaining = 2400
        while let (node, inside) = stack.popLast() {
            remaining -= 1
            guard remaining >= 0, ProcessInfo.processInfo.systemUptime < deadline else { return "请切到视频标签页重试" }
            var response: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, keys, [], &response) == .success,
                  let attrs = response as? [Any], attrs.count == 6 else { continue }
            let role = attrs[0] as? String ?? ""
            let labels = [attrs[1], attrs[2]].compactMap { $0 as? String }
            var matched = inside
            if role == "AXWebArea" {
                matched = labels.contains { titleMatches($0, title) }
                if !matched { continue }
            }
            if role == "AXButton" {
                if matched, attrs[4] as? Bool != false,
                   (labels + [attrs[5] as? String ?? ""]).contains(where: { button($0, playing: playing) }) {
                    controls.append(node)
                    if controls.count > 1 { return "网页有多个播放按钮" }
                }
                continue
            }
            if ["AXStaticText","AXImage","AXTextField","AXTextArea","AXLink","AXToolbar","AXMenuBar"].contains(role) { continue }
            if let children = attrs[3] as? [AXUIElement] {
                guard children.count <= remaining else { return "网页控件过多" }
                for child in children.reversed() { stack.append((child, matched)) }
            }
        }
        guard let control = controls.first else { return "请打开视频标签页或显示控件" }
        return AXUIElementPerformAction(control, kAXPressAction as CFString) == .success ? nil : "网页未接受播放操作"
    }
}

// Optional Apple Events path for background tabs. Supply data on stdin, never
// interpolate page titles into executable code. Only the matched tab runs JS.
extension BrowserMedia {
    static let tabScript = #"""
    ObjC.import('Foundation')
    function run() {
      const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile
      const input = JSON.parse(ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding)))
      const browser = Application(input.id)
      if (!browser.running()) return 'closed'
      const safari = input.id === 'com.apple.Safari'
      const clean = s => s.toLowerCase().trim().replace(/^\(\d+\)\s*/, '')
      const wanted = clean(input.title)
      const matches = []
      for (const win of browser.windows()) {
        const titles = safari ? win.tabs.name() : win.tabs.title()
        titles.forEach((t, i) => {
          if (!t) return
          const page = clean(t)
          if (page === wanted || [' - ',' — ',' | ','_','｜'].some(sep => page.startsWith(wanted + sep)))
            matches.push([win.tabs[i],t])
        })
      }
      if (matches.length !== 1) return 'ambiguous'
      const [tab, title] = matches[0]
      function control(title, playing, duration) {
        if (document.title !== title) return 'changed'
        const items = Array.from(document.querySelectorAll('video,audio')).filter(el =>
          el.readyState > 0 && !el.ended && el.paused === !playing &&
          (!duration || Math.abs(el.duration - duration) <= 2))
        if (items.length !== 1) return 'ambiguous'
        const media = items[0]
        if (playing) media.pause()
        else media.play().catch(() => {})
        return media.paused === playing ? 'ok' : 'blocked'
      }
      const args = [title, input.playing, input.duration].map(v => JSON.stringify(v)).join(',')
      const code = '(' + control.toString() + ')(' + args + ')'
      try {
        return safari ? browser.doJavaScript(code, {in:tab}) : tab.execute({javascript:code})
      } catch (e) {
        if (/javascript/i.test(String(e))) return 'scriptDisabled'
        throw e
      }
    }
    """#

    static func controlTab(_ id: String, _ media: CardPlayback) -> String? {
        guard ["com.apple.Safari","com.google.Chrome","com.microsoft.edgemac"].contains(id),
              let song = media.song, !song.title.isEmpty, song.title != "正在播放", song.title.utf8.count < 2048,
              let data = try? JSONSerialization.data(withJSONObject: ["id":id,"title":song.title,
                  "playing":media.playing,"duration":song.duration]) else { return "请切到视频标签页" }
        let result = PlayerBridge.run("/usr/bin/osascript", ["-l","JavaScript","-e",tabScript], input: data)
        switch result.flatMap({ String(data: $0, encoding: .utf8) })?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "ok": return nil
        case "ambiguous", "changed": return "无法唯一定位网页视频"
        case "scriptDisabled": return "浏览器未允许 Apple 事件执行 JavaScript"
        case "blocked": return "网页拒绝播放"
        default: return "请检查浏览器自动化权限"
        }
    }
}

// Chromium's own media session list. Never scan page content or send a
// global media key. Only dismiss the transient window opened by this call.
extension BrowserMedia {
    static func mediaToolbar(_ label: String) -> Bool {
        ["控制你的音乐、视频等内容","控制音乐、视频等内容","控制您的音樂、影片等內容",
         "Control your music, videos, and more","Control your music, videos and more"].contains(label)
    }

    static func sessionPanel(_ id: String, title: String, playing: Bool, open: Bool = false) -> String? {
        guard id == "com.microsoft.edgemac", AXIsProcessTrusted(),
              !title.isEmpty, title != "正在播放",
              let app = NSRunningApplication.runningApplications(withBundleIdentifier:id).first else { return "无法访问浏览器媒体面板" }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.15)
        func windows() -> [AXUIElement]? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(root,kAXWindowsAttribute as CFString,&value) == .success else { return nil }
            return value as? [AXUIElement]
        }
        let previous = NSWorkspace.shared.frontmostApplication
        var raised = false
        defer {
            if raised && app.isActive, let previous, !previous.isTerminated {
                _ = previous.activate(options:[])
            }
        }
        guard var original = windows() else { return "无法读取 Edge 窗口" }
        if open && original.isEmpty && !app.isActive && !app.isHidden && previous != nil {
            raised = app.activate(options:[])
            if raised {
                for _ in 0..<10 {
                    Thread.sleep(forTimeInterval:0.04)
                    original = windows() ?? []
                    if !original.isEmpty { Thread.sleep(forTimeInterval:0.20); original = windows() ?? []; break }
                }
            }
        }
        guard !original.isEmpty else { return "请显示浏览器窗口" }
        let keys = ["AXRole","AXTitle","AXDescription","AXHelp","AXEnabled","AXChildren"] as CFArray
        var remaining = 900
        let deadline = ProcessInfo.processInfo.systemUptime + 1.25
        func find(_ roots: [AXUIElement], toolbar: Bool) -> AXUIElement? {
            var stack = roots.map { ($0,false) }
            var match: AXUIElement?
            var groups = 0
            while let (node,inside) = stack.popLast() {
                remaining -= 1
                guard remaining >= 0, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                var result: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(node,keys,[],&result) == .success,
                      let values = result as? [Any], values.count == 6 else { return nil }
                let role = values[0] as? String ?? ""
                if ["AXWebArea","AXTextField","AXTextArea","AXImage","AXStaticText","AXMenuBar","AXRadioButton"].contains(role) { continue }
                let labels = values[1...3].compactMap { $0 as? String }
                if role == "AXButton" {
                    let valid = toolbar ? labels.contains(where:mediaToolbar) : inside && labels.contains { button($0,playing:playing) }
                    if valid && values[4] as? Bool != false {
                        guard match == nil else { return nil }
                        match = node
                    }
                    continue
                }
                let group = !toolbar && !inside && role == "AXGroup" && labels.contains(title)
                if group { groups += 1; if groups > 1 { return nil } }
                if let children = values[5] as? [AXUIElement] {
                    guard children.count <= remaining else { return nil }
                    for child in children { stack.append((child,inside || group)) }
                }
            }
            return match
        }
        // An already open panel belongs to the user. Leave it open.
        if let existing = find(original,toolbar:false) {
            return AXUIElementPerformAction(existing,kAXPressAction as CFString) == .success ? nil : "媒体面板未接受操作"
        }
        guard open else { return "未打开媒体面板" }
        guard let launcher = find(original,toolbar:true),
              AXUIElementPerformAction(launcher,kAXPressAction as CFString) == .success else { return "未找到浏览器媒体按钮" }
        func newWindows() -> [AXUIElement] {
            (windows() ?? []).filter { w in !original.contains { CFEqual(w,$0) } }
        }
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval:0.035)
            let added = newWindows()
            guard added.count <= 1 else { continue }
            guard let panel = added.first else { continue }
            defer {
                if newWindows().contains(where:{CFEqual($0,panel)}) {
                    AXUIElementPerformAction(launcher,kAXPressAction as CFString)
                }
            }
            var control = find([panel],toolbar:false)
            if control == nil {
                Thread.sleep(forTimeInterval:0.08)
                control = find([panel],toolbar:false)
            }
            guard let control else { return "未找到唯一的视频控件" }
            return AXUIElementPerformAction(control,kAXPressAction as CFString) == .success ? nil : "媒体面板未接受操作"
        }
        return "浏览器媒体面板未打开"
    }
}
