import SwiftUI
import OnAirSession
import OnAirVisuals

/// Uses the same glow, cooling transition and travelling wave as the Mac app.
struct DictationPanel: View {
    var phase: SessionPhase
    var level: Double
    var startedAt: Date?
    var cancel: () -> Void
    var finish: () -> Void
    var inserted = false
    var reduceMotionOverride: Bool? = nil
    var showsCancel = true
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    private var reducedMotion: Bool { reduceMotionOverride ?? systemReducedMotion }
    @State private var origin = Date()
    @State private var releasedAt = Date()
    @State private var insertedAt = Date()
    @State private var releaseLevel = 0.0
    @State private var envelope = LevelEnvelope()

    var body: some View {
        GeometryReader { geometry in
        let compact = geometry.size.height < 240
        ZStack {
            Color(uiColor: .systemBackground)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducedMotion)) { timeline in
                Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: true) { context, size in
                    let time = max(0, timeline.date.timeIntervalSince(origin))
                    let motion = envelope.motionTime(at: time)
                    let releaseTime = phase == .finishing || inserted ? (reducedMotion ? 0.35 : max(0, timeline.date.timeIntervalSince(releasedAt))) : 0
                    let frame = GlowFrame(time: motion,
                        level: phase == .finishing || inserted ? releaseLevel * (1 - GlowFrame.easeOut(releaseTime / 0.35)) : envelope.value(at: time),
                        presence: reducedMotion ? 1 : GlowFrame.easeOut(time / 0.5),
                        processing: phase == .finishing || inserted ? GlowFrame.easeInOut(releaseTime / 0.18) : 0,
                        wavePresence: phase == .finishing || inserted ? GlowFrame.easeInOut(releaseTime / 0.25) : 0,
                        processingTime: releaseTime, opacity: inserted ? 1 - GlowFrame.easeInOut(timeline.date.timeIntervalSince(insertedAt) / 0.7) : 1, reducedMotion: reducedMotion)
                    // Adapt the original renderer to the keyboard's shorter canvas.
                    var scaled = context
                    scaled.translateBy(x: 0, y: -size.height * 0.45)
                    GlowRenderer.draw(in: scaled, size: CGSize(width: size.width, height: size.height * 1.45), frame: frame)
                    if !reducedMotion, !inserted, phase == .recording || phase == .finishing {
                        drawSpeech(in: context, size: size, frame: frame)
                    }
                }
            }.accessibilityHidden(true).allowsHitTesting(false)
        VStack(spacing: compact ? 6 : 12) {
            HStack {
                if showsCancel {
                    Button("Cancel", systemImage: "xmark", action: cancel).buttonStyle(.bordered)
                        .accessibilityLabel("Cancel dictation")
                }
                Spacer()
                Button("Done", systemImage: "checkmark", action: finish)
                    .buttonStyle(.borderedProminent)
                    .disabled(phase != .recording)
                    .accessibilityLabel("Finish dictation")
            }.controlSize(compact ? .regular : .large)
                .opacity(inserted ? 0 : 1).allowsHitTesting(!inserted).accessibilityHidden(inserted)
            Spacer(minLength: 0)
            Image(systemName: inserted ? "checkmark" : phase == .finishing ? "waveform" : "mic.fill")
                .font(.system(size: compact ? 24 : 30, weight: .medium)).frame(height: compact ? 32 : 54).accessibilityHidden(true)
            Text(inserted ? "Inserted" : phase.label).font(.headline).accessibilityAddTraits(.updatesFrequently)
            if let startedAt, phase == .recording, !inserted {
                Text(startedAt, style: .timer).monospacedDigit().font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(compact ? 12 : 16)
        }.frame(maxWidth: .infinity)
        }
            .onChange(of: level, initial: true) { _, value in
                // Suppress the noise floor without affecting recorded samples.
                let speech = min(1, max(0, (value - 0.18) / 0.74))
                envelope.update(speech, at: Date().timeIntervalSince(origin))
            }
            .onChange(of: inserted) { _, value in if value { insertedAt = Date() } }
            .onChange(of: phase, initial: true) { _, value in
                if value == .finishing { releasedAt = Date(); releaseLevel = envelope.value(at: Date().timeIntervalSince(origin)) }
            }
    }

    /// A low ridge at rest. The line rises and travels faster with the voice,
    /// then gives way to the existing blue processing wave.
    private func drawSpeech(in context: GraphicsContext, size: CGSize, frame: GlowFrame) {
        let strength = frame.level
        let opacity = frame.presence * (1 - frame.processing) * (0.22 + 0.76 * strength)
        guard opacity > 0.01 else { return }
        let time = frame.time
        let centre = 0.5 + 0.16 * sin(time * 1.7)
        let rise = size.height * (0.005 + 0.048 * strength)
        let baseline = size.height * (0.965 - 0.050 * strength)
        var path = Path()
        for i in 0...160 {
            let u = Double(i) / 160
            let taper = exp(-pow((u - centre) / 0.29, 2))
            let crest = 0.68 * sin(29 * u - time * 8) + 0.32 * sin(48 * u - time * 12)
            let point = CGPoint(x: size.width * u, y: baseline + rise * taper * crest)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        let coral = Color(red: 1, green: 0.36, blue: 0.25)
        let light = Color(red: 1, green: 0.86, blue: 0.76)
        let gradient = Gradient(stops: [
            .init(color: coral.opacity(0), location: 0),
            .init(color: coral.opacity(opacity * 0.7), location: 0.2),
            .init(color: light.opacity(opacity), location: centre),
            .init(color: coral.opacity(opacity * 0.7), location: 0.8),
            .init(color: coral.opacity(0), location: 1)
        ])
        context.stroke(path, with: .linearGradient(gradient, startPoint: .zero,
            endPoint: CGPoint(x: size.width, y: 0)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
    }
}
