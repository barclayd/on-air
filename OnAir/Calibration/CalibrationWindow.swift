#if ON_AIR_PACKAGES
import OnAirCore
#endif
import AppKit
import SwiftUI

@MainActor
final class CalibrationWindow: NSWindowController, NSWindowDelegate {
    private let controller: PrototypeController

    init(controller: PrototypeController) {
        self.controller = controller
        super.init(window: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func present() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 544),
                                 styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.title = "Calibrate Dictation"
            panel.identifier = NSUserInterfaceItemIdentifier("on-air.calibration")
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.minSize = NSSize(width: 660, height: 480)
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.delegate = self
            let view = NSHostingView(rootView: CalibrationView(controller: controller, close: { [weak self] in
                self?.close()
            }))
            view.sizingOptions = []
            panel.contentView = view
            panel.center()
            window = panel
        }
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidBecomeKey(_ notification: Notification) { controller.calibration.focused = true }
    func windowDidResignKey(_ notification: Notification) {
        controller.calibration.focused = false
        if controller.calibration.stage == .recording {
            controller.calibration.discard("Recording stopped when you left this window. Try again.")
        }
    }
    func windowWillClose(_ notification: Notification) {
        controller.calibration.focused = false
        controller.calibration.reset()
        AppWindowLifecycle.didClose(window)
    }
}

