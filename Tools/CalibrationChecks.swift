import Foundation

enum CalibrationChecks {
    @MainActor static func run() throws {
        func check(_ condition: Bool, _ message: String) throws {
            if !condition { throw CoreChecks.CheckFailure(message: message) }
        }

        let name = "onair.test.calibration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try check(DictationMode.load(defaults) == .low, "Existing installations keep low delay")
        for mode in DictationMode.allCases {
            defaults.set(mode.rawValue, forKey: DictationMode.preference)
            try check(DictationMode.load(defaults) == mode, "Restore selected mode")
        }
        defaults.set("unsupported", forKey: DictationMode.preference)
        try check(DictationMode.load(defaults) == .low, "Ignore invalid preferences")

        var stream = AudioStreamBuffer()
        let data = Data(0..<12)
        var delivered = Data()
        func send(_ part: Data) { delivered.append(part) }
        stream.receive(AudioPacket(offset: 4, data: data.subdata(in: 4..<8)), send: send)
        try check(delivered.isEmpty, "Wait for the beginning of the recording")
        stream.receive(AudioPacket(offset: 0, data: data.prefix(4)), send: send)
        stream.receive(AudioPacket(offset: 0, data: data.prefix(4)), send: send)
        try check(delivered == data.prefix(8), "Drain ordered packets once")
        stream.finish(data, send: send)
        try check(delivered == data, "Release sends only the remaining tail")

        let reference = "Don’t send it now."
        var score = CalibrationScore()
        let first = CalibrationResult(reference, reference: reference, seconds: 0.5)
        try check(first.meaning == true, "Auto-score exact matches")
        score.include(first, reference: reference)
        var second = CalibrationResult("Don't send it NOW", reference: reference, seconds: 0.3)
        try check(second.meaning == nil, "A human judges changes")
        second.meaning = true
        score.include(second, reference: reference)
        try check(score.errorRate == "0.0%" && score.median == "0.40 s", "Ignore case and punctuation in word errors")
        var third = CalibrationResult("Send it now", reference: reference, seconds: 1.7)
        third.meaning = false
        score.include(third, reference: reference)
        score.include(CalibrationResult("  ", reference: reference, seconds: 2), reference: reference)
        try check(score.preserved == 2 && score.exact == 1 && score.attempts == 4 && score.missing == 1, "Meaning, exact and missing")
        try check(score.errorRate == "8.3%" && score.median == "0.50 s", "Weighted word error and median exclude failures")
        let version = CalibrationResult("version one dot two dot three", reference: "version 1.2.3", seconds: 1)
        try check(version.meaning == true, "Use the app's final formatting")
        try check(Set(CalibrationScript.sentences).count == 24, "Distinct reference sentences")
        print("PASS: calibration preferences, audio ordering, word error, meaning, missing results and timings")
    }
}
