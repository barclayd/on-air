import { css } from 'remix/component'

import { downloadUrl, guidePath, guides } from '../guides.ts'
import { Document, linkStyle, pillStyle } from './document.tsx'
import { PushToTalk } from './public/push-to-talk.tsx'
import { ScrollStory } from './public/scroll-story.tsx'
import { bezel, headline, lede } from './public/styles.ts'

const FEATURES = [
  {
    title: 'Your key.',
    body: 'On Air is free to download. OpenAI bills API usage to your account.',
  },
  {
    title: 'Your voice.',
    body: 'Compare three models on the same recording and pick the one that suits you.',
  },
  {
    title: 'Just light.',
    body: 'No windows, menus or timers. A soft glow tells you it’s listening.',
  },
]

export function LandingPage() {
  return () => (
    <Document>
      <main>
        <ScrollStory />

        <section mix={css({ padding: '140px 24px 120px', textAlign: 'center' })}>
          <h2 mix={headline}>Try it.</h2>
          <p mix={[lede, css({ marginTop: '14px' })]}>
            Hold the screen below or hover and hold space. This demo uses sample text and leaves
            your microphone off.
          </p>
          <div mix={laptopStyle}>
            <div mix={[bezel, lidStyle]}>
              <PushToTalk />
            </div>
            <div aria-hidden="true" mix={baseStyle}>
              <div mix={baseShadowStyle} />
              <div mix={baseBodyStyle} />
              <div mix={baseNotchStyle} />
            </div>
          </div>
        </section>

        <section aria-label="Features" mix={featuresStyle}>
          {FEATURES.map(({ title, body }) => (
            <div key={title}>
              <h3
                mix={css({
                  margin: 0,
                  fontSize: '28px',
                  fontWeight: 700,
                  letterSpacing: '-0.02em',
                })}
              >
                {title}
              </h3>
              <p
                mix={css({
                  margin: '10px 0 0',
                  fontSize: '17px',
                  color: 'var(--muted)',
                  lineHeight: 1.45,
                })}
              >
                {body}
              </p>
            </div>
          ))}
        </section>

        <section id="download" mix={downloadStyle}>
          <h2
            mix={css({
              margin: 0,
              fontSize: 'clamp(56px, 8vw, 104px)',
              fontWeight: 700,
              letterSpacing: '-0.045em',
              lineHeight: 1,
            })}
          >
            On Air
          </h2>
          <p mix={[lede, css({ marginTop: '16px' })]}>Hold fn. Speak. Let go.</p>
          <a
            href={downloadUrl}
            data-download="footer"
            mix={[
              linkStyle,
              pillStyle,
              css({
                display: 'inline-block',
                marginTop: '36px',
                padding: '14px 28px',
                fontSize: '17px',
              }),
            ]}
          >
            Download for Mac
          </a>
          <p mix={css({ fontSize: '14px', lineHeight: 1.6, color: 'var(--muted)' })}>
            macOS 14+ · Free download ·{' '}
            <a
              href={guidePath(guides[0])}
              mix={css({ color: 'inherit', textUnderlineOffset: '3px' })}
            >
              OpenAI API key required
            </a>
            <br />
            OpenAI bills usage separately.
          </p>
        </section>
      </main>
    </Document>
  )
}

const laptopStyle = css({
  width: 'min(1040px, 84vw)',
  margin: '28px auto 0',
  display: 'flex',
  flexDirection: 'column',
  alignItems: 'center',
})

const lidStyle = css({
  width: '100%',
  aspectRatio: '16 / 10.4',
  padding: '10px 10px 0',
  borderBottom: 0,
  borderRadius: '22px 22px 0 0',
  display: 'flex',
  flexDirection: 'column',
})

const baseStyle = css({ position: 'relative', width: '106%', aspectRatio: '100 / 2.6' })

const baseShadowStyle = css({
  position: 'absolute',
  left: '4%',
  right: '4%',
  bottom: '-38%',
  height: '70%',
  borderRadius: '50%',
  background: 'rgba(0, 0, 0, 0.75)',
  filter: 'blur(10px)',
})

const baseBodyStyle = css({
  position: 'absolute',
  inset: 0,
  borderRadius: '3px 3px 2.2% 2.2% / 3px 3px 100% 100%',
  background: [
    // A highlight along the top edge, then shading rolling off each side.
    'linear-gradient(180deg, transparent 16%, rgba(255, 255, 255, 0.18) 16%, rgba(255, 255, 255, 0.18) calc(16% + 1px), transparent calc(16% + 1px))',
    'linear-gradient(90deg, rgba(0, 0, 0, 0.28), transparent 1.6%, transparent 98.4%, rgba(0, 0, 0, 0.28))',
    'linear-gradient(180deg, #c9c9cd 0%, #a3a3a8 9%, #86868b 16%, #7b7b80 45%, #69696e 78%, #4a4a4e 100%)',
  ].join(', '),
  boxShadow: 'inset 0 1px 0 rgba(255, 255, 255, 0.7), inset 0 -1px 1px rgba(0, 0, 0, 0.35)',
})

// The thumb scoop for opening the lid.
const baseNotchStyle = css({
  position: 'absolute',
  left: '50%',
  top: 0,
  width: '14.5%',
  height: '52%',
  transform: 'translateX(-50%)',
  borderRadius: '0 0 12px 12px / 0 0 70% 70%',
  background: 'linear-gradient(180deg, #5c5c61 0%, #7d7d82 55%, #8e8e93 100%)',
  boxShadow: 'inset 0 2px 3px rgba(0, 0, 0, 0.45), inset 0 -1px 0 rgba(255, 255, 255, 0.25)',
})

const featuresStyle = css({
  display: 'grid',
  gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))',
  gap: '56px',
  width: 'min(1040px, 88vw)',
  margin: '0 auto',
  padding: '40px 0 0',
})

const downloadStyle = css({
  position: 'relative',
  overflow: 'hidden',
  padding: '160px 24px 180px',
  textAlign: 'center',
  '&::before': {
    content: '""',
    position: 'absolute',
    left: '50%',
    bottom: '-260px',
    width: '900px',
    height: '520px',
    transform: 'translateX(-50%)',
    background: 'radial-gradient(closest-side, rgba(255, 74, 58, 0.35), rgba(255, 74, 58, 0))',
    pointerEvents: 'none',
    zIndex: -1,
  },
  isolation: 'isolate',
})
