import AppKit

/// 顶部只有刘海宽度、下方全宽的漏斗形路径（左上原点坐标）。
enum NotchPath {
    /// reveal：只露出顶部这么高，用于展开动画的中间帧（顶部对齐，y 向下压扁）。
    static func make(size: CGSize, notchWidth: CGFloat, notchHeight: CGFloat,
                     bottomRadius: CGFloat = 18, hornRadius: CGFloat = 12,
                     reveal: CGFloat? = nil) -> CGPath {
        let w = size.width, h = size.height
        let nw = min(notchWidth, w), nh = min(notchHeight, h)
        let left = (w - nw) / 2, right = left + nw
        let br = min(bottomRadius, h / 2)
        let cr = min(hornRadius, nh)

        // reveal：按这个高度单独生成一个完整漏斗，圆角不被压扁，再顶到窗口上沿
        if let reveal, reveal < h {
            let small = make(size: CGSize(width: w, height: reveal), notchWidth: notchWidth,
                             notchHeight: notchHeight, bottomRadius: bottomRadius,
                             hornRadius: hornRadius)
            var up = CGAffineTransform(translationX: 0, y: h - reveal)
            return small.copy(using: &up) ?? small
        }

        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: nh))
        p.addLine(to: CGPoint(x: left - cr, y: nh))
        p.addQuadCurve(to: CGPoint(x: left, y: nh - cr), control: CGPoint(x: left, y: nh))
        p.addLine(to: CGPoint(x: left, y: 0))
        p.addLine(to: CGPoint(x: right, y: 0))
        p.addLine(to: CGPoint(x: right, y: nh - cr))
        p.addQuadCurve(to: CGPoint(x: right + cr, y: nh), control: CGPoint(x: right, y: nh))
        p.addLine(to: CGPoint(x: w, y: nh))
        p.addLine(to: CGPoint(x: w, y: h - br))
        p.addQuadCurve(to: CGPoint(x: w - br, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: br, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - br), control: CGPoint(x: 0, y: h))
        p.closeSubpath()

        // NSView 支持的 CALayer 是左下原点，翻一下 y
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        var path = p.copy(using: &flip) ?? p

        return path
    }
}
