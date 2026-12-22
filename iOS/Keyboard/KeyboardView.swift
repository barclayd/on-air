import Combine
import SwiftUI
import OnAirSession

@MainActor
final class KeyboardModel: ObservableObject {
    @Published var state = SessionSnapshot()
    @Published var fullAccess = false
    @Published var result: TranscriptRecord?
    @Published var issue: String?
    @Published var pending = false
    @Published var uncertainDelivery = false
    @Published var inserted = false
    @Published var needsHandoff = false
    var send: (SessionAction) -> Void = { _ in }
    var insert: () -> Void = {}
    var settings: () -> Void = {}
}

/// A voice surface; ordinary typing belongs to the system keyboard.
struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    var reduceMotionOverride: Bool? = nil
    @Environment(\.openURL) private var openURL
    private var active: Bool { [.starting, .recording, .finishing].contains(model.state.phase) }
    private var heading: String {
        if !model.fullAccess { return "Allow Full Access" }
        if model.result != nil { return "Transcript ready" }
        if model.pending { return "Connecting…" }
        return model.state.microphoneAuthorized ? model.state.phase.label : "Open On Air"
    }
    private var explanation: String {
        if !model.fullAccess { return "Enable Allow Full Access for On Air in Keyboard Settings." }
        if model.result != nil {
            return model.uncertainDelivery ? "Check the field before inserting again."
                : "Place the cursor where you want your words."
        }
        if let issue = model.issue ?? model.state.issue { return issue }
        return model.state.microphoneAuthorized ? "Open On Air to reconnect the microphone, then return here."
            : "Check microphone access in On Air Setup, then return here."
    }
    var body: some View {
        VStack(spacing: 0) {
            if model.state.microphoneAuthorized && (active || model.inserted) {
                DictationPanel(phase: model.state.phase, level: model.state.level, startedAt: model.state.startedAt,
                    cancel: { model.send(.cancel) }, finish: { model.send(.finish) }, inserted: model.inserted, reduceMotionOverride: reduceMotionOverride, showsCancel: false,
                    reconnecting: model.state.recoveryID != nil)
            } else if model.fullAccess, model.state.microphoneAuthorized, model.state.phase == .ready,
                      !model.pending, !model.needsHandoff, model.result == nil {
                VStack(spacing: 16) {
                    Text(model.issue ?? model.state.issue ?? "Ready for dictation")
                        .font(.headline).multilineTextAlignment(.center)
                    Button { model.send(.start) } label: {
                        Label(model.state.issue == nil ? "Start recording" : "Record again", systemImage: "mic.fill")
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }.padding(16)
            } else {
                VStack(spacing: 14) {
                    Spacer(minLength: 0)
                    Text(heading).font(.title3.weight(.semibold))
                    if !model.pending {
                        Text(explanation).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        if !model.fullAccess { Button("Open Settings", action: model.settings) }
                        else if model.result != nil {
                            Button(model.uncertainDelivery ? "Insert again if missing" : "Insert transcript", action: model.insert)
                        } else if model.needsHandoff || model.state.phase == .failed {
                            Link("Open On Air", destination: URL(string: "onair://keyboard")!)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(20).frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
        .onChange(of: model.needsHandoff) { _, needed in
            if needed && model.fullAccess && model.state.microphoneAuthorized && model.state.phase == .off {
                openURL(URL(string: "onair://keyboard")!) { accepted in
                    if !accepted && model.issue == nil && model.state.issue == nil { model.issue = "Open On Air to start the microphone, then return here." }
                }
            }
        }
    }
}
