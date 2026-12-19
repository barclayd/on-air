# On Air

A native macOS dictation app with the visual design from the supplied On Air film. Hold **fn / Globe**, speak, and release. A red glow responds to your voice; a blue waveform appears while OpenAI finishes the transcript, then the completed text is pasted into the original input field.

The iOS 18+ internal beta includes a voice keyboard, Live Activity and bring-your-own OpenAI key setup. See [beta setup and current validation](docs/IOS-BETA.md) and the [approved implementation plan](docs/IOS-BETA-PLAN.md). Physical dictation acceptance is still in progress; this is not a public App Store release.

By default, audio streams to `gpt-live-transcribe` while fn is held, using low delay, English, and the hint **ALM**. Choose **Settings → Dictation model** to change this on your Mac. Each ordinary dictation uses one model. On Air keeps audio in memory and skips any separate rewrite pass.

A local Swift rule formats clear dotted version numbers before insertion or Copy: **one dot two dot six → 1.2.6**. It requires at least three numeric components and a spoken “dot”, supports mixed words/digits and English number words through 999, and preserves surrounding text. Two-component phrases and unsupported/ambiguous number components stay unchanged. No additional API call is made.

Add and verify your OpenAI key during setup or in **Settings…**; it is stored in macOS Keychain. Existing developer installs can still import a literal `OPENAI_API_KEY` assignment from `~/.env` on first use. That file is parsed, never executed, and is not re-imported after removing a key in Settings. API keys, dictation notes, and transcript contents are excluded from app diagnostic logs.

## Build and run

Open `OnAir.xcodeproj` in Xcode, select **OnAir**, and run. The project uses Swift 6, built-in frameworks, Hardened Runtime, and the Audio Input entitlement; it is not sandboxed. Deployment target: macOS 14 or later.

The project is configured for the existing Apple Development signing identity on this Mac (team `R2GGK3VN2C`). Using the same bundle ID and signing identity keeps permission grants stable across rebuilds.

```sh
xcodebuild -project OnAir.xcodeproj -scheme OnAir \
  -configuration Debug -derivedDataPath .build build
open ".build/Build/Products/Debug/On Air.app"
```

The menu bar provides status, **Settings…**, **Quit On Air**, and **Copy transcript** or **Retry transcription** when needed. **Set up On Air…** appears only until setup is completed. Settings is also available through the standard On Air application menu and **⌘,** while the app is active. The app appears in the Dock while setup, calibration or Settings is open; closing the last window returns to menu-bar-only operation.

## Calibrate dictation on Mac

After setup, open **Calibrate Dictation…** from the menu bar. Choose a comparison before **Start calibration**. Hold fn, read the sentence naturally, then release. Each take sends the same audio and your Dictation notes to OpenAI for each selected option.

* **Live delays + GPT Transcribe** compares low, medium and high delay with GPT Transcribe for up to four paid requests per take.
* **All three models** compares GPT Live Transcribe, GPT Transcribe and GPT-6.3 Astra for up to three paid requests per take. It uses your saved Live delay and Extra thinking settings.

* Mark whether each changed transcript kept your meaning. Look especially for dropped negatives, swapped steps and incorrect names. Exact matches are scored automatically. Use **Retake** if you misread a sentence. Repeating a take uses additional credit.
* Choose **See results** between sentences or finish all 24. Compare meaning first, then word errors, missing results and the median time from release to final text. **Copy scores** copies aggregate numbers and mode names only.
* Choose an everyday mode only if you want to change this Mac. It takes effect on the next dictation and persists across launches. You can restore **GPT Live Transcribe** with **Low** delay from the same window without running another session.

Calibration never pastes a result. Leaving the window during recording discards the take. Audio already streamed to OpenAI cannot be recalled. On Air keeps the current comparison in memory and discards the text when you advance. Closing the window clears the session. No recordings, transcripts or scores are added to the project or shared with other users.

## Settings

Choose a **Dictation model** between dictations. Changes save on this Mac. Switching back restores the last option you used with that model. Upgrading preserves existing calibration choices.

| Model | When On Air sends audio to OpenAI | Options |
| --- | --- | --- |
| GPT Live Transcribe (`gpt-live-transcribe`) | While you hold fn | Low (default), Medium, High or Extra high delay. Higher delays allow more context. |
| GPT Transcribe (`gpt-transcribe`) | One full recording on release | No additional settings |
| GPT-6.3 Astra (`gpt-6.3-astra`) | One full recording on release via Responses with `store: false` | **Extra thinking** raises reasoning effort from low to high. It can take longer and use more API credit. |

Each model uses your OpenAI key. Model availability and pricing depend on your OpenAI account. You can compare your options in **Calibrate Dictation…** without changing your everyday choice.

