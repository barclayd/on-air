import * as assert from 'remix/assert'
import { describe, it } from 'remix/test'

import { downloadUrl, guidePath, guides, origin, pages } from '../guides.ts'
import { router } from '../router.ts'
import { routes } from '../routes.ts'

describe('root controller', () => {
  it('GET / returns the landing page', async () => {
    const response = await router.fetch(new URL(routes.home.href(), 'http://localhost'))

    assert.equal(response.status, 200)
    assert.match(response.headers.get('Content-Type') ?? '', /text\/html/)
    const body = await response.text()
    assert.match(body, /<html[\s>]/)
    assert.match(body, /On Air/)
  })
})

describe('public pages', () => {
  it('publishes every canonical URL with its own title and metadata', async () => {
    const sitemap = await (await router.fetch(new URL(routes.sitemap.href(), origin))).text()
    const robots = await (await router.fetch(new URL(routes.robots.href(), origin))).text()
    assert.ok(robots.includes(`Sitemap: ${origin}/sitemap.xml`))
    assert.equal(sitemap.match(/<loc>/g)?.length, pages.length)
    const titles = new Set()
    for (const path of pages) {
      const url = origin + path
      assert.ok(sitemap.includes(`<loc>${url}</loc>`))
      const response = await router.fetch(new URL(url))
      assert.equal(response.status, 200)
      const html = await response.text()
      assert.ok(html.includes(`rel="canonical" href="${url}"`))
      assert.ok(html.includes(`property="og:url" content="${url}"`))
      assert.ok(!html.includes('data-cf-beacon'))
      assert.ok(!html.includes('static.cloudflareinsights.com'))
      assert.equal(html.match(/<h1[ >]/g)?.length, 1)
      assert.ok(html.includes(`href="${downloadUrl}"`))
      const title = html.match(/<title>(.+?)<\/title>/)?.[1]
      assert.ok(title)
      titles.add(title)
      const data = JSON.parse(html.split('type="application/ld+json">')[1].split('</script>')[0])
      assert.equal(data.url, url)
      if (path.startsWith('/guides/')) assert.equal(data['@type'], 'Article')
    }
    assert.equal(titles.size, pages.length)
  })
  it('links to every article without JavaScript and rejects unknown guides', async () => {
    const body = await (await router.fetch(new URL(routes.guides.href(), origin))).text()
    for (const guide of guides) assert.ok(body.includes(`href="${guidePath(guide)}"`))
    assert.equal((await router.fetch(new URL('/guides/unknown', origin))).status, 404)
  })
})
