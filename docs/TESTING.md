# Regression testing

Run from the repository root:

```sh
Tools/test.sh
```

The suite currently contains **application E2E tests and two visual regression tests comparing twelve reference images and the glow intensity scale**, preceded by onboarding, settings, credential-parser, PCM/WAV, version-formatting, and clipboard checks. An incremental run takes a few minutes on this Mac. It needs macOS 14+, the full Xcode installation selected with `xcode-select`, and an unlocked desktop session with a display. A headless Linux runner cannot run these tests. On a macOS CI machine, run under a logged-in GUI user and retain `.build/e2e/tests.log` and `.build/e2e/artifacts/` on failure.

Tests run serially. Brief glows appear during the run. Leave focus and the clipboard alone during the main interaction test, which explicitly checks that neither changes. Do not pass `--parallel` or run two copies of the suite in one desktop session.

For a focused run:

```sh
Tools/test.sh --filter testWatchdogRecoversMissingFnUpEvent
Tools/test.sh --filter VisualRegressionTests
```

## What the E2E tests actually exercise

`Tools/test.sh` builds a separate `OnAirE2E.app`, with a distinct bundle ID and build directory. XCTest launches a fresh process for every scenario. Tests do not link or import the app module. The application runs its real SwiftUI lifecycle, menu-bar scene, `FunctionKeyMonitor`, `PrototypeController`, timers, `NSPanel`, `NSHostingView`, and renderer.

The test bridge posts `NSEvent`s into the application's event queue. They traverse its production local monitor; another monitor checks that events are not consumed. The bridge cannot set phases or invoke the controller's private start/end methods. Microphone authorization, hardware input, transcription responses, and text insertion are substituted at their boundaries; synthetic PCM samples use the production RMS/normalization function. Real time is used for animation completion, permission polling, envelope response, and the missed-release watchdog.

The bridge exists only when `E2E_TESTING` is explicitly compiled in. Ordinary Debug and Release builds contain no test control channel. The E2E build cannot launch without the driver's temporary directory, never installs a global keyboard monitor, never opens a real microphone, and never prompts for permissions. It leaves the installed On Air app unchanged.

| Area | Regressions guarded against |
| --- | --- |
| Idle/launch | Microphone opens on launch; overlay appears without fn; Dock app policy replaces accessory mode |
| Hold/release | Missing red/blue states, lingering microphone after fn-up, missing fade, unbounded finishing time |
| Real overlay | Empty hosting view, wrong glow color, opaque top of screen, focusable or non-click-through panel, duplicate windows |
| Fn handling | Repeated starts, F/arrow flags mistaken for fn, stray keys discarding a recording, modifiers held before fn triggering dictation, swallowed keys |
| Tap/concurrency | Short tap enters blue processing; a press during finishing queues another dictation |
| Missed release | Microphone remains active when a release event is swallowed |
| Permissions | Denied/restricted/start failure; delayed grant starts capture after release or applies to another hold; grant needs relaunch |
| Transcription | Partial/unfinished results pasted; duplicate paste; fast results skipping blue; changed focus receiving text; failed clips not retryable; retry reopening microphone; stale results after lock |
| Version formatting | Spoken/mixed version components left unformatted before paste, retry, or Copy; additional transcription requests caused by formatting; ordinary text changed |
| Onboarding | Unrequested prompts; duplicate windows; false permission grants; completion without a verified key; unnecessary fn configuration; saved key skips notes review; verification dismisses notes while editing; blank notes block setup; lost saved values; duplicate configuration refresh; revocation ignored; closing Settings cancels setup; decorative animation records audio |
| Settings | Missing standard Settings command; duplicate windows; lost notes; false key-verification success; key resurrection after removal; configuration changes interrupting dictation; window close leaving the app in the Dock |
| Audio | Silence/loud PCM mapping, level decay, input change silently restarts capture, old callbacks affect a new hold |
| Lifecycle | Sleep/lock/display changes leave capture active; cancelled completion hides a newer hold; quit leaves the panel/meter active |
| Desktop integrity | Fn cycle changes foreground application or clipboard change count |
| Motion | Reduce Motion responds to voice/time; glow/waveform geometry or colors drift from the reference images |

The red/blue E2E checks cache the **actual overlay's hosting view** into a bitmap, without capturing other apps. Their assertions inspect transparency and color distribution. The twelve fixed visual references separately compare `GlowRenderer` at known frames, in dark and light contexts, with a small pixel tolerance. Recording references include opposite decorative phases and a static Reduce Motion recording. The lower screen band has its own comparison so a missing thin waveform cannot hide in an otherwise unchanged image.

