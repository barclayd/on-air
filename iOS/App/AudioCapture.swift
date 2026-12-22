import AVFAudio
import Foundation
import OnAirCore

enum PlaybackPreference: String {
    case pause, lowerVolume
    static let key = "dictation.playback"

    static func load(_ defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .pause
    }
}

@MainActor
protocol AudioCapturing: AnyObject {
    var mailbox: AudioMailbox { get }
    var running: Bool { get }
    func start(collecting: Bool) throws
    var isDucking: Bool { get }
    var echoCancelled: Bool { get }
    var voiceProcessing: Bool { get }
    var primaryAudioPlaying: Bool { get }
    var isInterrupting: Bool { get }
    func requestPause() throws
    func setDucking(_ enabled: Bool) throws
    func stop()
}

extension AudioCapturing {
    // The keyboard keeps its engine running between turns. Lower other
    // audio before opening the gate and close the gate before restoring it.
    func setCollecting(_ collecting: Bool) {
        if !collecting { mailbox.gate(false) }
        guard running else { return }
        do {
            try setDucking(collecting)
        } catch {
            // Recording can continue if ducking is unavailable. If playback can't be
            // restored, release the session and finish with the captured PCM.
            if !collecting { stop(); return }
        }
        if collecting { mailbox.gate(true) }
    }
}

@MainActor
final class AudioCapture: AudioCapturing {
    let mailbox = AudioMailbox()
    private var engine: AVAudioEngine?
    private var ownsSession = false
    var running: Bool { engine?.isRunning == true }
    var primaryAudioPlaying: Bool { AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint }
    var isInterrupting: Bool {
        ownsSession && !AVAudioSession.sharedInstance().categoryOptions.contains(.mixWithOthers)
    }

    static func configurePause(on session: AVAudioSession) throws {
        // Both ducking and spoken-audio interruption imply mixing. Keep the
        // current route and voice processing mode when requesting exclusivity.
        var options = session.categoryOptions
        options.subtract([.duckOthers, .interruptSpokenAudioAndMixWithOthers, .mixWithOthers])
        try session.setCategory(.playAndRecord, mode: session.mode, options: options)
        guard !session.categoryOptions.contains(.mixWithOthers) else { throw CaptureError.unavailable }
    }

    func requestPause() throws {
        guard ownsSession, running else { throw CaptureError.unavailable }
        let session = AVAudioSession.sharedInstance()
        try Self.configurePause(on: session)
        try session.setActive(true)
        guard isInterrupting, running else { throw CaptureError.unavailable }
        // Mixable sounds can continue even when the main player pauses.
        if let input = engine?.inputNode, input.isVoiceProcessingEnabled {
            try? Self.setVoiceDucking(true, on: input)
        }
    }

    static func options(for outputs: [AVAudioSession.Port]) -> AVAudioSession.CategoryOptions {
        var options: AVAudioSession.CategoryOptions = [.mixWithOthers, .allowBluetoothHFP, .allowBluetoothA2DP]
        // playAndRecord can otherwise move speaker playback to the earpiece.
        // Never override a headset or an external output.
        if outputs.allSatisfy({ $0 == .builtInSpeaker || $0 == .builtInReceiver }) {
            options.insert(.defaultToSpeaker)
        }
        return options
    }

    static func voiceDucking(_ enabled: Bool) -> AVAudioVoiceProcessingOtherAudioDuckingConfiguration {
        // Apply a steady level for the entire recording, including speech pauses.
        .init(enableAdvancedDucking: false, duckingLevel: enabled ? .max : .min)
    }

    static func usesSpeaker(inputs: [AVAudioSession.Port], outputs: [AVAudioSession.Port]) -> Bool {
        inputs == [.builtInMic] && outputs == [.builtInSpeaker]
    }

    private static func setVoiceDucking(_ enabled: Bool, on input: AVAudioInputNode) throws {
        let config = voiceDucking(enabled)
        input.voiceProcessingOtherAudioDuckingConfiguration = config
        let actual = input.voiceProcessingOtherAudioDuckingConfiguration
        guard !actual.enableAdvancedDucking.boolValue, actual.duckingLevel == config.duckingLevel else {
            throw CaptureError.unavailable
        }
    }

