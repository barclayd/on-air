#if ON_AIR_PACKAGES
import OnAirCore
#endif
#if ON_AIR_PACKAGES
import OnAirVisuals
#endif
import AppKit
import AVFoundation
import ApplicationServices
import Observation
import OSLog

@MainActor
@Observable
final class PrototypeController {
    let glow: GlowPreferences
    private enum Phase { case idle, listening, processing, fading }
    private var phase: Phase = .idle
    private var startedAt = 0.0
    private var releasedAt = 0.0
    private var fadeAt = 0.0
    private var releaseLevel = 0.0
    private var releasePresence = 1.0
    private var recordingMotionPhase = 0.0
    private var discarded = false
    private var envelope = LevelEnvelope()
    private var issue: String?
    private struct Recovery {
        let text: String
        let expiresAt: Double
    }
    private var recoveries: [Recovery] = []
    var pendingTranscript: String? { recoveries.first?.text }
    var pendingTranscriptCount: Int { recoveries.count }
    private var retryAudio = Data()
    private var retryExpiry = 0.0
    private var configurationPending = false

    @ObservationIgnored private let keys: FunctionKeyMonitor
    @ObservationIgnored private let meter: any MicrophoneMeasuring
    @ObservationIgnored private let microphoneAuthorization: any MicrophoneAuthorizing
    @ObservationIgnored private let accessibilityTrusted: () -> Bool
    @ObservationIgnored private var transcriber: any Transcribing
    @ObservationIgnored private let inserter: any TranscriptInserting
    @ObservationIgnored private let overlay = OverlayWindowController()
    @ObservationIgnored private var destination: DictationDestination?
    @ObservationIgnored private let recoveryLifetime: TimeInterval
    @ObservationIgnored private var completion: Task<Void, Never>?
    @ObservationIgnored private var recoveryExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var holdID: UUID?
    @ObservationIgnored private var cycleID = UUID()
    @ObservationIgnored private var stream = AudioStreamBuffer()
    let calibration: CalibrationModel
    private(set) var mode: DictationMode
    private let defaults: UserDefaults
    private let makeTranscriber: (DictationMode) -> any Transcribing
    @ObservationIgnored private let logger = Logger(subsystem: "com.danbarclay.onair", category: "Dictation")

    init(keys: FunctionKeyMonitor = FunctionKeyMonitor(),
         meter: any MicrophoneMeasuring = MicrophoneMeter(),
         microphoneAuthorization: any MicrophoneAuthorizing = SystemMicrophoneAuthorization(),
         accessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
         defaults: UserDefaults = .standard,
         makeTranscriber: @escaping (DictationMode) -> any Transcribing = { $0.client() },
         calibrationClient: ((DictationMode) -> any Transcribing)? = nil,
         inserter: any TranscriptInserting = TranscriptInserter(),
         glow: GlowPreferences = GlowPreferences(),
         recoveryLifetime: TimeInterval = 300) {
        self.recoveryLifetime = recoveryLifetime
        self.glow = glow
        self.keys = keys
        self.meter = meter
        self.microphoneAuthorization = microphoneAuthorization
        self.accessibilityTrusted = accessibilityTrusted
        self.defaults = defaults
        let preferred = DictationMode.load(defaults)
        self.mode = preferred
        self.makeTranscriber = makeTranscriber
        self.transcriber = makeTranscriber(preferred)
        let session = URLSession(configuration: .ephemeral)
        self.calibration = CalibrationModel(meter: meter, makeClient: calibrationClient ?? { $0.client(session: session) })
        self.inserter = inserter
    }

    var isListening: Bool { phase == .listening || calibration.stage == .recording }
    var isTranscribing: Bool { phase == .processing || phase == .fading }
    var isVisible: Bool { phase != .idle }
    var canRetry: Bool { phase == .idle && !isListening && !retryAudio.isEmpty }

    var statusText: String {
        if !accessibilityTrusted() { return "Accessibility access needed" }
        if let issue { return issue }
        switch phase {
        case .idle: return pendingTranscript == nil ? "Hold fn to speak" : "Transcript ready — Copy from menu"
        case .listening: return "Listening"
        case .processing, .fading: return "Transcribing"
        }
    }

