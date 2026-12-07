import AppKit
import Vision

/// 本地文字识别，走系统 Vision，不联网、不需要任何系统授权。
enum OCR {
    private static var warmed = false

    /// 第一次调用要加载 Vision 的语言模型（本机实测 12.6s，之后 0.05s），
    /// 面板首次展开时预热一次，免得用户第一次粘贴以为卡死。
    static func warmUp() {
        guard !warmed else { return }
        warmed = true
        DispatchQueue.global(qos: .utility).async {
            let img = NSImage(size: NSSize(width: 16, height: 16))
            img.lockFocus()
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 16, height: 16).fill()
            img.unlockFocus()
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        }
    }

    static func recognize(_ data: Data, done: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let image = NSImage(data: data),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { return DispatchQueue.main.async { done("") } }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "en-US"]

            do {
                try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
            } catch {
                return DispatchQueue.main.async { done("") }
            }

            // Vision 的返回顺序不保证是阅读顺序，按行从上到下、同行从左到右重排
            let lines = (request.results ?? []).compactMap { obs -> (CGFloat, CGFloat, String)? in
                guard let s = obs.topCandidates(1).first?.string else { return nil }
                return (obs.boundingBox.maxY, obs.boundingBox.minX, s)
            }
            .sorted { a, b in
                if abs(a.0 - b.0) > 0.012 { return a.0 > b.0 }
                return a.1 < b.1
            }
            .map { $0.2 }

            DispatchQueue.main.async { done(lines.joined(separator: "\n")) }
        }
    }
}
