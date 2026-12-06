import AppKit

/// 贴在刘海上的无边框透明面板。收起时不允许成为 key window，避免抢焦点。
final class NotchPanel: NSPanel {
    static let panelColor = NSColor(srgbRed: 0.047, green: 0.047, blue: 0.055, alpha: 1).cgColor
    var isExpanded = false

    private let material = NSVisualEffectView()
    private let scrim = NSView()
    private let notchCover = NSView()

    init(rect: NSRect, notchHeight: CGFloat) {
        super.init(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .statusBar
        // 全屏 app 上也能浮出来；不参与 Cmd+` 循环
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        // 系统浅色模式下 .hudWindow 会渲染成浅色，和刘海/深色配色冲突，强制深色
        appearance = NSAppearance(named: .darkAqua)

        guard let host = contentView else { return }
        host.wantsLayer = true

        // 壁纸模糊垫在底下，由漏斗形 mask 一起裁
        material.appearance = NSAppearance(named: .vibrantDark)
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.autoresizingMask = [.width, .height]
        material.frame = host.bounds
        host.addSubview(material)

        // 壁纸透太多会把白底文本压成看不清，加一层黑纱统一到深色玻璃
        scrim.wantsLayer = true
        scrim.layer?.backgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.82).cgColor
        scrim.autoresizingMask = [.width, .height]
        scrim.frame = host.bounds
        host.addSubview(scrim)

        // 物理刘海那一条必须纯黑，否则和黑色刘海错色
        notchCover.wantsLayer = true
        notchCover.layer?.backgroundColor = NotchPanel.panelColor
        notchCover.autoresizingMask = [.width, .minYMargin]
        notchCover.frame = NSRect(x: 0, y: host.bounds.height - notchHeight,
                                  width: host.bounds.width, height: notchHeight)
        host.addSubview(notchCover)
    }

    override var canBecomeKey: Bool { isExpanded }
    override var canBecomeMain: Bool { false }

    /// 点面板时 app 必须真的激活，否则键盘事件进不了 WebView。
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
            makeKey()
        }
        super.sendEvent(event)
    }
}