private struct CalibrationView: View {
    let controller: PrototypeController
    let close: () -> Void
    private var model: CalibrationModel { controller.calibration }
    private let coral = Color(red: 1, green: 0.36, blue: 0.29)
    @State private var copied = false
    @State private var compareModels = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch model.stage {
                    case .intro: intro
                    case .summary: summary
                    default: sample
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
            Divider()
            HStack(spacing: 12) { actions }
                .controlSize(.large).padding(.horizontal, 28).padding(.vertical, 16)
        }
        .background(Color(red: 29/255, green: 28/255, blue: 27/255))
        .preferredColorScheme(.dark)
        .onChange(of: model.stage) { copied = false }
    }

    private var intro: some View {
        Group {
            Label("Find the best fit for your voice", systemImage: "waveform")
                .font(.system(size: 24, weight: .semibold)).foregroundStyle(.primary)
                .labelStyle(TitleIconStyle(tint: coral))
            Picker("Compare", selection: $compareModels) {
                Text("Live delays + GPT Transcribe").tag(false)
                Text("All three models").tag(true)
            }.pickerStyle(.segmented)
            detail("keyboard", "Read up to \(model.count) sentences at your usual pace",
                   "Hold fn for each sentence. You can finish after the first comparison.")
            detail("waveform.badge.plus", compareModels
                   ? controller.modelComparison.map(\.label).joined(separator: "  /  ")
                   : "Live at low, medium and high delay, plus GPT Transcribe",
                   "OpenAI receives your audio and Dictation notes in \(compareModels ? 3 : 4) paid requests per take, including retakes.")
            detail("checkmark.bubble", "Check whether each transcript keeps your meaning",
                   "Compare word errors and wait times. Nothing is pasted. Audio and results stay in memory on this Mac until you close this window.")
            Divider()
            preference
        }
    }

    private func detail(_ symbol: String, _ title: String, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).frame(width: 24).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var preference: some View {
        DictationModelControls(controller: controller)
            .help("Changes apply to your next everyday dictation.")
    }

    private var sample: some View {
        Group {
            HStack {
                Text("Sentence \(model.index + 1) of \(model.count)").font(.headline)
                Spacer()
                Text("\(model.completed) scored").foregroundStyle(.secondary)
            }
            ProgressView(value: Double(model.completed), total: Double(model.count)).tint(coral)
            Text(model.reference)
                .font(.system(size: model.stage == .review ? 19 : 28, weight: .medium, design: .rounded))
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            switch model.stage {
            case .review:
                review
            case .comparing:
                HStack { ProgressView().controlSize(.small); Text("Comparing results…") }
            case .recording:
                Label("Recording · Release fn when you finish", systemImage: "record.circle.fill")
                    .foregroundStyle(coral).font(.headline)
                ProgressView(value: min(1, max(0, model.level))).tint(coral).accessibilityLabel("Mic level")
            default:
                if let notice = model.notice { Text(notice).foregroundStyle(.orange) }
                Label("Hold fn and read aloud, then release.", systemImage: "globe").font(.headline)
                Text("Keep this window active. Each take sends the same audio to OpenAI \(model.modes.count) times. Recording stops after 30 seconds.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Did each transcript keep your meaning?").font(.headline)
            ForEach(model.modes) { mode in
                if let result = model.results[mode] {
                    Divider()
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mode.label).font(.callout.weight(.medium))
                            Text(String(format: "%.2f s", result.seconds)).monospacedDigit().foregroundStyle(.secondary)
                        }.frame(width: 104, alignment: .leading)
                        if result.text.isEmpty {
                            Text("No transcript").foregroundStyle(.orange)
                        } else if result.text == model.reference {
                            Label("Exact match", systemImage: "checkmark.circle.fill").foregroundStyle(.mint)
                        } else {
                            Text(verbatim: result.text).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            HStack(spacing: 6) {
                                ForEach([true, false], id: \.self) { kept in
                                    Button {
                                        model.judge(mode, preserved: kept)
                                    } label: {
                                        HStack(spacing: 4) {
                                            if result.meaning == kept { Image(systemName: "checkmark") }
                                            Text(kept ? "Yes" : "No")
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(result.meaning == kept ? (kept ? .teal : coral) : nil)
                                    .accessibilityLabel("\(mode.label) \(kept ? "kept" : "changed") the meaning")
                                    .accessibilityValue(result.meaning == kept ? "Selected" : "")
                                }
                            }.fixedSize()
                        }
                    }
                }
            }
            if model.results.values.contains(where: { $0.text.isEmpty }) {
                Text("Check your connection, API key and credit. You can retake this sentence or count missing responses as failures.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var summary: some View {
        Group {
            Text("Your results").font(.title.bold())
            Text("Compare meaning first. If two modes are close, look for fewer errors and a shorter wait.")
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 13) {
                GridRow {
                    Group {
                        Text("Mode"); Text("Meaning"); Text("Exact"); Text("Word error"); Text("Median"); Text("Missing")
                    }.font(.callout).foregroundStyle(.secondary)
                }
                ForEach(model.modes) { mode in
                    if let score = model.scores[mode] {
                        GridRow {
                            Text(mode.label)
                            Text("\(score.preserved)/\(score.attempts)").bold()
                            Text("\(score.exact)/\(score.attempts)")
                            Text(score.errorRate)
                            Text(score.median)
                            Text("\(score.missing)")
                        }
                    }
                }
            }.monospacedDigit()
            Text("Missing results count against meaning and exact matches. Word error and median time from release use returned transcripts only.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            preference
        }
    }

    @ViewBuilder private var actions: some View {
        switch model.stage {
        case .intro:
            Button("Cancel", action: close)
            Spacer()
            Button("Start calibration") {
                model.start(modes: compareModels ? controller.modelComparison : DictationMode.originalComparison)
            }.buttonStyle(.borderedProminent).disabled(controller.isVisible)
        case .ready:
            if model.completed == 0 { Button("Cancel", action: model.reset) }
            Spacer()
            if model.completed > 0 { Button("See results", action: model.finish) }
        case .recording, .comparing:
            Spacer()
            Button("Discard take") { model.discard() }
        case .review:
            Button("Retake") { model.discard() }
            Spacer()
            Button(model.index == model.count - 1 ? "See results" : "Next sentence", action: model.accept)
                .buttonStyle(.borderedProminent).disabled(!model.canScore).keyboardShortcut(.defaultAction)
        case .summary:
            Button(copied ? "Scores copied" : "Copy scores") {
                let board = NSPasteboard.general
                board.clearContents()
                copied = board.setString(model.scoreReport, forType: .string)
            }.help("Copy aggregate scores without audio, notes or transcripts")
            Spacer()
            Button("New session", action: model.reset)
            Button("Done", action: close).keyboardShortcut(.defaultAction)
        }
    }
}

private struct TitleIconStyle: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) { configuration.icon.foregroundStyle(tint); configuration.title }
    }
}
