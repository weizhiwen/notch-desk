import AppKit

/// 刘海几何。有刘海屏用 safeAreaInsets 量，无刘海屏退化成菜单栏下方一条胶囊。
struct NotchGeometry {
    let screen: NSScreen
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    static let expandedWidth: CGFloat = 600
    static let expandedHeight: CGFloat = 460

    init(screen: NSScreen) {
        self.screen = screen
        let frame = screen.frame
        let hasNotch = screen.safeAreaInsets.top > 0
            && screen.auxiliaryTopLeftArea != nil
            && screen.auxiliaryTopRightArea != nil

        if hasNotch, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            // 中间剩下的那段就是刘海
            self.notchWidth = frame.width - left.width - right.width
        } else {
            self.notchWidth = 180
        }
        self.notchHeight = hasNotch ? screen.safeAreaInsets.top : 24
    }

    var collapsedRect: NSRect {
        NSRect(
            x: screen.frame.midX - notchWidth / 2,
            y: screen.frame.maxY - notchHeight,
            width: notchWidth,
            height: notchHeight
        )
    }

    var expandedRect: NSRect {
        NSRect(
            x: screen.frame.midX - Self.expandedWidth / 2,
            y: screen.frame.maxY - notchHeight - Self.expandedHeight,
            width: Self.expandedWidth,
            height: notchHeight + Self.expandedHeight
        )
    }
}
