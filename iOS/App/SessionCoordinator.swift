import notify
@preconcurrency import ActivityKit
import AVFAudio
import Combine
import Network
import UIKit
import OSLog
import OnAirCore
import OnAirSession
import OnAirVisuals

/// One owner for UI, keyboard commands and headless system intents. All state
/// transitions run on this actor; an old completion can never mutate a new turn.
@MainActor
final class SessionCoordinator: ObservableObject {
    static let shared = SessionCoordinator()
    @Published private(set) var state = SessionSnapshot()
    @Published private(set) var microphoneGranted = AVAudioApplication.shared.recordPermission == .granted
    @Published private(set) var microphoneUndetermined = AVAudioApplication.shared.recordPermission == .undetermined
    private var permissionTask: Task<Bool, Never>?
    @Published private(set) var transcript: TranscriptRecord?
    private let capture: any AudioCapturing
    private let store: SessionStore?
    let diagnostics: SessionDiagnostics?
    private var lastLoggedPhase: SessionPhase?
    private var finishingAt: Date?
    private var commandToken: Int32?
    private var lastDrain = Date.distantPast
    @Published private(set) var mode: DictationMode
    private let defaults: UserDefaults
    private let makeTranscriber: (DictationMode) -> any Transcribing
    private var transcriber: any Transcribing
    private let validateKey: () throws -> Void
    private let microphonePermission: () -> Bool
    private let systemIntegration: Bool
    private enum ActivitySetupError: Error { case disabled }
    private var loop: Task<Void, Never>?
    private var completion: Task<Void, Never>?
    private var activityWatcher: Task<Void, Never>?
    private var activity: Activity<OnAirActivity>?
    private var activityTail: Task<Void, Never>?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    private var finalisationID = UUID()
    private var glow = VoiceGlow()
    private var turnPCM = Data()
    private var captureRequestedAt: Date?
    private var wantsReady = false
    private var seenCommands = Set<UUID>()
    private var observers: [NSObjectProtocol] = []
    private var lastPublished = Date.distantPast
    private var lastPurge = Date.distantPast
    private var lastActivityUpdate = Date.distantPast

    private convenience init() {
        self.init(store: try? SessionStore.appGroup(), capture: AudioCapture(),
            makeTranscriber: { mode in
                OpenAITranscriber(key: IPhoneKeychain.load, model: mode.configuration, notes: {
                    UserDefaults.standard.string(forKey: DictationPreferences.notesKey) ?? ""
                })
            }, validateKey: { _ = try IPhoneKeychain.load() })
    }

