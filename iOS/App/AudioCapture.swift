import AVFAudio
import Foundation
import OnAirCore

@MainActor
protocol AudioCapturing: AnyObject {
    var mailbox: AudioMailbox { get }
    var running: Bool { get }
    func start(collecting: Bool) throws
    var isDucking: Bool { get }
    var echoCancelled: Bool { get }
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

    static func options(for outputs: [AVAudioSession.Port]) -> AVAudioSession.CategoryOptions {
        var options: AVAudioSession.CategoryOptions = [.mixWithOthers, .allowBluetoothHFP, .allowBluetoothA2DP]
        // playAndRecord can otherwise move speaker playback to the earpiece.
        // Never override a headset or an external output.
        if outputs.allSatisfy({ $0 == .builtInSpeaker || $0 == .builtInReceiver }) {
            options.insert(.defaultToSpeaker)
        }
        return options
    }

    var isDucking: Bool {
        ownsSession && AVAudioSession.sharedInstance().categoryOptions.contains(.duckOthers)
    }
    var echoCancelled: Bool {
        if #available(iOS 18.2, *), ownsSession {
            return AVAudioSession.sharedInstance().isEchoCancelledInputEnabled
        }
        return false
    }
    func setDucking(_ enabled: Bool) throws {
        guard ownsSession else { throw CaptureError.unavailable }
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

    static func configure(_ session: AVAudioSession, collecting: Bool) throws {
        var options = options(for: session.currentRoute.outputs.map(\.portType))
        if collecting { options.insert(.duckOthers) }
        try session.setCategory(.playAndRecord, mode: .default, options: options)
        // The built-in speaker's echo canceller requires default mode. Its
        // availability varies by device, and iOS may decline the preference.
        if #available(iOS 18.2, *), session.isEchoCancelledInputAvailable {
            try? session.setPrefersEchoCancelledInput(true)
        }
    }

    func start(collecting: Bool) throws {
        if running { setCollecting(collecting); return }
        // Release an engine stopped by an interruption before installing a new tap.
        if engine != nil { stop() }
        let session = AVAudioSession.sharedInstance()
        var candidate: AVAudioEngine?
        var installedTap = false
        do {
            try Self.configure(session, collecting: collecting)
            // Keep the playback route's sample rate. Only captured PCM needs 24 kHz.
            try? session.setPreferredIOBufferDuration(0.02)
            try session.setActive(true)
            ownsSession = true
            let engine = AVAudioEngine()
            candidate = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0,
                  let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false),
                  let converter = AVAudioConverter(from: format, to: output) else { throw CaptureError.unavailable }
            let mailbox = mailbox
            mailbox.gate(collecting)
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                block: mailbox.makeTap(converter: converter, output: output))
            installedTap = true
            engine.prepare(); try engine.start(); self.engine = engine
        } catch {
            mailbox.gate(false)
            if installedTap { candidate?.inputNode.removeTap(onBus: 0) }
            candidate?.stop()
            _ = mailbox.take()
            if ownsSession { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
            ownsSession = false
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
