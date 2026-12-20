import { type Guide, guides } from './catalog.ts'
import { routes } from './routes.ts'

export { downloadUrl, type Guide, guides, origin } from './catalog.ts'
export const guidePath = (guide: Guide) => routes.guide.href({ slug: guide.slug })

export const pages = [
  routes.home.href(),
  routes.guides.href(),
  ...guides.map(guidePath),
  routes.privacy.href(),
]
