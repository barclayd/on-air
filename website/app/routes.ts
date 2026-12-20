import { get, route } from 'remix/routes'

export const routes = route({
  assets: get('/assets/*path'),
  home: '/',
  guides: '/guides',
  guide: get('/guides/:slug'),
  privacy: '/privacy',
  sitemap: '/sitemap.xml',
  robots: '/robots.txt',
})
