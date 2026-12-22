import SwiftUI
import OnAirVisuals

struct PhoneOnboarding: View {
    @ObservedObject var coordinator: SessionCoordinator
    let hasKey: Bool
    let verified: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("setup.keyboardGuideSeen") private var guideSeen = false
    @State private var showGuide = false
    @State private var connect = false
    @State private var preview = false
    private var connection: Bool { connect && coordinator.microphoneGranted && !hasKey }

    var body: some View {
        AirPage {
            VStack(spacing: 28) {
                Spacer(minLength: 0)
                VStack(spacing: 12) {
                    AirBrand()
                    Text(connection ? "Add your OpenAI key to start transcribing." :
                            "Dictate anywhere you type.")
                        .multilineTextAlignment(.center).foregroundStyle(AirStyle.secondary)
                }
                if connection {
                    VStack(alignment: .leading, spacing: 24) {
                        DictationNotes()
                        KeyEntry(mode: coordinator.mode, saved: false, beforeVerify: coordinator.turnOff, onSaved: verified)
                    }
                    .transition(.opacity)
                } else {
                    permissions.transition(.opacity)
                }
                Spacer(minLength: 0)
                if !hasKey || !coordinator.microphoneGranted {
                    VStack(spacing: 16) {
                        if connection {
                            Button("Back") { connect = false }.frame(minHeight: 44)
                        } else if !coordinator.microphoneGranted {
                            Button("How it works", systemImage: "play.circle") { preview = true }
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        } else {
                            Button(guideSeen ? "Continue" : "Set up keyboard") {
                                if guideSeen { connect = true } else { showGuide = true }
                            }
                            .buttonStyle(AirButtonStyle())
                        }
                        HStack(spacing: 6) {
                            ForEach(0..<2) { index in
                                let current = connection == (index == 1)
                                Capsule().fill(current ? AirStyle.red : .white.opacity(0.22))
                                    .frame(width: current ? 18 : 6, height: 6)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(connection ? "Step 2 of 2" : "Step 1 of 2")
                    }
                }
            }
        }
        .background(alignment: .bottom) {
            if !connection {
                RadialGradient(colors: [AirStyle.red.opacity(0.16), .clear],
                    center: .bottom, startRadius: 0, endRadius: 260)
                    .ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .fullScreenCover(isPresented: $preview) {
            ReadyAnimation(preview: true) { preview = false }
        }
        .sheet(isPresented: $showGuide) {
            KeyboardGuide {
                guideSeen = true
                connect = coordinator.microphoneGranted
            }
        }
        .animation(reducedMotion ? nil : .smooth(duration: 0.35), value: connection)
        .onChange(of: coordinator.microphoneGranted) { _, granted in
            if !granted { connect = false }
        }
    }

    private var permissions: some View {
        VStack(spacing: 18) {
            VStack(spacing: 0) {
                MicrophoneRow(coordinator: coordinator)
                Divider().padding(.leading, 68)
                Button { showGuide = true } label: {
                    HStack(spacing: 14) {
                        AirIcon(symbol: "keyboard", active: guideSeen)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("On Air keyboard").font(.body.weight(.semibold))
                            Text("Dictate in your favourite apps.").airCaption()
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(AirStyle.secondary)
                    }
                    .padding(16).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Set up On Air keyboard")
            }.airCard()
            Text("On Air keeps the microphone ready in the background. Only active dictations go to OpenAI.")
                .airCaption().multilineTextAlignment(.center).padding(.horizontal, 8)
        }
    }
}

struct MicrophoneRow: View {
    @ObservedObject var coordinator: SessionCoordinator
    @State private var requesting = false
    private var granted: Bool { coordinator.microphoneGranted }
    private var action: String { coordinator.microphoneUndetermined ? "Allow microphone access" : "Open Settings" }
    var body: some View {
        Button {
            if coordinator.microphoneUndetermined {
                requesting = true
                Task { await coordinator.prepareMicrophone(); requesting = false }
            } else {
                UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            }
        } label: {
            HStack(spacing: 14) {
                AirIcon(symbol: "mic", active: granted)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Microphone").font(.body.weight(.semibold))
                    Text(granted ? "Allowed" : coordinator.microphoneUndetermined ?
                        "Hear you while you dictate." : "Allow access in Settings.").airCaption()
                }
                Spacer(minLength: 0)
                if requesting { ProgressView() }
                else if granted {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(AirStyle.coral)
                } else {
                    Text(coordinator.microphoneUndetermined ? "Allow" : "Settings")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .foregroundStyle(AirStyle.card)
                        .background(AirStyle.text, in: Capsule())
                }
            }.padding(16).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(granted ? "Microphone, allowed" : action)
        .accessibilityHint(granted ? "Open Settings to change access." : "")
        .disabled(requesting)
    }
}

struct KeyboardGuide: View {
    @Environment(\.dismiss) private var dismiss
    var onContinue: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            AirPage {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    GlobeKey()
                    Text("Add the keyboard").font(.title.bold()).tracking(-0.5)
                        .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 22) {
                        step(1, "From the main Settings screen, open **General → Keyboard → Keyboards**.")
                        step(2, "Tap **Add New Keyboard** and choose **On Air**.")
                        step(3, "Tap **On Air** in the list and turn on **Allow Full Access**.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20).airCard()
                    Text("Full Access lets the keyboard start and stop dictation. The keyboard never receives your API key.")
                        .airCaption().multilineTextAlignment(.center)
                    Spacer(minLength: 0)
                    VStack(spacing: 10) {
                        Button("Open Settings") {
                            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                        }.buttonStyle(AirButtonStyle())
                        Button(onContinue == nil ? "Done" : "Continue") {
                            dismiss()
                            onContinue?()
                        }.frame(minHeight: 44)
                        .accessibilityIdentifier("setup.guide.continue")
                    }
                }
            }
            .background(AirStyle.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .foregroundStyle(AirStyle.text).tint(AirStyle.text)
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(n)").font(.subheadline.bold()).foregroundStyle(AirStyle.coral)
                .frame(width: 28, height: 28).background(AirStyle.red.opacity(0.12), in: Circle())
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
}

/// The same drawing code as the Mac introduction. This illustration never
/// starts recording or issues a transcription request.
struct ReadyAnimation: View {
    var preview = false
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var start = Date()
    @State private var blue = false
    @State private var rising = false
    @State private var finished = false
    private var settled: Bool { reducedMotion || finished }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                ZStack(alignment: .top) {
                    TimelineView(.animation(minimumInterval: 1 / 60, paused: settled)) { timeline in
                        Canvas { context, size in
                            let time = settled ? 6 : max(0, timeline.date.timeIntervalSince(start) * (preview ? 0.95 : 1.6))
                            SetupCompletionRenderer.draw(in: &context, size: size, time: time,
                                liveFrame: GlowFrame(time: 0, level: 0, presence: 0, processing: 0,
                                    wavePresence: 0, processingTime: 0, reducedMotion: reducedMotion))
                        }
                    }
                    .frame(height: proxy.size.height)
                    .accessibilityHidden(true).allowsHitTesting(false)
                    VStack(spacing: 24) {
                        VStack(spacing: 20) {
                            Text(preview ? "How it works" : "You’re On Air.").font(.largeTitle.weight(.semibold)).tracking(-0.8)
                                .accessibilityAddTraits(.isHeader)
                            GlobeKey().padding(.vertical, 4)
                            Text("Hold the globe key and choose **On Air**. Start talking, then tap **Done** to insert your words.")
                                .lineSpacing(3).foregroundStyle(AirStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.center)
                        .opacity(settled ? 1 : 0).accessibilityHidden(!settled)
                        .offset(y: settled ? 0 : 10)
                        .animation(reducedMotion ? nil : .easeOut(duration: 0.36), value: settled)
                        Spacer(minLength: 0)
                        Button("Done", action: done).buttonStyle(AirButtonStyle())
                            .opacity(settled ? 1 : 0).disabled(!settled).accessibilityHidden(!settled)
                    }
                    .padding(.top, proxy.size.height * 0.42 + 44)
                    .padding(.bottom, 28).padding(.horizontal, 24)
                    .frame(maxWidth: 508, minHeight: proxy.size.height)
                    if preview && !settled {
                        VStack(spacing: 14) {
                            Image(systemName: blue ? "waveform" : "mic.fill")
                                .font(.system(size: 30)).accessibilityHidden(true)
                            Text(blue ? "Tap Done." : "Start talking.")
                                .font(.title.weight(.semibold))
                            Text(blue ? "Blue means On Air is transcribing." : "The red glow follows your voice.")
                                .foregroundStyle(AirStyle.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.top, max(42, proxy.size.height * 0.16))
                        .animation(.easeOut(duration: 0.2), value: blue)
                        .opacity(rising ? 0 : 1)
                        .animation(.easeOut(duration: 0.25), value: rising)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .topTrailing) {
                    if !settled {
                        Button("Skip") { finished = true }
                            .padding(16).foregroundStyle(AirStyle.secondary)
                    }
                }
        }
        .background(AirStyle.background.ignoresSafeArea())
        .foregroundStyle(AirStyle.text)
        .task {
            guard !reducedMotion else { return }
            start = Date()
            do {
                try await Task.sleep(for: .seconds(preview ? 2.25 : 1.35))
                blue = true
                if preview {
                    try await Task.sleep(for: .seconds(1.55))
                    rising = true
                }
                try await Task.sleep(for: .seconds(preview ? 1.4 : 1.9))
                finished = true
            } catch { return }
        }
    }
}
