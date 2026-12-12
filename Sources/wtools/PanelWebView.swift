import AppKit
import WebKit

/// 面板不是浏览器：右键菜单里只留剪切/复制/粘贴/检查，去掉重新载入、前进后退、打开链接。
final class PanelWebView: WKWebView {
    private static let hidden: Set<String> = [
        "WKMenuItemIdentifierReload",
        "WKMenuItemIdentifierGoBack",
        "WKMenuItemIdentifierGoForward",
        "WKMenuItemIdentifierOpenLink",
        "WKMenuItemIdentifierOpenLinkInNewWindow",
        "WKMenuItemIdentifierDownloadImage",
        "WKMenuItemIdentifierDownloadLinkedFile",
    ]

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.items.removeAll { item in
            guard let id = item.identifier?.rawValue else { return false }
            return Self.hidden.contains(id)
        }
    }
}
