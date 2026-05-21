import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var engine = TranscriptionEngine()
    @StateObject private var models = ModelManager()
    @State private var audioURL: URL?
    @AppStorage("savedOutputDir") private var savedOutputDirPath: String = ""
    @AppStorage("categorize") private var categorize: Bool = false
    @State private var depWarning: String?
    @State private var dragOver: Bool = false
    @State private var dropPulse: Bool = false
    @State private var showModels: Bool = false

    private var outputDir: URL? {
        guard !savedOutputDirPath.isEmpty else { return nil }
        let url = URL(fileURLWithPath: savedOutputDirPath)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return (exists && isDir.boolValue) ? url : nil
    }

    private var canTranscribe: Bool {
        !engine.isRunning && audioURL != nil && outputDir != nil
    }

    var body: some View {
        ZStack {
            CreamBackground()
            VStack(spacing: 0) {
                chromeBar
                hero
                Divider().background(Color.peakLine)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if let depWarning {
                            warningBlock(depWarning)
                        }
                        audioPicker
                        savePicker
                        categorizeRow
                        actionRow
                        progressBlock
                        logBlock
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 24)
                }
            }
        }
        .onAppear { refreshDependencyWarning() }
        .task { await models.refresh() }
        .sheet(isPresented: $showModels) {
            ModelsSheet(models: models)
        }
    }

    // MARK: - Chrome bar

    private var chromeBar: some View {
        HStack(alignment: .center) {
            // Center the 28pt icon on the Anton cap band. Anton cap height =
            // 1760/2048 × 32 ≈ 27.5pt; placing the icon's text-baseline guide
            // at capHeight/2 + iconSize/2 below its top centers it on the caps.
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                VoxMark(size: 28, dark: true)
                    .alignmentGuide(.firstTextBaseline) { _ in 13.75 + 14 }
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("VOX")
                        .font(PeakFont.display(32))
                        .tracking(3)
                        .foregroundStyle(Color.peakBlack)
                    Text(".")
                        .font(PeakFont.display(32))
                        .foregroundStyle(Color.peakYellow)
                }
            }
            Spacer()
            HStack(spacing: 16) {
                Button(action: { showModels = true }) {
                    Text("MODELS")
                        .font(PeakFont.label(11))
                        .tracking(2.5)
                        .foregroundStyle(Color.peakInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.8))
                        .overlay(Capsule().stroke(Color.peakLine))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    WaveformBars(color: .peakBlack, inactiveColor: .peakGreySoft, bars: 5, active: engine.isRunning)
                        .frame(width: 56)
                    Text(engine.isRunning ? "RUNNING" : "READY")
                        .font(PeakFont.label(11))
                        .tracking(3)
                        .foregroundStyle(Color.peakGrey)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: engine.isRunning)
                }
            }
        }
        // Left-aligned with the body content (x = 32). The top padding drops
        // the row below the traffic-light zone so the logo can sit flush left.
        .padding(.horizontal, 32)
        .padding(.top, 24)
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            Color.peakLine.frame(height: 1)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("transcribe in")
                        .font(PeakFont.serifFont(28, italic: true))
                        .foregroundStyle(Color.peakInk)
                    Text("Hebrew.")
                        .font(PeakFont.display(34))
                        .tracking(1)
                        .foregroundStyle(Color.peakBlack)
                    Rectangle()
                        .fill(Color.peakYellow)
                        .frame(width: 16, height: 16)
                        .rotationEffect(.degrees(45))
                        .offset(y: -2)
                }
                Text("ivrit · whisper-large-v3 · running locally on your Mac")
                    .font(PeakFont.body(13))
                    .foregroundStyle(Color.peakGrey)
            }
            Spacer()
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 22)
        .background(Color.peakCreamDark.opacity(0.6))
    }

    // MARK: - Pickers

    private var audioPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionLabel("AUDIO")
                Spacer()
                if audioURL != nil {
                    Button("Clear") { withAnimation(.spring(response: 0.4)) { audioURL = nil } }
                        .buttonStyle(.plain)
                        .font(PeakFont.body(11))
                        .foregroundStyle(Color.peakGrey)
                }
            }
            DropZone(
                isTargeted: $dragOver,
                pulse: dropPulse,
                hasFile: audioURL != nil,
                fileName: audioURL?.lastPathComponent,
                action: pickAudio,
                onDrop: handleDrop
            )
        }
    }

    private var savePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("SAVE TO")
            HStack(spacing: 10) {
                Text(outputDir?.path ?? "Choose where to save the HTML…")
                    .font(PeakFont.body(13))
                    .foregroundStyle(outputDir == nil ? Color.peakGrey : Color.peakInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.peakLine))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                PeakButton(title: "CHOOSE…", primary: false, action: pickOutputDir)
            }
        }
    }

    // MARK: - Categorize toggle

    private var categorizeRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                    categorize.toggle()
                }
            }) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(categorize ? Color.peakYellow : Color.white)
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(categorize ? Color.peakYellowWarm : Color.peakLine,
                                    lineWidth: 1.5)
                        if categorize {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .heavy))
                                .foregroundStyle(Color.peakBlack)
                        }
                    }
                    .frame(width: 26, height: 26)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Categorize into points of interest")
                            .font(PeakFont.bodyBold(14))
                            .foregroundStyle(Color.peakBlack)
                        Text("Splits the transcript into colored chapters with a local LLM (Gemma 3)")
                            .font(PeakFont.body(12))
                            .foregroundStyle(Color.peakGrey)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "sparkles")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(categorize ? Color.peakYellowWarm : Color.peakGreySoft)
                }
                .padding(15)
                .background(categorize ? Color.peakYellowSoft.opacity(0.55) : Color.white.opacity(0.7))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(categorize ? Color.peakYellowWarm.opacity(0.8) : Color.peakLine,
                                lineWidth: categorize ? 1.6 : 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)

            if categorize && !models.categorizationReady {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.peakYellowWarm)
                    Text("Ollama + Gemma 3 not installed yet.")
                        .font(PeakFont.body(11))
                        .foregroundStyle(Color.peakGrey)
                    Button("Open Models") { showModels = true }
                        .buttonStyle(.plain)
                        .font(PeakFont.bodyBold(11))
                        .foregroundStyle(Color.peakYellowWarm)
                }
                .padding(.leading, 4)
            }
        }
    }

    // MARK: - Action row

    private var actionRow: some View {
        HStack(spacing: 12) {
            PeakButton(
                title: engine.isRunning ? "TRANSCRIBING" : "TRANSCRIBE  →",
                primary: true,
                disabled: !canTranscribe || engine.isRunning,
                ringPulse: canTranscribe && !engine.isRunning,
                action: start
            )
            .pulsingGlow(active: canTranscribe && !engine.isRunning, color: .peakYellow)

            if engine.isRunning {
                PeakButton(
                    title: "CANCEL",
                    primary: false,
                    action: { engine.cancel() }
                )
            } else {
                PeakButton(
                    title: "REVEAL",
                    primary: false,
                    disabled: engine.lastOutputURL == nil,
                    action: reveal
                )
                PeakButton(
                    title: "OPEN",
                    primary: false,
                    disabled: engine.lastOutputURL == nil,
                    action: openHTML
                )
            }
            Spacer()
        }
        .animation(.easeInOut(duration: 0.2), value: engine.isRunning)
    }

    // MARK: - Progress / log

    private var progressBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(engine.status.isEmpty ? (engine.lastOutputURL == nil ? "Ready" : "Done") : engine.status)
                    .font(PeakFont.body(13))
                    .foregroundStyle(Color.peakInk)
                    .contentTransition(.opacity)
                Spacer()
                if engine.isRunning && engine.progress > 0 {
                    Text("\(Int(engine.progress * 100))%")
                        .font(PeakFont.label(13))
                        .tracking(1)
                        .foregroundStyle(Color.peakYellowWarm)
                        .monospacedDigit()
                } else if !engine.isRunning && engine.lastOutputURL != nil {
                    Text("100%")
                        .font(PeakFont.label(13))
                        .tracking(1)
                        .foregroundStyle(Color.peakYellow)
                        .monospacedDigit()
                }
            }
            ShimmerProgressBar(progress: engine.progress, active: engine.isRunning)
        }
        .animation(.easeOut(duration: 0.3), value: engine.status)
    }

    private var logBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("LOG")
            ScrollViewReader { proxy in
                ScrollView {
                    Text(engine.log.isEmpty ? "—" : engine.log)
                        .font(PeakFont.mono(11))
                        .foregroundStyle(Color.peakInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(14)
                        .id("logEnd")
                }
                .background(Color.white.opacity(0.7))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.peakLine))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .frame(minHeight: 150)
                .onChange(of: engine.log) { _, _ in
                    withAnimation(.linear(duration: 0.12)) {
                        proxy.scrollTo("logEnd", anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(PeakFont.label(11))
            .tracking(3)
            .foregroundStyle(Color.peakGrey)
    }

    private func warningBlock(_ text: String) -> some View {
        Text(text)
            .font(PeakFont.body(12))
            .foregroundStyle(Color.peakError)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.white.opacity(0.6))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.peakError.opacity(0.3)))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Actions

    private func pickAudio() {
        let panel = NSOpenPanel()
        panel.title = "Select an audio or video file"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let exts = ["mp3","m4a","wav","flac","ogg","mp4","mov","aac","opus","webm"]
        var types: [UTType] = []
        for ext in exts {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                audioURL = url
            }
            triggerDropPulse()
        }
    }

    private func pickOutputDir() {
        let panel = NSOpenPanel()
        panel.title = "Choose where to save the HTML"
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if let existing = outputDir {
            panel.directoryURL = existing
        }
        if panel.runModal() == .OK, let url = panel.url {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                savedOutputDirPath = url.path
            }
        }
    }

    private func start() {
        guard let audio = audioURL, let out = outputDir else { return }
        Task {
            await engine.run(audioURL: audio, outputDir: out,
                             copyAudio: true, categorize: categorize)
        }
    }

    private func reveal() {
        guard let url = engine.lastOutputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func openHTML() {
        guard let url = engine.lastOutputURL else { return }
        NSWorkspace.shared.open(url)
    }

    private func refreshDependencyWarning() {
        let missing = engine.checkDependencies()
        depWarning = missing.isEmpty ? nil : "Setup issues:\n" + missing.joined(separator: "\n")
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let acceptedExts: Set<String> = ["mp3","m4a","wav","flac","ogg","mp4","mov","aac","opus","webm"]

        // Materialize against the file's content type (not a URL type) so the
        // system hands back the actual audio file rather than its URL string.
        let typeID: String = provider.registeredContentTypes
            .first(where: { !$0.conforms(to: .url) })?.identifier
            ?? UTType.data.identifier
        let suggestedName = provider.suggestedName

        // loadFileRepresentation gives a temp file valid only inside the
        // closure, so we copy it into our own inbox immediately — that copy
        // persists until transcription reads it.
        provider.loadFileRepresentation(forTypeIdentifier: typeID) { tempURL, _ in
            guard let tempURL else { return }
            let ext = tempURL.pathExtension.lowercased()
            guard acceptedExts.contains(ext) else { return }

            let fm = FileManager.default
            let inbox = fm.temporaryDirectory.appendingPathComponent("VoxInbox", isDirectory: true)
            try? fm.removeItem(at: inbox)
            guard (try? fm.createDirectory(at: inbox, withIntermediateDirectories: true)) != nil
            else { return }

            // Name the working copy after the dropped file when we can.
            var stem = (suggestedName as NSString?)?.deletingPathExtension
                ?? tempURL.deletingPathExtension().lastPathComponent
            if stem.isEmpty || stem.hasPrefix(".com.apple") { stem = "audio" }
            let dest = inbox.appendingPathComponent("\(stem).\(ext)")
            try? fm.removeItem(at: dest)
            guard (try? fm.copyItem(at: tempURL, to: dest)) != nil else { return }

            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                    audioURL = dest
                }
                triggerDropPulse()
            }
        }
        return true
    }

    private func triggerDropPulse() {
        dropPulse.toggle()
    }
}

