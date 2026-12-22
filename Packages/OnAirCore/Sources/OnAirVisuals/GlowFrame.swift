import Foundation

/// The renderer has no knowledge of microphones, keys, windows, or future transcription APIs.
public struct GlowFrame: Sendable {
    public var time: Double
    public var level: Double
    public var presence: Double
    public var processing: Double
    public var wavePresence: Double
    public var processingTime: Double
    public var opacity: Double = 1
    public var reducedMotion: Bool = false
    public var motionPhase: Double = 0
    public var intensity: Double = GlowIntensity.defaultValue

    public init(time: Double, level: Double, presence: Double, processing: Double,
                wavePresence: Double, processingTime: Double, opacity: Double = 1,
                reducedMotion: Bool = false, motionPhase: Double = 0,
                intensity: Double = GlowIntensity.defaultValue) {
        self.time = time; self.level = level; self.presence = presence
        self.processing = processing; self.wavePresence = wavePresence
        self.processingTime = processingTime; self.opacity = opacity
        self.reducedMotion = reducedMotion; self.motionPhase = motionPhase
        self.intensity = intensity
    }

    public static let hidden = GlowFrame(
        time: 0, level: 0, presence: 0, processing: 0,
        wavePresence: 0, processingTime: 0, opacity: 0
    )

    public static func easeOut(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return 1 - pow(1 - t, 3)
    }

    public static func easeInOut(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}

/// Eleven user-facing levels share a normalized 0...1 value. The midpoint is
/// the original appearance; the upper half deliberately has less headroom.
public struct GlowIntensity {
    public static let defaultValue = 0.5
    public static let steps = 10.0
    public let value: Double

    public init(_ value: Double) {
        self.value = value.isFinite ? min(1, max(0, value)) : Self.defaultValue
    }

    public static func snapped(_ value: Double) -> Double {
        (GlowIntensity(value).value * steps).rounded() / steps
    }

    public var height: Double { scale(minimum: 0.5, maximum: 1.18) }
    public var brightness: Double { scale(minimum: 0.42, maximum: 1.12) }
    public var movement: Double { scale(minimum: 0.35, maximum: 1.25) }

    private func scale(minimum: Double, maximum: Double) -> Double {
        value <= 0.5 ? minimum + (1 - minimum) * value * 2
            : 1 + (maximum - 1) * (value - 0.5) * 2
    }
}

/// Decorative spatial variation for a mono input, not an estimate of sound direction.
/// Smooth overlapping oscillations avoid random jumps and an obvious repeating sweep.
public struct RecordingTexture {
    private let activity: Double
    private let drift: Double

    public init(time: Double, phase: Double, level: Double, reducedMotion: Bool) {
        activity = reducedMotion ? 0 : 0.08 + 0.92 * min(1, max(0, level))
        drift = 0.68 * sin(time * 0.47 + phase)
            + 0.32 * sin(time * 0.83 + phase + 1.1)
    }

    private func focus(at x: Double) -> Double {
        exp(-pow((x - (0.5 + 0.22 * drift)) / 0.27, 2)) - 0.45
    }

    public func heightBias(at x: Double) -> Double {
        activity * (0.07 * drift * (2 * x - 1) + 0.06 * focus(at: x))
    }

    public func intensity(at x: Double) -> Double {
        1 + activity * (0.24 * focus(at: x) + 0.04 * drift * (2 * x - 1))
    }
}

public struct LevelEnvelope {
    private let attack: Double
    private let release: Double

    public init(attack: Double = 0.075, release: Double = 0.19) {
        self.attack = max(0.001, attack)
        self.release = max(0.001, release)
    }

    private var origin = 0.0
    private var target = 0.0
    private var changedAt = 0.0
    private var accumulated = 0.0
    private var response: Double { target > origin ? attack : release }

    public func value(at time: Double) -> Double {
        return target + (origin - target) * exp(-max(0, time - changedAt) / response)
    }

    // Integrate the same attack/release curve used for height. Multiplying
    // elapsed time by the latest level would jump backwards between syllables.
    private func area(at time: Double) -> Double {
        accumulated + target * max(0, time - changedAt) + (origin - value(at: time)) * response
    }

    public func motionTime(at time: Double) -> Double {
        0.32 * time + 1.5 * area(at: time)
    }

    public mutating func update(_ level: Double, at time: Double) {
        accumulated = area(at: time)
        origin = value(at: time)
        target = level
        changedAt = time
    }
}
