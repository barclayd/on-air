import AppKit
import SwiftUI

@main
struct OnAirApp: App {
    @NSApplicationDelegateAdaptor(OnAirDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            OnAirMenu(controller: delegate.controller, onboarding: delegate.onboarding.model,
                      openSetup: delegate.showSetup, openCalibration: delegate.showCalibration)
        } label: {
            Image(systemName: delegate.controller.isListening ? "record.circle.fill" : delegate.controller.isTranscribing ? "ellipsis" : "waveform")
                .symbolRenderingMode(.monochrome)
                .accessibilityLabel("On Air — \(delegate.controller.statusText)")
        }
        Settings {
            SettingsView(model: delegate.settings, updates: delegate.updates, controller: delegate.controller)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(delegate.updates.buttonTitle, action: delegate.updates.check)
                    .disabled(!delegate.updates.canCheck)
            }
        }
    }
}

private struct OnAirMenu: View {
    let controller: PrototypeController
    let onboarding: OnboardingModel
    let openSetup: () -> Void
    let openCalibration: () -> Void
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        Text(controller.statusText)
        if controller.pendingTranscript != nil {
            Button("Copy transcript") { controller.copyTranscript() }
        }
        if controller.canRetry {
            Button("Retry transcription") { controller.retryTranscription() }
        }
        Divider()
        if !onboarding.completed {
            Button("Set up On Air…", action: openSetup)
        }
        Button("Settings…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",")
        if onboarding.completed {
            Button("Calibrate Dictation…", action: openCalibration)
                .disabled(controller.isVisible)
        }
        Divider()
        Button("Quit On Air") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

@MainActor
final class OnAirDelegate: NSObject, NSApplicationDelegate {
    #if E2E_TESTING
    private let bridge = EndToEndBridge()
    lazy var controller = bridge.makeController()
    lazy var settings = bridge.makeSettings(controller: controller)
    lazy var onboarding = bridge.makeOnboarding(settings: settings, controller: controller)
    lazy var updates = bridge.makeUpdates(controller: controller)
    #else
    let controller = PrototypeController()
    lazy var settings = SettingsModel(glow: controller.glow, didChange: { [weak self] in self?.controller.settingsDidChange() })
    lazy var onboarding = OnboardingWindowController(model: OnboardingModel(settings: settings), controller: controller)
    lazy var updates = UpdateModel(driver: SparkleUpdateDriver(), dictationIsBusy: { [weak self] in
        guard let self else { return false }
        return controller.calibration.active || controller.isVisible || controller.canRetry || controller.pendingTranscriptCount > 0
    })
    #endif

    lazy var calibrationWindow = CalibrationWindow(controller: controller)
    func showCalibration() { calibrationWindow.present() }
    func showSetup() { onboarding.present() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        updates.start()
        #if E2E_TESTING
        _ = onboarding
        bridge.start(controller: controller, calibrationWindow: calibrationWindow)
        if bridge.shouldShowOnboarding { showSetup() }
        #else
        controller.start()
        if onboarding.model.shouldPresentOnLaunch { showSetup() }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        onboarding.model.disappear()
        controller.stop()
        #if E2E_TESTING
        bridge.didStop(controller: controller)
        #endif
    }
}