## Failure evidence

- `.build/e2e/tests.log` and `build.log`: test runner and application build output.
- `.build/e2e/artifacts/<test>-<id>/`: app log, commands, initial/final state, last observed state, and any rendered window images.
- `.build/e2e/artifacts/visual-<id>/`: actual images and renderer log.

Timeout errors identify the artifact directory. Polling waits for observable behavior, rather than relying on fixed sleeps to guess when a UI is ready. The explicit timed observation in the cancellation test lasts past the old completion deadline to catch a brief or delayed resurrection. Teardown quits the child app and falls back to terminating it after a bounded wait.

## Updating visual references

`Tests/EndToEnd/Baselines/` contains the native preview images reviewed for the initial prototype, generated on Apple silicon/macOS 27 with Xcode 27. Baselines are never overwritten by a test run. Do not replace them just because a test is red. Inspect the actual image against the reference and the supplied film first; check whether a macOS renderer change or an intentional design change explains the difference.

For an intentional design change, render into a separate review directory:

```sh
mkdir -p .build/visual-review
xcrun swiftc -parse-as-library Packages/OnAirCore/Sources/OnAirVisuals/GlowFrame.swift \
  Packages/OnAirCore/Sources/OnAirVisuals/GlowRenderer.swift Tools/RenderPreview.swift \
  -o .build/visual-review/render-preview
.build/visual-review/render-preview .build/visual-review
```

After reviewing the affected images, copy only those PNGs into `Tests/EndToEnd/Baselines/` and run the whole suite. Keep the visual change and its updated references together in review.

## Hardware checks that remain manual

This is app-process E2E coverage with controlled OS inputs, not a claim that macOS permissions and hardware were tested. It does not exercise the global monitor across other processes, actual TCC dialogs, physical microphone selection/disconnection, the system's Globe-key setting, or actual full-screen Space routing. The panel's full-screen/Space flags and pinning within a cycle are automated; selection of the destination display and behavior while switching displays/Spaces still need a physical smoke test.

Before shipping input or window-management changes, use the normal signed app in Codex, Chrome, and Slack. Hold/release physical fn, try a short tap, tap Control while speaking, and try fn+arrow/Delete, confirm the microphone indicator disappears on release, move focus between displays, and check a full-screen app. Confirm the menu's status and Quit action, and try the system Reduce Motion setting. Transcription state and insertion decisions are covered with fixtures. Core checks use a private pasteboard (never the general clipboard) to verify multi-item/multi-format restoration and protection of a newer user copy. `Tools/TranscriptionSmoke.swift` separately exercised the production Swift client against OpenAI for two consecutive generated-audio turns. The user verified physical fn, real microphone capture, recognition of the test sentence, and pasting on 3 October 2026. Cross-app/display/Space coverage and broader real-voice accuracy still need manual evaluation.

Clipboard failure checks cover a payload exceeding the 32 MiB snapshot limit and an advertised representation whose provider returns no data. Both must leave the private pasteboard intact. Direct-input checks reconstruct a long transcript from the generated Unicode events, including emoji and combining characters, and reject newlines, control characters, and oversized graphemes before any events are created for delivery. These tests never post the events; they verify framing and preservation, not whether another app accepts synthetic Unicode input. Exercise that fallback manually in each supported destination before claiming compatibility.

Version-formatting core checks in `Tools/VersionFormattingChecks.swift` cover 131 cases. Every fixture compares exact UTF-8 bytes and verifies idempotence. Positive examples cover case/spacing variants, mixed digits and words, tens/hundreds, leading zeroes, multiple versions, punctuation, and independent nearby numbers. Negative examples cover ordinary prose, two-component phrases, existing numeric versions, fractions, unsupported scales, currency/percent quantities, malformed dotted sequences, Unicode ranges/signs, URLs, paths, identifiers, combining characters, and eight kinds of line break. Four app-process tests verify completion-only formatting on live, retry, and Copy paths, including a mixed paragraph where only two clear versions may change. These checks exercise local formatting, not speech-recognition accuracy.

Run the fast fixtures with `Tools/test-core.sh`. Changes to the fixture file itself trigger the app CI workflow, including when production source is unchanged.

