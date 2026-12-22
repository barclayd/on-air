import SwiftUI
import OnAirCore
import OnAirSession
import OnAirVisuals

struct PhoneSetup: View {
    @ObservedObject var coordinator: SessionCoordinator
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PlaybackPreference.key) private var playback = PlaybackPreference.pause
    @State private var saved = false
    @State private var showGuide = false
    @State private var preview = false
    @State private var editKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { editKey = true } label: {
                        HStack {
                            AirIcon(symbol: "key", active: saved)
                            Text("OpenAI API key")
                            Spacer()
                            Text(saved ? "Saved" : "Add").foregroundStyle(AirStyle.secondary)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(AirStyle.secondary)
                        }.frame(minHeight: 44)
                    }
                    .accessibilityLabel("OpenAI API key")
                    .accessibilityValue(saved ? "Saved" : "Add")
                    .disabled(!coordinator.canSelectMode)
                }.listRowBackground(AirStyle.card)
                modelSettings
                Section {
                    Picker("Other audio", selection: $playback) {
                        Text("Pause").tag(PlaybackPreference.pause)
                        Text("Lower volume").tag(PlaybackPreference.lowerVolume)
                    }
                    .accessibilityIdentifier("settings.playback")
                } footer: {
                    if playback == .pause {
                        Text("Music and videos can resume when you tap Done. Some apps need another tap on Play.")
                    } else {
                        Text("Keep listening at a lower volume until recording ends.")
                    }
                }.listRowBackground(AirStyle.card)
                GlowSettings()
                Section {
                    DictationNotes()
                }.listRowBackground(Color.clear)
                Section("Getting started") {
                    MicrophoneRow(coordinator: coordinator).listRowInsets(EdgeInsets())
                    Button("Keyboard setup", systemImage: "keyboard") { showGuide = true }
                    Button("How it works", systemImage: "play.circle") { preview = true }
                    NavigationLink("Shortcuts and Control Centre") {
                        List {
                            Text("Add On Air’s Dictate control in Control Centre, or choose “Dictate with On Air” in Shortcuts or your Action Button settings.")
                            Text("Tap once to start and again to finish. Allow Live Activities for recording in the background.")
                        }.navigationTitle("Shortcuts")
                    }
                }.listRowBackground(AirStyle.card)
                Section {
                    NavigationLink("Privacy") { PhonePrivacy() }
                    NavigationLink("Dictation diagnostics") {
                        DiagnosticReport(diagnostics: coordinator.diagnostics)
                    }.accessibilityIdentifier("diagnostics")
                }.listRowBackground(AirStyle.card)
            }
            .scrollContentBackground(.hidden).background(AirStyle.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .onAppear { saved = (try? IPhoneKeychain.load()) != nil }
            .navigationTitle("Setup").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $showGuide) { KeyboardGuide() }
            .sheet(isPresented: $editKey) {
                KeyManagement(coordinator: coordinator, saved: $saved)
            }
            .fullScreenCover(isPresented: $preview) {
                ReadyAnimation(preview: true) { preview = false }
            }
        }
        .foregroundStyle(AirStyle.text).tint(AirStyle.coral)
    }

    private var modelSettings: some View {
        Section {
            Picker("Model", selection: Binding(
                get: { coordinator.mode.model }, set: { coordinator.selectModel($0) }
            )) {
                ForEach(DictationModel.allCases) { model in Text(model.rawValue).tag(model) }
            }
            .accessibilityIdentifier("settings.model")
            switch coordinator.mode.model {
            case .astra:
                Toggle("Extra thinking", isOn: Binding(
                    get: { coordinator.mode == .astraThinking },
                    set: { coordinator.selectMode($0 ? .astraThinking : .astra) }
                ))
                .accessibilityIdentifier("settings.extra-thinking")
            case .live:
                Picker("Live delay", selection: Binding(
                    get: { coordinator.mode }, set: { coordinator.selectMode($0) }
                )) {
                    ForEach(DictationMode.delays) { delay in Text(delay.delayLabel).tag(delay) }
                }
                .accessibilityIdentifier("settings.live-delay")
            case .file: EmptyView()
            }
        } header: {
            Text("Dictation")
        } footer: {
            switch coordinator.mode.model {
            case .astra: Text("Astra transcribes after you tap Done. Extra thinking takes longer and may use more API credit.")
            case .live: Text("Transcribes as you speak. A longer delay gives the model more context.")
            case .file: Text("Transcribes the full recording after you tap Done.")
            }
        }
        .listRowBackground(AirStyle.card)
        .disabled(!coordinator.canSelectMode)
    }
}

