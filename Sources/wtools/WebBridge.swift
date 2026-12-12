import AppKit
import ServiceManagement
import WebKit

/// JS ↔ Swift 的桥。所有能力都收在一条 "nd" 消息通道上。
final class WebBridge: NSObject, WKScriptMessageHandler, WKUIDelegate {
    private weak var web: WKWebView?
    private let translator = Translator()
    var onToggle: (() -> Void)?
    /// 外观切换（system / light / dark），由 AppDelegate 落到窗口
    var onTheme: ((String) -> Void)?

    func configuration(dark: Bool) -> WKWebViewConfiguration {
        let cfg = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.add(self, name: "nd")
        controller.addUserScript(WKUserScript(source: Self.accentJS(dark: dark), injectionTime: .atDocumentEnd,
                                             forMainFrameOnly: true))
        cfg.userContentController = controller
        return cfg
    }

    /// 强调色读系统设置，注入成 CSS 变量；用户改颜色或改外观时重新跑一遍同一个脚本。
    /// 系统强调色是满饱和原色，直接铺在 hudWindow 玻璃上会跳。注入前先降饱和、
    /// 再把明度拉到目标值：深色底实心按钮要够亮才压得住深字，浅色底要够暗白字才读得清。
    /// 色相不动，用户换系统强调色时仍能分辨蓝/绿/紫，只是都柔和一档。
    static func accentJS(dark: Bool) -> String {
        let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? NSColor.systemBlue
        let src = [c.redComponent, c.greenComponent, c.blueComponent]
        let gray = src.reduce(0, +) / 3
        let desat: CGFloat = dark ? 0.42 : 0.30
        var rgb = src.map { $0 * (1 - desat) + gray * desat }
        let lum = rgb[0] * 0.2126 + rgb[1] * 0.7152 + rgb[2] * 0.0722
        let target: CGFloat = dark ? 0.60 : 0.38
        if lum < target {
            let k = (target - lum) / (1 - lum)
            rgb = rgb.map { $0 + k * (1 - $0) }
        } else if lum > 0 {
            let k = target / lum
            rgb = rgb.map { $0 * k }
        }
        // 强调色当文字用：深色底再往白混一档，浅色底压暗一档
        let textRgb = dark ? rgb.map { $0 + 0.35 * (1 - $0) } : rgb.map { $0 * 0.78 }
        func ints(_ v: [CGFloat]) -> [Int] { v.map { Int((min(1, max(0, $0)) * 255).rounded()) } }
        let (r, g, b) = (ints(rgb)[0], ints(rgb)[1], ints(rgb)[2])
        let (lr, lg, lb) = (ints(textRgb)[0], ints(textRgb)[1], ints(textRgb)[2])
        // 实心按钮上的字：新 accent 够亮用深字，不够亮用白字（浅色模式 --accent-ink 的白走这条）
        let ink = target >= 0.5 ? "11,16,32" : "255,255,255"
        return """
        (function(){
          var id = 'nd-accent', s = document.getElementById(id);
          if (!s) { s = document.createElement('style'); s.id = id; document.head.appendChild(s); }
          s.textContent = ':root{--accent:rgb(\(r) \(g) \(b));--accent-text:rgb(\(lr) \(lg) \(lb));' +
            '--accent-soft:rgba(\(r),\(g),\(b),.16);--accent-line:rgba(\(r),\(g),\(b),.45);' +
            '--accent-ink:\(ink)}';
        })();
        """
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String
        else { return }
        let sender = message.webView
        web = sender

        switch type {
        case "translate":
            translator.start(
                text: body["text"] as? String ?? "",
                toZh: (body["to"] as? String) != "en",
                baseURL: body["baseURL"] as? String ?? "",
                model: body["model"] as? String ?? "",
                key: SecretStore.load(),
                onEvent: { [weak self] event in self?.emit(event) }
            )
        case "cancel":
            translator.cancel()
        case "copy":
            let text = body["text"] as? String ?? ""
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            // 带 ttl 的复制（密码）：到期只在剪贴板没被覆盖时清掉
            if let ttl = body["ttl"] as? Double, ttl > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + ttl) {
                    if NSPasteboard.general.string(forType: .string) == text {
                        NSPasteboard.general.clearContents()
                    }
                }
            }
        case "ocr":
            let b64 = body["image"] as? String ?? ""
            guard let data = Data(base64Encoded: b64) else { break }
            OCR.recognize(data) { [weak self] text in self?.emit(.ocr(text)) }
        case "saveKey":
            SecretStore.save(body["key"] as? String ?? "")
            emit(.key(saved: !((body["key"] as? String) ?? "").isEmpty))
        case "keyStatus":
            emit(.key(saved: !SecretStore.load().isEmpty))
        case "collapse":
            onToggle?()
        case "setTheme":
            onTheme?(body["mode"] as? String ?? "system")
        case "autostartStatus":
            emit(.autostart(on: Self.isAutostartOn(), error: nil))
        case "setAutostart":
            let on = body["on"] as? Bool ?? false
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                let now = Self.isAutostartOn()
                emit(.autostart(on: now, error: now == on ? nil : "设置失败，请在系统设置里开启"))
            } catch {
                emit(.autostart(on: Self.isAutostartOn(), error: "设置失败，请在系统设置里开启"))
            }
        default:
            break
        }
    }

    static func isAutostartOn() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// 外链用系统浏览器打开，不在面板里跳走。
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { NSWorkspace.shared.open(url) }
        return nil
    }

    private func emit(_ event: Event) {
        guard let json = event.json else { return }
        web?.evaluateJavaScript("window.nd && nd.emit(\(json))")
    }

    enum Event {
        case delta(String)
        case done
        case error(String)
        case key(saved: Bool)
        case ocr(String)
        case autostart(on: Bool, error: String?)

        var json: String? {
            let dict: [String: Any]
            switch self {
            case .delta(let s): dict = ["e": "delta", "t": s]
            case .done: dict = ["e": "done"]
            case .error(let m): dict = ["e": "error", "m": m]
            case .key(let saved): dict = ["e": "key", "saved": saved]
            case .autostart(let on, let error):
                dict = ["e": "autostart", "on": on, "error": error ?? ""]
            case .ocr(let text): dict = ["e": "ocr", "t": text]
            }
            guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }
}

/// API key 存在 Application Support 下，文件权限 0600。
/// 不用 Keychain：ad-hoc 签名每次重建都会变，Keychain 会因此反复弹授权框。
enum SecretStore {
    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("wtools", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("api-key")
    }

    static func load() -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    static func save(_ value: String) {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? v.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
