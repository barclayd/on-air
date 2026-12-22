import SwiftUI
import MetricKit
import OnAirSession

@main
struct OnAirPhoneApp: App {
    @StateObject private var coordinator = SessionCoordinator.shared
    private let subscriber = DiagnosticSubscriber(log: SessionCoordinator.shared.diagnostics)
    var body: some Scene {
        WindowGroup {
            PhoneHome(coordinator: coordinator)
                .onOpenURL { url in
                    guard url.scheme == "onair", url.host == "keyboard" else { return }
                    // A keyboard handoff isn't consent to request the microphone.
                    // Only the explicit setup button may show Apple's prompt.
                    coordinator.diagnostics?.record(.app, .handoff)
                    coordinator.refreshMicrophonePermission()
                    if coordinator.microphoneGranted { Task { await coordinator.activateReady() } }
                }
        }
    }
}

/// Store only numeric signals and durations delivered by iOS. These events
/// mark receipt, which can be later than the incident. Never export payloads.
private final class DiagnosticSubscriber: NSObject, MXMetricManagerSubscriber {
    private let log: SessionDiagnostics?
    init(log: SessionDiagnostics?) {
        self.log = log
        super.init()
        MXMetricManager.shared.add(self)
    }
    deinit { MXMetricManager.shared.remove(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                log?.record(.app, .crashSignalReceived, code: crash.signal?.intValue)
            }
            for hang in payload.hangDiagnostics ?? [] {
                log?.record(.app, .hangReceived, duration: hang.hangDuration.converted(to: .seconds).value)
            }
        }
    }
}