    var voiceProcessing: Bool { engine?.inputNode.isVoiceProcessingEnabled == true }
    var isDucking: Bool {
        if let input = engine?.inputNode, input.isVoiceProcessingEnabled {
            return input.voiceProcessingOtherAudioDuckingConfiguration.duckingLevel == .max
        }
        return ownsSession && AVAudioSession.sharedInstance().categoryOptions.contains(.duckOthers)
    }
    var echoCancelled: Bool {
        if voiceProcessing { return true }
        if #available(iOS 18.2, *), ownsSession {
            return AVAudioSession.sharedInstance().isEchoCancelledInputEnabled
        }
        return false
    }
    func setDucking(_ enabled: Bool) throws {
        guard ownsSession else { throw CaptureError.unavailable }
        if let input = engine?.inputNode, input.isVoiceProcessingEnabled {
            try Self.setVoiceDucking(enabled, on: input)
            return
        }
        try Self.setDucking(enabled, on: .sharedInstance())
    }

    static func setDucking(_ enabled: Bool, on session: AVAudioSession) throws {
        var options = session.categoryOptions
        guard options.contains(.duckOthers) != enabled else { return }
        if enabled { options.insert(.duckOthers) }
        else { options.remove(.duckOthers) }
        // Preserve the active route and mixing when the temporary request ends.
        options.insert(.mixWithOthers)
        try session.setCategory(.playAndRecord, mode: .default, options: options)
        guard session.categoryOptions.contains(.duckOthers) == enabled else { throw CaptureError.unavailable }
    }

    static func configure(_ session: AVAudioSession, collecting: Bool, voiceProcessing: Bool = false) throws {
        var options = options(for: session.currentRoute.outputs.map(\.portType))
        if !voiceProcessing, collecting { options.insert(.duckOthers) }
        try session.setCategory(.playAndRecord, mode: .default, options: options)
        // Voice processing has its own echo canceller. Keep the session-based
        // preference for routes where we use the ordinary input node.
        if #available(iOS 18.2, *), !voiceProcessing, session.isEchoCancelledInputAvailable {
            try? session.setPrefersEchoCancelledInput(true)
        }
    }

    func start(collecting: Bool) throws {
        if running { setCollecting(collecting); return }
        // Release an engine stopped by an interruption before installing a new tap.
        if engine != nil { stop() }
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        try startEngine(collecting: collecting, voiceProcessing: Self.options(for: outputs).contains(.defaultToSpeaker))
    }

    private func startEngine(collecting: Bool, voiceProcessing: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        var candidate: AVAudioEngine?
        var installedTap = false
        do {
            try Self.configure(session, collecting: collecting, voiceProcessing: voiceProcessing)
            // Keep the playback route's sample rate. Only captured PCM needs 24 kHz.
            try? session.setPreferredIOBufferDuration(0.02)
            try session.setActive(true)
            ownsSession = true
            let engine = AVAudioEngine()
            candidate = engine
            let input = engine.inputNode
            if voiceProcessing {
                let route = session.currentRoute
                guard Self.usesSpeaker(inputs: route.inputs.map(\.portType), outputs: route.outputs.map(\.portType)) else {
                    throw CaptureError.unavailable
                }
                // Configure once while stopped, before querying formats or
                // installing the tap. Only the ducking level changes per turn.
                try input.setVoiceProcessingEnabled(true)
                input.voiceProcessingOtherAudioDuckingConfiguration = Self.voiceDucking(collecting)
            }
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0,
                  let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false),
                  let converter = AVAudioConverter(from: format, to: output) else { throw CaptureError.unavailable }
            let mailbox = mailbox
            mailbox.gate(collecting)
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                block: mailbox.makeTap(converter: converter, output: output))
            installedTap = true
            engine.prepare(); try engine.start()
            if voiceProcessing {
                guard input.isVoiceProcessingEnabled, session.categoryOptions.contains(.mixWithOthers) else {
                    throw CaptureError.unavailable
                }
                try Self.setVoiceDucking(collecting, on: input)
            }
            self.engine = engine
        } catch {
            mailbox.gate(false)
            if installedTap { candidate?.inputNode.removeTap(onBus: 0) }
            candidate?.stop()
            if candidate?.inputNode.isVoiceProcessingEnabled == true {
                try? candidate?.inputNode.setVoiceProcessingEnabled(false)
            }
            _ = mailbox.take()
            if ownsSession { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
            ownsSession = false
            if voiceProcessing, candidate != nil {
                // One clean fallback for an unsupported route or engine. Never
                // repeat a failed permission check or audio session activation.
                candidate = nil
                try startEngine(collecting: collecting, voiceProcessing: false)
                return
            }
            throw error
        }
    }
    func stop() {
        mailbox.gate(false)
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil
        _ = mailbox.take()
        if ownsSession { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        ownsSession = false
    }
    enum CaptureError: Error { case unavailable }
}
