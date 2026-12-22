import SwiftUI
import AVFAudio
import OnAirCore
import OnAirSession
import OnAirVisuals

/// Separate simulator-only fixture; never embedded in the distributable app.
@main
struct InputFixture: App {
    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--host-keyboard") {
                KeyboardHost()
            } else {
                FixtureScreen()
            }
            #else
            FixtureScreen()
            #endif
        }
    }
}

private struct SyntheticAudioTap: @unchecked Sendable {
    let callback: AVAudioNodeTapBlock
    let buffer: AVAudioPCMBuffer
}

@MainActor private final class FixtureCapture: AudioCapturing {
    let mailbox = AudioMailbox()
    var running = false
    var starts = 0
    var stops = 0
    var startupError: Error?
    var simulateSpeech = false
    var phraseStart: Date?
    // Exercise the real audio session options without activating the session
    // or opening a microphone. The input tap still uses synthetic samples.
    var inactiveSession: AVAudioSession?
    var primaryAudioPlaying = false
    var isInterrupting = false
    var rejectPause = false
    var releases = 0
    func requestPause() throws {
        if rejectPause { throw AudioCapture.CaptureError.unavailable }
        if let inactiveSession { try AudioCapture.configurePause(on: inactiveSession) }
        isInterrupting = true
    }
    var isDucking = false
    var voiceProcessing = false
    var echoCancelled: Bool { voiceProcessing }
    var voiceConfig = AudioCapture.voiceDucking(false)
    var rejectedDucking: Bool?
    private var heartbeat: Task<Void, Never>?
    func setDucking(_ enabled: Bool) throws {
        if enabled == rejectedDucking { throw AudioCapture.CaptureError.unavailable }
        if voiceProcessing {
            voiceConfig = AudioCapture.voiceDucking(enabled)
            isDucking = voiceConfig.duckingLevel == .max
            return
        }
        if let inactiveSession { try AudioCapture.setDucking(enabled, on: inactiveSession) }
        isDucking = inactiveSession?.categoryOptions.contains(.duckOthers) ?? enabled
    }
    func start(collecting: Bool) throws {
        starts += 1
        if let startupError { throw startupError }
        if let inactiveSession {
            try AudioCapture.configure(inactiveSession, collecting: collecting, voiceProcessing: voiceProcessing)
        }
        try setDucking(collecting)
        running = true; mailbox.gate(collecting)
        let input = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false)!
        let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 9_600)!
        buffer.frameLength = 9_600
        for i in 0..<9_600 { buffer.floatChannelData![0][i] = 0.1 }
        let callback = mailbox.makeTap(converter: AVAudioConverter(from: input, to: output)!, output: output)
        // Real input arrives after engine startup returns to the coordinator.
        heartbeat?.cancel()
        heartbeat = Task {
            let start = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, running else { return }
                if simulateSpeech {
                    let t = max(0, Date().timeIntervalSince(phraseStart ?? start))
                    let phrase = t.truncatingRemainder(dividingBy: 5)
                    let gain = phrase < 3.2 ? min(1, phrase) * (0.12 + 0.11 * sin(13 * t)) : 0
                    let samples = buffer.floatChannelData![0]
                    for i in 0..<9_600 { samples[i] = Float(gain * sin(Double(i) * 2 * .pi / 240)) }
                }
                callback(buffer, AVAudioTime(sampleTime: 0, atRate: 48_000))
            }
        }
    }
    func stop() {
        if isInterrupting { releases += 1; isInterrupting = false }
        stops += 1; isDucking = false; running = false; heartbeat?.cancel(); heartbeat = nil; mailbox.gate(false)
    }
}

@MainActor private final class FixtureTranscriber: Transcribing {
    var result: CheckedContinuation<String, Error>?
    var begins = 0
    var bytes = 0
    var finishFailure: TranscriptionError?
    var retryFailures: [TranscriptionError] = []
    var retriedBytes: [Int] = []
    func warm() {}
    func begin() { begins += 1 }
    func append(_ pcm: Data) { bytes += pcm.count }
    func finish() async throws -> String {
        if let finishFailure { throw finishFailure }
        return try await withCheckedThrowingContinuation { result = $0 }
    }
    func retry(_ pcm: Data) async throws -> String {
        retriedBytes.append(pcm.count)
        if !retryFailures.isEmpty { throw retryFailures.removeFirst() }
        return "Synthetic dictation"
    }
    func cancel() { result?.resume(throwing: CancellationError()); result = nil }
    func shutdown() { cancel() }
    func complete() { result?.resume(returning: "Synthetic dictation"); result = nil }
    func fail() { result?.resume(throwing: TranscriptionError.noAudio); result = nil }
}

