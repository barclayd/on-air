import type { Guide } from '../guides.ts'
import { guidePath, guides } from '../guides.ts'
import { routes } from '../routes.ts'

export const articles = {
  'mac-dictation-openai-key': Setup,
  'dictate-coding-prompts': Coding,
  'compare-dictation-models': Models,
  'on-air-vs-wispr-flow': Comparison,
} satisfies Record<Guide['slug'], () => () => unknown>

function Setup() {
  return () => (
    <>
      <h2>Before you download</h2>
      <p>
        On Air runs on macOS 14 or later and has no subscription. You pay OpenAI for the API calls
        you make. A ChatGPT subscription and an API account have{' '}
        <a href="https://help.openai.com/en/articles/8156019">separate billing</a>. Check your API
        credit and model access before your first recording.
      </p>
      <h2>Connect your Mac</h2>
      <ol>
        <li>
          Download the disk image, open it and drag On Air to Applications. Launch that copy.
          Keeping one copy makes it easier to recognise the app in System Settings.
        </li>
        <li>
          Allow <strong>Microphone</strong> for recording and <strong>Accessibility</strong> so On
          Air can detect fn and paste into the original field. On newer Macs the privacy panel may
          say <strong>Device Control and Data Access</strong>.
        </li>
        <li>
          Open your <a href="https://platform.openai.com/api-keys">OpenAI API keys</a> page. Create
          a dedicated key and paste it into the OpenAI key field in On Air. Verify it. On Air saves
          the key in macOS Keychain.
        </li>
      </ol>
      <p>
        Leave Dictation notes empty at first. If a name keeps coming out wrong, add a short example
        with the spelling you use. The notes travel to OpenAI with your audio. Keep secrets out of
        them.
      </p>
      <h2>Try a sentence in Notes</h2>
      <p>
        Click into a new note. Hold fn, say the sentence below and release. The red glow means the
        microphone is listening. Wait for the blue light to clear before you type.
      </p>
      <blockquote>Move our review to Thursday and keep Friday free.</blockquote>
      <p>
        If the field stays empty, look for <strong>Copy transcript</strong> in the menu bar. Check
        the destination before pasting. A failed transcription instead offers{' '}
        <strong>Retry transcription</strong>, which sends the clip again and can use additional API
        credit.
      </p>
      <p>
        Once that works, <a href={guidePath(guides[2])}>compare models on your voice</a> or read
        about <a href={routes.privacy.href()}>what stays on your Mac</a>.
      </p>
    </>
  )
}

function Coding() {
  return () => (
    <>
      <p>
        Let the editor handle exact spelling. Use your voice for the change, the boundary and the
        evidence you want back. This is especially useful when a short request contains a file path,
        a function name and a couple of exceptions.
      </p>
      <h2>Start with an unsent draft</h2>
      <p>
        In Codex or Cursor, click in the message composer. Type the path and symbol, or use the
        editor’s file picker to attach context. For a practice run, use a blank note and this
        fictional example.
      </p>
      <p>
        <code>src/cart/totals.ts · calculateTotal()</code>
      </p>
      <p>
        Put the caret on the next line. Hold fn, speak the rest in one go, then release and wait for
        the text.
      </p>
      <blockquote>
        Find out why the discount applies twice when I remove a coupon and add it again. Write a
        failing test first. Don’t change the checkout code yet.
      </blockquote>
      <h2>Check three things before sending</h2>
      <ol>
        <li>
          <strong>Scope.</strong> Does the file or symbol still point at the cart? A similarly named
          function in checkout could send the agent to the wrong place.
        </li>
        <li>
          <strong>Order.</strong> Removing and then adding a coupon is the reproduction step.
          Swapping the verbs changes the bug.
        </li>
        <li>
          <strong>Permission.</strong> Losing “don’t” turns a request for a test into permission to
          edit production code. Read that sentence twice.
        </li>
      </ol>
      <h2>When the composer stays empty</h2>
      <p>
        On Air remembers the field you started in. Switching windows or typing while it finishes can
        prevent an automatic paste. Check the original draft, then use{' '}
        <strong>Copy transcript</strong> from the menu bar if needed. If an editor can’t accept a
        paste, dictate in Notes and copy the reviewed text across.
      </p>
      <p>
        If the same term trips you up repeatedly, put a non-sensitive spelling example in Dictation
        notes. Keep tokens, private paths and customer details out of spoken prompts. On Air sends
        audio and notes to OpenAI.
      </p>
    </>
  )
}

