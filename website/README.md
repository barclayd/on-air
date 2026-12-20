# On Air website

Website and guides for On Air, built with Remix 3, TypeScript, Biome and Bun. It's separate from the macOS app.

Download for Mac links directly to [the latest stable DMG on GitHub](https://github.com/barclayd/on-air/releases/latest/download/On-Air.dmg). The release pipeline attaches that fixed filename to every release, so new stable versions need no website redeploy. The link starts working after the first stable release is published; prereleases remain on their own GitHub release pages. Website-only changes skip the Mac app's build workflow.

## Commands

```sh
bun install
bun run dev        # http://localhost:44100, restarts on change
bun run start      # production mode, no build step
bun run test
bun run typecheck
bun run lint       # bun run format to fix
bun run build      # prerender into dist/
bun run preview    # build, then serve dist/ with wrangler dev on http://localhost:8787
bun run deploy     # build, then wrangler deploy
bun run analytics  # Cloudflare event report, last 7 days
bun run analytics 30
```

## Deploy

The `on-air` Worker serves prerendered HTML and assets directly. The event handler runs only for unmatched requests. The site builds independently of the Mac binary. Check the Cloudflare build on the pull request and verify the live site after merging to main.

`app/catalog.ts` lists the guides. Add each article to `app/actions/articles.tsx` under the same slug. `app/guides.ts` supplies the canonical paths for routing, prerendering and the XML sitemap. Use extensionless links without a trailing slash. `scripts/build.ts` writes HTML, fingerprinted modules, `robots.txt`, `sitemap.xml` and `public/` to `dist/`. The zone redirect for HTTP and www points to `https://useonair.app` and retains the path and query. Keep this outside asset redirects, which do not support host rules.

`public/_headers` sets long-lived caching on `/assets/*`. It also serves `.ts`/`.tsx` modules as JavaScript, because Cloudflare would otherwise send them as `video/mp2t`.

## Layout

- `app/actions/landing-page.tsx` is the server-rendered page: nav, features, download and footer.
- `app/actions/document.tsx` is the HTML shell and colour tokens (`--bg`, `--fg`, `--muted`, `--red`).
- `app/actions/public/` holds the code that's hydrated in the browser:
  - `scroll-story.tsx` is the sticky, scroll-driven "Hold fn → Speak → Let go → Done" story.
  - `push-to-talk.tsx` is the "Try it." hold-to-talk demo.
  - `notes-screen.tsx` is the mock Notes screen both of them use.
  - `light.ts` is the canvas renderer for the red glow and blue processing line.
- `server.ts` serves `app/router.ts` with `Bun.serve`.

## Reading website analytics

Cloudflare manages its own Web Analytics beacon for visits and performance. The zone uses the regional exclusion setting, so eligible traffic depends on location. The EEA, UK and Switzerland are excluded from Web Analytics. Do not inject a second script when it is absent. See [Cloudflare’s installation options](https://developers.cloudflare.com/web-analytics/get-started/).

The separate aggregate event report below works independently, including in those regions. Its totals cover a different population and must use its own page views as the denominator.

Custom events use Workers Analytics Engine. Run `bun run analytics` or `bun run analytics 30` here with the Cloudflare CLI (`cf`) signed in to the website account with Account Analytics Read. The report accepts 1 to 90 days. Cloudflare retains the data for three months. Export periodic reports if you need longer history.

- `page_view` counts a visible document. `demo_completed` counts a completed simulation on the homepage. `download_click` counts a click in the header, footer or an article. The GitHub link works independently of the request.
- `on_air_funnel` stores only the event, canonical path, placement, referral category, broad device class and a count of one. The event is also the sampling index. Each report weights counts by the sample interval. The source describes the current document. Following an internal link is counted as internal. Missing referrers are unknown.
- Repeats, blockers, privacy signals, bots and failed requests affect counts. Clicks per 100 recorded views can exceed 100. GitHub release downloads can include updates and tests. Neither system measures active installations or unique people.
- The handler accepts same-origin, bodyless POSTs at `/events` on the production site. It checks fixed values and limits bursts per event at each Cloudflare location. No cookies, full URLs, client IDs or raw device headers enter the dataset. No data comes from the Mac app.
- To exclude a testing browser, visit `https://useonair.app/privacy?analytics=off`. Clear site storage to rejoin. DNT and GPC also suppress the custom events. Local development and previews are excluded. To stop new custom writes, set `ANALYTICS_ENABLED` to `false` and redeploy.
