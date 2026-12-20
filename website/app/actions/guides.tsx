import { css, type Handle } from 'remix/component'
import { downloadUrl, type Guide, guidePath, guides } from '../guides.ts'
import { routes } from '../routes.ts'
import { articles } from './articles.tsx'
import { Document, linkStyle, pillStyle } from './document.tsx'

const index = {
  path: routes.guides.href(),
  title: 'Mac dictation guides',
  description:
    'Set up On Air, dictate coding prompts and find the right dictation model for your voice.',
}

export function GuidesPage() {
  return () => (
    <Document page={index}>
      <main mix={[wrap, css({ maxWidth: '880px' })]}>
        <header mix={css({ position: 'relative', paddingBottom: 'clamp(44px, 6vw, 76px)' })}>
          <Waveform />
          <h1
            mix={css({
              fontSize: 'clamp(58px, 9vw, 94px)',
              lineHeight: 1,
              margin: 0,
              letterSpacing: '-0.06em',
            })}
          >
            Guides
          </h1>
          <p mix={[intro, css({ maxWidth: '25em' })]}>{index.description}</p>
        </header>
        {guides.map((guide) => (
          <a key={guide.slug} href={guidePath(guide)} mix={row}>
            <span mix={label}>{guide.topic}</span>
            <div>
              <h2
                mix={css({
                  margin: 0,
                  fontSize: 'clamp(23px,3vw,30px)',
                  letterSpacing: '-0.035em',
                  lineHeight: 1.14,
                  textWrap: 'balance',
                })}
              >
                {guide.title}
              </h2>
              <p
                mix={css({
                  margin: '10px 0 0',
                  color: 'var(--muted)',
                  fontSize: '16px',
                  lineHeight: 1.5,
                  textWrap: 'pretty',
                })}
              >
                {guide.description}
              </p>
            </div>
            <span aria-hidden="true" mix={css({ fontSize: '24px', lineHeight: 1.2 })}>
              →
            </span>
          </a>
        ))}
      </main>
    </Document>
  )
}

// A small static echo of the light on the recording screen.
function Waveform() {
  return () => (
    <svg
      aria-hidden="true"
      viewBox="0 0 240 128"
      mix={css({
        position: 'absolute',
        right: 0,
        top: 0,
        width: '26%',
        color: 'var(--red)',
        filter: 'drop-shadow(0 0 14px rgba(255,74,58,0.46))',
        '@media (max-width: 760px)': { width: 'min(36%,140px)', top: '-6px' },
      })}
    >
      {[
        5, 8, 17, 12, 7, 13, 26, 43, 25, 12, 19, 34, 60, 92, 54, 24, 12, 24, 50, 79, 112, 72, 42,
        54, 32, 20, 11, 16, 25, 14, 9, 5, 4,
      ].map((height, i) => (
        <rect
          key={7 * i}
          x={6 + 7 * i}
          y={64 - height / 2}
          width="3.5"
          height={height}
          rx="1.75"
          fill="currentColor"
        />
      ))}
    </svg>
  )
}

export function ArticlePage(handle: Handle<{ guide: Guide }>) {
  return () => {
    const { guide } = handle.props
    const next = guides[(guides.indexOf(guide) + 1) % guides.length]
    const Content = articles[guide.slug]
    return (
      <Document page={{ ...guide, path: guidePath(guide), article: true }}>
        <main mix={wrap}>
          <article>
            <a href={index.path} mix={[linkStyle, label]}>
              ← All guides
            </a>
            <h1 mix={title}>{guide.title}</h1>
            <p mix={intro}>{guide.description}</p>
            <div mix={prose}>
              <Content />
            </div>
          </article>
          <aside
            mix={css({
              marginTop: '56px',
              borderTop: '1px solid #34302e',
              padding: '36px 0',
              display: 'flex',
              alignItems: 'center',
              flexWrap: 'wrap',
              gap: '12px 24px',
            })}
          >
            <a
              href={downloadUrl}
              data-download="guide"
              mix={[linkStyle, pillStyle, css({ padding: '12px 20px' })]}
            >
              Download for Mac
            </a>
            <span mix={css({ fontSize: '14px', color: 'var(--muted)', lineHeight: 1.6 })}>
              Free on macOS 14+
              <br />
              Bring your own OpenAI key. Usage billed separately.
            </span>
          </aside>
          <a
            href={guidePath(next)}
            mix={[
              linkStyle,
              css({
                display: 'block',
                borderTop: '1px solid #34302e',
                paddingTop: '30px',
                fontSize: '22px',
                fontWeight: 600,
                letterSpacing: '-0.02em',
              }),
            ]}
          >
            <span mix={label}>Next guide →</span>
            <span mix={css({ display: 'block', marginTop: '10px' })}>{next.title}</span>
          </a>
        </main>
      </Document>
    )
  }
}

