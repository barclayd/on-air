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
    var reconnecting = false
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    private var reducedMotion: Bool { reduceMotionOverride ?? systemReducedMotion }
    @State private var origin = Date()
    @State private var releasedAt = Date()
    @State private var insertedAt = Date()
    @State private var releaseLevel = 0.0
    @State private var envelope = VoiceGlow.envelope()

    var body: some View {
        GeometryReader { geometry in
        let compact = geometry.size.height < 240
        ZStack {
            Color(uiColor: .systemBackground)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducedMotion)) { timeline in
                let time = max(0, timeline.date.timeIntervalSince(origin))
                let cooling = phase == .finishing || inserted
                let releaseTime = cooling ? (reducedMotion ? 0.35 : max(0, timeline.date.timeIntervalSince(releasedAt))) : 0
                let strength = cooling ? releaseLevel * (1 - GlowFrame.easeOut(releaseTime / 0.35)) : envelope.value(at: time)
                let frame = GlowFrame(time: envelope.motionTime(at: time), level: strength,
                    presence: reducedMotion ? 1 : GlowFrame.easeOut(time / 0.5),
                    processing: cooling ? GlowFrame.easeInOut(releaseTime / 0.18) : 0,
                    wavePresence: cooling ? GlowFrame.easeInOut(releaseTime / 0.25) : 0,
                    processingTime: releaseTime,
                    opacity: inserted ? 1 - GlowFrame.easeInOut(timeline.date.timeIntervalSince(insertedAt) / 0.7) : 1,
                    reducedMotion: reducedMotion)
                PhoneGlowCanvas(frame: frame)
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
            Text(inserted ? "Inserted" : reconnecting ? "Reconnecting…" : phase.label).font(.headline).accessibilityAddTraits(.updatesFrequently)
            if let startedAt, phase == .recording, !inserted {
                Text(startedAt, style: .timer).monospacedDigit().font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(compact ? 12 : 16)
        }.frame(maxWidth: .infinity)
        }
            .onChange(of: level, initial: true) { _, value in
                envelope.update(value, at: Date().timeIntervalSince(origin))
            }
            .onChange(of: inserted) { _, value in if value { insertedAt = Date() } }
            .onChange(of: phase, initial: true) { _, value in
                if value == .finishing { releasedAt = Date(); releaseLevel = envelope.value(at: Date().timeIntervalSince(origin)) }
            }
    }
}

/// The settings preview and both recording surfaces use the same light.
struct PhoneGlowCanvas: View {
    let frame: GlowFrame

    var body: some View {
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: true) { context, size in
            var light = frame
            let response = frame.reducedMotion ? 0 : 1 - frame.processing
            // Keep the original still and blue endpoints. While listening,
            // let loud syllables lift and brighten the glow together.
            light.intensity += (VoiceGlow.intensity(level: frame.level) - light.intensity) * response
            let height = size.height * (1.45 + 0.7 * frame.level * response)
            context.translateBy(x: 0, y: size.height - height)
            GlowRenderer.draw(in: context, size: CGSize(width: size.width, height: height), frame: light)
        }
    }
}