Settings core checks use isolated UserDefaults, memory-only credentials, and a controlled verifier that can return replies after cancellation. They cover immediate notes persistence, prompt composition, length validation, masked keys, rejected keys, Keychain save/remove failures, closing during verification, replacement races, and removal races. They do not access the real Keychain or network. Settings app-process tests invoke the standard application Settings menu command and exercise the real model/window/controller with those OS boundaries substituted. Their `settings.png` artifacts capture the native window for review; these are inspection evidence, not new pixel baselines. Settings tests briefly activate their isolated app and restore menu-bar-only mode when closed.

Onboarding checks in `Tools/OnboardingChecks.swift` cover essential-permissions first launch, repeated permission clicks, stale callbacks, denial/restriction recovery, both privacy destinations, key validation, completion persistence, revocation at Done, and shared Settings/setup verification ownership. Legacy fn confirmation values (absent, false, and true) never gate readiness or healthy launches. Oversized optional notes preserve the previous saved value and show an error until corrected or cleared. Empty notes never block setup. Navigation cancellation covers dismissal, permission revocation, and key removal. Existing permissions need no repeat confirmation; saved-key verification leaves time to review optional notes before Continue.

Seven onboarding app-process tests exercise production windows, permission polling, the full setup-to-dictation flow, failure recovery, saved notes/key preservation, automatic saved-key reuse, optional notes persistence and validation, and returning to notes during verification. Regression assertions retain the 540 × 500 window and image proportions. Captures include the two essential permission rows, notes and key entry/errors, Settings, and the ready state. They are visual inspection evidence, not pixel baselines. Tests use isolated preferences and fake OS/network boundaries.

Four additional `OnboardingAnimationE2ETests` inspect actual ready-window pixels while exercising fn press/release, microphone-energy changes, waveform width, return to idle, Reduce Motion, a missed release after another key, sleep cancellation, and closing/reopening during a hold. They verify that the ready screen does not add capture or transcription sessions. The fixture’s `ON_AIR_E2E_REDUCE_MOTION` override is compiled out of normal builds.

For a focused run: `Tools/test.sh --filter Onboarding`. First-launch presentation is opt-in for the fixture so unrelated dictation tests retain their isolated starting state. The `ON_AIR_E2E_OPEN_SETTINGS=1` fixture flag is reserved for a manual navigation smoke test; it allows clicking setup's buttons to open real System Settings panes, but still never requests or grants real permissions. Automated runs do not set it.

The permission controls were manually verified on macOS 27 to open Microphone and Device Control and Data Access. The form was also exercised through native controls with a fake offline key; no real permissions or credentials were changed.

Before shipping onboarding, check both destination panes on supported macOS versions, grant/revoke access in the normal signed app, close/reopen setup, verify a real key, and try physical fn dictation. No fn/Globe setting confirmation is required. Deep links are macOS conventions rather than a guaranteed public routing API; the app includes manual paths.

## Explicit live-API checks

Normal regression tests make no OpenAI calls. Live checks are opt-in and bill the API key in `~/.env`:

```sh
xcrun swiftc -swift-version 6 -parse-as-library \
  Packages/OnAirCore/Sources/OnAirCore/Transcribing.swift OnAir/Transcription/APIKeyStore.swift \
  Packages/OnAirCore/Sources/OnAirCore/AstraTranscription.swift \
  Packages/OnAirCore/Sources/OnAirCore/OpenAITranscriber.swift Packages/OnAirCore/Sources/OnAirCore/DictationPreferences.swift \
  Tools/TranscriptionSmoke.swift \
  -o .build/transcription-smoke
.build/transcription-smoke .build/benchmarks/synthetic-10.wav
```

The generated WAV comes from `Tools/benchmark_transcription.py`; see `BENCHMARKS.md`. The smoke tool never opens a microphone or writes the key to Keychain. It checks for a complete expected result and reports timing, without printing the transcript or credentials.

Recording-glow checks cover immediate persistence, restoration in a new model, invalid saved values, interruptible interpolation and Reduce Motion. The app-process test changes intensity during a hold and verifies one uninterrupted capture/transcription/paste cycle, no connection reset, and persistence after reopening Settings. The visual scale test renders all eleven levels for silence, speech, peak voice and processing on light/dark backgrounds; it checks a visible minimum, progressively stronger output, bounded adjacent changes, clear upper screen, unchanged blue frames and static Reduce Motion. The original twelve golden images still guard the default appearance. To inspect the scale manually, run the preview executable with an output directory followed by `--glow-scale`.

