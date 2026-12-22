import Foundation

public enum DictationModel: String, CaseIterable, Identifiable, Sendable {
    case live = "GPT Live Transcribe"
    case file = "GPT Transcribe"
    case astra = "GPT-6.3 Astra"

    public var id: Self { self }
}

/// Keep the original raw values so upgrades preserve the previous calibration choice.
public enum DictationMode: String, CaseIterable, Identifiable, Sendable {
    case low, medium, high, xhigh, file, astra, astraThinking
    public var id: Self { self }
    public static let preference = "dictationMode"
    public static let delays: [Self] = [.low, .medium, .high, .xhigh]
    public static let originalComparison: [Self] = [.low, .medium, .high, .file]

    public var model: DictationModel {
        switch self {
        case .low, .medium, .high, .xhigh: .live
        case .file: .file
        case .astra, .astraThinking: .astra
        }
    }

    public var isLive: Bool { model == .live }
    public var label: String {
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

    public var delayLabel: String {
        self == .xhigh ? "Extra high" : rawValue.capitalized
    }

    public static func load(_ defaults: UserDefaults) -> Self {
        Self(rawValue: defaults.string(forKey: preference) ?? "") ?? .low
    }

    private static func key(for model: DictationModel) -> String? {
        switch model {
        case .live: "lastLiveDelay"
        case .astra: "lastAstraMode"
        case .file: nil
        }
    }

    public static func preferred(_ model: DictationModel, in defaults: UserDefaults) -> Self {
        guard let key = key(for: model) else { return .file }
        let current = load(defaults)
        if current.model == model { return current }
        if let value = Self(rawValue: defaults.string(forKey: key) ?? ""),
           value.model == model { return value }
        return model == .live ? .low : .astra
    }

    public func save(in defaults: UserDefaults) {
        let previous = Self.load(defaults)
        if previous.model != model, let key = Self.key(for: previous.model) {
            defaults.set(previous.rawValue, forKey: key)
        }
        defaults.set(rawValue, forKey: Self.preference)
    }

    public var configuration: OpenAITranscriber.Model {
        switch self {
        case .low, .medium, .high, .xhigh:
            .live(OpenAITranscriber.Delay(rawValue: rawValue) ?? .low)
        case .file: .transcribe
        case .astra, .astraThinking: .astra(extraThinking: self == .astraThinking)
        }
    }
}
