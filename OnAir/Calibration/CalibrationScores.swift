#if ON_AIR_PACKAGES
import OnAirCore
#endif
import Foundation

enum DictationModel: String, CaseIterable, Identifiable {
    case live = "GPT Live Transcribe"
    case file = "GPT Transcribe"
    case astra = "GPT-6.3 Astra"

    var id: Self { self }
}

/// Keep the original raw values so upgrades preserve the previous calibration choice.
enum DictationMode: String, CaseIterable, Identifiable {
    case low, medium, high, xhigh, file, astra, astraThinking
    var id: Self { self }
    static let preference = "dictationMode"
    static let delays: [Self] = [.low, .medium, .high, .xhigh]
    static let originalComparison: [Self] = [.low, .medium, .high, .file]

    var model: DictationModel {
        switch self {
        case .low, .medium, .high, .xhigh: .live
        case .file: .file
        case .astra, .astraThinking: .astra
        }
    }

    var isLive: Bool { model == .live }
    var label: String {
        switch self {
        case .low: "Live · Low"
        case .medium: "Live · Medium"
        case .high: "Live · High"
        case .xhigh: "Live · Extra high"
        case .file: "GPT Transcribe"
        case .astra: "Astra"
        case .astraThinking: "Astra · Extra"
        }
    }

    var delayLabel: String {
        self == .xhigh ? "Extra high" : rawValue.capitalized
    }

    static func load(_ defaults: UserDefaults) -> Self {
        Self(rawValue: defaults.string(forKey: preference) ?? "") ?? .low
    }

    private static func key(for model: DictationModel) -> String? {
        switch model {
        case .live: "lastLiveDelay"
        case .astra: "lastAstraMode"
        case .file: nil
        }
    }

    static func preferred(_ model: DictationModel, in defaults: UserDefaults) -> Self {
        guard let key = key(for: model) else { return .file }
        let current = load(defaults)
        if current.model == model { return current }
        if let value = Self(rawValue: defaults.string(forKey: key) ?? ""),
           value.model == model { return value }
        return model == .live ? .low : .astra
    }

    func save(in defaults: UserDefaults) {
        let previous = Self.load(defaults)
        if previous.model != model, let key = Self.key(for: previous.model) {
            defaults.set(previous.rawValue, forKey: key)
        }
        defaults.set(rawValue, forKey: Self.preference)
    }

    var configuration: OpenAITranscriber.Model {
        switch self {
        case .low, .medium, .high, .xhigh:
            .live(OpenAITranscriber.Delay(rawValue: rawValue) ?? .low)
        case .file: .transcribe
        case .astra, .astraThinking: .astra(extraThinking: self == .astraThinking)
        }
    }

    @MainActor func client(session: URLSession = URLSession(configuration: .ephemeral)) -> OpenAITranscriber {
        OpenAITranscriber(key: APIKeyStore.load, session: session, model: configuration,
                          notes: { UserDefaults.standard.string(forKey: DictationPreferences.notesKey) ?? "" })
    }
}

/// Only the current comparison holds text. Completed samples contribute counts and timings.
struct CalibrationResult {
    let text: String
    let seconds: Double
    var meaning: Bool?

    init(_ transcript: String?, reference: String, seconds: Double) {
        text = VersionNumberFormatter.format((transcript ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        self.seconds = seconds
        if text.isEmpty { meaning = false }
        else if text == reference { meaning = true }
    }
}

struct CalibrationScore {
    private(set) var attempts = 0
    private(set) var exact = 0
    private(set) var preserved = 0
    private var wordCount = 0
    private var edits = 0
    private var times: [Double] = []
    var missing: Int { attempts - times.count }
    var errorRate: String { wordCount == 0 ? "—" : String(format: "%.1f%%", 100 * Double(edits) / Double(wordCount)) }
    var median: String {
        guard !times.isEmpty else { return "—" }
        let values = times.sorted()
        return String(format: "%.2f s", (values[(times.count - 1) / 2] + values[times.count / 2]) / 2)
    }

    mutating func include(_ result: CalibrationResult, reference: String) {
        attempts += 1
        guard !result.text.isEmpty else { return }
        if result.text == reference { exact += 1 }
        if result.meaning == true { preserved += 1 }
        times.append(result.seconds)
        let expected = Self.words(reference)
        wordCount += expected.count
        edits += Self.distance(expected, Self.words(result.text))
    }

    private static func words(_ text: String) -> [Substring] {
        text.lowercased().filter { $0 != "'" && $0 != "’" }.split { !$0.isLetter && !$0.isNumber }
    }

    // Levenshtein distance over words, retaining only the previous row.
    private static func distance(_ expected: [Substring], _ actual: [Substring]) -> Int {
        var row = Array(0...expected.count)
        for (index, word) in actual.enumerated() {
            var next = [index + 1]
            for (i, target) in expected.enumerated() {
                next.append(min(next[i] + 1, row[i + 1] + 1, row[i] + (word == target ? 0 : 1)))
            }
            row = next
        }
        return row[expected.count]
    }
}

enum CalibrationScript {
    // General examples only. Never feed reference answers to the transcribers.
    static let sentences = [
        "Please check the order of the steps before you change anything.",
        "It is mostly the first few seconds that make the difference.",
        "I’ll also need a short summary of what changed.",
        "Don’t merge the pull request until the tests finish.",
        "Can you send the TestFlight link to the team on Friday?",
        "Check whether the package is already on npm before you publish it.",
        "Run the build and the tests in parallel, then wait for both to finish.",
        "Please organise the review for half past ten tomorrow morning.",
        "Move the launch to the week after next and call me after lunch.",
        "Keep the existing layout. I only want to change the colour.",
        "Could you compare version 1.4.2 with the previous release?",
        "If the first request fails, try again once and then stop.",
        "Change the label from pending to approved, not the other way around.",
        "The presenter will be on air in a few minutes.",
        "Is the latest build of On Air ready for the Mac?",
        "Open the issue on GitHub and link it to the pull request.",
        "Delete the temporary file but keep the original recording.",
        "The total was fifteen pounds, not fifty pounds.",
        "I think the API should return an empty list when there are no matches.",
        "Before you update the documentation, explain why the second step is needed.",
        "Could you check whether we can publish to both registries at the same time?",
        "It’s mainly the order of the arguments that I’m worried about.",
        "Wait until the upload finishes. Then let me know if the checksum matches.",
        "Please summarise the changes and leave the final decision to me."
    ]
}
