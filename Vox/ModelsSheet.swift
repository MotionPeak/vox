import SwiftUI

struct ModelsSheet: View {
    @ObservedObject var models: ModelManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Color.peakLine)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    sectionLabel("TRANSCRIPTION")
                    modelRow(
                        name: "ivrit whisper-large-v3",
                        detail: "Hebrew speech-to-text model (~3 GB). Required.",
                        installed: models.whisperInstalled,
                        phase: models.whisperPhase,
                        actionTitle: "DOWNLOAD",
                        action: { Task { await models.downloadWhisperModel() } }
                    )

                    Divider().background(Color.peakLine).padding(.vertical, 2)

                    sectionLabel("POINTS OF INTEREST")
                    Text("Optional — splits the transcript into categorized chapters.")
                        .font(PeakFont.body(12))
                        .foregroundStyle(Color.peakGrey)

                    modelRow(
                        name: "Ollama",
                        detail: "Local model runner. Installed via Homebrew.",
                        installed: models.ollamaReady,
                        phase: models.ollamaReady ? .idle : .idle,
                        actionTitle: "INSTALL & START",
                        action: { Task { await models.ensureOllamaReady() } }
                    )

                    modelRow(
                        name: "Gemma 3 12B",
                        detail: "Categorization model (~8 GB). Runs inside Ollama.",
                        installed: models.categorizeModelInstalled,
                        phase: models.categorizeModelPhase,
                        actionTitle: "DOWNLOAD",
                        action: { Task { await models.pullCategorizeModel() } }
                    )

                    if !models.statusLine.isEmpty {
                        Text(models.statusLine)
                            .font(PeakFont.mono(11))
                            .foregroundStyle(Color.peakGrey)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.white.opacity(0.6))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.peakLine))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(26)
            }
        }
        .frame(width: 520, height: 580)
        .background(Color.peakCream)
        .task { await models.refresh() }
    }

    // MARK: - Pieces

    private var header: some View {
        HStack {
            Text("MODELS")
                .font(PeakFont.display(24))
                .tracking(3)
                .foregroundStyle(Color.peakBlack)
            Spacer()
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.peakInk)
                    .frame(width: 30, height: 30)
                    .background(Color.white)
                    .overlay(Circle().stroke(Color.peakLine))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 26)
        .frame(height: 64)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(PeakFont.label(11))
            .tracking(3)
            .foregroundStyle(Color.peakGrey)
    }

    @ViewBuilder
    private func modelRow(name: String, detail: String, installed: Bool,
                          phase: ModelManager.Phase, actionTitle: String,
                          action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(PeakFont.bodyBold(15))
                        .foregroundStyle(Color.peakBlack)
                    Text(detail)
                        .font(PeakFont.body(12))
                        .foregroundStyle(Color.peakGrey)
                }
                Spacer()
                statusControl(installed: installed, phase: phase,
                              actionTitle: actionTitle, action: action)
            }
            if case .working(let p) = phase {
                if p >= 0 {
                    ProgressView(value: min(max(p, 0), 1))
                        .tint(Color.peakYellow)
                    Text("\(Int(p * 100))%")
                        .font(PeakFont.mono(10))
                        .foregroundStyle(Color.peakGrey)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Color.peakYellow)
                }
            }
            if case .failed(let msg) = phase {
                Text(msg)
                    .font(PeakFont.body(11))
                    .foregroundStyle(Color.peakError)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.7))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.peakLine))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func statusControl(installed: Bool, phase: ModelManager.Phase,
                               actionTitle: String, action: @escaping () -> Void) -> some View {
        if case .working = phase {
            Text("WORKING")
                .font(PeakFont.label(10))
                .tracking(2)
                .foregroundStyle(Color.peakGrey)
                .padding(.horizontal, 12).padding(.vertical, 8)
        } else if installed {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color(hex: 0x10b981))
                Text("READY")
                    .font(PeakFont.label(10))
                    .tracking(2)
                    .foregroundStyle(Color.peakInk)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(hex: 0x10b981).opacity(0.12))
            .clipShape(Capsule())
        } else {
            PeakButton(title: actionTitle, primary: true, action: action)
        }
    }
}
