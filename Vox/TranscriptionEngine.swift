import Foundation

struct WhisperOffsets: Decodable {
    let from: Int
    let to: Int
}

struct WhisperSegment: Decodable {
    let offsets: WhisperOffsets
    let text: String
}

struct WhisperJSON: Decodable {
    let transcription: [WhisperSegment]
}

enum TranscribeError: LocalizedError {
    case missingTool(String)
    case missingModel(String)
    case toolFailed(String, Int32, String)
    case copySource

    var errorDescription: String? {
        switch self {
        case .missingTool(let path):  return "Missing tool: \(path)"
        case .missingModel(let path): return "Model not found at \(path)"
        case .toolFailed(let tool, let code, let tail):
            return "\(tool) exited \(code).\n\(tail)"
        case .copySource: return "Failed to copy audio next to HTML."
        }
    }
}

@MainActor
final class TranscriptionEngine: ObservableObject {
    @Published var isRunning: Bool = false
    @Published var progress: Double = 0
    @Published var status: String = ""
    @Published var log: String = ""
    @Published var lastOutputURL: URL?

    private var currentProcess: Process?
    private var isCancelled: Bool = false
    private var partialFiles: [URL] = []

    static let whisperCLI = "/opt/homebrew/opt/whisper-cpp/bin/whisper-cli"
    static let ffmpeg     = "/opt/homebrew/bin/ffmpeg"
    static let modelPath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("whisper-models/ggml-ivrit-large-v3.bin").path
    }()

    func checkDependencies() -> [String] {
        var missing: [String] = []
        if !FileManager.default.fileExists(atPath: Self.whisperCLI) {
            missing.append("whisper-cli not found at \(Self.whisperCLI) — run: brew install whisper-cpp")
        }
        if !FileManager.default.fileExists(atPath: Self.ffmpeg) {
            missing.append("ffmpeg not found at \(Self.ffmpeg) — run: brew install ffmpeg")
        }
        if !FileManager.default.fileExists(atPath: Self.modelPath) {
            missing.append("Model not found at \(Self.modelPath)")
        }
        return missing
    }

    func cancel() {
        guard isRunning else { return }
        isCancelled = true
        status = "Cancelling…"
        appendLog("\nCancelling…\n")
        currentProcess?.terminate()
    }

    func run(audioURL: URL, outputDir: URL, copyAudio: Bool, categorize: Bool) async {
        guard !isRunning else { return }
        isRunning = true
        isCancelled = false
        partialFiles = []
        progress = 0
        log = ""
        status = "Starting…"
        lastOutputURL = nil
        defer {
            isRunning = false
            currentProcess = nil
        }

        do {
            let missing = checkDependencies()
            if !missing.isEmpty { throw TranscribeError.missingTool(missing.joined(separator: "\n")) }

            let stem = audioURL.deletingPathExtension().lastPathComponent
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

            var audioRel = ""
            if copyAudio {
                let dst = outputDir.appendingPathComponent(audioURL.lastPathComponent)
                if dst.standardizedFileURL != audioURL.standardizedFileURL {
                    appendLog("Copying audio next to the output HTML…\n")
                    if FileManager.default.fileExists(atPath: dst.path) {
                        try FileManager.default.removeItem(at: dst)
                    }
                    try FileManager.default.copyItem(at: audioURL, to: dst)
                    partialFiles.append(dst)
                }
                audioRel = audioURL.lastPathComponent
            }

            try checkCancellation()

            let tmp = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask,
                appropriateFor: outputDir, create: true
            )
            defer { try? FileManager.default.removeItem(at: tmp) }

            let wavURL = tmp.appendingPathComponent("audio.wav")
            try await convertToWav(input: audioURL, output: wavURL)
            try checkCancellation()

            let jsonPrefix = tmp.appendingPathComponent("out").path
            try await runWhisper(wavPath: wavURL.path, outPrefix: jsonPrefix)
            try checkCancellation()

            let jsonURL = URL(fileURLWithPath: jsonPrefix + ".json")
            let data = try Data(contentsOf: jsonURL)
            let decoded = try JSONDecoder().decode(WhisperJSON.self, from: data)

            var chapters: [Chapter] = []
            if categorize {
                status = "Finding points of interest…"
                do {
                    chapters = try await CategorizationEngine()
                        .categorize(segments: decoded.transcription) { [weak self] msg in
                            Task { @MainActor in self?.appendLog(msg) }
                        }
                    if chapters.isEmpty {
                        appendLog("⚠ The model returned no chapters — saving a plain transcript.\n")
                    }
                } catch {
                    appendLog("\n⚠ Categorization failed — saving a plain transcript instead.\n   Reason: \(error.localizedDescription)\n")
                }
                try checkCancellation()
            }

            appendLog("Building HTML…\n")
            status = "Writing HTML"
            let html = HTMLGenerator.build(
                segments: decoded.transcription,
                chapters: chapters,
                title: stem,
                audioRelativePath: audioRel
            )

            let outURL = outputDir.appendingPathComponent("\(stem).html")
            try html.data(using: .utf8)?.write(to: outURL, options: .atomic)
            partialFiles.append(outURL)
            lastOutputURL = outURL
            progress = 1
            status = "Done"
            partialFiles.removeAll()
            appendLog("\n✓ Saved: \(outURL.path)\n")
        } catch is CancellationError {
            cleanupPartialFiles()
            status = "Cancelled"
            progress = 0
            appendLog("\n× Cancelled. Removed any partial files.\n")
        } catch {
            if isCancelled {
                cleanupPartialFiles()
                status = "Cancelled"
                progress = 0
                appendLog("\n× Cancelled. Removed any partial files.\n")
            } else {
                appendLog("\n× Error: \(error.localizedDescription)\n")
                status = "Error"
            }
        }
    }

    private func checkCancellation() throws {
        if isCancelled { throw CancellationError() }
    }

    private func cleanupPartialFiles() {
        for url in partialFiles {
            try? FileManager.default.removeItem(at: url)
        }
        partialFiles.removeAll()
    }

    // MARK: - Steps

    private func convertToWav(input: URL, output: URL) async throws {
        status = "Converting audio to 16kHz WAV…"
        appendLog("Converting audio to 16kHz WAV…\n")
        let args = [
            "-y", "-i", input.path,
            "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le",
            output.path
        ]
        try await runProcess(executable: Self.ffmpeg, arguments: args, label: "ffmpeg")
    }

    private func runWhisper(wavPath: String, outPrefix: String) async throws {
        status = "Transcribing with ivrit whisper-large-v3…"
        appendLog("Running whisper-large-v3 (ivrit) — this may take a few minutes.\n")
        let threadCount = max(4, ProcessInfo.processInfo.activeProcessorCount - 2)
        let args = [
            "-m", Self.modelPath,
            "-f", wavPath,
            "-l", "he",
            "-oj",
            "-of", outPrefix,
            "-pp",
            "-t", String(threadCount)
        ]
        try await runProcess(executable: Self.whisperCLI, arguments: args, label: "whisper-cli", parseProgress: true)
    }

    // MARK: - Process

    private func runProcess(executable: String, arguments: [String], label: String, parseProgress: Bool = false) async throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        var capturedTail = ""
        let tailLock = NSLock()
        let appendTail: (String) -> Void = { chunk in
            tailLock.lock()
            capturedTail.append(chunk)
            if capturedTail.count > 4000 {
                capturedTail = String(capturedTail.suffix(4000))
            }
            tailLock.unlock()
        }

        let progressRegex = try? NSRegularExpression(pattern: #"progress\s*=\s*(\d+)%"#)
        let lastReported = AtomicBox(-1)
        let weakSelf = self

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            appendTail(chunk)
            if parseProgress, let re = progressRegex {
                let ns = chunk as NSString
                if let m = re.matches(in: chunk, range: NSRange(location: 0, length: ns.length)).last,
                   m.numberOfRanges >= 2 {
                    let pct = Int(ns.substring(with: m.range(at: 1))) ?? 0
                    if pct != lastReported.value {
                        lastReported.value = pct
                        Task { @MainActor in
                            weakSelf.progress = Double(pct) / 100.0
                            weakSelf.status = "Transcribing… \(pct)%"
                            if pct % 10 == 0 {
                                weakSelf.appendLog("Transcribing… \(pct)%\n")
                            }
                        }
                    }
                }
            }
        }

        try proc.run()
        currentProcess = proc
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            proc.terminationHandler = { _ in
                pipe.fileHandleForReading.readabilityHandler = nil
                cont.resume()
            }
        }
        currentProcess = nil

        if isCancelled { throw CancellationError() }
        if proc.terminationStatus != 0 {
            throw TranscribeError.toolFailed(label, proc.terminationStatus, capturedTail)
        }
    }

    private func appendLog(_ text: String) {
        if Thread.isMainThread {
            self.log.append(text)
        } else {
            Task { @MainActor in self.log.append(text) }
        }
    }
}

final class AtomicBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { self._value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); _value = newValue; lock.unlock() }
    }
}
