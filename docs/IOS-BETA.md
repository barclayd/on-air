# On Air iPhone beta

The iOS 18+ app, keyboard and Live Activity are in the `OnAirPhone` scheme.
Use your own OpenAI key in Setup; it is verified before being saved to the
iPhone's device-only Keychain. No key belongs in the repository or build settings.

## Trying the beta

1. First launch opens a two-step introduction. Tap **How it works** for a
   silent preview without credentials or microphone access. Tap **Allow** in
   the Microphone row to request access. A denial leaves a link to Settings.
2. Choose **Set up keyboard**. In the main iOS Settings list, go to
   **General → Keyboard → Keyboards → Add New Keyboard**. Add **On Air**,
   then tap its entry and enable **Allow Full Access** for dictation. Return
   to On Air and tap **Continue**. This acknowledges the guide, without
   assuming iOS granted access. Add optional dictation notes, enter an
   OpenAI API key and tap **Verify**. Successful setup plays the Mac
   completion animation. Skip and Reduce Motion both lead to the globe tip.
   Existing users with a saved key and permission go straight to the practice
   field. The keyboard guide and preview remain available under **Setup**.
3. Place the cursor in your app and select On Air from the keyboard list.
   Choosing the keyboard starts one dictation; there is no enable/disable switch.
4. Tap **Done** to finish the current dictation immediately. The red
   listening glow rises with speech and settles in pauses. The travelling
   wave only appears during blue transcription. Reduce Motion keeps it still.
   After insertion the keyboard returns directly to typing. VoiceOver still
   announces delivery.
   Choosing On Air again starts a new turn.
5. Repeated selection notifications from an unchanged message composer
   allow automatic insertion. If the host changes the field, edits the text,
   moves the cursor or cannot confirm the destination, the keyboard keeps
   listening. After Done, place the cursor and tap **Insert
   transcript**. On Air cannot safely refocus another app's input on iOS.
6. Hiding or switching keyboards cancels the turn and discards audio. Locking
   also cancels an active turn; starting a new turn requires an unlocked phone.
   The gated background session remains available. Dismiss On Air's Live Activity
   or close On Air to release the microphone; interruptions and route changes
   release it as well.

## Choosing a model

Open **On Air → Setup → Dictation**. On iPhone, a fresh install or upgrade
from build 13 starts with **GPT-6.3 Astra** and **Extra thinking** on. Astra
transcribes the recording after Done. Extra thinking uses high reasoning
effort and can increase waiting time and API cost. Turning it off uses low
effort. The Mac default stays the same.

**GPT Live Transcribe** streams as you speak and offers Low, Medium, High
and Extra high delay. **GPT Transcribe** uses the complete recording. On Air
remembers the selected model, Live delay and Astra switch on this device.
The keyboard, Shortcuts and Control Centre all use this choice. Change it
between dictations. If the key lacks access to a model, choose another in
Setup before recording again.

## Music and videos

Open **On Air → Setup → Other audio**. The choice applies to the next
recording and stays on this iPhone.

- **Pause** is the default. When iOS reports primary audio playing, On Air
  requests an interruption for the recording. Done tells iOS that playback
  can resume immediately, even while the transcript is pending. The player
  decides whether to resume. Some apps need another tap on Play.
- **Lower volume** keeps the audio playing and asks iOS to turn it down
  while recording. On Air also uses this behaviour when iOS declines the
  pause request or reports no primary playback.

## Tuning the red light

In **On Air → Setup → Glow sensitivity**, try the 70% default, then change
the percentage in 5% steps. The preview uses simulated speech. The next
dictation uses your saved setting in the keyboard and app, including when
the microphone is already ready. Speak softly, emphasise a few words, then
pause. The light should rise and brighten on speech and settle in the gaps.
Only the visuals change. Reduce Motion keeps the glow still.

## Brief connection losses

