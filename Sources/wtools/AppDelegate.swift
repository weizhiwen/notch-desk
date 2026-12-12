import AppKit
import Carbon.HIToolbox
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate {
    private var window: MainWindow!
    private var web: WKWebView!
    private var bridge: WebBridge!
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var visible = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard NSScreen.main != nil else { return NSApp.terminate(nil) }

        let w = MainWindow()
        window = w
        w.delegate = self
        // 首次启动居中；之后还原上次拖出来的位置和尺寸
        if !w.setFrameUsingName(MainWindow.frameAutosaveName) { w.center() }
        w.setFrameAutosaveName(MainWindow.frameAutosaveName)
        // 主题存 UserDefaults：Web 层稍后会用 localStorage 的值再同步一次
        w.theme = ThemeMode(rawValue: UserDefaults.standard.string(forKey: Self.themeKey) ?? "") ?? .system
        w.onAppearanceChange = { [weak self, weak w] in
            guard let self, let w else { return }
            self.web?.evaluateJavaScript(WebBridge.accentJS(dark: w.isDark))
        }

        bridge = WebBridge()
        bridge.onToggle = { [weak self] in self?.toggle() }
        bridge.onTheme = { [weak self] mode in self?.applyTheme(mode) }

        web = PanelWebView(frame: w.contentView?.bounds ?? NSRect(origin: .zero, size: MainWindow.defaultContentSize),
                           configuration: bridge.configuration(dark: w.isDark))
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = bridge
        // 窗口靠底下的材质层出画面，WebView 本身必须透明
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = .clear
        w.contentView?.addSubview(web)

        loadUI()

        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)) { [weak self] in
            self?.toggle()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.image = Self.statusIcon()
        statusItem?.button?.imagePosition = .imageOnly
        statusItem?.menu = makeStatusMenu()

        installEditMenu()

        // 页脚内存读数：2 秒推一次，窗口隐藏时跳过
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.visible else { return }
            self.web.evaluateJavaScript("window.nd && nd.mem(\(Self.residentBytes()))")
        }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.visible else { return event }
            if event.keyCode == 53 {          // Esc
                self.hideWindow()
                return nil
            }
            if event.keyCode == 15, event.modifierFlags.contains(.command),
               ProcessInfo.processInfo.arguments.contains("--dev") {   // ⌘R 只在 --dev 下重载
                self.loadUI()
                return nil
            }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "," {
                self.web.evaluateJavaScript("selectPane('settings')")
                return nil
            }
            if event.modifierFlags.contains(.command),
               let n = Int(event.charactersIgnoringModifiers ?? ""), (1...6).contains(n) {
                let names = ["translate", "json", "password", "calc", "ocr", "diff"]
                self.web.evaluateJavaScript("selectPane('\(names[n - 1])')")
                return nil
            }
            return event
        }

        // 系统设置里换强调色，窗口要跟着变
        DistributedNotificationCenter.default.addObserver(
            forName: NSNotification.Name("AppleColorPreferencesChangedNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.web.evaluateJavaScript(WebBridge.accentJS(dark: self?.window.isDark ?? true))
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(appResignedActive),
            name: NSApplication.didResignActiveNotification, object: nil
        )

        showWindow()

        // 自检用：先藏起来再做一轮显示/隐藏
        if ProcessInfo.processInfo.arguments.contains("--cycle") {
            hideWindow()
            for (t, open) in [(0.3, true), (1.2, false), (2.1, true), (3.0, false)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                    guard let self else { return }
                    open ? self.showWindow() : self.hideWindow()
                }
            }
        }
    }

    private static let themeKey = "ThemeMode"

    /// Web 设置页选了外观：存下来，立刻套到窗口和强调色上
    private func applyTheme(_ raw: String) {
        let mode = ThemeMode(rawValue: raw) ?? .system
        UserDefaults.standard.set(mode.rawValue, forKey: Self.themeKey)
        window.theme = mode
    }

    /// 本进程常驻内存（Activity Monitor「内存」列的近似值）
    private static func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return ok == KERN_SUCCESS ? UInt64(info.resident_size) : 0
    }

    private func showWindow() {
        guard !visible else { return }
        visible = true
        OCR.warmUp()
        if !ProcessInfo.processInfo.arguments.contains("--quiet") {
            NSApp.activate(ignoringOtherApps: true)
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
        web.evaluateJavaScript("window.nd && nd.onExpand(true)")
    }

    private func hideWindow() {
        guard visible else { return }
        visible = false
        window.orderOut(nil)
        web.evaluateJavaScript("window.nd && nd.onExpand(false)")
    }

    @objc private func toggle() {
        visible ? hideWindow() : showWindow()
    }

    private func loadUI() {
        let dir = uiDirectory()
        let html = Self.inline(at: dir)
        web.loadHTMLString(html, baseURL: dir)
    }

    private func uiDirectory() -> URL {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Sources/wtools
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
        if visible { webView.evaluateJavaScript("window.nd && nd.onExpand(true)") }
    }

    @objc private func appResignedActive() {
        if visible { hideWindow() }
    }

    // 红灯 / 黄灯不是退出：关掉和最小化都记为隐藏，⌥Space 能叫回来
    func windowWillClose(_ notification: Notification) {
        visible = false
        web.evaluateJavaScript("window.nd && nd.onExpand(false)")
    }

    func windowDidMiniaturize(_ notification: Notification) {
        visible = false
        web.evaluateJavaScript("window.nd && nd.onExpand(false)")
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

    /// 菜单栏图标：和 app 图标同一个「圆角方块 + 镂空 w」，template 单色。
    private static func statusIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let box = CGPath(roundedRect: CGRect(x: 1, y: 1, width: 14, height: 14),
                             cornerWidth: 3.4, cornerHeight: 3.4, transform: nil)
            ctx.addPath(box)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()

            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.setLineWidth(1.7)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: 3.6, y: 10.7))
            ctx.addLine(to: CGPoint(x: 5.8, y: 5.3))
            ctx.addLine(to: CGPoint(x: 8.0, y: 10.7))
            ctx.addLine(to: CGPoint(x: 10.2, y: 5.3))
            ctx.addLine(to: CGPoint(x: 12.4, y: 10.7))
            ctx.strokePath()
            ctx.restoreGState()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "显示 / 隐藏", action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 wtools", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        return menu
    }

    /// 设置就在窗口里（模型 / Key），菜单只负责把窗口叫到设置页上。
    @objc private func openSettings() {
        showWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.web.evaluateJavaScript("window.openSettings && openSettings()")
        }
    }
}
