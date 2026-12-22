import Foundation
import Testing
@testable import OnAirSession
@testable import OnAirCore

struct SessionTests {
    private let now = Date(timeIntervalSince1970: 1_000)
    private func temporaryStore() throws -> SessionStore {
        try SessionStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("onair-test-\(UUID())"))
    }
    @Test func retriesRequireFreshKeyboardConfirmationForThisAttemptAndDestination() {
        let destination = UUID(), challenge = UUID()
        let recording = KeyboardPresence(destinationID: destination, now: now)
        #expect(!recording.permitsRetry(destination, recoveryID: challenge, at: now))
        let approved = KeyboardPresence(destinationID: destination, now: now, recoveryID: challenge)
        #expect(approved.permitsRetry(destination, recoveryID: challenge, at: now))
        #expect(!approved.permitsRetry(UUID(), recoveryID: challenge, at: now))
        #expect(!approved.permitsRetry(destination, recoveryID: UUID(), at: now))
        #expect(!approved.permitsRetry(destination, recoveryID: challenge, at: now.addingTimeInterval(0.8)))
    }

    @Test func repeatedSelectionOfAnEmptyComposerAllowsDelivery() {
        let empty = InsertionContext(before: nil, selection: nil, after: "", hasText: false)
        let equivalent = InsertionContext(before: "", selection: "", after: nil, hasText: false)
        #expect(empty != nil && equivalent == empty)
        let document = UUID()
        var guardrail = InsertionGuard()
        let id = guardrail.capture(documentID: document, context: empty)
        let result = TranscriptRecord(turnID: UUID(), destinationID: id, text: "Fixture", now: now)
        for _ in 0..<4 {
            let unchanged = guardrail.revalidate(documentID: document, context: equivalent)
            #expect(unchanged)
        }
        #expect(guardrail.permits(result, documentID: document, visible: true, now: now))
        let replacement = guardrail.revalidate(documentID: UUID(), context: equivalent)
        #expect(!replacement)
        #expect(!guardrail.permits(result, documentID: document, visible: true, now: now))
    }

    @Test func missingDocumentDuringHandoffKeepsCaptureWithoutAutomaticDelivery() {
        let empty = InsertionContext(before: nil, selection: nil, after: nil, hasText: false)
        var target = InsertionGuard()
        let lease = target.capture(documentID: nil, context: empty)
        #expect(target.leaseID == lease && target.destinationID == nil)
        let id = target.capture(documentID: UUID(), context: empty)
        let same = target.revalidate(documentID: nil, context: empty)
        #expect(!same && target.leaseID == id && target.destinationID == nil)
    }

    @Test func editsSelectionAndUnavailableContextRequireManualInsertion() {
        let document = UUID()
        let original = InsertionContext(before: "ab", selection: nil, after: "c", hasText: true)
        let unavailable = InsertionContext(before: nil, selection: nil, after: nil, hasText: true)
        #expect(unavailable == nil)
        for change in [
            InsertionContext(before: "ax", selection: nil, after: "c", hasText: true),
            InsertionContext(before: "a", selection: nil, after: "bc", hasText: true),
            InsertionContext(before: "a", selection: "b", after: "c", hasText: true),
            unavailable
        ] {
            var guardrail = InsertionGuard()
            let id = guardrail.capture(documentID: document, context: original)
            let repeated = guardrail.revalidate(documentID: document, context: original)
            let moved = guardrail.revalidate(documentID: document, context: change)
            let returned = guardrail.revalidate(documentID: document, context: original)
            #expect(repeated && !moved && !returned)
            #expect(guardrail.leaseID == id && guardrail.destinationID == nil)
        }
        var guardrail = InsertionGuard()
        guardrail.capture(documentID: document, context: unavailable)
        let repeated = guardrail.revalidate(documentID: document, context: unavailable)
        #expect(!repeated)
    }

    @Test func selectionChangeProtectsInsertionWithoutEndingCapture() {
        let document = UUID()
        var target = InsertionGuard()
        let destination = target.capture(documentID: document)
        let record = TranscriptRecord(turnID: UUID(), destinationID: destination, text: "Fixture", now: now)
        target.documentChanged()
        #expect(target.leaseID == destination)
        #expect(!target.permits(record, documentID: document, visible: true, now: now))
        target.invalidate()
        #expect(target.leaseID == nil)
        #expect(target.capture(documentID: document) != destination)
        #expect(!target.permits(record, documentID: document, visible: true, now: now))
    }

    @Test func startAndPresenceArriveTogetherAndAnUnrelatedCommandCannotRenew() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let destination = UUID()
        let start = SessionCommand(action: .start, snapshot: SessionSnapshot(), destinationID: destination)
        try store.enqueue(start, renewPresence: true)
        #expect(store.keyboardPresence()?.permits(destination) == true)
        #expect(try store.drain().first?.id == start.id)
        try store.clearKeyboardPresence(destinationID: destination)
        try store.enqueue(SessionCommand(action: .finish, snapshot: SessionSnapshot(), destinationID: destination), renewPresence: true)
        #expect(store.keyboardPresence() == nil)
    }

    @Test func reportIsBoundedRedactedAndSurvivesRelaunch() async throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let log = SessionDiagnostics(store: store)
        let record = TranscriptRecord(turnID: UUID(), destinationID: UUID(), text: "Private test content", now: now)
        try store.save(record)
        for i in 0..<75 { log.record(.keyboard, .commandQueued, now: now.addingTimeInterval(Double(i))) }
        log.record(.app, .startFailed, since: now, code: -50, now: now.addingTimeInterval(1))
        log.record(.app, .hangReceived, duration: 3.25, now: now.addingTimeInterval(2))
        log.record(.app, .crashSignalReceived, code: 6, now: now.addingTimeInterval(3))
        let reopened = SessionDiagnostics(store: try SessionStore(directory: store.directory))
        let report = await reopened.report(now: now.addingTimeInterval(80))
        #expect(report.split(separator: "\n").count == 67)
        #expect(report.contains("startFailed  1000ms  code=-50"))
        #expect(report.contains("hangReceived  3250ms"))
        #expect(report.contains("crashSignalReceived  code=6"))
        #expect(!report.contains(record.text))
        #expect(!report.contains(record.turnID.uuidString))
        #expect(await reopened.report(now: now.addingTimeInterval(90_000)).isEmpty)
        try await reopened.clear()
        #expect(await log.report(now: now.addingTimeInterval(80)).isEmpty)
        #expect(store.result(now: now)?.turnID == record.turnID)
    }
    @Test func keyboardCaptureRequiresFreshMatchingPresence() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let destination = UUID()
        let presence = KeyboardPresence(destinationID: destination, now: now)
        try store.publishKeyboardPresence(presence)
        #expect(store.keyboardPresence()?.permits(destination, at: now) == true)
        #expect(!presence.permits(UUID(), at: now))
        #expect(!presence.permits(destination, at: now.addingTimeInterval(0.8)))
        #expect(!presence.permits(destination, at: now.addingTimeInterval(-2)))
        try store.clearKeyboardPresence(destinationID: UUID())
        #expect(store.keyboardPresence() != nil)
        try store.clearKeyboardPresence(destinationID: destination)
        #expect(store.keyboardPresence() == nil)
    }
    @Test func keyboardSelectionCanStartWithoutEnablingASession() {
        var state = SessionSnapshot(now: now)
        let denied = SessionCommand(action: .start, snapshot: state, now: now)
        #expect(!denied.applies(to: state, at: now))
        state.microphoneAuthorized = true
        let start = SessionCommand(action: .start, snapshot: state, now: now)
        #expect(start.applies(to: state, at: now))
        state.commandGeneration = UUID()
        #expect(!start.applies(to: state, at: now))
    }
    @Test func freshHeartbeatDoesNotProveAudio() {
        var state = SessionSnapshot(now: now)
        state.phase = .recording
        #expect(!state.isLive(at: now))
        state.audioAt = now.addingTimeInterval(-3)
        #expect(!state.isLive(at: now))
        state.audioAt = now
        #expect(state.isLive(at: now))
        #expect(!state.isLive(at: now.addingTimeInterval(3)))
        state.phase = .finishing
        state.updatedAt = now.addingTimeInterval(5)
        #expect(state.isLive(at: now.addingTimeInterval(5)))
    }
    @Test func staleKeyboardStatusPreservesPermissionAndFailure() {
        var state = SessionSnapshot(now: now)
        state.microphoneAuthorized = true
        state.phase = .recording; state.audioAt = now
        let expired = state.keyboardPresentation(at: now.addingTimeInterval(3))
        #expect(expired.microphoneAuthorized)
        #expect(expired.phase == .failed)
        #expect(!expired.canRetry)
        #expect(expired.issue?.contains("reconnect") == true)
        state.phase = .failed; state.issue = "Microphone in use"; state.canRetry = true
        #expect(state.keyboardPresentation(at: now.addingTimeInterval(30)) == state)
        state.phase = .off
        #expect(state.keyboardPresentation(at: now.addingTimeInterval(30)) == state)
        state.microphoneAuthorized = false
        #expect(!state.keyboardPresentation(at: now.addingTimeInterval(30)).microphoneAuthorized)
    }

    @Test func commandsExpireAndCannotCrossSessionsOrTurns() {
        var state = SessionSnapshot(now: now); state.phase = .recording; state.turnID = UUID()
        let finish = SessionCommand(action: .finish, snapshot: state, now: now)
        #expect(finish.applies(to: state, at: now))
        #expect(!finish.applies(to: state, at: now.addingTimeInterval(1)))
        state.turnID = UUID()
        #expect(!finish.applies(to: state, at: now))
        state.sessionID = UUID()
        #expect(!finish.applies(to: state, at: now))
    }
    @Test func cancellationInvalidatesQueuedStartEvenWhenReadyAgain() {
        var state = SessionSnapshot(now: now); state.phase = .ready; state.microphoneAuthorized = true
        let start = SessionCommand(action: .start, snapshot: state, now: now)
        #expect(start.applies(to: state, at: now))
        state.commandGeneration = UUID()
        #expect(!start.applies(to: state, at: now))
    }
    @Test func changedFieldsAndEditsNeverAutoInsert() {
        var guardrail = InsertionGuard(); let field = UUID()
        let destination = guardrail.capture(documentID: field)
        let result = TranscriptRecord(turnID: UUID(), destinationID: destination, text: "Synthetic phrase", now: now)
        #expect(guardrail.permits(result, documentID: field, visible: true, now: now))
        #expect(!guardrail.permits(result, documentID: UUID(), visible: true, now: now))
        #expect(!guardrail.permits(result, documentID: field, visible: false, now: now))
        #expect(!guardrail.permits(result, documentID: field, visible: true, now: now.addingTimeInterval(301)))
        guardrail.invalidate()
        #expect(!guardrail.permits(result, documentID: field, visible: true, now: now))
        let replacement = InsertionGuard()
        #expect(!replacement.permits(result, documentID: field, visible: true, now: now))
    }
    @Test func cancellationDrainsBeforeFinishAndOldCommandsDisappear() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        var state = SessionSnapshot(now: now); state.phase = .recording; state.turnID = UUID()
        let finish = SessionCommand(action: .finish, snapshot: state, now: now)
        let cancel = SessionCommand(action: .cancel, snapshot: state, now: now)
        let expired = SessionCommand(action: .start, snapshot: state, now: now.addingTimeInterval(-1))
        try store.enqueue(finish); try store.enqueue(cancel); try store.enqueue(expired)
        let commands = try store.drain(now: now)
        #expect(commands.map(\.action) == [.cancel, .finish])
        #expect(try store.drain(now: now).isEmpty)
    }
    @Test func oneUseClaimSurvivesExtensionRestart() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let result = TranscriptRecord(turnID: UUID(), destinationID: UUID(), text: "Synthetic phrase", now: now)
        try store.save(result)
        #expect(try store.claim(result.turnID, now: now)?.text == result.text)
        let replacement = try SessionStore(directory: store.directory)
        #expect(try replacement.claim(result.turnID, now: now) == nil)
        #expect(replacement.wasClaimed(result.turnID))
        #expect(try replacement.claim(result.turnID, explicit: true, now: now)?.turnID == result.turnID)
        try replacement.consume(result.turnID)
        #expect(store.result(now: now) == nil)
    }
    @Test func expiryIsEnforcedBeforePhysicalDeletion() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let result = TranscriptRecord(turnID: UUID(), destinationID: nil, text: "Synthetic phrase", now: now)
        try store.save(result)
        #expect(store.result(now: now) != nil)
        #expect(store.result(now: now.addingTimeInterval(300)) == nil)
        #expect(try store.claim(result.turnID, explicit: true, now: now.addingTimeInterval(300)) == nil)
        try store.purge(now: now.addingTimeInterval(301))
        #expect(!FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("result.json").path))
    }
    @Test func malformedOversizedAndFutureStateAreRejected() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let file = store.directory.appendingPathComponent("state.json")
        try Data("{malformed".utf8).write(to: file)
        #expect(store.snapshot() == nil)
        try Data(repeating: 0, count: 65_537).write(to: file)
        #expect(store.snapshot() == nil)
        var state = SessionSnapshot(now: now.addingTimeInterval(30)); state.phase = .ready; state.audioAt = now
        try store.publish(state)
        #expect(store.snapshot()?.isLive(at: now) == false)
    }
    @Test func resultBoundsAndQueueBoundsAreEnforced() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let oversized = TranscriptRecord(turnID: UUID(), destinationID: nil, text: String(repeating: "a", count: 70_000))
        #expect(throws: (any Error).self) { try store.save(oversized) }
        let state = SessionSnapshot(now: now)
        for _ in 0..<64 { try store.enqueue(SessionCommand(action: .cancel, snapshot: state, now: now)) }
        #expect(throws: (any Error).self) { try store.enqueue(SessionCommand(action: .cancel, snapshot: state, now: now)) }
    }
    @Test func concurrentClaimsHaveOneWinner() async throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        let result = TranscriptRecord(turnID: UUID(), destinationID: nil, text: "Synthetic phrase")
        try store.save(result)
        let wins = await withTaskGroup(of: Int.self) { group in
            for _ in 0..<16 {
                group.addTask {
                    let contender = try? SessionStore(directory: store.directory)
                    for _ in 0..<20 {
                        do { return try contender?.claim(result.turnID) == nil ? 0 : 1 }
                        catch { try? await Task.sleep(for: .milliseconds(5)) }
                    }
                    return 0
                }
            }
            var count = 0; for await value in group { count += value }; return count
        }
        #expect(wins == 1)
    }
    @Test func transportDoesNotExposeTranscriptInSnapshot() throws {
        let store = try temporaryStore(); defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.publish(SessionSnapshot(now: now))
        try store.save(TranscriptRecord(turnID: UUID(), destinationID: nil, text: "PRIVATE_SYNTHETIC_MARKER", now: now))
        let data = try Data(contentsOf: store.directory.appendingPathComponent("state.json"))
        #expect(!String(decoding: data, as: UTF8.self).contains("PRIVATE_SYNTHETIC_MARKER"))
        let values = try store.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }
    @Test func pcmWAVAndVersionFormattingRemainPortable() {
        let pcm = Data([0, 0, 255, 127, 0, 128])
        let wav = FileTranscription.wav(pcm)
        #expect(wav.count == 44 + pcm.count)
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(Array(wav[24..<28]) == [192, 93, 0, 0])
        #expect(wav.suffix(pcm.count) == pcm)
        #expect(VersionNumberFormatter.format("version one dot two dot three") == "version 1.2.3")
    }
}