// MARK: - Drop zone

struct DropZone: View {
    @Binding var isTargeted: Bool
    var pulse: Bool
    var hasFile: Bool
    var fileName: String?
    var action: () -> Void
    var onDrop: ([NSItemProvider]) -> Bool

    @State private var hover = false
    @State private var pulseScale: CGFloat = 1

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(hasFile ? Color.peakYellowSoft.opacity(0.6) : Color.white.opacity(hover ? 0.9 : 0.7))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.peakYellow : (hasFile ? Color.peakYellowWarm.opacity(0.8) : Color.peakLine),
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.2, dash: hasFile ? [] : [6, 5])
                )
            content
                .padding(.horizontal, 18)
                .padding(.vertical, 18)
        }
        .frame(minHeight: 92)
        .scaleEffect(pulseScale)
        .animation(.spring(response: 0.4, dampingFraction: 0.55), value: pulseScale)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hover = $0 }
        .onTapGesture { action() }
        .onChange(of: pulse) { _, _ in
            pulseScale = 1.025
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { pulseScale = 1 }
        }
        .onDrop(
            of: [UTType.fileURL, UTType.audio, UTType.movie, UTType.audiovisualContent, UTType.item],
            isTargeted: $isTargeted.animation(.easeOut(duration: 0.15))
        ) { providers in
            onDrop(providers)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let fileName, hasFile {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Color.peakYellow)
                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.peakBlack)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileName)
                        .font(PeakFont.bodyMedium(14))
                        .foregroundStyle(Color.peakBlack)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("Ready to transcribe")
                        .font(PeakFont.body(11))
                        .foregroundStyle(Color.peakGrey)
                }
                Spacer()
                Text("REPLACE")
                    .font(PeakFont.label(10))
                    .tracking(2)
                    .foregroundStyle(Color.peakGrey)
            }
        } else {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .strokeBorder(Color.peakYellowWarm.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.peakYellowWarm)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isTargeted ? "Drop it" : "Drop an audio file here")
                        .font(PeakFont.bodyMedium(14))
                        .foregroundStyle(Color.peakBlack)
                    Text("or click to browse · mp3, m4a, wav, mp4, mov…")
                        .font(PeakFont.body(11))
                        .foregroundStyle(Color.peakGrey)
                }
                Spacer()
                Text("BROWSE")
                    .font(PeakFont.label(10))
                    .tracking(2)
                    .foregroundStyle(Color.peakInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .overlay(RoundedRectangle(cornerRadius: 999).stroke(Color.peakLine))
            }
        }
    }
}

