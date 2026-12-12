import AppKit

/// 外观三选一：跟随系统 / 浅色 / 深色。Web 层的颜色靠 prefers-color-scheme 自己跟。
enum ThemeMode: String {
    case system, light, dark

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// 普通可缩放窗口：系统标题栏 + 玻璃内容。关掉只是隐藏，退出走菜单或 ⌘Q。
final class MainWindow: NSWindow {
    static let frameAutosaveName = "wtoolsMainWindow"
    static let defaultContentSize = NSSize(width: 880, height: 544)   // 880 / 1.618 ≈ 544
    static let minContentSize = NSSize(width: 520, height: 400)

    var theme: ThemeMode = .system { didSet { applyTheme() } }
    /// 外观变了（含跟随系统时系统自己变），让上层重刷强调色的深浅
    var onAppearanceChange: (() -> Void)?

    private let material = NSVisualEffectView()
    private let scrim = NSView()
    private var appearanceObs: NSKeyValueObservation?

    var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.defaultContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        title = "wtools"
        isReleasedWhenClosed = false       // 强引用在 AppDelegate，关掉不释放
        isOpaque = false
        backgroundColor = .clear
        animationBehavior = .none
        level = .floating                  // 始终浮在其它 app 之上
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentMinSize = Self.minContentSize

        guard let host = contentView else { return }
        host.wantsLayer = true

        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.autoresizingMask = [.width, .height]
        material.frame = host.bounds
        host.addSubview(material)

        scrim.wantsLayer = true
        scrim.autoresizingMask = [.width, .height]
        scrim.frame = host.bounds
        host.addSubview(scrim)

        appearanceObs = observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            self?.applyScrim()
            self?.onAppearanceChange?()
        }
        applyTheme()
    }

    /// appearance 一旦改，effectiveAppearance 要过一拍才更新，所以纱和材质分两步设。
    private func applyTheme() {
        appearance = theme.appearance
        material.appearance = NSAppearance(named: theme == .light ? .vibrantLight : .vibrantDark)
        applyScrim()
        onAppearanceChange?()
    }

    /// 壁纸透太多会把文字压成看不清，加一层纱统一到面板底色
    private func applyScrim() {
        let dark = isDark
        scrim.layer?.backgroundColor = dark
            ? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.82).cgColor
            : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.80).cgColor
    }

    /// 点窗口时 app 必须真的激活，否则键盘事件进不了 WebView。
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
            makeKey()
        }
        super.sendEvent(event)
    }
}