    func start() {
        keys.onPress = { [weak self] in
            guard let self, self.phase == .idle else { return }
            if self.calibration.focused {
                self.calibration.begin(authorized: self.microphoneAuthorization.status == .authorized)
            } else {
                self.beginHold()
            }
        }
        keys.onRelease = { [weak self] discard in
            guard let self else { return }
            if self.calibration.stage == .recording { self.calibration.release(shortcut: discard) }
            else { self.endHold(discard: discard) }
        }
        keys.start()
        if mode.isLive { transcriber.warm() }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(suspend),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func stop() {
        reset()
        transcriber.shutdown()
        keys.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    var canSelectMode: Bool { phase == .idle && !calibration.active }

    func preferredMode(for model: DictationModel) -> DictationMode {
        DictationMode.preferred(model, in: defaults)
    }

    var modelComparison: [DictationMode] {
        DictationModel.allCases.map { preferredMode(for: $0) }
    }

    func selectMode(_ newMode: DictationMode) {
        guard canSelectMode, mode != newMode else { return }
        transcriber.shutdown()
        mode = newMode
        mode.save(in: defaults)
        transcriber = makeTranscriber(mode)
        if mode.isLive { transcriber.warm() }
    }

    func settingsDidChange() {
        if calibration.active { calibration.reset() }
        configurationPending = true
        applyPendingConfigurationIfIdle()
    }

    private func applyPendingConfigurationIfIdle() {
        guard phase == .idle, configurationPending else { return }
        configurationPending = false
        transcriber.cancel()
        if issue == TranscriptionError.credentials.localizedDescription ||
            issue == TranscriptionError.rejected("invalid_api_key").localizedDescription { issue = nil }
        if mode.isLive { transcriber.warm() }
    }

    private func beginHold() {
        guard phase == .idle else { return }
        applyPendingConfigurationIfIdle()
        completion?.cancel()
        clearRetry()
        destination?.stopMonitoring()
        issue = nil
        cycleID = UUID()
        let id = cycleID
        holdID = id
        startedAt = ProcessInfo.processInfo.systemUptime
        recordingMotionPhase = Double.random(in: 0..<(2 * .pi))
        envelope = LevelEnvelope()
        discarded = false
        stream = AudioStreamBuffer()
        destination = inserter.captureDestination()
        phase = .listening
        guard overlay.show(controller: self) else {
            destination?.stopMonitoring()
            phase = .idle; holdID = nil
            return
        }
        if mode.isLive { transcriber.begin() }
        logger.info("Fn hold began")
        switch microphoneAuthorization.status {
        case .authorized: startMeter(for: id)
        case .notDetermined:
            microphoneAuthorization.requestAccess { [weak self] allowed in
                Task { @MainActor in
                    guard let self, self.holdID == id, self.phase == .listening else { return }
                    if allowed { self.startMeter(for: id) }
                    else { self.issue = "Microphone access needed" }
                }
            }
        case .denied, .restricted: issue = "Microphone access needed"
        @unknown default: issue = "Microphone unavailable"
        }
    }

    private func startMeter(for id: UUID) {
        do {
            try meter.start(onLevel: { [weak self] level in
                Task { @MainActor in
                    guard let self, self.holdID == id, self.phase == .listening else { return }
                    self.envelope.update(level, at: ProcessInfo.processInfo.systemUptime)
                }
            }, onInputChanged: { [weak self] in
                Task { @MainActor in
                    guard let self, self.holdID == id, self.phase == .listening else { return }
                    self.meter.stop()
                    self.issue = "Microphone changed — release fn"
                    self.logger.error("Capture interrupted by input/session failure")
                }
            }, onAudio: { [weak self] packet in
                Task { @MainActor in
                    guard let self, self.holdID == id, self.phase == .listening else { return }
                    if self.mode.isLive { self.stream.receive(packet, send: self.transcriber.append) }
                }
            })
        } catch {
            issue = "Microphone unavailable"
            logger.error("Microphone could not start")
        }
    }

    private func endHold(discard: Bool) {
        guard phase == .listening else { return }
        destination?.recordingEnded()
        // stop() drains the capture queue. Flush any packets whose main-actor callbacks
        // have not run yet, so the last word cannot be lost at the fn-up boundary.
        let audio = meter.stop()
        let now = ProcessInfo.processInfo.systemUptime
        holdID = nil
        releasedAt = now
        releaseLevel = envelope.value(at: now)
        releasePresence = GlowFrame.easeOut((now - startedAt) / 0.5)
        discarded = discard || now - startedAt < 0.15 || issue != nil
        if !discarded, audio.count < 4_800 {
            discarded = true
            issue = TranscriptionError.noAudio.localizedDescription
        }
        if discarded {
            stream = AudioStreamBuffer()
            logger.info("Fn hold discarded: shortcut=\(discard, privacy: .public), audioBytes=\(audio.count, privacy: .public)")
            transcriber.cancel()
            fade()
            return
        }
        if mode.isLive { stream.finish(audio, send: transcriber.append) }
        phase = .processing
        logger.info("Fn released: awaiting final transcript")
        complete(audio: audio, retry: !mode.isLive)
    }

    private func complete(audio: Data, retry: Bool) {
        let id = cycleID
        completion = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await (retry ? self.transcriber.retry(audio) : self.transcriber.finish())
                guard !Task.isCancelled, self.cycleID == id else { return }
                let text = VersionNumberFormatter.format(result.trimmingCharacters(in: .whitespacesAndNewlines))
                self.clearRetry()
                if text.isEmpty { self.issue = "No speech recognised — try again" }
                else {
                    let inserted: Bool
                    if let destination = self.destination {
                        inserted = await self.inserter.insert(text, into: destination)
                    } else {
                        self.logger.info("Automatic paste skipped: no destination captured at Fn-down")
                        inserted = false
                    }
                    guard !Task.isCancelled, self.cycleID == id else { return }
                    if !inserted {
                        self.retainTranscript(text)
                    }
                    self.logger.info("Final transcript ready: autoPaste=\(inserted, privacy: .public)")
                }
                self.destination?.stopMonitoring()
                self.destination = nil
                self.fade()
            } catch {
                guard !Task.isCancelled, self.cycleID == id else { return }
                self.transcriber.cancel()
                self.issue = (error as? TranscriptionError)?.localizedDescription ?? "Transcription failed — retry from the menu"
                self.retryAudio = audio
                self.retryExpiry = ProcessInfo.processInfo.systemUptime + self.recoveryLifetime
                self.scheduleRecoveryExpiry()
                self.logger.error("Transcription failed; recording retained in memory for retry")
                self.fade()
            }
        }
    }