The model-switching test captures all three Settings layouts, checks independent delay and reasoning choices, and tries to change modes during capture and processing. Run `swift test --package-path Packages/OnAirCore` for offline request formatting, model access, retry routing and rejection of partial or refused Astra responses. The transport fixture handles requests locally.

For a manual review, switch between all three models with the menu and keyboard. Change Extra thinking, choose a different Live delay, quit and reopen On Air, then switch back to confirm both choices persist. Confirm that GPT Transcribe shows neither control. Keep screenshots free of personal notes and keys.

Settings design checks also exercise the actual AppKit slider through pointer drags in both directions, arrow-key events and accessibility increment/decrement actions, including range endpoints, percentage value descriptions, persistence, and zero microphone starts or transcription reconnects. The key-verification test retains empty, error and verified window captures for visual review. Shared notes/key sections are covered by the onboarding tests.

## Focus recovery

`Tools/FocusRecoveryChecks.swift` runs 69 checks of the production destination policy against controlled OS boundaries. It checks typing during a hold, protection of a new message after release, unchanged focus, external activation, delayed activation, bounded failure, prior clicks/navigation, changed/closed/uninspectable targets, edits during and after preparation (even if undone), and fresh input cancelling an in-flight restoration, final validation, cancellation, session invalidation and observer cleanup. It also covers moving caret offsets without text snapshots, protection of replacement selections, temporary accessibility failures, bounded retries and recovery without repeated activation. It never posts events or moves desktop focus. Paste checks cover one-shot and delayed delivery, an ignored first paste, two misses, focus and caret changes, new input, obscured or incomplete values, replacement selections and bounded UTF-16 measurements. The comparison starts immediately before paste, never during a hold.

Twenty-one `FocusRecoveryE2ETests` run the real app/controller with that same production policy and a controlled destination adapter. They cover typing before and after release, interruptions during recording and transcription, refused restoration, unchanged UI/status, clicking another app or field during recording/transcription, clicking away and back, fresh clicks during restoration, edited/closed destinations, preservation across a successful subsequent dictation, ordered recovery, failed Copy, copying an older result during a new microphone failure, independent expiry during a new hold, session lock during restoration, retries crossing the old expiry deadline and the five-result memory bound. Copy fallback tests use a changed original destination, while focus-only changes must return to the captured field.

For actual macOS Accessibility and event delivery, run separately from the E2E suite:

```sh
Tools/test-focus-integration.sh
```

This opt-in check compiles the production destination adapter and transcript inserter alongside a disposable native editor fixture. It launches two fixture processes, briefly switches focus between their windows, and tests real AX capture, restoration and paste. It also sends real clicks into another app and another field, verifies replacement of the captured selection, exercises clicking away and back, insertion at the current caret after a real keyboard edit with and without a focus switch, protection of edits made after release, keyboard activity in the other app, closed windows and clipboard preservation. Continuous background output changes both the field value and its caret offset while dictation is pending and during paste; this must work with unchanged focus and after restoring focus. Changing the selected words while keeping the same selection range must still prevent replacement. A disposable NSTextView also ignores one paste after losing focus, delays a paste by 480 ms and ignores both attempts. Check that the first case recovers, the second inserts once and the third reports failure for Copy. It restores the previous foreground app and closes the fixture processes on exit. Existing Accessibility/event-posting access is required; it does not open permission prompts. Do not run it concurrently with another desktop test or interact with the clipboard/windows during the check. It opens no microphone and makes no API calls. Evidence goes to `.build/focus-integration/`.

Native fixture coverage does not establish compatibility with every third-party editor. Before release, also check physical Fn dictation in Codex, Chrome and Slack, including full-screen Spaces, app focus theft, intentional navigation and a destination that closes mid-transcription. The normal glow, status text and menu must remain unchanged.

On 18 October 2026, the updated native integration check passed all nine checks on this Mac, including actual clicks into another app and another field, restoration of the original selection, paste delivery, navigation before restoration and clipboard preservation. This is fixture-window coverage, not a claim that physical Fn, microphone capture or every third-party editor was retested.

Later that day, all twelve expanded native checks passed with the resilient destination implementation. Running the same expanded suite against the previous destination implementation failed at `Background text updates prevented insertion`, establishing that the new continuous-output case reproduces the regression. That version blocked all observed keyboard input in the original field. Starting in 1.3.1, a verified caret can accept dictation after typing during the hold.

