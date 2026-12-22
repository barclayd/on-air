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
    @Published var needsHandoff = false
    var send: (SessionAction) -> Void = { _ in }
    var insert: () -> Void = {}
    var settings: () -> Void = {}
    @Published var typing = false
    var typeKey: (String?) -> Void = { _ in }
}

/// Keep typing available when dictation cannot run.
struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    var reduceMotionOverride: Bool? = nil
    private var active: Bool { [.starting, .recording, .finishing].contains(model.state.phase) }
    private var heading: String {
        if !model.fullAccess { return "Allow Full Access" }
        if model.result != nil { return "Transcript ready" }
        if model.pending { return "Connecting…" }
        return model.state.microphoneAuthorized ? model.state.phase.label : "Open On Air"
    }
    private var explanation: String {
        if !model.fullAccess { return "For dictation, turn on Allow Full Access in Settings → On Air → Keyboards." }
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
            if model.typing {
                LocalKeys(type: model.typeKey) { model.typing = false }
            } else if model.state.microphoneAuthorized && active {
                DictationPanel(phase: model.state.phase, level: model.state.level, startedAt: model.state.startedAt,
                    cancel: { model.send(.cancel) }, finish: { model.send(.finish) }, reduceMotionOverride: reduceMotionOverride, showsCancel: false,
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
                    if model.issue != nil || model.state.issue != nil {
                        Button("Type instead") { model.typing = true }
                    }
                }.padding(16)
            } else {
                VStack(spacing: 14) {
                    Spacer(minLength: 0)
                    Text(heading).font(.title3.weight(.semibold))
                    if !model.pending {
                        Text(explanation).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        if model.result != nil {
                            Button(model.uncertainDelivery ? "Insert again if missing" : "Insert transcript", action: model.insert)
                        } else {
                            HStack(spacing: 22) {
                                if !model.fullAccess { Button("Open Settings", action: model.settings) }
                                Button("Type instead") { model.typing = true }
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(20).frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
    }
}

/// A local fallback. Only the current key layout lives in the extension.
private struct LocalKeys: View {
    let type: (String?) -> Void
    let back: () -> Void
    @State private var numbers = false
    @State private var shift = false

    var body: some View {
        GeometryReader { proxy in
            let unit = max(1, (proxy.size.width - 10 - 9 * 5) / 10)
            VStack(spacing: 6) {
                HStack(spacing: 5) { letters(numbers ? "1234567890" : "qwertyuiop", width: unit) }
                HStack(spacing: 5) { letters(numbers ? "-/:;()£&@" : "asdfghjkl", width: unit) }
                HStack(spacing: 5) {
                    if !numbers {
                        Button { shift.toggle() } label: {
                            Image(systemName: shift ? "shift.fill" : "shift")
                        }.accessibilityLabel("Shift")
                    }
                    letters(numbers ? ".,?!'\"+=" : "zxcvbnm", width: unit)
                    Button { type(nil) } label: { Image(systemName: "delete.left") }
                        .accessibilityLabel("Delete")
                }
                HStack(spacing: 5) {
                    Button(numbers ? "ABC" : "123") { numbers.toggle(); shift = false }
                        .frame(width: unit * 1.8)
                    Button(action: back) { Image(systemName: "mic") }
                        .frame(width: unit * 1.5).accessibilityLabel("Back to dictation")
                    Button("space") { type(" ") }
                    Button("return") { type("\n") }.frame(width: unit * 2.25)
                }
                .font(.subheadline)
            }
            .buttonStyle(LocalKeyStyle())
            .padding(.horizontal, 5).padding(.vertical, 6)
        }
    }

    private func letters(_ row: String, width: CGFloat) -> some View {
        ForEach(Array(row), id: \.self) { item in
            let character = shift ? String(item).uppercased() : String(item)
            Button(character) { type(character); shift = false }.frame(width: width)
        }
    }
}

private struct LocalKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(configuration.isPressed ? 0.25 : 0.1),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}
