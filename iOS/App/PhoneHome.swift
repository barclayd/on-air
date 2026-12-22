import AVFAudio
import SwiftUI
import OnAirCore
import OnAirSession
import OnAirVisuals

struct PhoneHome: View {
    @ObservedObject var coordinator: SessionCoordinator
    @State private var showSetup = false
    @State private var practice = ""
    @FocusState private var practiceFocused: Bool
    @State private var hasKey = false
    private var active: Bool { [.starting, .recording, .finishing].contains(coordinator.state.phase) }

    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        NavigationStack {
            Form {
                if !coordinator.microphoneGranted {
                    Section("Microphone") {
                        MicrophoneAccess(coordinator: coordinator)
                    }
                }
                if !hasKey {
                    Section {
                        Button("Set up On Air") { showSetup = true }
                    }
                }
                if coordinator.state.phase == .ready {
                    Section {
                        Label("Ready for dictation", systemImage: "mic")
                    } footer: {
                        Text("The microphone stays available for your keyboard. Idle audio is discarded.")
                    }
                }
                if active && coordinator.state.destinationID == nil && !practiceFocused {
                    DictationPanel(phase: coordinator.state.phase, level: coordinator.state.level,
                        startedAt: coordinator.state.startedAt, cancel: { coordinator.cancel() }, finish: { coordinator.finish() },
                        reconnecting: coordinator.state.recoveryID != nil)
                        .frame(height: 260).listRowInsets(EdgeInsets())
                }
                if let issue = coordinator.state.issue {
                    Section {
                        Text(issue).foregroundStyle(.secondary)
                        if coordinator.microphoneGranted && hasKey && !practiceFocused {
                            if coordinator.state.phase == .ready ||
                                (coordinator.state.phase == .failed && coordinator.state.turnID != nil && coordinator.state.destinationID == nil) {
                                Button("Record again", systemImage: "mic.fill") { Task { await coordinator.startDictation() } }
                            } else if coordinator.state.phase == .failed {
                                Button("Reconnect microphone") { Task { await coordinator.activateReady() } }
                            }
                        }
                    }
                }
                if let result = coordinator.transcript {
                    Section("Transcript") {
                        Text(result.text).textSelection(.enabled)
                        Button("Copy transcript", systemImage: "doc.on.doc") { coordinator.copyTranscript() }
                    }
                }
                if coordinator.microphoneGranted && hasKey {
                    Section {
                        Text("Choose On Air from your keyboard list to dictate.").foregroundStyle(.secondary)
                        TextField("Tap here, then select On Air", text: $practice, axis: .vertical)
                            .lineLimit(3...6).focused($practiceFocused).accessibilityIdentifier("practiceField")
                    }
                }
            }
            .navigationTitle("On Air").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Setup", systemImage: "slider.horizontal.3") { showSetup = true } } }
            .sheet(isPresented: $showSetup, onDismiss: refreshKey) { PhoneSetup(coordinator: coordinator) }
            .onAppear(perform: refreshKey)
            .task { coordinator.refreshMicrophonePermission() }
            .onChange(of: coordinator.microphoneGranted) { _, granted in
                if granted { refreshKey() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { coordinator.refreshMicrophonePermission(); refreshKey() }
            }
        }
    }
    private func refreshKey() {
        hasKey = (try? IPhoneKeychain.load()) != nil
        if hasKey, coordinator.microphoneGranted {
            Task { await coordinator.activateReady() }
        }
    }
}

