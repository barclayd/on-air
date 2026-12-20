// Independent of the demo and Remix hydration. Never send a referrer URL or query string.
function referral() {
  if (!document.referrer) return 'unknown'
  const host = new URL(document.referrer).hostname
  if (!host) return 'unknown'
  if (host === location.hostname) return 'internal'
  if (host === 'github.com') return 'github'
  if (host === 'danbarclay.dev') return 'portfolio'
  if (
    /(^|\.)(chatgpt\.com|chat\.openai\.com|perplexity\.ai|claude\.ai|gemini\.google\.com|copilot\.microsoft\.com)$/.test(
      host,
    )
  )
    return 'ai'
  if (
    /(^|\.)(google\.[a-z.]{2,6}|bing\.com|duckduckgo\.com|search\.yahoo\.com|search\.brave\.com)$/.test(
      host,
    )
  )
    return 'search'
  return 'other'
}

function enabled() {
  if (
    location.origin !== 'https://useonair.app' ||
    window.self !== window.top ||
    navigator.webdriver ||
    navigator.doNotTrack === '1' ||
    ('globalPrivacyControl' in navigator && navigator.globalPrivacyControl)
  )
    return false
  const opt = new URLSearchParams(location.search).get('analytics')
  try {
    if (opt === 'off') localStorage.setItem('on-air-analytics-off', '1')
    return !localStorage.getItem('on-air-analytics-off')
  } catch {
    return false
  }
}

// This is the public Web Analytics snippet ID. A deferred module runs after the
// HTML parser, so automatic injection always takes precedence when present.
function ensureBeacon() {
  if (
    document.querySelector(
      'script[data-cf-beacon],script[src*="static.cloudflareinsights.com/beacon"]',
    )
  )
    return
  const script = document.createElement('script')
  script.type = 'module'
  script.src = 'https://static.cloudflareinsights.com/beacon.min.js'
  script.dataset.cfBeacon = '{"token": "f0ea536936b04184b7a3a2e09d1186a8"}'
  document.head.append(script)
}

function start() {
  const source = referral()
  function count(event: string, placement = 'none') {
    void fetch('/events', {
      method: 'POST',
      keepalive: true,
      credentials: 'omit',
      referrerPolicy: 'no-referrer',
      headers: {
        'X-Event': event,
        'X-Page': location.pathname,
        'X-Placement': placement,
        'X-Source': source,
      },
    }).catch(() => {})
  }
  count('page_view')
  ensureBeacon()
  document.addEventListener('on-air:demo-completed', () => count('demo_completed'))
  document.addEventListener('click', (event) => {
    if (!event.isTrusted || event.defaultPrevented || !(event.target instanceof Element)) return
    const link = event.target.closest<HTMLAnchorElement>('a[data-download]')
    if (link) count('download_click', link.dataset.download)
  })
}

if (enabled()) {
  if (document.visibilityState === 'visible') start()
  else document.addEventListener('visibilitychange', start, { once: true })
}
