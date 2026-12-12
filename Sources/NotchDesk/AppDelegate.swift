import AppKit
import Carbon.HIToolbox
import QuartzCore
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private var panel: NotchPanel!
    private let maskLayer = CAShapeLayer()
    private var geometry: NotchGeometry!
    private var web: WKWebView!
    private var bridge: WebBridge!
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var expanded = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.main else { return NSApp.terminate(nil) }
        geometry = NotchGeometry(screen: screen)

        // 窗口尺寸固定为展开态：长度变化会让 WKWebView 每帧重排，动画抖
        let p = NotchPanel(rect: geometry.expandedRect, notchHeight: geometry.notchHeight)
        p.alphaValue = 0
        panel = p
        bridge = WebBridge(geometry: geometry)
        bridge.onExpandToggle = { [weak self] in self?.setExpanded(!(self?.expanded ?? false)) }

        web = PanelWebView(frame: NSRect(origin: .zero, size: geometry.expandedRect.size), configuration: bridge.configuration())
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = bridge
        // 面板靠底下的材质层出画面，WebView 本身必须透明
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = .clear
        p.contentView?.addSubview(web)
        p.ignoresMouseEvents = true
        p.orderFrontRegardless()

        loadUI()

        print("[ND] screen=\(screen.frame) notch=\(geometry.notchWidth)x\(geometry.notchHeight)")

        if ProcessInfo.processInfo.arguments.contains("--cycle") {
            for (t, open) in [(0.6, true), (1.5, false), (2.4, true), (3.3, false)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                    self?.setExpanded(open)
                }
            }
        }

        if ProcessInfo.processInfo.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.setExpanded(true) }
        }

        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)) { [weak self] in
            guard let self else { return }
            self.setExpanded(!self.expanded)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.image = Self.statusIcon()
        statusItem?.button?.imagePosition = .imageOnly
        statusItem?.menu = makeStatusMenu()

        installEditMenu()

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.expanded else { return event }
            if event.keyCode == 53 {          // Esc
                self.setExpanded(false)
                return nil
            }
            if event.keyCode == 15, event.modifierFlags.contains(.command),
               ProcessInfo.processInfo.arguments.contains("--dev") {   // ⌘R 只在 --dev 下重载
                self.loadUI()
                return nil
            }
            if event.modifierFlags.contains(.command),
               let n = Int(event.charactersIgnoringModifiers ?? ""), (1...5).contains(n) {
                let names = ["translate", "json", "password", "calc", "ocr"]
                self.web.evaluateJavaScript("selectPane('\(names[n - 1])')")
                return nil
            }
            return event
        }

        // 系统设置里换强调色，面板要跟着变
        DistributedNotificationCenter.default.addObserver(
            forName: NSNotification.Name("AppleColorPreferencesChangedNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.web.evaluateJavaScript(WebBridge.accentJS())
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(appResignedActive),
            name: NSApplication.didResignActiveNotification, object: nil
        )

        // 换分辨率 / 插拔显示器后重新贴回刘海
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.relayout()
        }

    }

    private func relayout() {
        guard let screen = NSScreen.main else { return }
        geometry = NotchGeometry(screen: screen)
        panel.setFrame(geometry.expandedRect, display: false)
        installMask()
        maskLayer.path = expanded ? fullMaskPath() : foldedMaskPath()
        web.evaluateJavaScript("document.documentElement.style.setProperty('--notch-h','\(geometry.notchHeight)px')")
    }

    private func loadUI() {
        let dir = uiDirectory()
        let html = Self.inline(at: dir)
        web.loadHTMLString(html, baseURL: dir)
    }

    private func uiDirectory() -> URL {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Sources/NotchDesk
            .deletingLastPathComponent()   // Sources
            .deletingLastPathComponent()   // 项目根
            .appendingPathComponent("Resources/ui")

        // --dev 直接读仓库里的界面，配合 ⌘R 重载，改完不用重新构建
        if ProcessInfo.processInfo.arguments.contains("--dev"),
           FileManager.default.fileExists(atPath: repo.appendingPathComponent("index.html").path) {
            print("[ND] dev ui=\(repo.path)")
            return repo
        }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("ui"),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("index.html").path) {
            return res
        }
        return repo
    }

    /// WKWebView 对 file:// 子资源的读取在裸二进制里不可靠，改成内联后一次加载。
    private static func inline(at dir: URL) -> String {
        func read(_ name: String) -> String? {
            try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
        }
        guard var html = read("index.html") else {
            return "<body style='background:#111;color:#eee;font:13px -apple-system;padding:20px'>找不到 Resources/ui/index.html</body>"
        }
        if let css = read("app.css") {
            html = html.replacingOccurrences(of: "<link rel=\"stylesheet\" href=\"app.css\">",
                                             with: "<style>\n\(css)\n</style>")
        }
        if let js = read("app.js") {
            html = html.replacingOccurrences(of: "<script src=\"app.js\"></script>",
                                             with: "<script>\n\(js)\n</script>")
        }
        return html
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("[ND] didFail \(error)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        print("[ND] didFailProvisional \(error)")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let js = "document.documentElement.style.setProperty('--notch-h','\(geometry.notchHeight)px')"
        webView.evaluateJavaScript(js)
        if expanded { webView.evaluateJavaScript("window.nd && nd.onExpand(true)") }
    }

    @objc private func appResignedActive() {
        if expanded { setExpanded(false) }
    }

    /// LSUIElement 没有可见菜单栏，但 ⌘C/⌘V/⌘A 靠菜单的 key equivalent 触发，
    /// 不装这份 Edit 菜单，WebView 里的粘贴、全选就全失效。
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let root = NSMenuItem()
        root.submenu = edit
        let main = NSMenu()
        main.addItem(root)
        NSApp.mainMenu = main
    }

    /// 菜单栏图标：实心屏幕 + 顶部刘海缺口，和系统图标一样是 template。
    private static func statusIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            let p = NSBezierPath()
            p.move(to: NSPoint(x: 6.6, y: 12.6))
            p.line(to: NSPoint(x: 3.9, y: 12.6))
            p.curve(to: NSPoint(x: 1.9, y: 10.6), controlPoint1: NSPoint(x: 2.7, y: 12.6), controlPoint2: NSPoint(x: 1.9, y: 11.9))
            p.line(to: NSPoint(x: 1.9, y: 5.4))
            p.curve(to: NSPoint(x: 3.9, y: 3.4), controlPoint1: NSPoint(x: 1.9, y: 4.1), controlPoint2: NSPoint(x: 2.7, y: 3.4))
            p.line(to: NSPoint(x: 12.1, y: 3.4))
            p.curve(to: NSPoint(x: 14.1, y: 5.4), controlPoint1: NSPoint(x: 13.3, y: 3.4), controlPoint2: NSPoint(x: 14.1, y: 4.1))
            p.line(to: NSPoint(x: 14.1, y: 10.6))
            p.curve(to: NSPoint(x: 12.1, y: 12.6), controlPoint1: NSPoint(x: 14.1, y: 11.9), controlPoint2: NSPoint(x: 13.3, y: 12.6))
            p.line(to: NSPoint(x: 9.4, y: 12.6))
            p.line(to: NSPoint(x: 9.4, y: 11.4))
            p.curve(to: NSPoint(x: 8.5, y: 10.5), controlPoint1: NSPoint(x: 9.4, y: 10.9), controlPoint2: NSPoint(x: 9.0, y: 10.5))
            p.line(to: NSPoint(x: 7.5, y: 10.5))
            p.curve(to: NSPoint(x: 6.6, y: 11.4), controlPoint1: NSPoint(x: 7.0, y: 10.5), controlPoint2: NSPoint(x: 6.6, y: 10.9))
            p.close()
            NSColor.black.setFill()
            p.fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "展开 / 收起", action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 NotchDesk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        return menu
    }

    /// 设置就在面板里（模型 / Key），菜单只负责把面板叫到设置面板上。
    @objc private func openSettings() {
        setExpanded(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { [weak self] in
            self?.web.evaluateJavaScript("window.openSettings && openSettings()")
        }
    }

    @objc private func toggle() { setExpanded(!expanded) }



    private func setExpanded(_ next: Bool) {
        guard next != expanded else { return }
        expanded = next
        if next { OCR.warmUp() }
        panel.isExpanded = next
        panel.ignoresMouseEvents = !next

        if next, panel.contentView?.layer?.mask == nil,
           !ProcessInfo.processInfo.arguments.contains("--nomask") {
            installMask()
        }

        // 表面（遮罩路径）先铺开，内容随后淡入。窗口 frame 和 WebView 尺寸全程不动，
        // 所以既没有重排，也不会被拉变形。
        let full = fullMaskPath()
        let folded = foldedMaskPath()
        let reveal = CABasicAnimation(keyPath: "path")
        reveal.fromValue = next ? folded : full
        reveal.toValue = next ? full : folded
        reveal.duration = next ? 0.3 : 0.16
        reveal.timingFunction = next
            ? CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            : CAMediaTimingFunction(name: .easeIn)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = next ? 0 : 1
        fade.toValue = next ? 1 : 0
        fade.duration = next ? 0.2 : 0.08
        fade.beginTime = CACurrentMediaTime() + (next ? 0.07 : 0)
        fade.fillMode = .backwards    // 延迟期间也要按 fromValue 显示，否则先闪一帧满内容
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)

        if next {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            maskLayer.path = folded
            web.layer?.opacity = 0
            CATransaction.commit()
        }

        // 模型值必须同步落到终点，否则动画播完后会闪回一次起始画面
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if next { panel.alphaValue = 1 }
        maskLayer.path = next ? full : folded
        maskLayer.add(reveal, forKey: "reveal")
        if let layer = web.layer {
            layer.opacity = next ? 1 : 0
            layer.add(fade, forKey: "fade")
        }
        CATransaction.setCompletionBlock { [weak self] in
            guard let self else { return }
            if !self.expanded {
                self.panel.alphaValue = 0
                DispatchQueue.main.async {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.maskLayer.path = self.fullMaskPath()
                    self.web.layer?.opacity = 1
                    CATransaction.commit()
                }
            }
        }
        CATransaction.commit()

        if next {
            panel.makeKeyAndOrderFront(nil)
            if !ProcessInfo.processInfo.arguments.contains("--quiet") {
                NSApp.activate(ignoringOtherApps: true)
            }
            panel.makeFirstResponder(web)
        }

        web.evaluateJavaScript("window.nd && nd.onExpand(\(next))")
    }

    /// 漏斗遮罩只装一次，锚在顶边中点。
    private func installMask() {
        guard let host = panel.contentView else { return }
        host.wantsLayer = true
        guard let layer = host.layer else { return }
        maskLayer.frame = host.bounds
        maskLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
        maskLayer.position = CGPoint(x: host.bounds.midX, y: host.bounds.maxY)
        maskLayer.path = foldedMaskPath()
        layer.mask = maskLayer
    }

    private func fullMaskPath() -> CGPath? {
        guard let host = panel.contentView else { return nil }
        return NotchPath.make(size: host.bounds.size,
                              notchWidth: geometry.notchWidth,
                              notchHeight: geometry.notchHeight)
    }

    private func foldedMaskPath() -> CGPath? {
        guard let host = panel.contentView else { return nil }
        return NotchPath.make(size: host.bounds.size,
                              notchWidth: geometry.notchWidth,
                              notchHeight: geometry.notchHeight,
                              reveal: geometry.notchHeight)
    }

}