    func retryTranscription() {
        guard canRetry, ProcessInfo.processInfo.systemUptime < retryExpiry else { clearRetry(); return }
        issue = nil
        discarded = false
        releasedAt = ProcessInfo.processInfo.systemUptime
        releasePresence = 1
        releaseLevel = 0
        phase = .processing
        overlay.reshow()
        let audio = retryAudio
        clearRetry()
        complete(audio: audio, retry: true)
    }

    func copyTranscript() {
        guard let recovery = recoveries.first else { return }
        guard inserter.copy(recovery.text) else { return }
        recoveries.removeFirst()
        // Copying an older result must not clear a newer recording's error.
        scheduleRecoveryExpiry()
    }

    private func retainTranscript(_ text: String) {
        recoveries.append(Recovery(text: text,
            expiresAt: ProcessInfo.processInfo.systemUptime + recoveryLifetime))
        // Preserve undelivered results across new holds without creating disk history.
        // The existing Copy transcript action consumes the oldest waiting result.
        if recoveries.count > 5 { recoveries.removeFirst(recoveries.count - 5) }
        scheduleRecoveryExpiry()
    }

    private func fade() {
        fadeAt = ProcessInfo.processInfo.systemUptime
        phase = .fading
        if discarded { destination?.stopMonitoring(); destination = nil }
        let id = cycleID
        completion = Task { [weak self] in
            guard let self else { return }
            do { try await Task.sleep(for: .seconds(self.discarded ? 0.18 : 0.7)) } catch { return }
            guard self.cycleID == id else { return }
            self.phase = .idle
            self.overlay.hide()
            self.applyPendingConfigurationIfIdle()
            if self.mode.isLive { self.transcriber.warm() }
        }
    }

    private func clearRetry() {
        retryAudio = Data()
        retryExpiry = 0
        scheduleRecoveryExpiry()
    }

    private func clearRecovery() {
        recoveryExpiryTask?.cancel()
        recoveryExpiryTask = nil
        retryAudio = Data()
        retryExpiry = 0
        recoveries.removeAll()
    }

    private func scheduleRecoveryExpiry() {
        recoveryExpiryTask?.cancel()
        let deadlines = recoveries.map(\.expiresAt) + (retryExpiry > 0 ? [retryExpiry] : [])
        guard let deadline = deadlines.min() else { recoveryExpiryTask = nil; return }
        recoveryExpiryTask = Task { [weak self] in
            let delay = max(0, deadline - ProcessInfo.processInfo.systemUptime)
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.recoveries.removeAll { $0.expiresAt <= now }
            if self.retryExpiry > 0, self.retryExpiry <= now {
                self.retryAudio = Data()
                self.retryExpiry = 0
                self.destination?.stopMonitoring()
                self.destination = nil
            }
            self.scheduleRecoveryExpiry()
        }
    }

    func frame(at now: Double, reducedMotion: Bool) -> GlowFrame {
        guard phase != .idle else { return .hidden }
        let elapsed = max(0, now - startedAt)
        let releaseTime = phase == .listening ? 0 : max(0, now - releasedAt)
        let level = phase == .listening ? envelope.value(at: now)
            : releaseLevel * (1 - GlowFrame.easeOut(releaseTime / 0.35))
        let presence = phase == .listening ? GlowFrame.easeOut(elapsed / 0.5) : releasePresence
        // Real final transcripts can arrive in <500 ms. Show blue promptly, not after
        // the film's one-second simulated cooling delay.
        let processing = phase == .listening || discarded ? 0 : GlowFrame.easeInOut(releaseTime / 0.18)
        let wave = phase == .listening || discarded ? 0 : GlowFrame.easeInOut(releaseTime / 0.25)
        let opacity = phase == .fading ? 1 - GlowFrame.easeInOut((now - fadeAt) / (discarded ? 0.18 : 0.7)) : 1
        return GlowFrame(time: elapsed, level: level, presence: presence, processing: processing,
            wavePresence: wave, processingTime: releaseTime, opacity: opacity, reducedMotion: reducedMotion,
            motionPhase: recordingMotionPhase,
            intensity: glow.displayedIntensity(at: now, reducedMotion: reducedMotion))
    }

    @objc private func suspend() {
        reset()
        transcriber.cancel()
    }

    private func reset() {
        cycleID = UUID()
        completion?.cancel()
        destination?.invalidate()
        destination = nil
        holdID = nil
        meter.stop()
        clearRecovery()
        stream = AudioStreamBuffer()
        calibration.reset()
        keys.reset()
        phase = .idle
        overlay.hide()
    }
}
