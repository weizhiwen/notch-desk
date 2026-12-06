import Foundation

/// OpenAI 兼容的 /chat/completions 流式翻译。不用 Combine，靠回调往页面推。
final class Translator {
    typealias Event = WebBridge.Event

    private var task: Task<Void, Never>?

    func start(text: String, toZh: Bool, baseURL: String, model: String, key: String,
               onEvent: @escaping (Event) -> Void) {
        cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !key.isEmpty else { return onEvent(.error("还没设置 API key")) }

        let root = baseURL.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: root + "/chat/completions") else {
            return onEvent(.error("Base URL 不合法"))
        }

        let system = toZh
            ? "把用户给的文本翻译成自然的中文。只输出译文，不要解释。"
            : "Translate the user's text into natural English. Output only the translation."

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 60
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model.isEmpty ? "deepseek-chat" : model,
            "stream": true,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": trimmed],
            ],
        ])

        task = Task { [weak self] in
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: req)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    var detail = ""
                    for try await line in bytes.lines { detail += line; if detail.count > 300 { break } }
                    throw NSError(domain: "Translator", code: http.statusCode, userInfo: [
                        NSLocalizedDescriptionKey: "HTTP \(http.statusCode) \(detail.prefix(200))",
                    ])
                }
                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    guard line.hasPrefix("data:") else { continue }
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" { break }
                    guard let data = payload.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let choices = obj["choices"] as? [[String: Any]],
                          let delta = choices.first?["delta"] as? [String: Any],
                          let piece = delta["content"] as? String
                    else { continue }
                    onEvent(.delta(piece))
                }
                onEvent(.done)
            } catch is CancellationError {
                onEvent(.done)
            } catch {
                onEvent(.error(error.localizedDescription))
            }
            self?.task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}
