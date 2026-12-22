import Foundation

/// Maps the microphone level to the iPhone's recording light.
/// Changing sensitivity leaves the recorded audio untouched.
public struct VoiceGlow {
    public static let preference = "voiceGlowSensitivity"
    public static let defaultSensitivity = 0.7
    public let sensitivity: Double

    public init(sensitivity: Double? = nil) {
        if let sensitivity, sensitivity.isFinite {
            self.sensitivity = min(1, max(0, sensitivity))
        } else {
            self.sensitivity = Self.defaultSensitivity
        }
    }

    public func level(decibels: Double) -> Double {
        guard decibels.isFinite else { return 0 }
        // Keep a fixed noise floor and headroom up to -4 dBFS. Raise softer
        // speech at higher sensitivities without turning peaks into a plateau.
        let speech = min(1, max(0, (decibels + 56) / 52))
        return (0.32 + 0.68 * sensitivity) * pow(speech, 1.7 - 1.3 * sensitivity)
    }

    /// A syllable should be visible within one 50 ms keyboard update.
    public static func envelope() -> LevelEnvelope {
        LevelEnvelope(attack: 0.035, release: 0.135)
    }

    public static func intensity(level: Double) -> Double {
        0.16 + 0.84 * level
    }
}