struct PhoneSetup: View {
    @ObservedObject var coordinator: SessionCoordinator
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DictationPreferences.notesKey) private var notes = ""
    @AppStorage(PlaybackPreference.key) private var playback = PlaybackPreference.pause
    @State private var key = ""
    @State private var saved = false
    @State private var status: String?
    @State private var verification: Task<Void, Never>?
    @State private var verifying = false
    @State private var verificationID = UUID()

    var body: some View {
        NavigationStack {
            Form {
                Section("Microphone") {
                    MicrophoneAccess(coordinator: coordinator)
                }
                Section {
                    SecureField(saved ? "Replace OpenAI key" : "OpenAI API key", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .privacySensitive().accessibilityIdentifier("apiKeyField")
                    Button(verifying ? "Checking connection…" : "Verify and save key", action: verify)
                        .disabled(verifying || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    if saved {
                        Button("Remove saved key", role: .destructive) {
                            verificationID = UUID(); verification?.cancel(); verifying = false
                            coordinator.turnOff()
                            do { try IPhoneKeychain.remove(); saved = false; status = "Key removed" }
                            catch { status = "Could not remove the key. Try again." }
                        }
                    }
                } header: { Text("1 · Your OpenAI key") } footer: {
                    Text("Stored in this iPhone’s Keychain. Only the On Air app reads it; the keyboard never receives your key. Dictation uses your OpenAI account and API billing.")
                }
                modelSettings
                Section {
                    Picker("Other audio", selection: $playback) {
                        Text("Pause").tag(PlaybackPreference.pause)
                        Text("Lower volume").tag(PlaybackPreference.lowerVolume)
                    }
                    .accessibilityIdentifier("settings.playback")
                } footer: {
                    if playback == .pause {
                        Text("Pause music and videos while recording. Some apps may need you to press play afterwards.")
                    } else {
                        Text("Keep listening at a lower volume until recording ends.")
                    }
                }
                GlowSettings()
                Section {
                    Text("Settings → General → Keyboard → Keyboards → Add New Keyboard → On Air")
                    Text("Then select On Air and enable Allow Full Access.")
                    Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                } header: { Text("2 · Enable the keyboard") } footer: {
                    Text("Full Access lets the keyboard send recording commands to On Air. Switch to Apple’s keyboard for typing. Typed text and surrounding field content are never sent to OpenAI.")
                }
                Section {
                    TextField("Names, vocabulary and spelling preferences", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                        .onChange(of: notes) { _, value in if value.count > DictationPreferences.notesLimit { notes = String(value.prefix(DictationPreferences.notesLimit)) } }
                } header: { Text("3 · Make it yours") } footer: {
                    Text("Choose On Air from your keyboard list to dictate. Done ends your dictation and inserts your words. The microphone stays ready for your next keyboard selection.")
                }
                Section("Shortcuts and Control Centre") {
                    Text("Add On Air’s Dictate control in Control Centre, or choose “Dictate with On Air” in Shortcuts or your Action Button settings. Tap again to finish. Allow Live Activities in Settings for background recording.")
                }
                Section {
                    NavigationLink("Dictation diagnostics") {
                        DiagnosticReport(diagnostics: coordinator.diagnostics)
                    }.accessibilityIdentifier("diagnostics")
                } footer: {
                    Text("Review recent timings and errors on this iPhone. Sharing is optional. Audio, dictated and typed text, and credentials are excluded.")
                }
                Section("Privacy") {
                    Text("To avoid opening On Air for every dictation, iOS microphone access stays active in the background. The microphone indicator remains visible. Idle audio is discarded immediately; only active dictations are sent directly to OpenAI. Dismiss On Air’s Live Activity or close On Air to release the microphone. On brief connection failures, On Air can make up to two more requests while you stay in place. Audio is discarded when the dictation ends. Completed text is briefly saved in a protected, backup-excluded shared file for keyboard delivery; it expires after five minutes and is deleted when consumed or when the app next runs after expiry. No audio files or dictation history are saved. No analytics are collected.")
                    Link("OpenAI data controls", destination: URL(string: "https://platform.openai.com/docs/guides/your-data")!)
                }
            }.navigationTitle("Set up On Air").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .onAppear { saved = (try? IPhoneKeychain.load()) != nil }
                .onDisappear { verificationID = UUID(); verification?.cancel(); key = "" }
        }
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
        .disabled(verifying || !coordinator.canSelectMode)
    }

    private func verify() {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("sk-") else { status = "Enter an OpenAI API key"; return }
        coordinator.turnOff()
        verification?.cancel(); let id = UUID(); verificationID = id; verifying = true; status = nil
        verification = Task {
            let client = OpenAITranscriber(key: { value }, model: coordinator.mode.configuration)
            defer { client.shutdown(); if verificationID == id { verifying = false } }
            do {
                try await client.verifyConnection()
                guard !Task.isCancelled, verificationID == id else { return }
                try IPhoneKeychain.save(value)
                saved = true; key = ""; status = "Key verified and saved"
            } catch {
                guard !Task.isCancelled, verificationID == id else { return }
                status = (error as? TranscriptionError)?.localizedDescription ?? "Could not save the key. Try again."
            }
        }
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
                    .tint(.red)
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
                .background(Color(uiColor: .secondarySystemGroupedBackground))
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

/// Permission is a one-time iOS consent step, separate from recording controls.
private struct MicrophoneAccess: View {
    @ObservedObject var coordinator: SessionCoordinator
    var body: some View {
        if coordinator.microphoneGranted {
            Label("Allowed", systemImage: "checkmark.circle")
        } else if coordinator.microphoneUndetermined {
            Text("On Air needs microphone access to hear your dictation.")
            Button("Allow microphone access") { Task { await coordinator.prepareMicrophone() } }
        } else {
            Text("Microphone access is denied. Allow On Air to use the microphone in Settings.")
            Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
        }
    }
}
