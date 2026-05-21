import Foundation

/// Manages the two local models Vox depends on:
///  - the ivrit whisper-large-v3 GGML model (for transcription, via whisper-cli)
///  - the gemma3:12b model in Ollama (for categorizing transcripts into points of interest)
@MainActor
final class ModelManager: ObservableObject {

    enum Phase: Equatable {
        case idle
        case working(Double)   // 0...1, or negative for indeterminate
        case failed(String)
    }

    @Published var whisperInstalled = false
    @Published var whisperPhase: Phase = .idle

    @Published var ollamaInstalled = false
    @Published var ollamaReady = false

    @Published var categorizeModelInstalled = false
    @Published var categorizeModelPhase: Phase = .idle

    @Published var statusLine = ""

    static let whisperURL = URL(string: "https://huggingface.co/ivrit-ai/whisper-large-v3-ggml/resolve/main/ggml-model.bin")!
    static var whisperPath: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("whisper-models/ggml-ivrit-large-v3.bin")
    }
    static let categorizeModelTag = "gemma3:12b"
    static let categorizeModelName = "Gemma 3 12B"
    static let ollamaBase = "http://127.0.0.1:11434"
    static let ollamaBinaryPaths = ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]
    static let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]

    private lazy var longSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 7200
        return URLSession(configuration: cfg)
    }()

    // MARK: - Status

    func refresh() async {
        whisperInstalled = FileManager.default.fileExists(atPath: Self.whisperPath.path)
        ollamaInstalled = Self.ollamaBinaryPaths.contains { FileManager.default.fileExists(atPath: $0) }
        ollamaReady = await pingOllama()
        categorizeModelInstalled = ollamaReady ? await ollamaHasModel(Self.categorizeModelTag) : false
    }

    var allReady: Bool { whisperInstalled }
    var categorizationReady: Bool { ollamaReady && categorizeModelInstalled }

    // MARK: - Whisper model

    func downloadWhisperModel() async {
        whisperPhase = .working(-1)
        statusLine = "Downloading ivrit whisper-large-v3 (~3 GB)…"
        let delegate = FileDownloadDelegate(destination: Self.whisperPath) { [weak self] frac in
            Task { @MainActor in self?.whisperPhase = .working(frac) }
        }
        do {
            try await delegate.download(from: Self.whisperURL)
            whisperInstalled = true
            whisperPhase = .idle
            statusLine = "Whisper model installed."
        } catch {
            whisperPhase = .failed(error.localizedDescription)
            statusLine = "Whisper download failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Ollama

    func pingOllama() async -> Bool {
        guard let url = URL(string: "\(Self.ollamaBase)/api/version") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 2.5
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func ollamaHasModel(_ tag: String) async -> Bool {
        guard let url = URL(string: "\(Self.ollamaBase)/api/tags") else { return false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let models = json?["models"] as? [[String: Any]] ?? []
            let names = models.compactMap { $0["name"] as? String }
            return names.contains(tag) || names.contains { $0.hasPrefix(tag.components(separatedBy: ":").first ?? tag) && $0.contains(":") && $0 == tag }
        } catch {
            return false
        }
    }

    /// Installs Ollama (via Homebrew) if needed and starts the daemon. Returns true once the API responds.
    @discardableResult
    func ensureOllamaReady() async -> Bool {
        if await pingOllama() { ollamaReady = true; return true }

        let brew = Self.brewPaths.first { FileManager.default.fileExists(atPath: $0) }

        if !ollamaInstalled {
            guard let brew else {
                statusLine = "Homebrew not found — install Ollama from ollama.com, then retry."
                return false
            }
            statusLine = "Installing Ollama via Homebrew (this can take a few minutes)…"
            let ok = await runShell(brew, ["install", "ollama"])
            if !ok {
                statusLine = "‘brew install ollama’ failed."
                return false
            }
            ollamaInstalled = true
        }

        statusLine = "Starting Ollama…"
        if let brew {
            _ = await runShell(brew, ["services", "start", "ollama"])
        }
        if !(await pingOllama()), let bin = Self.ollamaBinaryPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            // Fallback: spawn `ollama serve` detached
            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            p.arguments = ["serve"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
        }

        for _ in 0..<40 {
            if await pingOllama() { ollamaReady = true; return true }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        statusLine = "Ollama did not start in time."
        return false
    }

    func pullCategorizeModel() async {
        categorizeModelPhase = .working(-1)
        statusLine = "Preparing Ollama…"
        guard await ensureOllamaReady() else {
            categorizeModelPhase = .failed("Ollama not available")
            return
        }
        statusLine = "Pulling \(Self.categorizeModelTag) (~8 GB)…"
        guard let url = URL(string: "\(Self.ollamaBase)/api/pull") else {
            categorizeModelPhase = .failed("Bad URL"); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": Self.categorizeModelTag, "stream": true])

        do {
            let (bytes, _) = try await longSession.bytes(for: req)
            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { continue }
                if let err = obj["error"] as? String {
                    categorizeModelPhase = .failed(err)
                    statusLine = "Pull failed: \(err)"
                    return
                }
                if let status = obj["status"] as? String {
                    statusLine = status
                }
                if let total = obj["total"] as? NSNumber,
                   let completed = obj["completed"] as? NSNumber,
                   total.int64Value > 0 {
                    categorizeModelPhase = .working(completed.doubleValue / total.doubleValue)
                }
            }
            categorizeModelInstalled = await ollamaHasModel(Self.categorizeModelTag)
            categorizeModelPhase = categorizeModelInstalled ? .idle : .failed("Model not found after pull")
            statusLine = categorizeModelInstalled ? "\(Self.categorizeModelName) ready." : statusLine
        } catch {
            categorizeModelPhase = .failed(error.localizedDescription)
            statusLine = "Pull failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Shell helper

    private func runShell(_ executable: String, _ args: [String]) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: executable)
                p.arguments = args
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    cont.resume(returning: p.terminationStatus == 0)
                } catch {
                    cont.resume(returning: false)
                }
            }
        }
    }
}

/// URLSession download delegate that writes to a fixed destination and reports progress.
final class FileDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?

    init(destination: URL, onProgress: @escaping (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func download(from url: URL) async throws {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForResource = 7200
        let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.continuation = cont
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let cont = continuation else { return }
        continuation = nil
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destination.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: location, to: destination)
            cont.resume()
        } catch {
            cont.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, let cont = continuation {
            continuation = nil
            cont.resume(throwing: error)
        }
    }
}
