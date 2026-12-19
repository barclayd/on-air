#if ON_AIR_PACKAGES
import OnAirCore
#endif
import Foundation
import Observation

@MainActor @Observable
final class CalibrationModel {
    enum Stage: String { case intro, ready, recording, comparing, review, summary }
    private(set) var stage = Stage.intro
    var focused = false
    private(set) var modes = DictationMode.originalComparison
    private(set) var index = 0
    private(set) var notice: String?
    private(set) var results: [DictationMode: CalibrationResult] = [:]
    private(set) var scores: [DictationMode: CalibrationScore] = [:]
    private(set) var level = 0.0
    var count: Int { CalibrationScript.sentences.count }
    var reference: String { CalibrationScript.sentences[index] }
    var completed: Int { scores.values.first?.attempts ?? 0 }
    var canScore: Bool {
        stage == .review && results.count == modes.count &&
            results.values.allSatisfy { $0.meaning != nil }
    }
    var active: Bool { stage != .intro && stage != .summary }

    private let meter: any MicrophoneMeasuring
    private let makeClient: (DictationMode) -> any Transcribing
    @ObservationIgnored private var clients: [DictationMode: any Transcribing] = [:]
    @ObservationIgnored private var recordingLimit: Task<Void, Never>?
    @ObservationIgnored private var work: [Task<Void, Never>] = []
    @ObservationIgnored private var stream = AudioStreamBuffer()
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var started = 0.0

    init(meter: any MicrophoneMeasuring, makeClient: @escaping (DictationMode) -> any Transcribing) {
        self.meter = meter
        self.makeClient = makeClient
    }

    func start(modes: [DictationMode] = DictationMode.originalComparison) {
        guard stage == .intro else { return }
        reset()
        self.modes = modes
        stage = .ready
        prepareClients()
    }

    private func prepareClients() {
        for mode in modes {
            let client = makeClient(mode)
            clients[mode] = client
            if mode.isLive { client.warm() }
        }
    }

    func begin(authorized: Bool) {
        guard focused, stage == .ready else { return }
        guard authorized else { notice = "Enable microphone access in System Settings first."; return }
        notice = nil
        stage = .recording
        let id = UUID()
        generation = id
        started = ProcessInfo.processInfo.systemUptime
        for (mode, client) in clients where mode.isLive { client.begin() }
        do {
            try meter.start(onLevel: { [weak self] level in
                Task { @MainActor in
                    guard let self, self.generation == id, self.stage == .recording else { return }
                    self.level = level
                }
            }, onInputChanged: { [weak self] in
                Task { @MainActor in
                    guard let self, self.generation == id, self.stage == .recording else { return }
                    self.discard("Audio input changed. Try again.")
                }
            }, onAudio: { [weak self] packet in
                Task { @MainActor in
                    guard let self, self.generation == id, self.stage == .recording else { return }
                    self.stream.receive(packet, send: self.broadcast)
                }
            })
        } catch {
            discard("Microphone unavailable. Check your input and try again.")
            return
        }
        recordingLimit = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self, self.generation == id, self.stage == .recording else { return }
            self.discard("Recording stopped after 30 seconds. Try a shorter take.")
        }
    }

    private func broadcast(_ data: Data) {
        for (mode, client) in clients where mode.isLive { client.append(data) }
    }

    func release(shortcut: Bool) {
        guard stage == .recording else { return }
        let released = ProcessInfo.processInfo.systemUptime
        let pcm = meter.stop()
        stage = .comparing
        guard !shortcut, focused, released - started >= 0.15, pcm.count >= 4_800 else {
            discard("Take discarded. Hold fn while you read the full sentence.")
            return
        }
        recordingLimit?.cancel()
        recordingLimit = nil
        level = 0
        stream.finish(pcm, send: broadcast)
        let id = generation
        for (mode, client) in clients {
            work.append(Task { [weak self] in
                guard !Task.isCancelled else { return }
                let text = try? await (mode.isLive ? client.finish() : client.retry(pcm))
                let elapsed = ProcessInfo.processInfo.systemUptime - released
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.results[mode] = CalibrationResult(text, reference: self.reference, seconds: elapsed)
                if self.results.count == self.modes.count {
                    self.stage = .review
                    self.work.removeAll()
                }
            })
        }
    }

    func judge(_ mode: DictationMode, preserved: Bool) {
        guard stage == .review, let text = results[mode]?.text, !text.isEmpty, text != reference else { return }
        // Identical responses should always receive the same decision.
        for other in modes where results[other]?.text == text {
            results[other]?.meaning = preserved
        }
    }

    func accept() {
        guard canScore else { return }
        for (mode, result) in results {
            scores[mode, default: CalibrationScore()].include(result, reference: reference)
        }
        results.removeAll()
        stage = .ready
        if index == count - 1 { finish() }
        else { index += 1 }
    }

    func discard(_ reason: String? = nil) {
        guard active else { return }
        if stage == .recording { meter.stop() }
        stopWork()
        // A late send or cancellation from a discarded take must never reach the new turn.
        for client in clients.values { client.shutdown() }
        prepareClients()
        stage = .ready
        notice = reason
    }

    func finish() {
        guard completed > 0, stage == .ready else { return }
        shutDown()
        stage = .summary
    }

    func reset() {
        shutDown()
        scores.removeAll()
        notice = nil
        index = 0
        stage = .intro
    }

    private func shutDown() {
        if stage == .recording { meter.stop() }
        stopWork()
        for client in clients.values { client.shutdown() }
        clients.removeAll()
    }

    private func stopWork() {
        generation = UUID()
        recordingLimit?.cancel()
        recordingLimit = nil
        work.forEach { $0.cancel() }
        work.removeAll()
        results.removeAll()
        level = 0
        stream = AudioStreamBuffer()
    }
}

extension CalibrationModel {
    var scoreReport: String {
        let rows = modes.compactMap { mode -> String? in
            guard let score = scores[mode] else { return nil }
            return "\(mode.label) | \(score.preserved)/\(score.attempts) | \(score.exact)/\(score.attempts) | \(score.errorRate) | \(score.median) | \(score.missing)"
        }
        return (["On Air calibration", "Mode | Meaning kept | Exact | Word error | Median wait | Missing"] + rows).joined(separator: "\n")
    }
}
