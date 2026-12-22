import XCTest

final class CalibrationE2ETests: XCTestCase {
    private var app: AppDriver!
    override func tearDownWithError() throws { app?.close(); app = nil }

    private func open() throws {
        app = try AppDriver(test: name)
        try app.send("openCalibration")
        try app.wait("calibration window active") { $0.bool("calibrationFocused") }
    }

    func testCompareOnceReviewAndOptIntoFileDictation() throws {
        try open()
        try app.send("renderCalibration")
        XCTAssertEqual(try app.send("tap").number("starts"), 0)
        let armed = try app.send("startCalibration")
        XCTAssertEqual(armed.number("starts"), 0)
        try app.down()
        try app.remains("one recording", for: 0.3) { $0.bool("meterRunning") && $0.number("starts") == 1 }
        try app.up()
        let result = try app.wait("four answers") { $0.raw["calibration"] as? String == "review" }
        XCTAssertEqual(result.number("calibrationFinishes"), 3)
        XCTAssertEqual(result.number("calibrationFiles"), 1)
        let lengths = try XCTUnwrap(result.raw["calibrationBytes"] as? [Int])
        XCTAssertEqual(lengths.count, 4)
        XCTAssertGreaterThan(lengths.min() ?? 0, 4_800)
        XCTAssertEqual(Set(lengths).count, 1)
        XCTAssertFalse(result.bool("calibrationRated"))
        XCTAssertEqual(result.number("transcriptionBegins"), 0)
        XCTAssertEqual(result.number("pasteCount"), 0)
        XCTAssertEqual(result.number("clipboardChangeCount"), armed.number("clipboardChangeCount"))
        try app.send("renderCalibration")
        try app.send("scoreCalibration")
        let summary = try app.send("finishCalibration")
        XCTAssertEqual(summary.number("calibrationScored"), 1)
        XCTAssertEqual(summary.raw["mode"] as? String, "low")
        try app.send("renderCalibration")
        try app.send("useFile")
        let closed = try app.send("closeCalibration")
        XCTAssertEqual(closed.number("calibrationScored"), 0)
        XCTAssertEqual(closed.raw["mode"] as? String, "file")
        XCTAssertTrue(closed.bool("accessory"))
        try app.send("transcription", ["delay": 0.1])
        try app.down()
        try app.remains("ordinary capture", for: 0.3) { $0.bool("meterRunning") }
        try app.up()
        let pasted = try app.wait("single file request") { $0.number("pasteCount") == 1 }
        XCTAssertEqual(pasted.number("transcriptionBegins"), 0)
        XCTAssertEqual(pasted.number("transcriptionRetries"), 1)
        XCTAssertEqual(pasted.number("calibrationFiles"), 1)
    }

    func testCompareModelsUsesSavedOptionsAndIdenticalAudio() throws {
        try open()
        try app.send("selectMode", ["mode": "xhigh"])
        try app.send("selectMode", ["mode": "astraThinking"])
        let armed = try app.send("startModelComparison")
        XCTAssertEqual(armed.raw["calibrationModes"] as? [String], ["xhigh", "file", "astraThinking"])
        XCTAssertEqual(try app.send("useFile").raw["mode"] as? String, "astraThinking")
        try app.down()
        try app.remains("recording one take", for: 0.3) { $0.bool("meterRunning") && $0.number("starts") == 1 }
        try app.send("key", ["code": 59, "modifiers": ["control"]])
        try app.send("key", ["code": 59])
        try app.up()
        let result = try app.wait("three answers") { $0.raw["calibration"] as? String == "review" }
        XCTAssertEqual(result.number("calibrationFinishes"), 1)
        XCTAssertEqual(result.number("calibrationFiles"), 2)
        let lengths = try XCTUnwrap(result.raw["calibrationBytes"] as? [Int])
        XCTAssertEqual(lengths.count, 3)
        XCTAssertGreaterThan(lengths.min() ?? 0, 4800)
        XCTAssertEqual(Set(lengths).count, 1)
        XCTAssertTrue(result.bool("calibrationRated"))
        XCTAssertEqual(result.number("pasteCount"), 0)
        try app.send("scoreCalibration")
        let summary = try app.send("finishCalibration")
        XCTAssertEqual(summary.number("calibrationScored"), 1)
        XCTAssertTrue(summary.bool("calibrationReportSafe"))
        XCTAssertEqual(summary.raw["mode"] as? String, "astraThinking")
        try app.send("renderCalibration")
    }

    func testRetakeAndFinishAllSamplesWithOneMissingMode() throws {
        try open()
        try app.send("startCalibration")
        try app.send("failCalibrationFile")
        try app.down()
        try app.remains("first take", for: 0.2) { $0.bool("meterRunning") }
        try app.up()
        try app.send("retakeCalibration")
        try app.remains("discard late responses", for: 0.3) {
            $0.number("calibrationScored") == 0 && $0.raw["calibration"] as? String == "ready"
        }
        for index in 1...24 {
            try app.down()
            try app.remains("recording", for: 0.2) { $0.bool("meterRunning") }
            try app.up()
            try app.wait("partial results") { $0.raw["calibration"] as? String == "review" }
            let scored = try app.send("scoreCalibration")
            XCTAssertEqual(scored.number("calibrationScored"), Double(index))
            XCTAssertEqual(scored.number("calibrationMissing"), Double(index))
        }
        let summary = try app.send("snapshot")
        XCTAssertEqual(summary.raw["calibration"] as? String, "summary")
        XCTAssertTrue(summary.bool("calibrationReportSafe"))
        XCTAssertEqual(summary.number("pasteCount"), 0)
        XCTAssertEqual(summary.raw["mode"] as? String, "low")
    }

    func testClosingAndLockDiscardWithoutPasting() throws {
        try open()
        try app.send("startCalibration")
        try app.down()
        try app.send("closeCalibration")
        let stopped = try app.up()
        XCTAssertTrue(stopped.idle)
        XCTAssertEqual(stopped.number("calibrationFiles"), 0)
        try app.send("openCalibration")
        try app.wait("calibration window active") { $0.bool("calibrationFocused") }
        try app.send("startCalibration")
        try app.down()
        try app.remains("capturing", for: 0.3) { $0.bool("meterRunning") }
        try app.up()
        try app.send("lifecycle", ["notification": "lock"])
        try app.remains("late results discarded", for: 0.4) {
            $0.idle && $0.raw["calibration"] as? String == "intro" &&
                $0.number("calibrationScored") == 0 && $0.number("pasteCount") == 0
        }
    }
}
