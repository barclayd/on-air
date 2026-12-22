import Foundation

/// Only fixed event names and numbers cross the diagnostic boundary. No command,
/// document or session IDs, free-form errors, credentials, field text or audio.
public struct SessionDiagnostics: Sendable {
    public enum Source: String, Sendable, Codable, CaseIterable { case app, keyboard }
    public enum Event: String, Sendable, Codable {
        case launched, permissionRequested, permissionAllowed, permissionDenied, permissionUndecided
        case keyboardShown, keyboardHidden, handoff, commandQueued, commandAcknowledged, commandReceived, commandTimeout
        case inputUnchanged, destinationChanged, startFailed, engineStopped, audioTimeout, audioOverflow
        case duckingEnabled, duckingUnavailable, duckingEnded, echoCancellationEnabled, voiceProcessingEnabled
        case mediaPauseRequested, mediaPauseUnavailable, mediaResumeRequested, readyRestartFailed
        case leaseLost, interruption, routeChanged, locked, storageFailure
        case starting, ready, recording, finishing, failed, off, retry, cancelled
        case retryWaiting, retrySent, retryStopped, storageBusy
        case transcriptionFailed, resultSaved, manualInsertion, insertionRequested, insertionUncertain
        case crashSignalReceived, hangReceived
    }
    private struct Entry: Codable {
        let at: Date
        let source: Source
        let event: Event
        let milliseconds: Int?
        let code: Int?
    }
    private let directory: URL
    private static let queue = DispatchQueue(label: "com.danbarclay.onair.diagnostics", qos: .utility)
    private static let limit = 64
    private static let lifetime: TimeInterval = 86_400

    public init(store: SessionStore) { directory = store.directory }
    private func file(_ source: Source) -> URL {
        directory.appendingPathComponent("events-\(source.rawValue).json")
    }
    private func recent(_ source: Source, now: Date) -> [Entry] {
        let url = file(source)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 32_768,
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.filter { $0.source == source && (0...Self.lifetime).contains(now.timeIntervalSince($0.at)) }
    }

    // Separate files for the two processes. Never wait for the session lock or
    // do diagnostic I/O on the main actor or audio callback.
    public func record(_ source: Source, _ event: Event, since: Date? = nil, code: Int? = nil,
                       duration: TimeInterval? = nil, now: Date = Date()) {
        let seconds = duration ?? since.map { now.timeIntervalSince($0) }
        let ms = seconds.map { Int(min(86_400, max(0, $0)) * 1_000) }
        Self.queue.async {
            var entries = recent(source, now: now)
            entries.append(Entry(at: now, source: source, event: event, milliseconds: ms, code: code))
            guard let bytes = try? JSONEncoder().encode(entries.suffix(Self.limit)) else { return }
            #if os(iOS)
            try? bytes.write(to: file(source), options: [.atomic, .completeFileProtection])
            #else
            try? bytes.write(to: file(source), options: .atomic)
            #endif
        }
    }

    public func report(now: Date = Date()) async -> String {
        await withCheckedContinuation { continuation in
            Self.queue.async {
                let entries = Source.allCases.flatMap { recent($0, now: now) }.sorted { $0.at < $1.at }
                let start = entries.first?.at ?? now
                let rows = entries.map { entry in
                    let offset = Int(entry.at.timeIntervalSince(start) * 1_000)
                    var row = "+\(offset)ms  \(entry.source.rawValue)  \(entry.event.rawValue)"
                    if let ms = entry.milliseconds { row += "  \(ms)ms" }
                    if let code = entry.code { row += "  code=\(code)" }
                    return row
                }
                continuation.resume(returning: rows.joined(separator: "\n"))
            }
        }
    }

    public func clear() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.queue.async {
                do {
                    for source in Source.allCases where FileManager.default.fileExists(atPath: file(source).path) {
                        try FileManager.default.removeItem(at: file(source))
                    }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}