// MARK: - PeakButton

struct PeakButton: View {
    let title: String
    var primary: Bool = false
    var disabled: Bool = false
    var ringPulse: Bool = false
    let action: () -> Void
    @State private var hover = false
    @State private var pressed = false

    var body: some View {
        Button(action: { if !disabled { action() } }) {
            Text(title)
                .font(PeakFont.label(12))
                .tracking(2.5)
                .foregroundStyle(foreground)
                .padding(.horizontal, 20)
                .padding(.vertical, 13)
                .background(background)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1.2))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .scaleEffect(pressed ? 0.96 : (hover && !disabled ? 1.03 : 1.0))
                .animation(.spring(response: 0.32, dampingFraction: 0.62), value: hover)
                .animation(.spring(response: 0.18, dampingFraction: 0.55), value: pressed)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering in if !disabled { hover = hovering } }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !disabled { pressed = true } }
            .onEnded { _ in pressed = false }
        )
    }

    private var background: Color {
        if disabled { return Color.peakLine.opacity(0.6) }
        if primary { return hover ? Color.peakYellowWarm : Color.peakYellow }
        return hover ? Color.peakYellowSoft : Color.white
    }
    private var foreground: Color {
        if disabled { return Color.peakGreySoft }
        return primary ? Color.peakBlack : Color.peakInk
    }
    private var border: Color {
        if disabled { return Color.peakLine }
        if primary { return Color.peakYellowWarm }
        return Color.peakLine
    }
}

#Preview {
    ContentView()
        .frame(width: 820, height: 720)
}