- **Dictation notes** save automatically on this Mac and supplement the transcription context for each model and retry. Keep them concise (up to 1,000 characters). Oversized edits show an error and preserve the previous usable notes. Changes apply to the next dictation without interrupting a current hold or finalisation.
- **Glow intensity** offers eleven levels displayed as 0% (faint) to 100% (fuller), with the original appearance at 50%. The preview uses no microphone. Changes save automatically, apply smoothly during a hold, and respect Reduce Motion; the blue finishing animation stays unchanged.
- **Verify** checks a live session or looks up the selected recording model without opening the microphone or sending audio. Model lookup checks visibility only. Only accepted keys are saved to Keychain. Settings rechecks stored keys on opening and when you switch models.
- **Show / Hide** reveals only the draft key. A saved key shows its last four characters. **Remove** deletes On Air’s Keychain entry and prevents the legacy `~/.env` fallback from re-importing it; it does not revoke the key at OpenAI or modify `~/.env`.

Notes are context hints, not a separate AI cleanup step or a guarantee of exact wording. The local version-number formatter still runs after transcription.

The signed functional Release build is installed at `/Users/danbarclay/Applications/On Air.app`.

## macOS setup

On first launch, a native setup window follows the supplied On Air Onboarding design. It can be closed at any time and reopened from **Set up On Air…** in the menu bar until setup is completed. Finishing setup removes that menu item immediately and on subsequent launches.

1. **Microphone** requests the native permission when its switch is clicked. Previously denied access opens Privacy & Security → Microphone; restricted access explains that administrator help is needed.
2. **Accessibility** opens the relevant privacy pane so you can enable On Air. On macOS 27 this pane is named **Device Control and Data Access**. Accessibility covers both the existing global fn monitor and pasting; On Air does not request separate Input Monitoring access.
3. **OpenAI API key** is saved in Keychain after checking access for the selected model. Existing keys are reused and verified automatically. There is no recording or audio transmission during verification.

These are the only required setup tasks. The next screen also offers **Dictation notes — Optional**, above the API key as in the design. Notes can be left blank and save immediately to the same preference shown in Settings. Already-granted permissions are skipped; a stored key is verified automatically, then **Continue** leaves time to review notes. Existing notes and credentials are preserved.

The window retains the HTML’s 540 × 500 layout, compact switches, and red-glow → blue-waveform → checkmark sequence. Permission rows reflect live macOS status, including changes made while System Settings is frontmost. A click, a return to the app, or a cached permission callback never counts as a grant. **Done** rechecks both permissions and the verified key. The finish animation is decorative; only fn can start recording. On the ready screen, holding fn depresses the illustrated key and makes the checkmark and bottom glow pulse red with your voice. Releasing fn shows a blue waveform until transcription finishes, then restores the checkmark. Reduce Motion preserves static colour feedback without pulsing or morphing.

Changing fn / Globe to **Do Nothing** is not required. If the emoji picker or another macOS action interferes with dictation, that preference can be changed in System Settings → Keyboard as optional troubleshooting. It is not part of onboarding.

Completed setup is remembered. Subsequent launches reopen setup if a required permission or stored key is missing. Both setup and Settings can remain open without one closing the other's application menu or cancelling its key verification. System Settings links include manual navigation guidance if opening fails.

## Interaction

