import XCTest

final class PhoneUITests: XCTestCase {
    @MainActor func testPauseReleasesBeforeTranscriptionAndFallsBackToLowerVolume() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-pause"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Pause released before transcription"].waitForExistence(timeout: 15))
    }

    @MainActor func testPlaybackPreferenceDefaultsToPauseAndPersists() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios")
        let picker = app.buttons["settings.playback"]
        func openSetup() {
            app.launch()
            app.buttons["Setup"].tap()
            if !picker.waitForExistence(timeout: 1) || !picker.isHittable {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.68))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -285)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 5))
        }
        openSetup()
        XCTAssertTrue(picker.label.contains("Pause"))
        picker.tap()
        app.buttons["Lower volume"].tap()
        app.terminate()
        openSetup()
        XCTAssertTrue(picker.label.contains("Lower volume"))
        picker.tap()
        app.buttons["Pause"].tap()
        XCTAssertTrue(picker.label.contains("Pause"))
    }

    @MainActor func testDuckingFollowsCaptureAndReleasesOnRestoreFailure() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-playback"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Playback restored or session released"].waitForExistence(timeout: 15))
    }

    @MainActor func testModelsSwitchBetweenTurnsAndReplayOnlyCompletedRecordings() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-models"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Astra, file and live dictation shared one session"].waitForExistence(timeout: 20))
    }

    @MainActor func testDictationSettingsRememberAstraThinkingAndLiveDelay() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios")
        let model = app.descendants(matching: .any)["settings.model"].firstMatch
        let thinking = app.descendants(matching: .any)["settings.extra-thinking"].firstMatch
        let delay = app.descendants(matching: .any)["settings.live-delay"].firstMatch
        func toggleThinking() {
            // SwiftUI exposes the entire row as the switch. Tap the trailing control.
            XCTAssertTrue(thinking.wait(for: \.isHittable, toEqual: true, timeout: 5))
            thinking.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        func openSetup() {
            app.launch()
            XCTAssertTrue(app.buttons["Setup"].waitForExistence(timeout: 10))
            app.buttons["Setup"].tap()
            XCTAssertTrue(model.waitForExistence(timeout: 5))
            // Leave space for the row below the picker when its content
            // changes on a short screen, including the Duo's outer display.
            if app.frame.height < 750 {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.45))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
                XCTAssertTrue(model.wait(for: \.isHittable, toEqual: true, timeout: 5))
            }
        }
        openSetup()
        XCTAssertTrue(model.label.contains("GPT-6.3 Astra"))
        XCTAssertEqual(thinking.value as? String, "1")
        toggleThinking()
        XCTAssertEqual(thinking.value as? String, "0")
        model.tap()
        app.buttons["GPT Live Transcribe"].tap()
        XCTAssertTrue(delay.waitForExistence(timeout: 3))
        XCTAssertFalse(thinking.exists)
        delay.tap()
        app.buttons["Extra high"].tap()
        XCTAssertTrue(delay.label.contains("Extra high"))
        model.tap()
        app.buttons["GPT Transcribe"].tap()
        XCTAssertFalse(delay.exists)
        XCTAssertFalse(thinking.exists)
        app.terminate()
        openSetup()
        XCTAssertTrue(model.label.contains("GPT Transcribe"))
        model.tap()
        app.buttons["GPT Live Transcribe"].tap()
        XCTAssertTrue(delay.label.contains("Extra high"))
        delay.tap()
        app.buttons["Low"].tap()
        model.tap()
        app.buttons["GPT-6.3 Astra"].tap()
        XCTAssertEqual(thinking.value as? String, "0")
        toggleThinking()
        XCTAssertEqual(thinking.value as? String, "1")
    }

    @MainActor func testGlowSensitivityPersistsAcrossLaunches() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios")
        func openSlider() -> XCUIElement {
            app.launch()
            app.buttons["Setup"].tap()
            let slider = app.sliders["settings.glow"]
            // On the Duo the form creates the slider only once scrolled into view.
            if !slider.waitForExistence(timeout: 1) || !slider.isHittable { app.swipeUp() }
            XCTAssertTrue(slider.wait(for: \.isHittable, toEqual: true, timeout: 5))
            return slider
        }
        let slider = openSlider()
        // XCTest drags the thumb in screen coordinates. Check the exact
        // snapped value across launches, including a stored zero.
        let initial = slider.normalizedSliderPosition
        let target: CGFloat = initial > 0.5 ? 0 : 1
        slider.adjust(toNormalizedSliderPosition: target)
        let selected = slider.normalizedSliderPosition
        XCTAssertEqual(selected, target, accuracy: 0.001)
        app.terminate()
        let saved = openSlider()
        XCTAssertEqual(saved.normalizedSliderPosition, selected, accuracy: 0.001)
        saved.adjust(toNormalizedSliderPosition: initial)
    }

    @MainActor func testKeyboardHandoffDoesNotPromptForMicrophoneAccess() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios")
        app.resetAuthorizationStatus(for: .microphone)
        app.open(URL(string: "onair://keyboard")!)
        XCTAssertTrue(app.buttons["Allow microphone access"].waitForExistence(timeout: 10))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(springboard.alerts.firstMatch.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Allow microphone access"].isHittable)
    }

    @MainActor func testNetworkRetryRequiresSameDestinationAndStopsAfterTwoAttempts() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-network-recovery"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Network retries bounded and destination checked"].waitForExistence(timeout: 35))
    }

    @MainActor func testStoppedEngineRecoversWithFreshAudio() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-engine-loss"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Stopped engine recovered with fresh audio"].waitForExistence(timeout: 10))
    }

    @MainActor func testRecordAgainStartsListeningAfterNoSpeech() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--empty-turn", "--compact-voice-panel"]
        app.launch()
        XCTAssertTrue(app.staticTexts["No speech detected"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Retry transcription"].exists)
        XCTAssertFalse(app.staticTexts["Dictation paused"].exists)
        XCTAssertTrue(app.buttons["Record again"].isHittable)
        app.buttons["Record again"].tap()
        XCTAssertTrue(app.staticTexts["Listening"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Finish dictation"].isHittable)
    }

    @MainActor func testCompactKeyboardKeepsDoneInsidePanel() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--compact-voice-panel"]
        app.launch()
        XCTAssertTrue(app.buttons["previewStart"].waitForExistence(timeout: 10))
        app.buttons["previewStart"].tap()
        let done = app.buttons["Finish dictation"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        XCTAssertTrue(done.isHittable)
        XCTAssertTrue(app.otherElements["previewVoicePanel"].frame.contains(done.frame))
    }

    @MainActor func testDoneStopsCaptureBeforeTranscriptionAndDoesNotRestart() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-done-stops"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Done stopped microphone"].waitForExistence(timeout: 10))
    }

    @MainActor func testTwentyKeyboardDictationsReuseSessionWithoutCollectingIdleAudio() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-keyboard-session"]
        app.launch()
        XCTAssertTrue(app.staticTexts["20 dictations · one audio session · idle audio discarded"].waitForExistence(timeout: 120))
    }

    @MainActor func testStartupFailureRecoversAndPermissionRevocationStopsCapture() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-start-recovery"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Startup recovered; revocation stopped capture"].waitForExistence(timeout: 10))
    }

    @MainActor func testIOSAudioTapRunsOnBackgroundQueue() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launchArguments = ["--check-audio-callback"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Audio callback passed"].waitForExistence(timeout: 10))
    }

    @MainActor func testMicrophonePermissionPrecedesCredentials() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios")
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()
        XCTAssertTrue(app.buttons["Allow microphone access"].waitForExistence(timeout: 10))
        app.buttons["Allow microphone access"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.alerts.firstMatch.waitForExistence(timeout: 10))
        springboard.alerts.firstMatch.buttons["Allow"].tap()
        XCTAssertTrue(app.buttons["Set up On Air"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["sessionToggle"].exists)
        XCTAssertFalse(app.textFields["practiceField"].exists)
        app.buttons["Setup"].tap()
        XCTAssertTrue(app.staticTexts["Allowed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["apiKeyField"].exists)
        XCTAssertFalse(app.buttons["Verify and save key"].isEnabled)
        XCTAssertFalse(app.switches["Stay ready after dictation"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Set up On Air"].exists)
    }

    @MainActor func testDeniedMicrophoneKeepsDictationUnavailable() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios")
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()
        XCTAssertTrue(app.buttons["Allow microphone access"].waitForExistence(timeout: 10))
        app.buttons["Allow microphone access"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.alerts.firstMatch.waitForExistence(timeout: 10))
        springboard.alerts.firstMatch.buttons["Don’t Allow"].tap()
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["sessionToggle"].exists)
        XCTAssertFalse(app.textFields["practiceField"].exists)
        XCTAssertTrue(app.buttons["Set up On Air"].exists)
    }

    @MainActor func testRecordingPresentationAndRecovery() {
        let app = XCUIApplication(bundleIdentifier: "com.danbarclay.onair.ios.fixture")
        app.launch()
        XCTAssertTrue(app.buttons["previewStart"].waitForExistence(timeout: 10))
        app.buttons["previewStart"].tap()
        XCTAssertTrue(app.staticTexts["Listening"].waitForExistence(timeout: 3))
        let listening = XCTAttachment(screenshot: app.screenshot()); listening.name = "Listening preview"; listening.lifetime = .keepAlways; add(listening)
        app.buttons["Finish dictation"].tap()
        XCTAssertTrue(app.staticTexts["Transcribing"].waitForExistence(timeout: 3))
        let finishing = XCTAttachment(screenshot: app.screenshot()); finishing.name = "Finishing preview"; finishing.lifetime = .keepAlways; add(finishing)
        XCTAssertFalse(app.buttons["Show keys"].exists)
        XCTAssertFalse(app.buttons["space"].exists)
        XCTAssertFalse(app.buttons["Turn microphone off"].exists)
        XCTAssertFalse(app.buttons["Cancel dictation"].exists)
        app.buttons["Simulate insertion"].tap()
        XCTAssertFalse(app.staticTexts["Inserted"].exists)
        XCTAssertEqual(app.textFields["firstField"].value as? String, "A little less typing.")
        XCTAssertTrue(app.buttons["previewStart"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Listening"].exists)
    }
}