export function PrivacyPage() {
  const page = {
    path: routes.privacy.href(),
    title: 'Privacy',
    description:
      'How the On Air Mac app handles audio, API keys and transcripts, and what this website counts.',
  }
  return () => (
    <Document page={page}>
      <main mix={wrap}>
        <h1 mix={title}>Privacy</h1>
        <div mix={prose}>
          <h2>On your Mac</h2>
          <p>
            On Air saves your API key in macOS Keychain. It sends your audio and any Dictation notes
            to OpenAI for transcription. Live audio streams while you hold fn. The other two models
            receive a recording when you let go. Review{' '}
            <a href="https://developers.openai.com/api/docs/guides/your-data/">
              OpenAI’s API data controls
            </a>{' '}
            before dictating sensitive information.
          </p>
          <p>
            On Air checks the destination field locally to help paste into the right place. It keeps
            no transcript history on disk. If a request or paste fails, the app can keep a failed
            recording or unpasted text in memory for up to five minutes for recovery. Quitting
            clears it.
          </p>
          <h2>On this website</h2>
          <p>
            The interactive demo plays sample text. It never opens your microphone. Download links
            go directly to{' '}
            <a href="https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement">
              GitHub
            </a>
            .
          </p>
          <p>
            Cloudflare serves this site and provides{' '}
            <a href="https://developers.cloudflare.com/web-analytics/">Web Analytics</a> for traffic
            and performance. We also count page views, demo completions and download clicks in
            Cloudflare Analytics Engine. These counts include the page, button position, broad
            referral source and device category. They expire after three months.
          </p>
          <p>
            Our event counts use no cookies, personal identifiers, full referring URLs or dictation
            content. They cannot tell us who installed or uses the app. We skip these events when
            your browser sends Global Privacy Control or Do Not Track. You can also{' '}
            <a href="/privacy?analytics=off" rel="nofollow">
              exclude this browser from event counts
            </a>
            . This saves a single preference on this device. Clear this site’s storage to undo it.
          </p>
        </div>
      </main>
    </Document>
  )
}

const wrap = css({
  maxWidth: '680px',
  margin: '0 auto',
  padding: 'clamp(104px,12vw,156px) clamp(22px,6vw,60px) 96px',
})
const title = css({
  fontSize: 'clamp(38px,6vw,62px)',
  fontWeight: 700,
  lineHeight: 1.04,
  letterSpacing: '-0.048em',
  margin: '28px 0 0',
  textWrap: 'balance',
})
const intro = css({
  fontSize: 'clamp(19px,2.2vw,23px)',
  letterSpacing: '-0.015em',
  lineHeight: 1.45,
  color: 'var(--muted)',
  margin: '20px 0 0',
  textWrap: 'pretty',
})
const label = css({ color: '#ff7061', fontSize: '14px', fontWeight: 600, lineHeight: 2 })
const row = css({
  display: 'grid',
  gridTemplateColumns: '145px 1fr 32px',
  gap: '24px',
  padding: '36px 0',
  color: 'inherit',
  textDecoration: 'none',
  borderTop: '1px solid #34302e',
  '&:hover, &:focus-visible': { color: '#ff8276' },
  '@media (max-width: 720px)': {
    gridTemplateColumns: '1fr 24px',
    gap: '8px 12px',
    padding: '26px 0',
    '& > span:first-child': { gridColumn: '1 / -1' },
  },
})
const prose = css({
  marginTop: '42px',
  fontSize: 'clamp(17px, 2vw, 19px)',
  letterSpacing: '-0.008em',
  lineHeight: 1.65,
  color: '#d8d4cf',
  '& h2': {
    fontSize: 'clamp(24px,3vw,30px)',
    lineHeight: 1.2,
    color: 'var(--fg)',
    letterSpacing: '-0.025em',
    margin: '44px 0 14px',
    textWrap: 'balance',
  },
  '& p': { margin: '0 0 18px', textWrap: 'pretty' },
  '& li': { marginBottom: '12px', paddingLeft: '6px' },
  '& ol, & ul': { paddingLeft: '22px' },
  '& li::marker': { color: '#ff7061' },
  '& a': { color: 'var(--fg)', textDecorationColor: '#ff7061', textUnderlineOffset: '4px' },
  '& strong': { fontWeight: 600, color: 'var(--fg)' },
  '& blockquote': {
    margin: '28px 0',
    padding: '4px 0 4px 24px',
    fontSize: '1.12em',
    color: 'var(--fg)',
    borderLeft: '3px solid var(--red)',
  },
  '& code': { fontSize: '0.88em', color: 'var(--fg)', overflowWrap: 'anywhere' },
})