struct FixtureScreen: View {
    @StateObject private var keyboard = KeyboardModel()
    @State private var audioStatus: String?
    @State private var first = ""
    @State private var second = ""
    @State private var phase = SessionPhase.off
    @State private var startedAt: Date?
    @State private var level = 0.0
    @State private var reduceMotion = false
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("On Air").font(.largeTitle.weight(.semibold))
            if let audioStatus { Text(audioStatus) }
            Text("SIMULATOR PREVIEW · SYNTHETIC AUDIO").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            TextField("First destination", text: $first).textFieldStyle(.roundedBorder).accessibilityIdentifier("firstField")
            TextField("Second destination", text: $second).textFieldStyle(.roundedBorder).accessibilityIdentifier("secondField")
            Toggle("Reduce Motion", isOn: $reduceMotion)
            Spacer()
            if phase == .off {
                Button("Preview dictation") { startedAt = Date(); phase = .recording }
                    .buttonStyle(.borderedProminent).tint(.primary).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("previewStart")
            } else {
                KeyboardView(model: keyboard, reduceMotionOverride: reduceMotion)
                    .frame(height: ProcessInfo.processInfo.arguments.contains("--compact-voice-panel") ? 180 : 316)
                    .accessibilityElement(children: .contain).accessibilityIdentifier("previewVoicePanel").clipShape(RoundedRectangle(cornerRadius: 24))
            }
            if phase == .finishing {
                Button("Simulate insertion") {
                    first += "A little less typing."
                    phase = .off
                }
            }
            if phase != .off { Button("Close preview") { phase = .off } }
            Text("Preview only. No microphone, API key or network is used.")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding(24)
            .onChange(of: phase) { _, value in
                keyboard.state.phase = value; keyboard.state.startedAt = startedAt
            }
            .task {
                if ProcessInfo.processInfo.arguments.contains("--check-models") {
                    await checkModels()
                }
                if ProcessInfo.processInfo.arguments.contains("--check-network-recovery") {
                    await checkNetworkRecovery()
                }
                if ProcessInfo.processInfo.arguments.contains("--check-engine-loss") {
                    await checkEngineLoss()
                }
                if ProcessInfo.processInfo.arguments.contains("--check-playback") {
                    await checkPlayback()
                }
                if ProcessInfo.processInfo.arguments.contains("--check-pause") {
                    await checkPause()
                }
                if ProcessInfo.processInfo.arguments.contains("--check-keyboard-session") ||
                   ProcessInfo.processInfo.arguments.contains("--preview-keyboard-session") {
                    await checkKeyboardSession(preview: ProcessInfo.processInfo.arguments.contains("--preview-keyboard-session"))
                }
                if ProcessInfo.processInfo.arguments.contains("--check-done-stops") {
                    do {
                        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                        let store = try SessionStore(directory: directory)
                        defer { try? FileManager.default.removeItem(at: directory) }
                        let capture = FixtureCapture(); let transcriber = FixtureTranscriber()
                        let session = SessionCoordinator(store: store, capture: capture, defaultMode: .low,
                            makeTranscriber: { _ in transcriber }, validateKey: {},
                            microphonePermission: { true }, systemIntegration: false)
                        await session.startDictation()
                        for _ in 0..<40 {
                            if session.state.phase == .recording { break }
                            try await Task.sleep(for: .milliseconds(25))
                        }
                        session.finish()
                        let stoppedBeforeTranscription = !capture.running && session.state.phase == .finishing
                        for _ in 0..<40 {
                            if transcriber.result != nil { break }
                            try await Task.sleep(for: .milliseconds(25))
                        }
                        transcriber.complete()
                        try await Task.sleep(for: .milliseconds(500))
                        audioStatus = stoppedBeforeTranscription && !capture.running && capture.starts == 1 &&
                            session.state.phase == .off && store.result() != nil ? "Done stopped microphone" : "Stop check failed: \(session.state.phase.rawValue), starts \(capture.starts), running \(capture.running), stopped early \(stoppedBeforeTranscription), result \(store.result() != nil), issue \(session.state.issue ?? "none")"
                        session.turnOff()
                    } catch { audioStatus = "Stop check failed" }
                }
                if ProcessInfo.processInfo.arguments.contains("--check-start-recovery") {
                    do {
                        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                        let store = try SessionStore(directory: directory)
                        defer { try? FileManager.default.removeItem(at: directory) }
                        let capture = FixtureCapture(); let transcriber = FixtureTranscriber()
                        var allowed = true
                        let session = SessionCoordinator(store: store, capture: capture, defaultMode: .low,
                            makeTranscriber: { _ in transcriber }, validateKey: {},
                            microphonePermission: { allowed }, systemIntegration: false)
                        capture.startupError = NSError(domain: NSOSStatusErrorDomain,
                            code: AVAudioSession.ErrorCode.insufficientPriority.rawValue)
                        await session.startDictation()
                        let failedSafely = !capture.running && session.state.phase == .failed &&
                            session.state.microphoneAuthorized && session.state.issue?.contains("call") == true
                        try await Task.sleep(for: .milliseconds(250))
                        let noAutomaticRestart = capture.starts == 1
                        capture.startupError = nil
                        await session.startDictation()
                        for _ in 0..<40 {
                            if session.state.phase == .recording { break }
                            try await Task.sleep(for: .milliseconds(25))
                        }
                        let recovered = session.state.phase == .recording && capture.starts == 2
                        allowed = false; session.refreshMicrophonePermission()
                        let revoked = !capture.running && session.state.phase == .off && !session.state.microphoneAuthorized
                        await session.startDictation()
                        audioStatus = failedSafely && noAutomaticRestart && recovered && revoked && capture.starts == 2
                            ? "Startup recovered; revocation stopped capture" : "Recovery check failed"
                        session.turnOff()
                    } catch { audioStatus = "Recovery check failed" }
                }
                if ProcessInfo.processInfo.arguments.contains("--check-audio-callback") {
                    let input = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
                    let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false)!
                    let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 4_800)!
                    buffer.frameLength = 4_800
                    for i in 0..<4_800 { buffer.floatChannelData![0][i] = 0.1 }
                    let mailbox = AudioMailbox(); mailbox.gate(true)
                    let invocation = SyntheticAudioTap(callback: mailbox.makeTap(converter: AVAudioConverter(from: input, to: output)!, output: output), buffer: buffer)
                    await withCheckedContinuation { continuation in
                        DispatchQueue.global().async {
                            invocation.callback(invocation.buffer, AVAudioTime(sampleTime: 0, atRate: 48_000))
                            continuation.resume()
                        }
                    }
                    audioStatus = mailbox.take().pcm.isEmpty ? "Audio callback failed" : "Audio callback passed"
                }
                if ProcessInfo.processInfo.arguments.contains("--local-typing") {
                    let binding = $first
                    keyboard.typeKey = { key in
                        if let key { binding.wrappedValue.append(key) }
                        else if !binding.wrappedValue.isEmpty { binding.wrappedValue.removeLast() }
                    }
                    phase = .ready
                    return
                }
                keyboard.fullAccess = true
                keyboard.state.microphoneAuthorized = true
                if ProcessInfo.processInfo.arguments.contains("--empty-turn") {
                    phase = .ready
                    keyboard.state.issue = "No speech detected"
                }
                keyboard.send = { action in
                    switch action {
                    case .start: keyboard.state.issue = nil; startedAt = Date(); phase = .recording
                    case .finish: phase = .finishing
                    case .cancel, .turnOff: phase = .off
                    default: break
                    }
                }


                while !Task.isCancelled {
                    level = 0.2 + 0.5 * abs(sin(Date().timeIntervalSince1970 * 2.4))
                    keyboard.state.level = level
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
    }
}

