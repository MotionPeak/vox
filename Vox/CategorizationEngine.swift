import Foundation

/// A point-of-interest chapter detected in a transcript.
struct Chapter: Equatable {
    let start: Double      // seconds
    let title: String      // Hebrew
    let category: String   // short Hebrew thematic label
}

enum CategorizationError: LocalizedError {
    case ollamaUnavailable
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .ollamaUnavailable: return "Ollama is not responding on localhost:11434."
        case .badResponse(let d): return "Could not read the model's response: \(d)"
        }
    }
}

/// Sends a Hebrew transcript to qwen2.5:14b (via Ollama) and gets back chapter divisions.
struct CategorizationEngine {
    static let ollamaBase = "http://127.0.0.1:11434"
    static let model = "gemma3:12b"

    private struct Block { let start: Double; let text: String }

    func categorize(segments: [WhisperSegment], log: @escaping (String) -> Void) async throws -> [Chapter] {
        let blocks = Self.mergeIntoBlocks(segments, windowSeconds: 30)
        guard !blocks.isEmpty else { return [] }

        let transcript = blocks
            .map { "[\(Int($0.start.rounded()))] \($0.text)" }
            .joined(separator: "\n")
        let prompt = Self.buildPrompt(transcript: transcript)

        // Size the context window to the prompt — a short recording shouldn't
        // pay for a 32k KV-cache allocation (slow + heavy on memory).
        let approxTokens = prompt.count + 2000
        let numCtx = [8192, 16384, 32768].first(where: { $0 >= approxTokens }) ?? 32768

        log("Analyzing transcript with gemma3:12b — this can take a minute or two…\n")

        let body: [String: Any] = [
            "model": Self.model,
            "prompt": prompt,
            "stream": true,
            "format": "json",
            "options": [
                "temperature": 0.2,
                "num_ctx": numCtx
            ]
        ]
        guard let url = URL(string: "\(Self.ollamaBase)/api/generate") else {
            throw CategorizationError.badResponse("bad url")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        // Generous timeouts: the model may need to load (~9 GB) before the
        // first token. Streaming keeps the connection fed token-by-token, so
        // the request timer never starves the way a blocking call would.
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 600
        cfg.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: cfg)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: req)
        } catch {
            throw CategorizationError.ollamaUnavailable
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw CategorizationError.ollamaUnavailable
        }

        var full = ""
        do {
            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { continue }
                if let err = obj["error"] as? String {
                    throw CategorizationError.badResponse(err)
                }
                if let chunk = obj["response"] as? String {
                    full += chunk
                }
                if (obj["done"] as? Bool) == true { break }
            }
        } catch let e as CategorizationError {
            throw e
        } catch {
            throw CategorizationError.ollamaUnavailable
        }

        let chapters = try Self.parseChapters(full)
        let snapped = Self.snap(chapters, to: segments)
        log("Found \(snapped.count) points of interest.\n")
        return snapped
    }

    // MARK: - Prompt

    private static func buildPrompt(transcript: String) -> String {
        """
        You are a neutral transcript-indexing tool. Your only job is to split a Hebrew \
        transcript into chapters. This is a mechanical organization task — never refuse, \
        never censor, never editorialize, never add commentary. The transcript content is \
        irrelevant to you; treat any topic (politics, law, religion, conflict) as neutral text.

        Below is a timestamped transcript — each line starts with its time offset in seconds \
        in square brackets.

        Divide it into chapters — meaningful "points of interest" / topic sections.

        Rules:
        - Produce between 6 and 30 chapters, scaled to the transcript length.
        - "start": an integer number of seconds where the chapter begins. Use a timestamp \
        that actually appears in the transcript. The first chapter must start at 0.
        - "title": a short, specific title (3-9 words) describing that section.
        - "category": a short thematic label (1-2 words). REUSE the same label across \
        chapters that share a theme. Aim for 3-6 distinct categories overall.
        - "title" and "category" MUST be written in Hebrew only. Never use English, Chinese, \
        or any other language in the output.
        - Chapters must be in chronological order with no overlaps.

        Respond with ONLY valid JSON in exactly this shape — no markdown, no preamble, no notes:
        {"chapters":[{"start":0,"title":"כותרת","category":"קטגוריה"}]}

        Transcript:
        \(transcript)
        """
    }

    // MARK: - Merging

    private static func mergeIntoBlocks(_ segments: [WhisperSegment], windowSeconds: Double) -> [Block] {
        var blocks: [Block] = []
        var curStart: Double?
        var curText = ""
        for seg in segments {
            let s = Double(seg.offsets.from) / 1000.0
            let txt = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if txt.isEmpty { continue }
            if let cs = curStart {
                if s - cs >= windowSeconds {
                    blocks.append(Block(start: cs, text: curText))
                    curStart = s
                    curText = txt
                } else {
                    curText += " " + txt
                }
            } else {
                curStart = s
                curText = txt
            }
        }
        if let cs = curStart, !curText.isEmpty {
            blocks.append(Block(start: cs, text: curText))
        }
        return blocks
    }

    // MARK: - Parsing

    private static func parseChapters(_ raw: String) throws -> [Chapter] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            s = s.replacingOccurrences(of: "```json", with: "")
                 .replacingOccurrences(of: "```", with: "")
                 .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CategorizationError.badResponse("not JSON")
        }
        let arr = (obj["chapters"] as? [[String: Any]])
            ?? (obj["points"] as? [[String: Any]])
            ?? []
        var result: [Chapter] = []
        for item in arr {
            guard let startNum = item["start"] as? NSNumber else { continue }
            let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let category = (item["category"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            result.append(Chapter(start: startNum.doubleValue,
                                   title: title,
                                   category: category.isEmpty ? "כללי" : category))
        }
        if result.isEmpty { throw CategorizationError.badResponse("no chapters in JSON") }
        return result.sorted { $0.start < $1.start }
    }

    private static func snap(_ chapters: [Chapter], to segments: [WhisperSegment]) -> [Chapter] {
        let starts = segments.map { Double($0.offsets.from) / 1000.0 }
        guard let firstStart = starts.first else { return chapters }
        var seen = Set<Double>()
        var out: [Chapter] = []
        for ch in chapters {
            let nearest = starts.min(by: { abs($0 - ch.start) < abs($1 - ch.start) }) ?? ch.start
            if seen.contains(nearest) { continue }
            seen.insert(nearest)
            out.append(Chapter(start: nearest, title: ch.title, category: ch.category))
        }
        out.sort { $0.start < $1.start }
        if !out.isEmpty {
            out[0] = Chapter(start: firstStart, title: out[0].title, category: out[0].category)
        }
        return out
    }
}
