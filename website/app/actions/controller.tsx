import { createController } from 'remix/router'

import { assets } from '../assets.ts'
import { guides, origin, pages } from '../guides.ts'
import { routes } from '../routes.ts'
import { ArticlePage, GuidesPage, PrivacyPage } from './guides.tsx'
import { LandingPage } from './landing-page.tsx'

export default createController(routes, {
  actions: {
    async assets(context) {
      return (await assets.fetch(context.request)) ?? new Response('Not Found', { status: 404 })
    },
    guides(context) {
      return context.render(<GuidesPage />)
    },
    guide(context) {
      const guide = guides.find((item) => item.slug === context.params.slug)
      return guide
        ? context.render(<ArticlePage guide={guide} />)
        : new Response('Not Found', { status: 404 })
    },
    privacy(context) {
      return context.render(<PrivacyPage />)
    },
    robots() {
      return new Response(`User-agent: *\nAllow: /\n\nSitemap: ${origin}${routes.sitemap.href()}\n`)
    },
    sitemap() {
      const urls = pages.map((path) => `  <url><loc>${origin}${path}</loc></url>`).join('\n')
      return new Response(
        `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`,
        { headers: { 'Content-Type': 'application/xml; charset=utf-8' } },
      )
    },
    home(context) {
      return context.render(<LandingPage />)
    },
  },
})