function Models() {
  return () => (
    <>
      <p>
        A missed comma is easy to fix. A missed “never” can reverse a request. When you compare
        dictation models, decide which mistakes would make you stop and retype a sentence.
      </p>
      <h2>Pick a starting point</h2>
      <ul>
        <li>
          <strong>GPT Live Transcribe</strong> streams while you speak. Start with Low delay for
          quick exchanges. Try a higher delay to give the model more context.
        </li>
        <li>
          <strong>GPT Transcribe</strong> gets the whole recording when you release fn. It’s a
          simple way to try a full recording without tuning a delay.
        </li>
        <li>
          <strong>GPT-6.3 Astra</strong> also gets the whole recording. Extra thinking increases
          reasoning effort and may use more time and API credit. Try it on longer instructions with
          several conditions.
        </li>
      </ul>
      <h2>Record once for all three</h2>
      <p>
        In the On Air menu, choose <strong>Calibrate Dictation</strong>, then{' '}
        <strong>All three models</strong>. Check your Live delay, Astra setting and Dictation notes
        first. Calibration uses those settings and your own API key. Each take can make three paid
        requests.
      </p>
      <p>
        Read a few prompts naturally. If you misread one, retake it. Each model receives the same
        audio for that take, so your pace, microphone and background noise stay the same.
        Calibration keeps the results in its window without pasting them into another app.
      </p>
      <h2>Read the result like an editor</h2>
      <p>
        For each changed transcript, mark whether the meaning survived. Imagine saying the following
        at the end of a long request.
      </p>
      <blockquote>Only update the staging server after both checks pass.</blockquote>
      <p>
        “After the checks pass” might be fine in context. “Before both checks pass” reverses the
        order. Both can look like small differences in a word error score.
      </p>
      <p>
        Open <strong>See results</strong>. Compare meaning first and check for missing results. If
        two options are close, compare word errors and the median delay from releasing fn to getting
        final text. Use <strong>Copy scores</strong> to save the summary before closing. Changing
        your everyday model is optional.
      </p>
      <p>
        Try a second round on another day before settling on a winner. Your voice, vocabulary and
        tolerance for delay matter more here than somebody else’s leaderboard.
      </p>
    </>
  )
}

function Comparison() {
  return () => (
    <>
      <p>
        Choose On Air if you already use the OpenAI API and want to compare transcription models on
        your Mac. Choose Wispr Flow if you prefer a managed account, a weekly free allowance or
        dictation across several devices.
      </p>
      <p>
        <small>
          Product comparison by On Air · 20 December 2026 · Based on published features, without a
          head-to-head accuracy test.
        </small>
      </p>
      <h2>What do you pay for?</h2>
      <p>
        On Air is a free Mac download. You supply an API key and pay OpenAI for the requests you
        make. Your bill depends on the models, audio and settings you use. Comparing three models
        sends each take to all three.
      </p>
      <p>
        <a href="https://wisprflow.ai/pricing">Wispr Flow’s plans</a> include a weekly allowance on
        the free tier. Pro offers unlimited dictation. If you only dictate a few short messages, try
        the free allowance before deciding whether a paid plan makes sense.
      </p>
      <h2>How do you tune it?</h2>
      <p>
        On Air gives you three models, a delay control for live transcription, Extra thinking for
        Astra and optional notes for recurring names. Its{' '}
        <a href={guidePath(guides[2])}>calibration tool</a> lets you compare one recording across
        models.
      </p>
      <p>
        Flow’s <a href="https://docs.wisprflow.ai/articles/3152211871">setup</a> starts with signing
        in and practising a shortcut. It offers a personal dictionary and snippets. For a phrase you
        repeat dozens of times a day, a saved snippet may be more useful than changing the
        transcription model.
      </p>
      <h2>Where does the recording go?</h2>
      <p>
        Both workflows need a connection. On Air sends audio and any Dictation notes to OpenAI using
        your key. Wispr processes dictation in the cloud. Read{' '}
        <a href={routes.privacy.href()}>On Air’s privacy notes</a> and{' '}
        <a href="https://docs.wisprflow.ai/articles/3467817258-security-and-compliance-faq">
          Wispr’s data controls
        </a>{' '}
        before using either at work.
      </p>
      <h2>A five-minute test</h2>
      <p>
        Quit one app while testing the other so shortcuts don’t compete. Use the same microphone.
        Read a short message, an instruction with a date and a sentence containing an unusual name.
        Count the corrections you make and the time it takes to get a sendable draft. Repeat in the
        app where you actually write.
      </p>
    </>
  )
}
