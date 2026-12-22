import SwiftUI
import OnAirSession

struct PhoneHome: View {
    @ObservedObject var coordinator: SessionCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var showSetup = false
    @State private var hasKey = false
    @State private var celebrate = false

    private enum Screen { case onboarding, completion, home }
    private var screen: Screen {
        guard hasKey && coordinator.microphoneGranted else { return .onboarding }
        return celebrate ? .completion : .home
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AirStyle.background.ignoresSafeArea()
                switch screen {
                case .onboarding:
                    PhoneOnboarding(coordinator: coordinator, hasKey: hasKey) {
                        celebrate = true
                        refreshKey()
                    }
                case .completion:
                    ReadyAnimation() { celebrate = false }
                case .home:
                    DictationHome(coordinator: coordinator)
                }
            }
            .animation(reducedMotion ? nil : .easeInOut(duration: 0.32), value: celebrate)
            .toolbar {
                if screen != .completion {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Setup", systemImage: "slider.horizontal.3") { showSetup = true }
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSetup, onDismiss: refreshKey) {
                PhoneSetup(coordinator: coordinator)
            }
            .onAppear { coordinator.refreshMicrophonePermission(); refreshKey() }
            .onChange(of: coordinator.microphoneGranted) { _, granted in
                if granted { refreshKey() } else { celebrate = false }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { coordinator.refreshMicrophonePermission(); refreshKey() }
            }
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(AirStyle.text)
        .tint(AirStyle.text)
    }

    private func refreshKey() {
        hasKey = (try? IPhoneKeychain.load()) != nil
        if hasKey, coordinator.microphoneGranted, !showSetup {
            Task { await coordinator.activateReady() }
        }
    }
}

private struct DictationHome: View {
    @ObservedObject var coordinator: SessionCoordinator
    @State private var practice = ""
    @State private var guide = false
    @FocusState private var practiceFocused: Bool
    private var active: Bool { [.starting, .recording, .finishing].contains(coordinator.state.phase) }

    var body: some View {
        AirPage {
            VStack(spacing: 24) {
                Spacer(minLength: 4)
                if active && coordinator.state.destinationID == nil && !practiceFocused {
                    DictationPanel(phase: coordinator.state.phase, level: coordinator.state.level,
                        startedAt: coordinator.state.startedAt, cancel: { coordinator.cancel() },
                        finish: { coordinator.finish() }, reconnecting: coordinator.state.recoveryID != nil)
                        .frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 22))
                } else {
                    VStack(spacing: 12) {
                        AirBrand()
                        Text(coordinator.state.phase.label).foregroundStyle(AirStyle.secondary)
                    }
                }
                if let result = coordinator.transcript {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(result.text).textSelection(.enabled).privacySensitive()
                        Button("Copy transcript", systemImage: "doc.on.doc") { coordinator.copyTranscript() }
                            .foregroundStyle(AirStyle.coral)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18).airCard()
                }
                if let issue = coordinator.state.issue {
                    Text(issue).foregroundStyle(AirStyle.secondary).multilineTextAlignment(.center)
                    if !practiceFocused && !active {
                        if coordinator.state.phase == .ready || (coordinator.state.phase == .failed &&
                            coordinator.state.turnID != nil && coordinator.state.destinationID == nil) {
                            Button("Record again") { Task { await coordinator.startDictation() } }
                                .buttonStyle(AirButtonStyle())
                        } else {
                            reconnect
                        }
                    }
                } else if coordinator.state.phase == .off {
                    reconnect
                }
                if !active || practiceFocused || coordinator.state.destinationID != nil {
                    VStack(spacing: 18) {
                        if !practiceFocused {
                            GlobeKey()
                            Text("Hold the globe key and choose **On Air**.")
                                .multilineTextAlignment(.center).font(.subheadline)
                        }
                        TextField("Try dictation here", text: $practice, axis: .vertical)
                            .lineLimit(2...6).focused($practiceFocused).accessibilityIdentifier("practiceField")
                            .privacySensitive()
                            .padding(16).airCard().tint(AirStyle.coral)
                    }
                    if !practiceFocused {
                        Button("Keyboard setup") { guide = true }
                            .font(.subheadline.weight(.medium)).foregroundStyle(AirStyle.secondary)
                            .frame(minHeight: 44)
                    }
                }
                Spacer(minLength: 4)
                if !practiceFocused && coordinator.state.phase == .ready {
                    Text("The microphone stays ready for your keyboard. Idle audio is discarded.")
                        .airCaption().multilineTextAlignment(.center)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if practiceFocused && !active {
                        Spacer()
                        Button("Done") { practiceFocused = false }
                    }
                }
            }
        }
        .sheet(isPresented: $guide) { KeyboardGuide() }
    }

    private var reconnect: some View {
        Button("Reconnect microphone") { Task { await coordinator.activateReady() } }
            .buttonStyle(AirButtonStyle())
    }
}
