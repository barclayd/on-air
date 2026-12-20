import * as assert from 'remix/assert'
import { describe, it } from 'remix/test'
import { origin } from './app/catalog.ts'
import { guidePath, guides } from './app/guides.ts'
import worker from './worker.ts'

const base = {
  origin,
  'sec-fetch-site': 'same-origin',
  'user-agent': 'Mozilla/5.0 (Macintosh)',
  'x-event': 'page_view',
  'x-page': '/',
  'x-source': 'ai',
  'x-placement': 'none',
}
async function run(
  headers: Record<string, string> = {},
  options: {
    enabled?: boolean
    limited?: boolean
    url?: string
    method?: string
    body?: string
  } = {},
) {
  const writes: unknown[] = []
  const result = await worker.fetch(
    new Request(options.url ?? `${origin}/events`, {
      method: options.method ?? 'POST',
      headers: { ...base, ...headers },
      body: options.body,
    }),
    {
      FUNNEL: { writeDataPoint: (point) => writes.push(point) },
      ANALYTICS_ENABLED: options.enabled === false ? 'false' : 'true',
      EVENT_LIMIT: { limit: async () => ({ success: !options.limited }) },
    },
  )
  return { status: result.status, writes }
}

describe('website analytics', () => {
  it('writes one aggregate point per valid interaction', async () => {
    const view = await run({
      'user-agent': 'Mozilla iPhone Mobile',
      referer: 'https://invalid.example/sensitive',
      cookie: 'unused',
    })
    assert.deepEqual(view, {
      status: 204,
      writes: [
        { indexes: ['page_view'], blobs: ['page_view', '/', 'none', 'ai', 'mobile'], doubles: [1] },
      ],
    })
    assert.equal((await run({ 'x-event': 'demo_completed' })).writes.length, 1)
    for (const guide of guides) {
      const res = await run({
        'x-event': 'download_click',
        'x-placement': 'guide',
        'x-page': guidePath(guide),
      })
      assert.equal(res.writes.length, 1)
    }
    for (const placement of ['header', 'footer'])
      assert.equal(
        (await run({ 'x-event': 'download_click', 'x-placement': placement })).writes.length,
        1,
      )
  })
  it('ignores opt-outs, bots and disabled collection', async () => {
    for (const [key, value] of [
      ['dnt', '1'],
      ['sec-gpc', '1'],
      ['user-agent', 'Googlebot'],
      ['user-agent', 'HeadlessChrome'],
    ]) {
      assert.deepEqual(await run({ [key]: value }), { status: 204, writes: [] })
    }
    assert.deepEqual(await run({}, { enabled: false }), { status: 204, writes: [] })
  })
  it('rejects unrecognised fields, cross-site requests and bursts', async () => {
    for (const [key, value] of [
      ['x-event', 'paste'],
      ['x-page', '/?sensitive'],
      ['x-source', 'private.example'],
      ['x-placement', 'guide'],
    ]) {
      assert.deepEqual(await run({ [key]: value }), { status: 400, writes: [] })
    }
    assert.equal((await run({ 'x-event': 'demo_completed', 'x-page': '/privacy' })).status, 400)
    assert.equal((await run({ origin: 'https://example.org' })).status, 403)
    assert.equal((await run({ 'sec-fetch-site': 'cross-site' })).status, 403)
    assert.equal((await run({}, { url: 'https://preview.example/events' })).status, 403)
    assert.equal((await run({}, { url: `${origin}/bogus` })).status, 404)
    assert.equal((await run({}, { method: 'GET' })).status, 405)
    assert.equal((await run({}, { body: '' })).writes.length, 1)
    assert.equal((await run({}, { body: 'unknown' })).status, 400)
    assert.deepEqual(await run({}, { limited: true }), { status: 429, writes: [] })
  })
})
