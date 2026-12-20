import { guides, origin } from './app/catalog.ts'

interface Env {
  ANALYTICS_ENABLED: string
  FUNNEL: { writeDataPoint(point: { indexes: string[]; blobs: string[]; doubles: number[] }): void }
  EVENT_LIMIT: { limit(input: { key: string }): Promise<{ success: boolean }> }
}

const guidePaths = new Set(guides.map((guide) => `/guides/${guide.slug}`))
const paths = new Set(['/', '/guides', '/privacy', ...guidePaths])
const sources = new Set(['unknown', 'internal', 'github', 'portfolio', 'ai', 'search', 'other'])

function device(ua: string) {
  if (/iPad|Tablet|Android(?!.*Mobile)/i.test(ua)) return 'tablet'
  if (/Mobile|iPhone|Android/i.test(ua)) return 'mobile'
  if (/Macintosh|Windows NT|X11/i.test(ua)) return 'desktop'
  return 'unknown'
}

// Cloudflare serves matching pages and assets first. Only the event endpoint takes writes.
export default {
  async fetch(request: Request, env: Env) {
    const url = new URL(request.url)
    if (url.pathname !== '/events') return new Response('Not Found', { status: 404 })
    if (request.method !== 'POST')
      return new Response(null, { status: 405, headers: { Allow: 'POST' } })
    const h = request.headers
    if (
      url.origin !== origin ||
      h.get('origin') !== origin ||
      (h.has('sec-fetch-site') && h.get('sec-fetch-site') !== 'same-origin')
    )
      return new Response(null, { status: 403 })

    const ua = h.get('user-agent') ?? ''
    const empty = new Response(null, { status: 204 })
    if (
      env.ANALYTICS_ENABLED !== 'true' ||
      h.get('sec-gpc') === '1' ||
      h.get('dnt') === '1' ||
      !ua ||
      /bot|spider|crawler|headless|curl\/|wget\/|preview|lighthouse|slurp/i.test(ua)
    )
      return empty

    const event = h.get('x-event')
    const page = h.get('x-page') ?? ''
    const placement = h.get('x-placement')
    const source = h.get('x-source') ?? ''
    const valid =
      (event === 'page_view' && placement === 'none') ||
      (event === 'demo_completed' && page === '/' && placement === 'none') ||
      (event === 'download_click' &&
        (placement === 'header' ||
          (placement === 'footer' && page === '/') ||
          (placement === 'guide' && guidePaths.has(page))))
    if (!valid || !paths.has(page) || !sources.has(source) || url.search)
      return new Response(null, { status: 400 })

    // workerd can represent a zero-byte POST as a non-null stream.
    if (request.body && !(await request.body.getReader().read()).done)
      return new Response(null, { status: 400 })

    // Limit bursts per location and event kind. No IP addresses or browser IDs.
    if (!(await env.EVENT_LIMIT.limit({ key: event })).success)
      return new Response(null, { status: 429 })
    env.FUNNEL.writeDataPoint({
      indexes: [event],
      blobs: [event, page, placement, source, device(ua)],
      doubles: [1],
    })
    return empty
  },
}