extension FixtureScreen {
    @MainActor private func checkPause() async {
        let name = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: directory) }
        do {
            let store = try SessionStore(directory: directory)
            let capture = FixtureCapture(), client = FixtureTranscriber()
            let audio = AVAudioSession.sharedInstance()
            capture.inactiveSession = audio
            capture.primaryAudioPlaying = true
            let session = SessionCoordinator(store: store, capture: capture, defaults: defaults, defaultMode: .low,
                makeTranscriber: { _ in client }, validateKey: {},
                microphonePermission: { true }, systemIntegration: false)
            defer { session.turnOff() }
            await session.activateReady()
            try await session.waitForPhase(.ready)
            guard !capture.isInterrupting, audio.categoryOptions.contains(.mixWithOthers) else { return }

            // The first turn uses the default. Changing preferences mid-turn
            // must not strand the player or affect a recording in progress.
            await session.startDictation()
            try await session.waitForPhase(.recording)
            guard capture.isInterrupting, audio.categoryOptions.isDisjoint(with: [.mixWithOthers, .duckOthers]) else { return }
            defaults.set(PlaybackPreference.lowerVolume.rawValue, forKey: PlaybackPreference.key)
            session.finish()
            guard session.state.phase == .finishing, capture.releases == 1, capture.running,
                  audio.categoryOptions.contains(.mixWithOthers), !capture.isDucking else { return }
            for _ in 0..<40 where client.result == nil { try await Task.sleep(for: .milliseconds(25)) }
            client.complete()
            try await session.waitForPhase(.ready)

            for fallback in [false, true] {
                capture.rejectPause = fallback
                if fallback { defaults.removeObject(forKey: PlaybackPreference.key) }
                await session.startDictation()
                try await session.waitForPhase(.recording)
                guard capture.isDucking, !capture.isInterrupting else { return }
                session.cancel()
                guard !capture.isDucking, capture.releases == 1 else { return }
            }
            capture.rejectPause = false
            await session.startDictation()
            try await session.waitForPhase(.recording)
            session.cancel()
            guard capture.releases == 2, capture.running, !capture.isInterrupting else { return }

            // A failed background reactivation must not cost the finished turn.
            await session.startDictation()
            try await session.waitForPhase(.recording)
            capture.startupError = AudioCapture.CaptureError.unavailable
            session.finish()
            guard capture.releases == 3, !capture.running, session.state.phase == .finishing else { return }
            for _ in 0..<40 where client.result == nil { try await Task.sleep(for: .milliseconds(25)) }
            client.complete()
            try await session.waitForPhase(.off)
            guard store.result() != nil else { return }
            audioStatus = "Pause released before transcription"
        } catch { audioStatus = "Pause check failed" }
    }

    @MainActor private func checkPlayback() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let speaker = AudioCapture.options(for: [.builtInSpeaker])
            guard AudioCapture.usesSpeaker(inputs: [.builtInMic], outputs: [.builtInSpeaker]),
                  !AudioCapture.usesSpeaker(inputs: [.builtInMic], outputs: [.headphones]),
                  !AudioCapture.usesSpeaker(inputs: [.bluetoothHFP], outputs: [.bluetoothHFP]) else { return }
            guard speaker.contains([.mixWithOthers, .defaultToSpeaker]), !speaker.contains(.duckOthers),
                  !AudioCapture.options(for: [.headphones]).contains(.defaultToSpeaker),
                  !AudioCapture.options(for: [.bluetoothA2DP]).contains(.defaultToSpeaker) else { return }
            let store = try SessionStore(directory: directory)
            let capture = FixtureCapture(), client = FixtureTranscriber()
            let audio = AVAudioSession.sharedInstance()
            capture.inactiveSession = audio
            // A cold start from a system control records immediately.
            try AudioCapture.configure(audio, collecting: true)
            guard audio.mode == .default, audio.categoryOptions.contains([.mixWithOthers, .duckOthers]) else { return }
            try AudioCapture.configure(audio, collecting: true, voiceProcessing: true)
            guard !audio.categoryOptions.contains(.duckOthers) else { return }
            let session = SessionCoordinator(store: store, capture: capture, defaultMode: .low,
                makeTranscriber: { _ in client }, validateKey: {},
                microphonePermission: { true }, systemIntegration: false)
            defer { session.turnOff() }
            await session.activateReady()
            try await session.waitForPhase(.ready)
            guard audio.mode == .default, audio.categoryOptions.contains(.mixWithOthers),
                  !audio.categoryOptions.contains(.duckOthers) else { return }

            enum End { case done, cancel, lock }
            for action in [End.done, .cancel, .lock] {
                await session.startDictation()
                try await session.waitForPhase(.recording)
                guard audio.mode == .default, audio.categoryOptions.contains(.duckOthers) else { return }
                switch action {
                case .done:
                    session.finish()
                    guard session.state.phase == .finishing, !audio.categoryOptions.contains(.duckOthers) else { return }
                    for _ in 0..<40 where client.result == nil { try await Task.sleep(for: .milliseconds(25)) }
                    client.complete()
                case .cancel:
                    session.cancel()
                case .lock:
                    NotificationCenter.default.post(name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
                }
                try await session.waitForPhase(.ready)
                guard !audio.categoryOptions.contains(.duckOthers), audio.categoryOptions.contains(.mixWithOthers), capture.running else { return }
            }
            let report = await session.diagnostics?.report() ?? ""
            guard report.contains("duckingEnabled"), report.contains("duckingEnded") else { return }

            // If changing ducking is unavailable, preserve speech on the way in
            // and release the microphone on the way out.
            capture.rejectedDucking = true
            await session.startDictation()
            try await session.waitForPhase(.recording)
            guard !audio.categoryOptions.contains(.duckOthers), client.bytes > 0 else { return }
            session.cancel()
            capture.rejectedDucking = false
            await session.startDictation()
            try await session.waitForPhase(.recording)
            session.finish()
            guard !capture.running, session.state.phase == .finishing else { return }
            for _ in 0..<40 where client.result == nil { try await Task.sleep(for: .milliseconds(25)) }
            client.complete()
            try await session.waitForPhase(.off)
            guard store.result() != nil else { return }
            audioStatus = "Playback restored or session released"
        } catch { audioStatus = "Playback check failed" }
    }

    @MainActor private func checkModels() async {
        let name = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: directory) }
        do {
            let store = try SessionStore(directory: directory)
            let capture = FixtureCapture()
            var clients = [DictationMode: FixtureTranscriber]()
            let session = SessionCoordinator(store: store, capture: capture, defaults: defaults,
                makeTranscriber: { mode in
                    let client = FixtureTranscriber()
                    clients[mode] = client
                    return client
                }, validateKey: {}, microphonePermission: { true }, systemIntegration: false)
            defer { session.turnOff() }
            guard session.mode == .astraThinking, let astra = clients[.astraThinking] else { return }
            astra.retryFailures = [.connection, .timeout]
            await session.activateReady()
            try await session.waitForPhase(.ready)
            await session.startDictation()
            try await session.waitForPhase(.recording)
            session.selectMode(.xhigh)
            guard session.mode == .astraThinking, astra.begins == 0, astra.bytes == 0,
                  astra.retriedBytes.isEmpty else { return }
            session.finish()
            session.selectMode(.file)
            for _ in 0..<300 where session.state.phase == .finishing {
                try await Task.sleep(for: .milliseconds(25))
            }
            guard session.state.phase == .ready, session.mode == .astraThinking, store.result() != nil,
                  astra.retriedBytes.count == 3, Set(astra.retriedBytes).count == 1,
                  astra.retriedBytes[0] >= 4_800 else { return }

            // A rejected recording must not block the next model or be resent.
            session.selectMode(.astra)
            guard let standard = clients[.astra] else { return }
            standard.retryFailures = [.rejected("403")]
            await session.startDictation()
            try await session.waitForPhase(.recording)
            session.finish()
            try await session.waitForPhase(.ready)
            guard session.state.issue != nil, standard.retriedBytes.count == 1 else { return }
            session.selectModel(.file)
            await session.startDictation()
            try await session.waitForPhase(.recording)
            guard session.state.issue == nil, clients[.file]?.retriedBytes.isEmpty == true else { return }
            session.finish()
            try await session.waitForPhase(.ready)
            guard clients[.file]?.retriedBytes.count == 1, store.result() != nil else { return }

            session.selectMode(.xhigh)
            await session.startDictation()
            try await session.waitForPhase(.recording)
            guard let live = clients[.xhigh], live.begins == 1, live.bytes > 0 else { return }
            session.finish()
            for _ in 0..<40 where live.result == nil { try await Task.sleep(for: .milliseconds(25)) }
            live.complete()
            try await session.waitForPhase(.ready)
            guard live.retriedBytes.isEmpty, store.result() != nil, capture.starts == 1,
                  DictationMode.load(defaults) == .xhigh else { return }
            audioStatus = "Astra, file and live dictation shared one session"
        } catch { audioStatus = "Model switching failed" }
    }

    @MainActor private func checkNetworkRecovery() async {
        enum Scenario: CaseIterable { case reconnect, offline, lostField, cancelled, rejected }
        do {
            for scenario in Scenario.allCases {
                audioStatus = "Network case \(scenario)"
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: directory) }
                let store = try SessionStore(directory: directory)
                let capture = FixtureCapture(), client = FixtureTranscriber()
                client.finishFailure = scenario == .rejected ? .rejected("401") : .connection
                client.retryFailures = scenario == .offline ? [.timeout, .connection] : [.timeout]
                let session = SessionCoordinator(store: store, capture: capture, defaultMode: .low,
                    makeTranscriber: { _ in client }, validateKey: {},
                    microphonePermission: { true }, systemIntegration: false)
                defer { session.turnOff() }
                let field = UUID()
                try store.publishKeyboardPresence(KeyboardPresence(destinationID: field))
                let presence = Task {
                    while !Task.isCancelled {
                        let challenge = scenario == .lostField ? nil : session.state.recoveryID
                        try? store.publishKeyboardPresence(KeyboardPresence(destinationID: field, recoveryID: challenge))
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
                defer { presence.cancel() }
                await session.activateReady()
                try await session.waitForPhase(.ready)
                await session.startDictation(destinationID: field)
                try await session.waitForPhase(.recording)
                for _ in 0..<80 where client.bytes < 4_800 {
                    try await Task.sleep(for: .milliseconds(25))
                }
                session.finish()
                guard !capture.isDucking else { throw AudioCapture.CaptureError.unavailable }
                if scenario == .cancelled {
                    try await Task.sleep(for: .milliseconds(150))
                    session.cancel()
                    try await Task.sleep(for: .milliseconds(1_050))
                }
                for _ in 0..<250 where session.state.phase == .finishing {
                    try await Task.sleep(for: .milliseconds(25))
                }
                let success = scenario == .reconnect
                let stopped = scenario == .cancelled
                let expectedCount = (success || scenario == .offline) ? 2 : 0
                guard client.retriedBytes.count == expectedCount, client.bytes > 0,
                      client.retriedBytes.allSatisfy({ $0 == client.bytes }),
                      session.state.recoveryID == nil,
                      session.state.phase == .ready,
                      (session.state.issue != nil) == (!success && !stopped),
                      (store.result() != nil) == success else {
                    audioStatus = "Network failure \(scenario) · \(session.state.phase.rawValue) · \(client.retriedBytes.count) retries"
                    return
                }
            }
            audioStatus = "Network retries bounded and destination checked"
        } catch { audioStatus = "Network recovery failed" }
    }

    @MainActor private func checkEngineLoss() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let store = try SessionStore(directory: directory)
            let capture = FixtureCapture(), client = FixtureTranscriber()
            let session = SessionCoordinator(store: store, capture: capture, defaultMode: .low,
                makeTranscriber: { _ in client }, validateKey: {},
                microphonePermission: { true }, systemIntegration: false)
            defer { session.turnOff() }
            await session.activateReady()
            try await session.waitForPhase(.ready)
            capture.stop()
            try await session.waitForPhase(.failed)
            await session.activateReady()
            try await session.waitForPhase(.ready)
            await session.startDictation()
            try await session.waitForPhase(.recording)
            try await Task.sleep(for: .milliseconds(200))
            capture.stop()
            try await session.waitForPhase(.failed)
            let oldTurn = session.state.turnID
            await session.activateReady()
            try await session.waitForPhase(.ready)
            await session.startDictation()
            try await session.waitForPhase(.recording)
            guard capture.starts == 3, session.state.turnID != oldTurn, store.result() == nil,
                  client.retriedBytes.isEmpty else { throw AudioCapture.CaptureError.unavailable }
            audioStatus = "Stopped engine recovered with fresh audio"
        } catch { audioStatus = "Engine recovery failed" }
    }

    @MainActor private func checkKeyboardSession(preview: Bool) async {
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let store = try SessionStore(directory: directory)
            defer { try? FileManager.default.removeItem(at: directory) }
            let capture = FixtureCapture(); let client = FixtureTranscriber()
            let name = UUID().uuidString
            let defaults = UserDefaults(suiteName: name)!
            defer { defaults.removePersistentDomain(forName: name) }
            capture.simulateSpeech = preview
            capture.voiceProcessing = true
            let session = SessionCoordinator(store: store, capture: capture, defaults: defaults, defaultMode: .low,
                makeTranscriber: { _ in client }, validateKey: {},
                microphonePermission: { true }, systemIntegration: false)
            defer { session.turnOff() }
            func show() {
                keyboard.fullAccess = true; keyboard.state = session.state
                phase = session.state.phase; startedAt = session.state.startedAt
                let ducking = capture.isDucking ? "Max" : "Min"
                let glow = Int((defaults.double(forKey: VoiceGlow.preference) * 100).rounded())
                audioStatus = "Ducking · \(ducking)" + (glow > 0 ? "   ·   Glow \(glow)%" : "")
            }
            await session.activateReady()
            try await session.waitForPhase(.ready)
            if preview { show(); try await Task.sleep(for: .seconds(2)) }
            if !preview {
                audioStatus = "Waiting beyond the old handoff expiry"
                try await Task.sleep(for: .seconds(31))
                guard session.state.phase == .ready, capture.starts == 1 else { throw AudioCapture.CaptureError.unavailable }
            }
            try await Task.sleep(for: .milliseconds(150))
            guard client.bytes == 0, capture.mailbox.take().pcm.isEmpty else { throw AudioCapture.CaptureError.unavailable }
            let count = preview ? 3 : 20
            var firstLevel = 0.0
            for n in 1...count {
                let sensitivity = [0.15, VoiceGlow.defaultSensitivity, 1.0][(n - 1) % 3]
                defaults.set(sensitivity, forKey: VoiceGlow.preference)
                if !preview { audioStatus = "Keyboard dictation \(n) of \(count) · one audio session" }
                let destination = UUID()
                try store.publishKeyboardPresence(KeyboardPresence(destinationID: destination))
                let lease = Task {
                    while !Task.isCancelled {
                        try? store.publishKeyboardPresence(KeyboardPresence(destinationID: destination))
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
                defer { lease.cancel() }
                try store.enqueue(SessionCommand(action: .start, snapshot: session.state, destinationID: destination))
                try await session.waitForPhase(.recording)
                guard capture.voiceConfig.duckingLevel == .max, !capture.voiceConfig.enableAdvancedDucking.boolValue else {
                    throw AudioCapture.CaptureError.unavailable
                }
                if preview {
                    capture.phraseStart = Date()
                    for _ in 0..<86 {
                        show()
                        try await Task.sleep(for: .milliseconds(50))
                    }
                } else {
                    // The same constant-level signal should react to a change
                    // between turns even while the audio engine stays active.
                    if n == 1 { firstLevel = session.state.level }
                    if n == 3, firstLevel <= 0 || session.state.level < 2 * firstLevel {
                        throw AudioCapture.CaptureError.unavailable
                    }
                }
                let staleStart = SessionCommand(action: .start, snapshot: session.state, destinationID: destination)
                try store.enqueue(SessionCommand(action: .finish, snapshot: session.state))
                try await session.waitForPhase(.finishing)
                if preview { show() }
                let bytesAtDone = client.bytes
                try await Task.sleep(for: .milliseconds(preview ? 1_400 : 75))
                guard capture.voiceConfig.duckingLevel == .min, capture.running,
                      client.bytes == bytesAtDone, capture.mailbox.take().pcm.isEmpty,
                      !staleStart.applies(to: session.state), client.result != nil else { throw AudioCapture.CaptureError.unavailable }
                client.complete()
                try await session.waitForPhase(.ready)
                if preview { show() }
                guard store.result()?.destinationID == destination else { throw AudioCapture.CaptureError.unavailable }
                try store.consume(session.state.turnID!)
                lease.cancel(); try store.clearKeyboardPresence(destinationID: destination)
                if preview { phase = .off }
                try await Task.sleep(for: .milliseconds(100))
                guard session.state.phase == .ready, capture.starts == 1, capture.stops == 0,
                      client.bytes == bytesAtDone, client.begins == n else { throw AudioCapture.CaptureError.unavailable }
            }
            if !preview {
                let destination = UUID()
                try store.publishKeyboardPresence(KeyboardPresence(destinationID: destination))
                let lease = Task {
                    while !Task.isCancelled {
                        try? store.publishKeyboardPresence(KeyboardPresence(destinationID: destination))
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
                defer { lease.cancel() }
                try store.enqueue(SessionCommand(action: .start, snapshot: session.state, destinationID: destination))
                try await session.waitForPhase(.recording)
                try store.enqueue(SessionCommand(action: .finish, snapshot: session.state))
                try await session.waitForPhase(.finishing)
                for _ in 0..<40 {
                    if client.result != nil { break }
                    try await Task.sleep(for: .milliseconds(25))
                }
                let oldTurn = session.state.turnID
                let staleCancel = SessionCommand(action: .cancel, snapshot: session.state)
                client.fail()
                try await session.waitForPhase(.ready)
                guard session.state.issue == "No speech detected", session.state.turnID == nil,
                      session.state.destinationID == nil, !staleCancel.applies(to: session.state),
                      capture.running, store.result() == nil else { throw AudioCapture.CaptureError.unavailable }
                lease.cancel(); try store.clearKeyboardPresence(destinationID: destination)
                let idleBytes = client.bytes
                try await Task.sleep(for: .milliseconds(200))
                guard client.bytes == idleBytes, client.retriedBytes.isEmpty,
                      session.state.phase == .ready else { throw AudioCapture.CaptureError.unavailable }
                let next = UUID()
                try store.enqueue(SessionCommand(action: .start, snapshot: session.state, destinationID: next),
                                  renewPresence: true)
                try await session.waitForPhase(.recording)
                guard session.state.turnID != oldTurn, session.state.issue == nil,
                      session.state.destinationID == next, client.bytes > idleBytes else {
                    throw AudioCapture.CaptureError.unavailable
                }
                session.finish()
                for _ in 0..<40 where client.result == nil { try await Task.sleep(for: .milliseconds(25)) }
                client.complete(); try await session.waitForPhase(.ready)
                guard capture.starts == 1, store.result()?.destinationID == next,
                      client.retriedBytes.isEmpty else { throw AudioCapture.CaptureError.unavailable }
                try store.consume(session.state.turnID!)
                try store.clearKeyboardPresence(destinationID: next)
            }
            // Disappearing keyboards cancel only the current turn. Reuse survives
            // locking, while explicit native session termination releases hardware.
            let destination = UUID()
            try store.publishKeyboardPresence(KeyboardPresence(destinationID: destination))
            try store.enqueue(SessionCommand(action: .start, snapshot: session.state, destinationID: destination))
            try await session.waitForPhase(.recording)
            try store.clearKeyboardPresence(destinationID: destination)
            try await session.waitForPhase(.ready)
            guard !capture.isDucking else { throw AudioCapture.CaptureError.unavailable }
            NotificationCenter.default.post(name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
            try await Task.sleep(for: .milliseconds(100))
            guard capture.running, session.state.phase == .ready, capture.starts == 1 else { throw AudioCapture.CaptureError.unavailable }
            session.turnOff()
            guard !capture.running, session.state.phase == .off else { throw AudioCapture.CaptureError.unavailable }
            phase = .off
            audioStatus = "\(count) dictations · one audio session · idle audio discarded"
        } catch { audioStatus = "Keyboard session check failed"; phase = .off }
    }
}

private extension SessionCoordinator {
    func waitForPhase(_ expected: SessionPhase) async throws {
        for _ in 0..<120 {
            if state.phase == expected { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw AudioCapture.CaptureError.unavailable
    }
}

#if targetEnvironment(simulator)
/// A real text input host for the installed keyboard extension on a dedicated
/// simulator. Only capture and the remote transcription response are synthetic.
private struct KeyboardHost: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var background = UIBackgroundTaskIdentifier.invalid
    @State private var first = ""
    @State private var second = ""
    @State private var status = "Starting"
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("On Air").font(.largeTitle.bold())
            Text("Simulator · Synthetic audio and transcript").font(.subheadline).foregroundStyle(.secondary)
            Label(status, systemImage: "waveform")
            TextField("First field", text: $first).accessibilityIdentifier("hostFirst")
            TextField("Second field", text: $second).accessibilityIdentifier("hostSecond")
            Spacer()
        }.textFieldStyle(.roundedBorder).padding(24)
        .onChange(of: scenePhase) { _, phase in
            // A short, explicit simulator window for exercising the installed
            // extension in Messages. No microphone or production background mode.
            guard ProcessInfo.processInfo.arguments.contains("--test-other-host") else { return }
            if phase == .inactive && background == .invalid {
                background = UIApplication.shared.beginBackgroundTask { endWindow() }
            } else if phase == .active {
                endWindow()
            }
        }
        .task(id: background) {
            guard background != .invalid else { return }
            do { try await Task.sleep(for: .seconds(18)) } catch { return }
            endWindow()
        }
        .task {
            do {
                let store = try SessionStore.appGroup()
                let capture = FixtureCapture(), client = FixtureTranscriber()
                capture.simulateSpeech = true
                let emptyTurns = ProcessInfo.processInfo.arguments.contains("--empty-turns")
                if emptyTurns { client.retryFailures = [.noAudio, .noAudio] }
                if ProcessInfo.processInfo.arguments.contains("--drop-connection") {
                    client.finishFailure = .connection
                    client.retryFailures = [.timeout]
                }
                let session = SessionCoordinator(store: store, capture: capture, defaultMode: emptyTurns ? .astraThinking : .low,
                    makeTranscriber: { _ in client }, validateKey: {},
                    microphonePermission: { true }, systemIntegration: false)
                defer { session.turnOff() }
                await session.activateReady()
                while !Task.isCancelled {
                    if status != session.state.phase.label { status = session.state.phase.label }
                    if client.result != nil {
                        try await Task.sleep(for: .milliseconds(600))
                        client.complete()
                    }
                    try await Task.sleep(for: .milliseconds(50))
                }
            } catch { status = "Shared session unavailable" }
        }
    }

    private func endWindow() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }
}
#endif
