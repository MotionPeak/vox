import SwiftUI

// MARK: - Letter-by-letter reveal

struct LetteredReveal: View {
    let text: String
    var font: Font
    var color: Color = .peakBlack
    var tracking: CGFloat = 0
    var delay: Double = 0
    var perLetter: Double = 0.045
    var rise: CGFloat = 18

    @State private var shown = 0

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { idx, ch in
                Text(String(ch))
                    .font(font)
                    .foregroundStyle(color)
                    .tracking(tracking)
                    .opacity(idx < shown ? 1 : 0)
                    .offset(y: idx < shown ? 0 : rise)
                    .blur(radius: idx < shown ? 0 : 4)
                    .animation(
                        .spring(response: 0.55, dampingFraction: 0.78)
                            .delay(delay + Double(idx) * perLetter),
                        value: shown
                    )
            }
        }
        .onAppear { shown = text.count }
    }
}

// MARK: - Waveform (animated audio levels)

struct WaveformBars: View {
    var color: Color = .peakYellow
    var inactiveColor: Color = .peakLine
    var bars: Int = 7
    var active: Bool = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<bars, id: \.self) { i in
                    let phase = Double(i) * 0.55
                    let raw = (sin(t * 4.2 + phase) + sin(t * 2.1 + phase * 1.7) * 0.6) / 1.6
                    let mag = active ? max(0.18, abs(raw)) : 0.22
                    RoundedRectangle(cornerRadius: 2)
                        .fill(active ? color : inactiveColor)
                        .frame(width: 4, height: 4 + CGFloat(mag) * 22)
                        .animation(.linear(duration: 1.0 / 30.0), value: mag)
                }
            }
            .frame(height: 28)
        }
    }
}

// MARK: - Progress bar (minimal)

struct ShimmerProgressBar: View {
    var progress: Double
    var active: Bool

    private let trackHeight: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let fillWidth = max(progress > 0 ? trackHeight : 0,
                                CGFloat(progress) * geo.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.peakLine.opacity(0.7))

                Capsule()
                    .fill(Color.peakYellow)
                    .frame(width: fillWidth)
                    .overlay(alignment: .leading) {
                        if active {
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                                let t = ctx.date.timeIntervalSinceReferenceDate
                                let cycle: Double = 2.6
                                let pct = CGFloat((t.truncatingRemainder(dividingBy: cycle)) / cycle)
                                let sweep: CGFloat = max(48, fillWidth * 0.32)
                                let x = -sweep + pct * (fillWidth + sweep)
                                LinearGradient(
                                    stops: [
                                        .init(color: .white.opacity(0),    location: 0.0),
                                        .init(color: .white.opacity(0.32), location: 0.5),
                                        .init(color: .white.opacity(0),    location: 1.0)
                                    ],
                                    startPoint: .leading, endPoint: .trailing
                                )
                                .frame(width: sweep, height: trackHeight)
                                .offset(x: x)
                                .frame(width: fillWidth, height: trackHeight, alignment: .leading)
                                .blendMode(.plusLighter)
                            }
                            .frame(width: fillWidth, height: trackHeight)
                            .mask(Capsule())
                        }
                    }
                    .animation(.spring(response: 0.55, dampingFraction: 0.88), value: progress)
            }
        }
        .frame(height: trackHeight)
        .clipShape(Capsule())
    }
}

// MARK: - Pulsing glow modifier

struct PulsingGlow: ViewModifier {
    var active: Bool
    var color: Color = .peakYellow
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .shadow(color: active ? color.opacity(0.55) : .clear,
                    radius: active ? (10 + phase * 14) : 0,
                    x: 0, y: active ? 6 : 0)
            .onChange(of: active) { _, newValue in
                if newValue {
                    withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                        phase = 1
                    }
                } else {
                    phase = 0
                }
            }
            .onAppear {
                if active {
                    withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                        phase = 1
                    }
                }
            }
    }
}

extension View {
    func pulsingGlow(active: Bool, color: Color = .peakYellow) -> some View {
        modifier(PulsingGlow(active: active, color: color))
    }
}

// MARK: - Vox mark (the app icon, native)

struct VoxMark: View {
    var size: CGFloat = 30
    /// `dark` inverts the squircle to ink so it has contrast on a cream background.
    var dark: Bool = false

    var body: some View {
        let barW   = size * 0.0696
        let gap    = size * 0.058
        let corner = barW * 0.42
        let heights: [CGFloat] = [0.26, 0.44, 0.62, 0.44, 0.26]

        let squircleFill: LinearGradient = dark
            ? LinearGradient(colors: [Color(hex: 0x1F1F1F), Color(hex: 0x0A0A0A)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(colors: [Color(hex: 0xF4EFE2), Color(hex: 0xE6DDC4)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
        let sideBar = dark ? Color(hex: 0xF4EFE2) : Color.peakBlack

        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .fill(squircleFill)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                        .strokeBorder(Color.black.opacity(dark ? 0 : 0.06), lineWidth: 0.5)
                )

            HStack(alignment: .center, spacing: gap) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(i == 2 ? Color.peakYellow : sideBar)
                        .frame(width: barW, height: heights[i] * size)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(dark ? 0.22 : 0.10),
                radius: dark ? 3 : 2, x: 0, y: 1)
    }
}

/// Just the five peak bars (no squircle) — for inline use next to the wordmark.
struct VoxBars: View {
    var height: CGFloat = 22

    var body: some View {
        let barW   = height * 0.15
        let gap    = height * 0.10
        let corner = barW * 0.45
        // Scaled so the tallest bar fills the full height
        let fractions: [CGFloat] = [0.42, 0.71, 1.0, 0.71, 0.42]

        HStack(alignment: .center, spacing: gap) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(i == 2 ? Color.peakYellow : Color.peakBlack)
                    .frame(width: barW, height: fractions[i] * height)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Background grain / vignette

struct CreamBackground: View {
    var body: some View {
        ZStack {
            Color.peakCream
            RadialGradient(
                colors: [Color.peakYellowSoft.opacity(0.5), Color.clear],
                center: .topLeading, startRadius: 20, endRadius: 700
            )
            .blendMode(.multiply)
            .opacity(0.6)
            RadialGradient(
                colors: [Color.peakCreamDark.opacity(0.7), Color.clear],
                center: .bottomTrailing, startRadius: 80, endRadius: 600
            )
            .blendMode(.multiply)
        }
        .ignoresSafeArea()
    }
}