struct DictationNotes: View {
    @AppStorage(DictationPreferences.notesKey) private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Dictation notes").font(.body.weight(.semibold))
                Text("Optional").airCaption()
            }
            TextField("Dictation notes", text: $notes,
                prompt: Text("Use British English. I work with GitHub and TestFlight.").foregroundColor(AirStyle.secondary),
                axis: .vertical)
                .accessibilityLabel("Dictation notes")
                .privacySensitive()
                .lineLimit(3...6).padding(14).airCard().tint(AirStyle.coral)
                .onChange(of: notes) { _, value in
                    if value.count > DictationPreferences.notesLimit {
                        notes = String(value.prefix(DictationPreferences.notesLimit))
                    }
                }
            Text("Names and spelling preferences are sent to OpenAI with your dictation.").airCaption()
        }
    }
}

private struct KeyManagement: View {
    @ObservedObject var coordinator: SessionCoordinator
    @Binding var saved: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var remove = false
    @State private var removalFailed = false
    @State private var verifying = false

    var body: some View {
        NavigationStack {
            AirPage {
                VStack(alignment: .leading, spacing: 24) {
                    KeyEntry(mode: coordinator.mode, saved: saved, beforeVerify: {
                        verifying = true
                        coordinator.turnOff()
                    }, onSaved: {
                        saved = true
                        dismiss()
                    }, onFinished: { verifying = false })
                    if saved {
                        Button("Remove saved key", role: .destructive) { remove = true }
                            .disabled(verifying || !coordinator.canSelectMode)
                        if removalFailed { Text("Couldn’t remove the key. Try again.").airCaption() }
                    }
                    Spacer()
                }
            }
            .background(AirStyle.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .confirmationDialog("Remove your API key from this iPhone?", isPresented: $remove, titleVisibility: .visible) {
                Button("Remove key", role: .destructive) {
                    coordinator.turnOff()
                    do { try IPhoneKeychain.remove(); saved = false; dismiss() }
                    catch { removalFailed = true }
                }
            }
        }
        .foregroundStyle(AirStyle.text)
    }
}

struct KeyEntry: View {
    let mode: DictationMode
    let saved: Bool
    let beforeVerify: () -> Void
    let onSaved: () -> Void
    var onFinished: () -> Void = {}
    @State private var key = ""
    @State private var status: String?
    @State private var verification: Task<Void, Never>?
    @State private var verifying = false
    @State private var verificationID = UUID()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(saved ? "Replace OpenAI key" : "OpenAI API key").font(.body.weight(.semibold))
            HStack(spacing: 10) {
                SecureField("OpenAI API key", text: $key, prompt: Text("sk-…").foregroundColor(AirStyle.secondary))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .privacySensitive().accessibilityIdentifier("apiKeyField")
                    .accessibilityLabel("OpenAI API key").focused($focused)
                    .frame(minHeight: 50).padding(.horizontal, 14).airCard()
                    .disabled(verifying).tint(AirStyle.coral)
                    .onSubmit { if !key.isEmpty { verify() } }
                Button(verifying ? "Checking…" : "Verify", action: verify)
                    .accessibilityLabel(verifying ? "Checking connection" : "Verify and save key")
                    .buttonStyle(AirButtonStyle(compact: true))
                    .disabled(verifying || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let status { Text(status).font(.footnote).foregroundStyle(AirStyle.coral) }
            Text("Stored in your iPhone’s Keychain. OpenAI bills API usage separately from ChatGPT.").airCaption()
            Link(destination: URL(string: "https://platform.openai.com/api-keys")!) {
                Label("Create an API key", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
        .onDisappear {
            verificationID = UUID()
            verification?.cancel()
            key = ""
        }
    }

    private func verify() {
        guard !verifying else { return }
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("sk-") else { status = "Enter an OpenAI API key."; return }
        focused = false
        beforeVerify()
        let id = UUID()
        verificationID = id
        verifying = true
        status = nil
        verification = Task {
            let client = OpenAITranscriber(key: { value }, model: mode.configuration)
            defer {
                client.shutdown()
                if verificationID == id { verifying = false; onFinished() }
            }
            do {
                try await client.verifyConnection()
                guard !Task.isCancelled, verificationID == id else { return }
                try IPhoneKeychain.save(value)
                key = ""
                onSaved()
            } catch {
                guard !Task.isCancelled, verificationID == id else { return }
                status = (error as? TranscriptionError)?.localizedDescription ?? "Couldn’t save the key. Try again."
            }
        }
    }
}

private struct PhonePrivacy: View {
    var body: some View {
        List {
            Section("Microphone") {
                Text("The On Air app keeps the microphone ready in the background for the keyboard. The microphone indicator stays visible. Idle audio is discarded immediately.")
                Text("Dismiss On Air’s Live Activity or close the app to release the microphone.")
            }
            Section("Transcription") {
                Text("On Air sends active dictation audio and your dictation notes directly to OpenAI using your key. The keyboard never receives your key. Surrounding text stays on the device.")
                Text("On a brief connection loss, On Air can retry twice while you stay in the same field.")
                Link("OpenAI data controls", destination: URL(string: "https://platform.openai.com/docs/guides/your-data")!)
            }
            Section("On this iPhone") {
                Text("Audio is discarded when your dictation ends. A transcript waits in protected storage for insertion. It expires after five minutes and is deleted when used or next checked after expiry.")
                Text("On Air keeps no recording history and collects no analytics. Sharing diagnostics is optional.")
            }
        }.navigationTitle("Privacy")
    }
}

private struct GlowSettings: View {
    @AppStorage(VoiceGlow.preference) private var sensitivity = VoiceGlow.defaultSensitivity
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var origin = Date()

    var body: some View {
        Section {
            VStack(spacing: 8) {
                HStack {
                    Text("Glow sensitivity")
                    Spacer()
                    Text(sensitivity, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
                Slider(value: $sensitivity, in: 0...1, step: 0.05)
                    .tint(AirStyle.red)
                    .accessibilityLabel("Glow sensitivity")
                    .accessibilityIdentifier("settings.glow")
                HStack {
                    Text("Subtle")
                    Spacer()
                    Text("Strong")
                }
                .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .padding(.bottom, 20)
            .listRowBackground(
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducedMotion)) { timeline in
                    let time = timeline.date.timeIntervalSince(origin)
                    // A repeating phrase with a pause. Never enable a microphone for Setup.
                    let phrase = max(0, sin(time * 1.65))
                    let syllables = 0.8 + 0.2 * sin(time * 13)
                    let level = VoiceGlow(sensitivity: sensitivity).level(decibels: -56 + 47 * phrase * syllables)
                    PhoneGlowCanvas(frame: GlowFrame(time: time, level: level, presence: 1,
                        processing: 0, wavePresence: 0, processingTime: 0, reducedMotion: reducedMotion))
                }
                .background(AirStyle.card)
                .allowsHitTesting(false).accessibilityHidden(true)
            )
        } footer: {
            Text(reducedMotion ? "The light stays still while Reduce Motion is on." :
                "The preview simulates speech. This changes how the red light responds to your voice.")
        }
    }
}

private struct DiagnosticReport: View {
    let diagnostics: SessionDiagnostics?
    @State private var report = ""
    @State private var issue: String?
    private var header: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "On Air \(version) (\(build)) · iOS \(UIDevice.current.systemVersion)"
    }
    var body: some View {
        List {
            Section {
                Text(header).font(.subheadline.weight(.medium))
                ShareLink(item: header + "\n" + report) {
                    Label("Share report", systemImage: "square.and.arrow.up")
                }.disabled(report.isEmpty)
            } footer: {
                Text("Up to 64 events each from the app and keyboard in the last 24 hours. Times start at the first event shown. iOS may report a crash or hang later. No recordings, field contents or personal identifiers are included.")
            }
            Section("Recent events") {
                if let issue { Text(issue).foregroundStyle(.secondary) }
                else if report.isEmpty { Text("No recent events").foregroundStyle(.secondary) }
                else { Text(report).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
            }
            if !report.isEmpty {
                Button("Clear report", role: .destructive) {
                    Task {
                        do { try await diagnostics?.clear(); report = ""; issue = nil }
                        catch { issue = "Couldn’t clear diagnostics. Try again." }
                    }
                }
            }
        }
        .navigationTitle("Dictation diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let diagnostics else { issue = "Shared keyboard storage unavailable."; return }
            report = await diagnostics.report()
        }
    }
}
