import type { Handle, RemixNode } from 'remix/component'
import { css } from 'remix/component'
import { ImportMap } from 'remix/component/server'

import { analyticsEntry, scriptEntry } from '../assets.ts'
import { downloadUrl, origin } from '../guides.ts'
import { routes } from '../routes.ts'

const image = `${origin}/og.png`
const description =
  'Hold fn to dictate and release to paste on macOS 14+. Compare three models with your own OpenAI API key. The Mac app is free. OpenAI bills API usage separately.'
const home: Page = { path: '/', title: 'On Air · Push-to-talk dictation for Mac', description }
const author = { '@type': 'Organization', name: 'On Air', url: `${origin}/` }

interface Page {
  path: string
  title: string
  description: string
  article?: boolean
}

export function Document(handle: Handle<{ children?: RemixNode; page?: Page }>) {
  return () => {
    const { href, importMap, preloads } = scriptEntry
    const page = handle.props.page ?? home
    const isHome = page.path === '/'
    const url = origin + page.path
    const title = isHome ? page.title : `${page.title} · On Air`
    const structuredData = {
      '@context': 'https://schema.org',
      name: isHome ? 'On Air' : page.title,
      description: page.description,
      url,
      image,
      ...(isHome
        ? {
            '@type': 'SoftwareApplication',
            downloadUrl,
            operatingSystem: 'macOS 14 or later',
            applicationCategory: 'UtilitiesApplication',
            offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
          }
        : page.article
          ? {
              '@type': 'Article',
              headline: page.title,
              author,
              mainEntityOfPage: url,
            }
          : { '@type': page.path === routes.guides.href() ? 'CollectionPage' : 'WebPage' }),
    }
    return (
      <html lang="en">
        <head>
          <meta charSet="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <meta name="color-scheme" content="dark" />
          <meta name="description" content={page.description} />
          <link rel="icon" type="image/svg+xml" href="/favicon.svg" />
          <link rel="canonical" href={url} />
          <title>{title}</title>
          <meta property="og:type" content={page.article ? 'article' : 'website'} />
          <meta property="og:site_name" content="On Air" />
          <meta property="og:title" content={title} />
          <meta property="og:description" content={page.description} />
          <meta property="og:url" content={url} />
          <meta property="og:image" content={image} />
          <meta
            property="og:image:alt"
            content="A MacBook with fn held down and a red glow rising up the screen."
          />
          <meta property="og:image:width" content="1200" />
          <meta property="og:image:height" content="630" />
          <meta name="twitter:card" content="summary_large_image" />
          <script type="application/ld+json">{JSON.stringify(structuredData)}</script>
          {isHome && <ImportMap value={importMap} />}
          {isHome &&
            preloads.map((preloadHref) => (
              <link key={preloadHref} rel="modulepreload" href={preloadHref} />
            ))}
          {isHome && <script type="module" src={href}></script>}
          <script type="module" src={analyticsEntry.href}></script>
        </head>
        <body mix={bodyStyle}>
          <nav mix={navStyle}>
            <a
              href="/"
              mix={[
                linkStyle,
                css({ display: 'flex', alignItems: 'center', gap: '9px', marginRight: 'auto' }),
              ]}
            >
              <span mix={dotStyle} />
              On Air
            </a>
            <a
              href={routes.guides.href()}
              mix={[
                linkStyle,
                css({
                  fontSize: '14px',
                  marginRight: '20px',
                  color: page.path.startsWith('/guides') ? 'var(--fg)' : 'var(--muted)',
                  '&:hover': { color: 'var(--fg)' },
                }),
              ]}
            >
              Guides
            </a>
            <a
              href={downloadUrl}
              data-download="header"
              mix={[linkStyle, pillStyle, css({ padding: '6px 14px', fontSize: '13px' })]}
            >
              Download
            </a>
          </nav>
          {handle.props.children}
          <footer mix={footerStyle}>
            <a href="/" mix={linkStyle}>
              On Air for Mac
            </a>
            <a href={routes.guides.href()} mix={linkStyle}>
              Guides
            </a>
            <a href={routes.privacy.href()} mix={linkStyle}>
              Privacy
            </a>
            <a href="https://github.com/barclayd/on-air" mix={linkStyle}>
              GitHub
            </a>
          </footer>
        </body>
      </html>
    )
  }
}

const bodyStyle = css({
  '--bg': '#0b0a0a',
  '--fg': '#f2efeb',
  '--muted': '#a39e98',
  '--red': '#ff4a3a',
  margin: 0,
  background: 'var(--bg)',
  color: 'var(--fg)',
  fontFamily:
    "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', Helvetica, sans-serif",
  WebkitFontSmoothing: 'antialiased',
  MozOsxFontSmoothing: 'grayscale',
})
const navStyle = css({
  position: 'fixed',
  inset: '0 0 auto',
  zIndex: 10,
  height: '52px',
  display: 'flex',
  alignItems: 'center',
  justifyContent: 'space-between',
  padding: '0 24px',
  background: 'rgba(11, 10, 10, 0.7)',
  backdropFilter: 'saturate(180%) blur(20px)',
  WebkitBackdropFilter: 'saturate(180%) blur(20px)',
  borderBottom: '1px solid rgba(255, 255, 255, 0.06)',
  fontSize: '15px',
  fontWeight: 600,
})

export const linkStyle = css({ color: 'inherit', textDecoration: 'none' })

const dotStyle = css({
  width: '10px',
  height: '10px',
  borderRadius: '50%',
  background: 'var(--red)',
  boxShadow: '0 0 10px rgba(255, 74, 58, 0.8)',
  animation: 'dot-pulse 2.8s ease-in-out infinite',
  '@keyframes dot-pulse': {
    '0%, 100%': { boxShadow: '0 0 8px 0 rgba(255, 74, 58, 0.6)' },
    '50%': { boxShadow: '0 0 14px 2px rgba(255, 74, 58, 0.9)' },
  },
  '@media (prefers-reduced-motion: reduce)': { animation: 'none' },
})

export const pillStyle = css({
  borderRadius: '999px',
  background: 'var(--fg)',
  color: 'var(--bg)',
  fontWeight: 600,
  transition: 'opacity 0.2s',
  '&:hover': { opacity: 0.85 },
})

const footerStyle = css({
  padding: '28px 24px',
  borderTop: '1px solid rgba(255, 255, 255, 0.06)',
  textAlign: 'center',
  fontSize: '13px',
  color: 'var(--muted)',
  display: 'flex',
  flexWrap: 'wrap',
  gap: '18px',
  justifyContent: 'center',
})
