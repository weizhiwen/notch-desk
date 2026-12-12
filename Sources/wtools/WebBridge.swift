import AppKit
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
    static func accentJS(dark: Bool) -> String {
        let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? NSColor.systemBlue
        func comps(_ l: NSColor) -> (Int, Int, Int) {
            (Int((l.redComponent * 255).rounded()),
             Int((l.greenComponent * 255).rounded()),
             Int((l.blueComponent * 255).rounded()))
        }
        let (r, g, b) = comps(c)
        // 强调色当文字用：深色底混 45% 白提亮，浅色底压到 72% 保证够暗
        let t: (CGFloat) -> CGFloat = { v in dark ? min(1, v * 0.55 + 0.45) : v * 0.72 }
        let (lr, lg, lb) = comps(NSColor(srgbRed: t(c.redComponent), green: t(c.greenComponent),
                                        blue: t(c.blueComponent), alpha: 1))
        return """
        (function(){
          var id = 'nd-accent', s = document.getElementById(id);
          if (!s) { s = document.createElement('style'); s.id = id; document.head.appendChild(s); }
          s.textContent = ':root{--accent:rgb(\(r) \(g) \(b));--accent-text:rgb(\(lr) \(lg) \(lb));' +
            '--accent-soft:rgba(\(r),\(g),\(b),.16);--accent-line:rgba(\(r),\(g),\(b),.45)}';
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
        default:
            break
        }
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

        var json: String? {
            let dict: [String: Any]
            switch self {
            case .delta(let s): dict = ["e": "delta", "t": s]
            case .done: dict = ["e": "done"]
            case .error(let m): dict = ["e": "error", "m": m]
            case .key(let saved): dict = ["e": "key", "saved": saved]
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