On Air keeps the current turn in memory while you speak. If the connection
drops, keep speaking and tap Done as usual. On a connection error, timeout or
HTTP 408, 502, 503 or 504, the keyboard shows **Reconnecting…** and can make up
to two additional requests using the complete recording. Astra keeps the same
Extra thinking setting. Both Transcribe models use GPT Transcribe for replay.
Each request may use API credit.
A lost response does not prove the server did not process a request.

The delays are one and three seconds. If iOS reports no network route, each
wait can extend to ten seconds. Before each request, the original keyboard
must confirm the same document and cursor context for that attempt. Leaving
the keyboard or changing fields prevents further automatic requests. Direct
app dictation requires the app to be active. Cancellation and locking discard
the turn. A completed result still passes the normal insertion checks.

Once a dictation ends, On Air discards its audio. If there is no speech or
the automatic attempts fail, tap **Record again** to start a new recording.
Switching away and selecting On Air again also starts fresh with a ready
microphone. Neither action resubmits the previous recording. Unavailable
credentials, rate limits, empty audio and storage errors never trigger replay.

## Troubleshooting the beta

The **Allow** button in the Microphone row is the only way the app
requests microphone consent. Returning from the keyboard does not trigger the
permission dialog. Full Access is a separate iOS keyboard setting. If the
microphone stops unexpectedly, open On Air to reconnect it, then return
to your message and select the keyboard again.

After a stall or crash, reopen On Air and choose **Setup → Dictation
diagnostics → Share report**. Review the report before sharing and include a
short description of the last action. **Clear report** removes local events.
The app and keyboard each keep up to 64 events in separate protected files in
the backup-excluded App Group. Each write drops entries older than 24 hours
from that file. Reports exclude older events even before another write. The
keyboard can only write events with Full Access. There is no automatic upload.

The report includes the current app build and iOS version. Relative times start
at the oldest displayed event. Command receipts measure time since the command
was created. Recording and initial ready events measure time to first audio.
Retry waiting and retry sent show the attempt number. Retry stopped means
the destination or network was no longer available. Result saved measures
time since finalisation began. An inputUnchanged event
means the host repeated an input notification for the same document and cursor
context. A destinationChanged event means the keyboard could no longer confirm
that context. Neither event contains field values. Insertion requested means
the keyboard called the host's insertion API. It cannot prove that the host
accepted the edit. When iOS delivers MetricKit diagnostics the app records only
the numeric crash signal or hang duration at receipt. Delivery may be delayed
or unavailable. Reports contain no audio, transcripts, field contents, key
values, host names, account identifiers or raw Apple payloads.

## Why the microphone session stays active

