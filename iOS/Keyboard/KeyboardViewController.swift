import Combine
import SwiftUI
import UIKit
import OnAirSession

final class KeyboardViewController: UIInputViewController {
    private let model = KeyboardModel()
    private var store: SessionStore?
    private var diagnostics: SessionDiagnostics? { store.map(SessionDiagnostics.init) }
    private var lastLease = Date.distantPast
    private var hosting: UIHostingController<KeyboardView>?
    private var poll: Task<Void, Never>?
    private var visible = false
    private var insertion = InsertionGuard()
    private var inserting = false
    private var loggedUnchangedInput = false
    private var pendingCommand: SessionCommand?
    private var resumeAfter = Date.distantPast
    private var autoListen = true
    private var waitingForMicrophone = false
    private let inputModeButton = UIButton(type: .system)
    private var contentBottom: NSLayoutConstraint?
    private var heightConstraint: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        hasDictationKey = true
        model.send = { [weak self] action in self?.send(action) }
        model.insert = { [weak self] in self?.deliver(explicit: true) }
        model.typeKey = { [weak self] key in
            guard let self, visible, model.typing else { return }
            // Keep manual input entirely between the extension and its host.
            if let key { textDocumentProxy.insertText(key) }
            else { textDocumentProxy.deleteBackward() }
        }
        model.settings = { [weak self] in
            // Public settings route only. Cold activation uses an explicit visit
            // to the containing app; no responder-chain/private launch workaround.
            self?.extensionContext?.open(URL(string: UIApplication.openSettingsURLString)!)
        }
        let hosting = UIHostingController(rootView: KeyboardView(model: model))
        hosting.view.backgroundColor = .clear
        addChild(hosting); view.addSubview(hosting.view); hosting.didMove(toParent: self)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        let contentBottom = hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        self.contentBottom = contentBottom
        // Apple supplies the switcher below the keyboard on current iPhones.
        // Supply its standard input-mode-list control only when UIKit requires it.
        inputModeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        inputModeButton.accessibilityLabel = "Next keyboard"
        inputModeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        inputModeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(inputModeButton)
        NSLayoutConstraint.activate([
            inputModeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            inputModeButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            inputModeButton.widthAnchor.constraint(equalToConstant: 44),
            inputModeButton.heightAnchor.constraint(equalToConstant: 44),
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            contentBottom,
        ])
        self.hosting = hosting
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        autoListen = true; model.needsHandoff = false; model.issue = nil
        resumeAfter = .distantPast
        model.typing = false
        visible = true; model.fullAccess = hasFullAccess
        store = model.fullAccess ? try? SessionStore.appGroup() : nil
        diagnostics?.record(.keyboard, .keyboardShown)
        poll?.cancel()
        poll = Task { [weak self] in
            // Let UIKit attach the host proxy and deliver its initial selection
            // before taking the snapshot. Never ignore a change after capture.
            try? await Task.sleep(for: .milliseconds(30))
            while !Task.isCancelled {
                self?.refresh()
                let recording = self?.model.state.phase == .recording
                try? await Task.sleep(for: .milliseconds(recording ? 50 : 100))
            }
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        inputModeButton.isHidden = !needsInputModeSwitchKey
        contentBottom?.constant = needsInputModeSwitchKey ? -48 : 0
        let height: CGFloat = view.bounds.width > 600 ? 230 : 260
        if heightConstraint == nil {
            heightConstraint = view.heightAnchor.constraint(equalToConstant: height)
            heightConstraint?.priority = .init(999); heightConstraint?.isActive = true
        } else { heightConstraint?.constant = height }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        diagnostics?.record(.keyboard, .keyboardHidden)
        leaveKeyboard()
        visible = false; poll?.cancel(); poll = nil
        pendingCommand = nil; model.pending = false
    }
    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        documentChanged()
    }
    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        documentChanged()
    }
    private func documentID(of proxy: any UITextDocumentProxy) -> UUID? {
        // During textDidChange between two fields, UIKit can return nil from
        // this public nonnull getter. Bridging nil directly to Swift.UUID traps.
        let getter = #selector(getter: UITextDocumentProxy.documentIdentifier)
        guard proxy.responds(to: getter) else { return nil }
        return proxy.perform(getter)?.takeUnretainedValue() as? UUID
    }

    private func context(of proxy: any UITextDocumentProxy) -> InsertionContext? {
        InsertionContext(before: proxy.documentContextBeforeInput, selection: proxy.selectedText,
                         after: proxy.documentContextAfterInput, hasText: proxy.hasText)
    }

    private func documentChanged() {
        guard visible, !inserting, insertion.destinationID != nil else { return }
        let proxy = textDocumentProxy
        let document = documentID(of: proxy)
        let snapshot = document == nil ? nil : context(of: proxy)
        if !insertion.revalidate(documentID: document, context: snapshot) {
            diagnostics?.record(.keyboard, .destinationChanged)
            if model.state.phase == .finishing, let id = insertion.leaseID {
                try? store?.clearKeyboardPresence(destinationID: id)
            }
        } else if !loggedUnchangedInput {
            diagnostics?.record(.keyboard, .inputUnchanged)
            loggedUnchangedInput = true
        }
    }

    private func refresh() {
        guard visible else { return }
        let allowed = hasFullAccess
        if model.fullAccess != allowed {
            model.fullAccess = allowed
            autoListen = allowed
            if !allowed {
                store = nil; model.result = nil; model.state = SessionSnapshot()
                model.issue = nil; model.needsHandoff = false
                pendingCommand = nil; model.pending = false; waitingForMicrophone = false
                insertion.invalidate()
            }
        }
        guard !model.typing else {
            autoListen = false
            return
        }
        guard allowed else { return }
        if store == nil { store = try? SessionStore.appGroup() }
        if let snapshot = store?.snapshot() {
            if snapshot.isLive() || snapshot.phase == .off || snapshot.phase == .failed {
                let oldPhase = model.state.phase
                if snapshot != model.state { model.state = snapshot }
                if model.needsHandoff, snapshot.phase == .ready, snapshot.isLive() {
                    model.needsHandoff = false; model.issue = nil; autoListen = true
                }
                if snapshot.phase == .recording || snapshot.phase == .finishing { autoListen = false; waitingForMicrophone = false }
                if oldPhase != snapshot.phase {
                    UIAccessibility.post(notification: .announcement, argument: snapshot.issue ?? snapshot.phase.label)
                }
                if let pendingCommand, snapshot.acknowledgedCommand == pendingCommand.id {
                    diagnostics?.record(.keyboard, .commandAcknowledged, since: pendingCommand.createdAt)
                    self.pendingCommand = nil; model.pending = false; model.issue = nil
                }
            } else {
                if model.state.phase != .off { insertion.invalidate() }
                model.state = snapshot.keyboardPresentation()
            }
        }
        if let pendingCommand, pendingCommand.expiresAt <= Date() {
            diagnostics?.record(.keyboard, .commandTimeout, since: pendingCommand.createdAt)
            self.pendingCommand = nil; model.pending = false; insertion.invalidate(); autoListen = false
            if pendingCommand.action == .start {
                model.needsHandoff = true
                model.issue = "Return to your app after On Air starts the microphone."
            } else {
                model.issue = "Dictation stopped. Open On Air to reconnect."
            }
        }
        if let destinationID = insertion.leaseID, Date().timeIntervalSince(lastLease) >= 0.20,
           pendingCommand?.action == .start || model.state.phase == .starting || model.state.phase == .recording {
            renewPresence(KeyboardPresence(destinationID: destinationID))
        }
        if let challenge = model.state.recoveryID, model.state.phase == .finishing,
           let destination = insertion.destinationID, destination == model.state.destinationID,
           Date().timeIntervalSince(lastLease) >= 0.20 {
            let proxy = textDocumentProxy
            if let document = documentID(of: proxy),
               insertion.revalidate(documentID: document, context: context(of: proxy)) {
                renewPresence(KeyboardPresence(destinationID: destination, recoveryID: challenge))
            } else {
                insertion.documentChanged()
                try? store?.clearKeyboardPresence(destinationID: destination)
                diagnostics?.record(.keyboard, .destinationChanged)
            }
        }
        let latest = store?.result()
        if latest?.turnID != model.result?.turnID { model.result = latest }
        if let result = model.result {
            let claimed = store?.wasClaimed(result.turnID) == true
            if model.uncertainDelivery != claimed { model.uncertainDelivery = claimed }
            if !claimed, let destination = insertion.destinationID, destination == result.destinationID {
                deliver(explicit: false)
                return
            }
        }
        if !model.pending, model.result == nil, model.state.phase == .failed,
           autoListen || waitingForMicrophone {
            // One handoff for a failed start; never reopen after Done or retry in a loop.
            autoListen = false; waitingForMicrophone = false; model.needsHandoff = true
        }
        if autoListen, !model.state.microphoneAuthorized, !model.pending, model.result == nil {
            autoListen = false; waitingForMicrophone = false; model.needsHandoff = true
        }
        if autoListen, model.state.microphoneAuthorized, !model.pending, model.result == nil,
           model.state.phase == .ready || model.state.phase == .off,
           Date() >= resumeAfter {
            send(.start)
        }
    }
    private func renewPresence(_ presence: KeyboardPresence) {
        do {
            try store?.publishKeyboardPresence(presence)
            lastLease = Date()
        } catch SessionStore.StoreError.busy {
            // Leave lastLease unchanged so the next poll renews immediately.
            diagnostics?.record(.keyboard, .storageBusy)
        } catch { diagnostics?.record(.keyboard, .storageFailure) }
    }

    private func leaveKeyboard() {
        autoListen = false; waitingForMicrophone = false
        if let destinationID = insertion.leaseID {
            try? store?.clearKeyboardPresence(destinationID: destinationID)
        }
        if model.state.destinationID == insertion.leaseID, insertion.leaseID != nil,
           model.state.phase == .recording || model.state.phase == .starting { send(.cancel) }
        insertion.invalidate()
    }
    private func send(_ action: SessionAction) {
        guard pendingCommand?.action != action else { return }
        guard hasFullAccess else { model.issue = "Enable Allow Full Access in Settings for dictation."; return }
        guard let store, let state = store.snapshot(), state.isLive() || (action == .start && state.phase == .off) else {
            model.issue = "Open On Air to prepare your microphone, then return here."; return
        }
        if action == .start, !state.microphoneAuthorized || (state.phase != .ready && state.phase != .off) {
            model.issue = "Open On Air to prepare your microphone, then return here."; return
        }
        var destination: UUID?
        if action == .start {
            let proxy = textDocumentProxy
            loggedUnchangedInput = false
            let document = documentID(of: proxy)
            destination = insertion.capture(documentID: document, context: document == nil ? nil : context(of: proxy))
        }
        if action == .finish || action == .cancel || action == .turnOff { autoListen = false; waitingForMicrophone = false }
        if action == .cancel { resumeAfter = Date().addingTimeInterval(0.3) }
        if action == .cancel || action == .turnOff {
            if let destinationID = insertion.leaseID { try? store.clearKeyboardPresence(destinationID: destinationID) }
            insertion.invalidate()
        }
        let command = SessionCommand(action: action, snapshot: state, destinationID: destination)
        do {
            try store.enqueue(command, renewPresence: destination != nil)
            if destination != nil { lastLease = Date() }
            diagnostics?.record(.keyboard, .commandQueued)
            pendingCommand = command; model.pending = true; model.issue = nil
            if action == .start { autoListen = false; waitingForMicrophone = true }
        } catch {
            diagnostics?.record(.keyboard, .storageFailure)
            if action == .start { insertion.invalidate(); model.needsHandoff = true }
            autoListen = false; model.issue = "Could not contact On Air. Open On Air and try again."
        }
    }
    private func deliver(explicit: Bool) {
        guard visible, hasFullAccess, let store, let result = store.result() else { return }
        if !explicit {
            let proxy = textDocumentProxy
            guard let document = documentID(of: proxy),
                  insertion.revalidate(documentID: document, context: context(of: proxy)),
                  insertion.permits(result, documentID: document, visible: visible) else {
                insertion.documentChanged()
                diagnostics?.record(.keyboard, .destinationChanged)
                return
            }
        }
        do {
            let claimed: TranscriptRecord
            do {
                guard let value = try store.claim(result.turnID, explicit: explicit) else { return }
                claimed = value
            } catch SessionStore.StoreError.busy where !explicit {
                // No claim or insertion happened. Revalidate on the next poll.
                diagnostics?.record(.keyboard, .storageBusy)
                return
            }
            // No async suspension between the destination check, claim and insertion.
            diagnostics?.record(.keyboard, explicit ? .manualInsertion : .insertionRequested)
            inserting = true
            textDocumentProxy.insertText(claimed.text)
            inserting = false
            if let destinationID = insertion.leaseID { try? store.clearKeyboardPresence(destinationID: destinationID) }
            insertion.invalidate()
            try store.consume(claimed.turnID)
            model.result = nil
            autoListen = false; waitingForMicrophone = false
            UIAccessibility.post(notification: .announcement, argument: "Transcript inserted")
            if visible { advanceToNextInputMode() }
        } catch {
            diagnostics?.record(.keyboard, .insertionUncertain)
            inserting = false; insertion.invalidate()
            model.issue = "Delivery needs checking. Use Insert only if the text is missing."
        }
    }
}