## Local dictation diagnostics

For an instrumented build, enable content-free destination diagnostics with
`defaults write com.danbarclay.onair dictationDiagnosticsEnabled -bool true`.
Capture the running app with
`log stream --level info --style compact --predicate 'process == "On Air" AND subsystem == "com.danbarclay.onair"'`.
These opt-in events identify the captured app/process, a random destination ID,
selection snapshot availability, state changes, the first disqualifying check, accessibility
attribute/error codes and restoration results. They never include dictated text,
field/clipboard contents, selections, content digests, window titles or API keys.
Only state changes are logged while polling. Logging itself does not alter capture,
restoration or paste decisions. Disable with
`defaults delete com.danbarclay.onair dictationDiagnosticsEnabled` and stop the
log capture when the investigation finishes. Keep captures local unless the user
explicitly asks to share them.

## Updates

See [UPDATING.md](UPDATING.md) for the updater checks, actual Sparkle/signature fixtures, nonpublishing release validation, and the final signed replacement acceptance test. Keep desktop tests serial and the session unlocked; macOS can refuse native keyboard/menu dispatch while showing the lock screen.


## iPhone beta checks

Run `Tools/test-ios.sh` for the portable package and two simulator UI checks,
and `python3 -m unittest discover -s Tools/IOSReleaseTests -v` for internal beta
packaging safeguards. Set `IOS_SIMULATOR_UDID` to select an existing task device.
The default script uses a dedicated `On Air CI` simulator. Tests use synthetic
text/audio, never a real API key. The presentation fixture is a separate app,
excluded from archives.

The package exercises PCM conversion, bounded capture queues, discarded idle
audio, session freshness, command cancellation/expiry, changed destinations,
protected temporary results and one-use delivery claims. Simulator UI checks
cover first-launch setup and the shared glow/waveform panel. They do not prove
real keyboard installation, foreground/background microphone behaviour,
Shortcuts cold starts, host-app insertion or energy use. Follow the physical
acceptance matrix in [the iOS plan](IOS-BETA-PLAN.md) and record outcomes against
the exact beta version/build. See [beta setup](IOS-BETA.md).

The iPhone permission checks reset the simulator's microphone authorisation and
exercise both Allow and Don't Allow before any API key is saved. Denial hides the practice field and prevents keyboard recording. The audio tap is constructed
in the nonisolated mailbox and invoked on a background queue in regression
coverage: an earlier device crash trapped in `AudioCapture.start(collecting:)`
through `swift_task_checkIsolatedSwift` on AVFoundation's realtime messenger.
Raw device crash reports remain private under `.build`.

The single-turn regression runs the production iPhone session coordinator with
synthetic PCM and a suspended transcriber. It verifies that Done stops capture
before transcription resolves, that the completed session is off, and that
capture is not restarted. The presentation fixture also ends after insertion
instead of simulating another listening turn. The keyboard consumes one start
per appearance and returns to the native typing keyboard after its confirmation.

## Mac dictation calibration

`Tools/test-core.sh` checks the persisted mode and fallback, ordered PCM including the release tail, final version formatting, exact matches, word error rate and median wait. `Tools/test.sh --filter CalibrationE2ETests` uses the real window and fn monitor with a synthetic microphone, isolated preferences and fixture clients. The three-model comparison uses the two stored options and checks one live and two complete-recording requests. The original comparison exercises consent, equal audio lengths, one file request, human meaning checks, early and full completion, partial failure, late responses, session clearing and ordinary file dictation. It never reads an API key or records real speech.

For a manual check, use the signed preview on a Mac with setup complete and an API key approved for paid checks. Start a session with a steady microphone and network. Hold fn for each sentence, speaking at a normal pace. Retake slips and check consequential word changes manually. Compare the scores on repeated runs before changing defaults. Test closing the window during capture, leaving it during a hold, normal fn dictation in another app, returning to the window, and restoring the original mode. Verify no text is pasted during calibration. Keep live results private.

Meaning and exact counts use all scored sentences. Missing or failed results count against both and appear separately. Word error rate is total word insertions, substitutions and deletions divided by reference words for returned transcripts. It ignores case and punctuation and keeps repeated words. Timings measure release to response, including upload for complete recordings, excluding paste. Compare alongside missing counts, since failed requests are excluded from error rate and median timing. Simultaneous requests may affect network timing. These figures describe one voice and setup.