Apple does not allow keyboard extensions to access the microphone directly,
including with Full Access ([Apple keyboard capabilities](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)).
[Wispr Flow documents](https://wisprflow.ai/enterprise-privacy) that its iOS
background mode retains microphone capture to avoid switching apps per dictation.
On Air uses the same architecture: finishing setup prepares an audio session in
its containing app, then the keyboard sends commands over protected shared storage.
Done closes the audio gate before transcription. Idle samples are discarded before PCM conversion, retention
or networking. The orange iOS microphone indicator therefore remains visible.

The ready session always mixes with other apps. To pause primary playback
On Air requests a nonmixing session. When recording ends, it stops the engine,
[notifies interrupted apps](https://developer.apple.com/documentation/avfaudio/avaudiosession/setactiveoptions/notifyothersondeactivation)
and prepares a mixing session again if the keyboard needs it. If iOS refuses
to restart the microphone, the completed recording can still be transcribed.
Open On Air to reconnect for a new turn.

Lower volume keeps the engine running between turns. On the built-in microphone and speaker, On Air uses
[Apple voice processing](https://developer.apple.com/videos/play/wwdc2023/10235/)
for echo cancellation. It requests maximum attenuation of other apps while
recording, including pauses, and minimum attenuation while ready or transcribing.
Done changes the level immediately, before any network recovery. Cancelling,
switching away or locking the phone also ends the recording.

Other routes and devices that cannot start voice processing use the session's
[temporary ducking option](https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/duckothers)
and request echo cancellation where available. If iOS refuses to clear the
volume reduction, On Air releases the session. Reopen On Air to prepare the
microphone in that case. The system controls the actual level. On Air never
moves the volume slider or sends playback commands.
There are no enable switches or session-duration controls.

A terminated app or released audio session still needs a foreground start.
Open On Air, then return to your text field. The extension only offers to
open Settings. If dictation is unavailable, **Type instead** provides local
letters, numbers, punctuation, space, return and delete without Full Access
or a network request. Text goes directly to the current field. Use the
microphone key to return to dictation or the globe to change keyboards.
An established session has no handoff expiry and is reused after Done,
keyboard changes and locking. Background resumption, routes, battery impact and
cross-app insertion still need physical-device checks. Active dictations and
completed transcript delivery are each limited to five minutes.

To check playback on a physical iPhone, start a spoken video through the
built-in speaker and open On Air. Confirm playback continues while it is ready.
Dictate into an empty draft twice with each setting. Check for a pause or a
volume drop during recording, resumption when the panel turns blue and no
words from the video in the draft. Repeat, switching keyboards mid-recording. Confirm that selecting On Air
again starts another recording. With headphones connected, check that playback
stays on the headphones. The simulator checks the requested processing levels
with synthetic input and the fallback options on an inactive audio session.
It cannot measure the speaker level.

Diagnostics distinguish a pause request (`mediaPauseRequested`), a refused
request (`mediaPauseUnavailable`), release (`mediaResumeRequested`) and a
failed microphone restart (`readyRestartFailed`). For volume reduction they
record whether the session reports the request at recording start
(`duckingEnabled` or `duckingUnavailable`) and when it clears (`duckingEnded`).
`voiceProcessingEnabled` indicates the voice-processing input node is active.
`echoCancellationEnabled` indicates voice processing or active session echo cancellation.
These events cannot confirm how loud another app sounded.

The Shortcuts/Action Button intent and Control Centre button
start or finish dictation through the containing app and require a Live Activity
for background starts. Their physical-device behaviour remains to be checked.

The keyboard compares a short-lived, process-local fingerprint of the input
before and after the cursor and the selection. It checks the system document
identifier separately. Neither the fingerprint nor any input text goes into the
shared session or the diagnostic report. A missing document identifier disables
automatic insertion for the rest of that turn, including during field changes.

## Local checks

```sh
Tools/test-ios.sh
Tools/test-core.sh
python3 -m unittest discover -s Tools/IOSReleaseTests -v
```

Set `IOS_SIMULATOR_UDID` to use a specific simulator; otherwise the script creates
or reuses its isolated `On Air CI` simulator. The CI job runs these same checks.
`OnAirInputFixture` is a separate simulator presentation/input fixture: its
recording levels are synthetic, and it never uses the microphone or OpenAI.
It is not embedded in the iPhone app or its archive. Launch the fixture with
`--preview-keyboard-session` to compare 15%, 70% and 100% sensitivity using
the same simulated speech pattern over three dictations.

The portable package includes transcription, formatting, rendering and session
contracts. Mac targets import it; standalone compiler checks compile the same
sources directly. Credentials and OS input/audio ownership remain platform-specific.

## Exercising the installed extension

For a separate simulator-only integration check, build the scheme with
`xcodebuild -project OnAir.xcodeproj -scheme OnAirPhone -destination "id=$IOS_SIMULATOR_UDID" -derivedDataPath .build/keyboard-host build-for-testing`.
Keep simulator signing enabled for App Groups. Use a fresh, dedicated simulator
and install both OnAirPhone.app and OnAirInputFixture.app from its Debug products.
Add the keyboard in simulated Settings and check the Full Access instructions
before enabling that permission. Try **Type instead** and test shift, numbers and delete in the fixture. Launch the fixture with
`xcrun simctl launch "$IOS_SIMULATOR_UDID" com.danbarclay.onair.ios.fixture --host-keyboard`.

The fixture owns the production coordinator in the foreground and supplies
synthetic loud and quiet passages and a fixed synthetic response. It shares the simulator's session
directory with the actual extension. Use the globe to select On Air, wait for
Listening, tap Done and check for exactly one insertion and a return to typing.
Alternate fields for 20 turns. Change fields mid-turn and verify that no text
appears until Insert transcript is tapped. Switch keyboards while listening
and verify that capture ends. Quit the fixture before opening On Air. Test the
report and clear controls separately. This does not test iPhone background
scheduling, a real audio route, a live API request or a third-party host.

Add `--drop-connection` to `--host-keyboard` to simulate a live disconnect,
a timeout on the first file request and recovery on the second. Confirm one
insertion and a return to typing. Change the field during Reconnecting and
verify that the keyboard stops automatic recovery and offers **Record again**.

Launch the host with `--host-keyboard --empty-turns` to simulate two recordings
with no speech detected. Choose On Air, tap Done, then **Record again**. After
the second Done, switch away and select On Air again. Both paths must start a
fresh turn and only the third recording should insert text.

On a clean simulator, open a built-in Messages sample conversation and focus
the composer. Launch the fixture with both `--host-keyboard --test-other-host`
and immediately return to Messages. The simulator fixture requests up to
18 seconds of background execution to drive the installed extension. Select
On Air and tap Done. Verify one automatic insertion without sending anything.
Repeat with an existing draft, then move the cursor during a turn and verify
insertion waits for a tap. This exercises the real Messages composer with a
simulated audio source. The fixture is excluded from the TestFlight app.

## Before a public release

This is an internal build. Check fresh setup, upgrading with a saved key,
larger text, Reduce Motion, real microphone handoff, playback and keyboard
switching with Full Access off and on. Review the [extension requirements](https://developer.apple.com/app-store/review/guidelines/#extensions),
privacy disclosures, third-party AI consent and reviewer access before any
App Store submission.

## Validation status

The original implementation passed twenty portable transport, insertion and real PCM
mailbox checks, the existing Mac core checks, iPhone simulator UI checks and
a Mac Debug build. The Mac E2E run covered 75 tests; a blue endpoint rounding
regression found there was fixed and both visual checks rerun successfully with
the original baselines. Development signing now succeeds for the app and both
extensions with the shared App Group.
A production-coordinator regression executes twenty keyboard command cycles with
synthetic PCM and controlled transcription. It checks one engine activation,
no idle PCM or network appends, fresh destination IDs per turn, Done, lost keyboard
leases, lock cancellation and explicit session shutdown. One-shot app dictation
still releases the engine on Done.

The original simulator checks covered presentation and setup. The separate host check exercises actual keyboard insertion on the simulator. Startup failure/recovery and permission revocation use the production coordinator with controlled audio/network boundaries. Stale connection status preserves the last known consent and error; it never serves as proof of live capture. Optional Live Activity creation cannot block keyboard dictation. Native permission actions distinguish undecided, allowed and denied access.

On an existing installation, Apple does not repeat a permission prompt that was already answered. Check **Setup → Microphone** for the current status. After a startup failure, **Reconnect microphone** prepares capture in the foreground. A call or another higher-priority audio session may need to finish first. Startup failure events in the shared report include only a numeric code and elapsed time.

The initial development beta was installed on the paired iPhone Duo. Exact
build availability and TestFlight delivery status are recorded on the
[implementation PR](https://github.com/barclayd/on-air/pull/30). Twenty consecutive
real dictations, audio routes/interruptions, energy use, lock handling and real
host-app compatibility still need acceptance checks. Follow the matrix in
[the approved plan](IOS-BETA-PLAN.md).


The [iOS release instructions](RELEASING.md#internal-iphone-beta) describe local
account-based delivery and the separate internal-only CI workflow. Build
provenance records the exact source, all three signed targets and the IPA hash;
an upload alone does not establish internal tester access.

Completed text uses a protected, backup-excluded App Group file for delivery.
It expires after five minutes and is deleted when consumed or on the next
execution after expiry. Raw audio is never written to disk. Audio is released
after completion, cancellation or terminal failure. Ordinary
typed text and surrounding field content are not sent to the app or OpenAI.