    init(store: SessionStore?, capture: any AudioCapturing, defaults: UserDefaults = .standard,
         defaultMode: DictationMode = .astraThinking,
         makeTranscriber: @escaping (DictationMode) -> any Transcribing,
         validateKey: @escaping () throws -> Void,
         microphonePermission: @escaping () -> Bool = { AVAudioApplication.shared.recordPermission == .granted },
         systemIntegration: Bool = true) {
        // Registration supplies the iPhone default without overwriting a saved choice.
        defaults.register(defaults: [DictationMode.preference: defaultMode.rawValue])
        let mode = DictationMode.load(defaults)
        self.mode = mode; self.defaults = defaults
        self.makeTranscriber = makeTranscriber; self.transcriber = makeTranscriber(mode)
        self.store = store; self.capture = capture
        diagnostics = store.map(SessionDiagnostics.init)
        diagnostics?.record(.app, .launched)
        self.validateKey = validateKey; self.microphonePermission = microphonePermission
        self.systemIntegration = systemIntegration; self.microphoneGranted = microphonePermission()
        // An activity left by a terminated process is never evidence of a live mic.
        if systemIntegration { for orphan in Activity<OnAirActivity>.activities { Task { await orphan.end(nil, dismissalPolicy: .immediate) } } }
        try? store?.purge()
        transcript = store?.result()
        publish()
        let centre = NotificationCenter.default
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.interrupt(reason: .interruption) }
            })
        }
        observers.append(centre.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil, queue: .main) { [weak self] _ in
                // End the turn on lock, but retain the gated keyboard session.
                // New turns still require protected data to be available.
                Task { @MainActor in
                    self?.diagnostics?.record(.app, .locked)
                    self?.cancel()
                }
            })
        observers.append(centre.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue ||
                  reason == AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue else { return }
            Task { @MainActor in self?.interrupt(reason: .routeChanged) }
        })
        // A nudge carries no data. Validate the protected commands on receipt,
        // with a slower fallback poll if the system coalesces notifications.
        var token: Int32 = 0
        if notify_register_dispatch(SessionStore.commandNotification, &token, .main, { [weak self] _ in
            MainActor.assumeIsolated { self?.drainCommands(now: Date()) }
        }) == NOTIFY_STATUS_OK { commandToken = token }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self else { return }
                self.tick()
            }
        }
    }

    deinit {
        if let commandToken { notify_cancel(commandToken) }
        loop?.cancel()
    }

    var canSelectMode: Bool {
        [.off, .ready, .failed].contains(state.phase)
    }

    func selectModel(_ model: DictationModel) {
        selectMode(.preferred(model, in: defaults))
    }

    func selectMode(_ next: DictationMode) {
        guard canSelectMode, mode != next else { return }
        transcriber.shutdown()
        transcriber = makeTranscriber(next)
        next.save(in: defaults)
        mode = next
    }

    /// Permission is requested in the foreground setup flow, independently of API credentials.
    func prepareMicrophone() async {
        // A URL can arrive before the receiving scene becomes active. Never ask
        // TCC or activate the microphone during that transition.
        if systemIntegration {
            for _ in 0..<40 {
                if UIApplication.shared.applicationState == .active { break }
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
            }
            guard UIApplication.shared.applicationState == .active else { return }
        }
        if let permissionTask { _ = await permissionTask.value; refreshMicrophonePermission(); return }
        let task = Task {
            if AVAudioApplication.shared.recordPermission == .undetermined {
                diagnostics?.record(.app, .permissionRequested)
                return await AVAudioApplication.requestRecordPermission()
            }
            return AVAudioApplication.shared.recordPermission == .granted
        }
        permissionTask = task
        _ = await task.value
        permissionTask = nil
        refreshMicrophonePermission()
    }
    func refreshMicrophonePermission() {
        microphoneUndetermined = AVAudioApplication.shared.recordPermission == .undetermined
        microphoneGranted = microphonePermission()
        diagnostics?.record(.app, microphoneGranted ? .permissionAllowed :
            (microphoneUndetermined ? .permissionUndecided : .permissionDenied))
        if !microphoneGranted, state.phase != .off { turnOff() }
        publish()
    }

    func activateReady() async {
        guard state.phase == .off || state.phase == .failed else { return }
        guard !systemIntegration || UIApplication.shared.applicationState == .active else { return }
        await start(readyOnly: true, requiresActivity: false)
    }
    func startDictation(requiresActivity: Bool = false, destinationID: UUID? = nil) async {
        if state.phase == .ready {
            do { try ensureActivity(required: requiresActivity) }
            catch { fail("Open On Air and check Live Activities in Settings."); return }
            beginTurn(destinationID: destinationID); return
        }
        guard state.phase == .off || state.phase == .failed else { return }
        await start(readyOnly: false, requiresActivity: requiresActivity, destinationID: destinationID)
    }
    private func start(readyOnly: Bool, requiresActivity: Bool, destinationID: UUID? = nil) async {
        guard UIApplication.shared.isProtectedDataAvailable else { fail("Unlock your iPhone to start dictation"); return }
        guard store != nil else { fail("App Group unavailable — reinstall the signed beta"); return }
        guard microphonePermission() else {
            fail("Allow microphone access in On Air Setup before dictating."); return
        }
        do { try validateKey() } catch { fail("Add and verify your OpenAI key in Setup"); return }
        if let destinationID, store?.keyboardPresence()?.permits(destinationID) != true { return }
        state.sessionID = UUID(); seenCommands.removeAll(); state.turnID = nil; state.destinationID = destinationID
        state.phase = .starting; state.issue = nil
        turnPCM.removeAll()
        wantsReady = readyOnly || destinationID != nil
        publish()
        do { try ensureActivity(required: requiresActivity) }
        catch {
            fail(error is ActivitySetupError
                 ? "Allow Live Activities for On Air in Settings to use this control."
                 : "Open On Air before using this control.")
            return
        }
        captureRequestedAt = Date()
        state.audioAt = nil
        do {
            if readyOnly { try capture.start(collecting: false) }
            else { try beginCapture() }
        }
        catch {
            let failure = error as NSError
            diagnostics?.record(.app, .startFailed, since: captureRequestedAt, code: failure.code)
            // Only codes are logged: no audio, transcripts, credentials or error userInfo.
            Logger(subsystem: "com.danbarclay.onair.ios", category: "microphone").error("Start failed: domain=\(failure.domain, privacy: .public) code=\(failure.code) foreground=\(UIApplication.shared.applicationState == .active)")
            if !microphonePermission() {
                refreshMicrophonePermission()
                fail("Allow microphone access in On Air Setup before dictating.")
            } else if failure.domain == NSOSStatusErrorDomain,
                      failure.code == AVAudioSession.ErrorCode.insufficientPriority.rawValue {
                fail("The microphone is in use by a call or another app. Try again when it finishes.")
            } else if UIApplication.shared.applicationState != .active {
                fail("Open On Air to start the microphone, then return to your app.")
            } else {
                fail("The microphone is unavailable. Check your audio connection, then try again.")
            }
            return
        }
        do {
            if !readyOnly {
                state.turnID = UUID(); state.destinationID = destinationID
                try store?.clearResult(); transcript = nil
                beginTranscription()
            }
            publish()
        } catch { fail("Could not prepare dictation. Try again.") }
    }
    private func beginTurn(destinationID: UUID?) {
        guard state.phase == .ready, state.isLive(), capture.running else { return }
        guard UIApplication.shared.isProtectedDataAvailable else { cancel(); return }
        guard microphonePermission() else { refreshMicrophonePermission(); return }
        do { try validateKey() } catch { fail("Add and verify your OpenAI key in Setup"); return }
        if let destinationID, store?.keyboardPresence()?.permits(destinationID) != true { return }
        turnPCM.removeAll()
        state.turnID = UUID(); state.destinationID = destinationID
        state.phase = .starting; state.issue = nil
        state.startedAt = nil; state.audioAt = nil; captureRequestedAt = Date()
        do { try store?.clearResult() } catch { fail("Could not prepare dictation. Try again."); return }
        transcript = nil
        beginTranscription()
        do { try beginCapture() }
        catch { lostAudio(.startFailed); return }
        publish()
    }

    private func beginCapture() throws {
        // Sample the preference and primary playback only at the start of a turn.
        // Preparing the keyboard must never pause another app.
        if PlaybackPreference.load(defaults) == .pause, capture.primaryAudioPlaying {
            if !capture.running { try capture.start(collecting: false) }
            do {
                try capture.requestPause()
                diagnostics?.record(.app, .mediaPauseRequested)
                capture.mailbox.gate(true)
                return
            } catch {
                diagnostics?.record(.app, .mediaPauseUnavailable, code: (error as NSError).code)
                // A rejected activation may still have changed the category.
                if capture.isInterrupting || !capture.running { capture.stop() }
            }
        }
        if capture.running { capture.setCollecting(true) }
        else { try capture.start(collecting: true) }
    }
    private func beginTranscription() {
        // Read once per turn. The keyboard only needs the resulting level.
        glow = VoiceGlow(sensitivity: defaults.object(forKey: VoiceGlow.preference) as? Double)
        if mode.isLive { transcriber.begin() }
    }
    func finish(expectedTurn: UUID? = nil) {
        guard state.phase == .recording, let turnID = state.turnID,
              expectedTurn == nil || expectedTurn == turnID else { return }
        // Drain the tail before closing the sample gate; no idle samples reach the socket.
        ingest(capture.mailbox.take())
        guard state.phase == .recording else { return }
        // Restore playback before waiting for transcription or network recovery.
        endCapture()
        state.commandGeneration = UUID() // Reject any queued start from this turn.
        state.phase = .finishing; state.level = 0; publish()
        guard turnPCM.count >= 4_800 else { endFailedTurn("No speech detected"); return }
        finalise(turnID: turnID)
    }
    // Keep all retries on this turn and in memory. Old completions must never
    // authorise a new request or interfere with a subsequent recording.
    private func canReplay(_ challenge: UUID) -> Bool {
        guard state.phase == .finishing, state.recoveryID == challenge,
              UIApplication.shared.isProtectedDataAvailable, microphonePermission() else { return false }
        guard let destination = state.destinationID else {
            return UIApplication.shared.applicationState == .active
        }
        return store?.keyboardPresence()?.permitsRetry(destination, recoveryID: challenge) == true
    }

    private func finishWithRecovery(turn: UUID, generation: UUID) async throws -> String {
        var monitor: NWPathMonitor?
        defer { monitor?.cancel() }
        for attempt in 0...2 {
            try Task.checkCancellation()
            do {
                if attempt == 0, mode.isLive { return try await transcriber.finish() }
                // Astra and GPT Transcribe use the complete recording even on the first attempt.
                return try await transcriber.retry(turnPCM)
            } catch let error as TranscriptionError {
                try Task.checkCancellation()
                guard attempt < 2, state.phase == .finishing, state.turnID == turn,
                      finalisationID == generation, !turnPCM.isEmpty else { throw error }
                switch error {
                case .connection, .timeout, .rejected("408"), .rejected("502"),
                     .rejected("503"), .rejected("504"): break
                default: throw error
                }
                transcriber.shutdown()
                let challenge = UUID()
                state.recoveryID = challenge
                diagnostics?.record(.app, .retryWaiting, code: attempt + 1)
                publish(updateActivity: false)
                if systemIntegration, monitor == nil {
                    monitor = NWPathMonitor()
                    monitor?.start(queue: DispatchQueue(label: "com.danbarclay.onair.path"))
                }
                // Avoid spending both attempts during a brief handover. Bound
                // the wait even when the phone never gets a usable route.
                let deadline = ContinuousClock.now.advanced(by: .seconds(10))
                try await Task.sleep(for: .seconds(attempt == 0 ? 1 : 3))
                while monitor?.currentPath.status == .unsatisfied, ContinuousClock.now < deadline,
                      canReplay(challenge) {
                    try await Task.sleep(for: .milliseconds(250))
                }
                try Task.checkCancellation()
                guard finalisationID == generation, state.turnID == turn, canReplay(challenge),
                      monitor?.currentPath.status != .unsatisfied else {
                    diagnostics?.record(.app, .retryStopped)
                    throw error
                }
                diagnostics?.record(.app, .retrySent, code: attempt + 1)
            }
        }
        throw TranscriptionError.connection
    }

    private func finalise(turnID: UUID) {
        finishingAt = Date()
        let sessionID = state.sessionID
        finalisationID = UUID()
        let finalisationID = finalisationID
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Finish dictation") { [weak self] in
            Task { @MainActor in
                guard let self, self.finalisationID == finalisationID,
                      self.state.sessionID == sessionID, self.state.turnID == turnID,
                      self.state.phase == .finishing else { return }
                self.interrupt()
            }
        }
        completion = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.finishWithRecovery(turn: turnID, generation: finalisationID)
                guard !Task.isCancelled, self.finalisationID == finalisationID,
                      self.state.sessionID == sessionID, self.state.turnID == turnID,
                      self.state.phase == .finishing, UIApplication.shared.isProtectedDataAvailable else { return }
                let text = VersionNumberFormatter.format(result.trimmingCharacters(in: .whitespacesAndNewlines))
                guard !text.isEmpty else { throw TranscriptionError.noAudio }
                let record = TranscriptRecord(turnID: turnID, destinationID: self.state.destinationID, text: text)
                // Contention with the keyboard must not cost another API call.
                for attempt in 0...3 {
                    guard !Task.isCancelled, self.finalisationID == finalisationID,
                          self.state.turnID == turnID, self.state.phase == .finishing,
                          UIApplication.shared.isProtectedDataAvailable else { return }
                    do {
                        guard let store = self.store else { throw SessionStore.StoreError.unavailable }
                        try store.save(record)
                        break
                    } catch SessionStore.StoreError.busy where attempt < 3 {
                        self.diagnostics?.record(.app, .storageBusy)
                        try await Task.sleep(for: .milliseconds(25))
                    }
                }
                self.diagnostics?.record(.app, .resultSaved, since: self.finishingAt)
                self.transcript = record; self.turnPCM.removeAll()
                self.state.issue = nil
                self.returnToReadyOrOff(); self.endBackgroundTask()
            } catch {
                guard !Task.isCancelled, self.finalisationID == finalisationID,
                      self.state.sessionID == sessionID, self.state.turnID == turnID,
                      self.state.phase == .finishing else { return }
                self.diagnostics?.record(.app, error is SessionStore.StoreError ? .storageFailure : .transcriptionFailed,
                                         since: self.finishingAt, code: (error as NSError).code)
                self.endFailedTurn((error as? TranscriptionError)?.localizedDescription ?? "Couldn’t save the transcript")
            }
        }
    }
    private func endCapture() {
        if capture.isInterrupting {
            // Switching back to mixing alone doesn't notify the interrupted
            // player. Release first, then re-arm with the sample gate closed.
            capture.stop()
            diagnostics?.record(.app, .mediaResumeRequested)
            if wantsReady, microphonePermission(), UIApplication.shared.isProtectedDataAvailable {
                do { try capture.start(collecting: false) }
                catch {
                    // The completed turn can still be transcribed.
                    diagnostics?.record(.app, .readyRestartFailed, code: (error as NSError).code)
                }
            }
            return
        }
        let wasDucking = capture.isDucking
        if wantsReady { capture.setCollecting(false) }
        else { capture.stop() }
        if wasDucking && !capture.isDucking { diagnostics?.record(.app, .duckingEnded) }
    }

    func cancel(expectedTurn: UUID? = nil) {
        guard expectedTurn == nil || expectedTurn == state.turnID else { return }
        if state.phase == .recording || state.phase == .starting { diagnostics?.record(.app, .cancelled) }
        state.commandGeneration = UUID()
        completion?.cancel(); completion = nil; transcriber.cancel()
        endCapture()
        turnPCM.removeAll()
        state.turnID = nil; state.destinationID = nil; state.issue = nil
        try? store?.clearResult(); transcript = nil
        returnToReadyOrOff(); endBackgroundTask()
    }
    func turnOff() {
        wantsReady = false; cancel()
        state.sessionID = UUID(); seenCommands.removeAll(); publish()
    }
    func copyTranscript() {
        guard let result = store?.result() else { transcript = nil; return }
        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: result.text]], options: [
            .localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
        try? store?.consume(result.turnID); transcript = nil
    }
    private func interrupt(reason: SessionDiagnostics.Event = .interruption) {
        diagnostics?.record(.app, reason)
        let wasActive = state.phase != .off
        turnOff()
        if wasActive { state.issue = "Session ended. Open On Air to start again."; publish() }
    }
    private func returnToReadyOrOff() {
        state.level = 0; state.startedAt = nil
        transcriber.shutdown()
        if wantsReady, capture.running {
            state.phase = .ready
        } else {
            capture.stop(); state.phase = .off; wantsReady = false
        }
        publish()
    }
    // A finished recording can fail while the microphone is healthy. End
    // that turn, keep the sample gate closed and accept only a fresh start.
    private func endFailedTurn(_ message: String) {
        guard wantsReady, capture.running else { fail(message); return }
        turnPCM.removeAll()
        state.commandGeneration = UUID()
        state.turnID = nil; state.destinationID = nil; state.issue = message
        returnToReadyOrOff()
        endBackgroundTask()
    }

    private func fail(_ message: String) {
        capture.stop(); wantsReady = false
        turnPCM.removeAll()
        transcriber.shutdown()
        state.phase = .failed; state.issue = message; state.level = 0
        publish(); endBackgroundTask()
    }
    private func ingest(_ batch: AudioMailbox.Batch) {
        if let audioAt = batch.audioAt { state.audioAt = audioAt }
        guard state.phase == .recording || state.phase == .starting else { return }
        if batch.overflow {
            diagnostics?.record(.app, .audioOverflow)
            fail("Audio capture fell behind — please try again"); return
        }
        guard state.turnID != nil else { return }
        if !batch.pcm.isEmpty {
            guard turnPCM.count + batch.pcm.count <= 14_400_000 else { finish(); return }
            turnPCM.append(batch.pcm)
            if mode.isLive { transcriber.append(batch.pcm) }
            state.level = glow.level(decibels: batch.peakDecibels)
        }
    }
    private func lostAudio(_ reason: SessionDiagnostics.Event) {
        diagnostics?.record(.app, reason, since: state.audioAt ?? captureRequestedAt)
        fail("Microphone disconnected. Open On Air to reconnect.")
    }

    private func tick() {
        let now = Date()
        if (state.phase == .starting || state.phase == .recording), let destinationID = state.destinationID,
           store?.keyboardPresence()?.permits(destinationID, at: now) != true {
            diagnostics?.record(.app, .leaseLost)
            cancel(expectedTurn: state.turnID)
        }
        if !capture.running, [.starting, .recording, .ready].contains(state.phase) {
            if state.phase == .recording { ingest(capture.mailbox.take()) }
            if state.phase != .finishing && state.phase != .failed { lostAudio(.engineStopped) }
        } else if capture.running {
            ingest(capture.mailbox.take())
            if state.phase == .starting, let audioAt = state.audioAt,
               audioAt >= (captureRequestedAt ?? .distantFuture) {
                state.phase = state.turnID == nil ? .ready : .recording
                state.startedAt = state.turnID == nil ? nil : audioAt
                publish()
            }
            if state.phase == .starting, now.timeIntervalSince(captureRequestedAt ?? now) > 2 {
                lostAudio(.audioTimeout)
            } else if (state.phase == .ready || state.phase == .recording), now.timeIntervalSince(state.audioAt ?? now) > 2 {
                lostAudio(.audioTimeout)
            }
        }
        if state.phase == .recording, now.timeIntervalSince(state.startedAt ?? now) >= 300 { finish() }
        if now.timeIntervalSince(lastDrain) >= 0.25 { drainCommands(now: now) }
        // Publish samples at the capture tick only while speech is being metered.
        let interval = state.phase == .ready ? 0.5 : (state.phase == .recording ? 0.05 : 0.1)
        if now.timeIntervalSince(lastPublished) >= interval {
            if state.phase != .off && state.phase != .failed { publish(updateActivity: false) }
        }
        if now.timeIntervalSince(lastPurge) > 1 {
            try? store?.purge()
            let latest = store?.result()
            if latest?.turnID != transcript?.turnID { transcript = latest }
            lastPurge = now
        }
        if activity != nil, now.timeIntervalSince(lastActivityUpdate) >= 15 { syncActivity() }
    }
    private func drainCommands(now: Date) {
        guard let commands = try? store?.drain(now: now) else { return }
        lastDrain = now
        for command in commands {
            guard !seenCommands.contains(command.id), command.applies(to: state, at: now) else { continue }
            diagnostics?.record(.app, .commandReceived, since: command.createdAt)
            seenCommands.insert(command.id); state.acknowledgedCommand = command.id
            switch command.action {
            case .start:
                if state.phase == .ready { beginTurn(destinationID: command.destinationID) }
                else { Task { await self.startDictation(destinationID: command.destinationID) } }
            case .finish: finish(expectedTurn: command.turnID)
            case .cancel: cancel(expectedTurn: command.turnID)
            case .turnOff: turnOff()
            }
        }
    }
    private func publish(updateActivity: Bool = true) {
        if state.phase != .finishing { state.recoveryID = nil }
        if lastLoggedPhase != state.phase {
            lastLoggedPhase = state.phase
            if state.phase == .recording {
                if capture.voiceProcessing { diagnostics?.record(.app, .voiceProcessingEnabled) }
                if !capture.isInterrupting {
                    diagnostics?.record(.app, capture.isDucking ? .duckingEnabled : .duckingUnavailable)
                }
                if capture.echoCancelled { diagnostics?.record(.app, .echoCancellationEnabled) }
            }
            if let event = SessionDiagnostics.Event(rawValue: state.phase.rawValue) {
                let starting = state.phase == .ready || state.phase == .recording
                diagnostics?.record(.app, event, since: starting ? captureRequestedAt : nil)
                if starting { captureRequestedAt = nil }
            }
        }
        state.microphoneAuthorized = microphonePermission()
        state.revision &+= 1; state.updatedAt = Date(); lastPublished = state.updatedAt
        do {
            try store?.publish(state)
        } catch {
            diagnostics?.record(.app, .storageFailure, code: (error as NSError).code)
            // An extension must never act on an unpublishable recording state.
            capture.stop(); transcriber.shutdown(); wantsReady = false; turnPCM.removeAll()
            state.phase = .failed; state.issue = "Shared keyboard connection unavailable"
            syncActivity()
        }
        if updateActivity { syncActivity() }
    }
    private func activityContent() -> ActivityContent<OnAirActivity.ContentState> {
        ActivityContent(state: .init(phase: state.phase.rawValue, label: state.phase.label,
            turnID: state.turnID?.uuidString ?? "", startedAt: state.startedAt),
            staleDate: Date().addingTimeInterval(30))
    }
    private func ensureActivity(required: Bool) throws {
        guard systemIntegration else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            if required { throw ActivitySetupError.disabled }; return
        }
        // Optional presentation must never block microphone startup. iOS can
        // reject new activities while the containing app is in the background.
        guard required || UIApplication.shared.applicationState == .active else { return }
        if activity == nil {
            let current: Activity<OnAirActivity>
            do { current = try Activity.request(attributes: OnAirActivity(sessionID: state.sessionID.uuidString), content: activityContent(), pushType: nil) }
            catch { if required { throw error }; return }
            activity = current
            activityWatcher?.cancel()
            activityWatcher = Task { [weak self] in
                for await status in current.activityStateUpdates {
                    guard !Task.isCancelled else { return }
                    if status == .dismissed || status == .ended {
                        guard let self, self.activity?.id == current.id else { return }
                        self.turnOff(); return
                    }
                }
            }
        }
    }
    private func syncActivity() {
        guard let current = activity else { return }
        lastActivityUpdate = Date()
        let content = activityContent()
        let ends = state.phase == .off || (state.phase == .failed && !capture.running)
        let previous = activityTail
        if ends { activity = nil; activityWatcher?.cancel(); activityWatcher = nil }
        activityTail = Task {
            await previous?.value
            if ends { await current.end(content, dismissalPolicy: .immediate) }
            else { await current.update(content) }
        }
    }
    private func endBackgroundTask() {
        if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask); backgroundTask = .invalid }
    }
}