- Only fn-down starts a hold; only fn-up finishes one. No toggle, Escape control, or start/stop button.
- Pressing another key during the hold leaves that shortcut untouched and discards the dictation on release.
- Taps shorter than 150 ms fade without a processing phase.
- One hold at a time. Fn presses during the blue phase are ignored until a fresh press after it finishes.
- The overlay is click-through, never takes focus, and stays on the destination window's display for the entire cycle. It also appears over full-screen apps.
- The system-selected microphone is pinned for each hold with an `AVCaptureSession`. A disconnected input or capture failure stops capture instead of silently changing microphones mid-hold.
- The microphone stops immediately on release. Late permission replies and queued audio callbacks cannot restart it.
- Sleep, session lock, or a display configuration change clears the overlay and stops capture.
- The red glow subtly varies its height and pulse intensity across the screen. Voice level drives the strength; a smooth decorative drift gives each hold a different starting balance. This is not sound-source tracking.
- Reduce Motion uses a quiet, static glow and line with colour/opacity transitions.
- Fn-down fixes the destination for that dictation. Clicking another app or another field while recording or awaiting transcription does not retarget the words. Once the final transcript is ready, On Air makes one bounded attempt to restore the original app, window and field, gives delayed activation time to settle, verifies the target, then pastes. Background text updates and moving caret offsets do not invalidate the original field; replacement selections must still contain the same selected words at the same range. Temporary accessibility failures are retried within that bounded attempt. It never forces focus back during recording. Keyboard input into the original field, changed replacement selections, closed windows, secure fields, unverifiable targets and fresh input during restoration use the existing **Copy transcript** action. The recording UI is unchanged.
- Clipboard items and formats are restored after ⌘V; a newer user copy is never overwritten.
- For an ordinary caret insertion in a readable field of up to 65,536 UTF-16 units, On Air compares a temporary in-memory fingerprint of the field immediately before and after paste. If the text and caret are still unchanged after two 350 ms intervals, it tries once more. It rechecks the original field, keyboard and clipboard before sending. New input, a focus interruption or an uncertain result prevents replay. A second miss leaves **Copy transcript** available. Large fields, unreadable fields, replacement selections and direct Unicode input keep single-attempt delivery. Field text and fingerprints stay on the Mac and are never logged or saved.
- If the clipboard cannot be fully preserved, ordinary single-line dictation uses Unicode keyboard input without changing the clipboard. Multiline/control text uses **Copy transcript** instead. The same destination and modifier checks apply; compatibility of direct input depends on the receiving app.
- On API failure or timeout (20 seconds for transcription, 90 seconds for Astra), one failed clip stays in memory for up to five minutes for **Retry transcription**. Retry uses Astra when selected and GPT Transcribe otherwise. You can switch models before retrying. Retry never activates the microphone. A new hold, success, sleep/lock, or quitting clears the failed audio. Up to five uninserted transcripts stay in memory for five minutes each, including across new holds and successful dictations; **Copy transcript** consumes them oldest first. Sleep/lock or quitting clears them. No transcript history is written to disk.
- Capture retention is bounded to eight minutes per hold; ordinary dictations are expected to be 10–60 seconds. The socket stays warm while the app is running; the microphone does not.

## Release pipeline

GitHub Actions checks app, project, test, and app-pipeline changes with core tests and a universal unsigned DMG build. Website/docs-only changes skip app CI. Version tags trigger Developer ID signing, Apple notarization, and GitHub Releases publication after verification. Manual runs can produce a notarized artifact without publishing.

Each release includes a versioned DMG and an identical `On-Air.dmg` for the website's [permanent latest-stable download link](https://github.com/barclayd/on-air/releases/latest/download/On-Air.dmg), which starts working after the first stable release is published. Older versions remain on [GitHub Releases](https://github.com/barclayd/on-air/releases). See [release setup and instructions](docs/RELEASING.md) for the Apple credentials and versioning.

## Regression tests

```sh
Tools/test.sh
```

Runs app-process E2E tests and two visual regression tests covering twelve reference images and the glow intensity scale, plus checks for onboarding, settings, credential parsing, PCM/WAV framing, version formatting, clipboard preservation, and focus recovery. Coverage includes first-launch setup, permission denial/revocation, key-gated readiness, preservation of saved notes/keys, automatic reuse of existing access, optional notes review and validation, shared-window lifecycle, native Settings commands, notes persistence, key verification/removal, safe settings changes during dictation, final-only pasting, formatted versions in live/retry/Copy results, changed focus, failure/retry, fn handling, permissions, lifecycle interruptions, and native overlay rendering. Each E2E test launches a fresh app with controlled keyboard, microphone, transcription, credentials, and insertion inputs. It does not record you or call OpenAI. Test controls are excluded from normal Debug and Release builds.

Requires Xcode and a logged-in macOS desktop session. Test logs and window captures go to `.build/e2e/`. See [testing documentation](docs/TESTING.md) for coverage, limitations, focused runs, and updating visual references.

## Visual verification

`Tools/RenderPreview.swift` renders the same native SwiftUI Canvas used in the app into recording/processing previews. This is an offline development tool, not another way to activate recording.

```sh
mkdir -p .build/previews
xcrun swiftc -parse-as-library \
  OnAir/Overlay/GlowFrame.swift OnAir/Overlay/GlowRenderer.swift \
  Tools/RenderPreview.swift -o .build/render-preview
.build/render-preview .build/previews
```

See [benchmark results](docs/BENCHMARKS.md), [testing details](docs/TESTING.md), [product decisions](docs/DECISIONS.md), and the [distribution recommendation](docs/DISTRIBUTION.md).

### In-app updates

On Air integrates Sparkle 2.10.0. **Check for Updates…** is available in the Updates section in Settings and the application menu while Settings is open. The menu bar dropdown stays uncluttered with Settings and Quit. Automatic daily checks can be switched off; downloading and installing remain user-controlled. Background discoveries add a quiet reminder in Settings and the application menu without activating the app. Restart waits for recording, transcription, and pending Copy/Retry work to finish.

Updates preserve the app's identity, saved preferences, and Keychain service. Versions through 1.0.6 require one manual replacement to gain this updater. See [update behavior and validation](docs/UPDATING.md) and [release operations](docs/RELEASING.md).
