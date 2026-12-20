import { mkdir } from 'node:fs/promises'
import { resolve } from 'node:path'

const days = Number(Bun.argv[2] ?? 7)
if (!Number.isInteger(days) || days < 1 || days > 90) throw new Error('Choose 1 to 90 days.')
const sql = `SELECT blob1 AS action, blob2 AS page, blob3 AS placement, blob4 AS source, blob5 AS device, SUM(_sample_interval * double1) AS total
FROM on_air_funnel
WHERE timestamp >= NOW() - INTERVAL '${days}' DAY
GROUP BY action, page, placement, source, device
ORDER BY action, page, placement, source, device
FORMAT JSON`

// Use the existing CLI login. Keep account selection caches outside tracked files.
const cwd = resolve(import.meta.dir, '../tmp')
await mkdir(cwd, { recursive: true })
const result = Bun.spawnSync(['cf', 'analytics-engine', 'sql', 'query', '--body', sql], { cwd })
if (!result.success)
  throw new Error(
    'Check cf login, Account Analytics Read and whether on_air_funnel has received its first event.',
  )
type Row = {
  action: string
  page: string
  placement: string
  source: string
  device: string
  total: string | number
}
const rows: Row[] = JSON.parse(result.stdout.toString()).data
const columns = ['page', 'source', 'device', 'placement'] as const
console.log(`On Air · last ${days} days · estimated event counts, including repeated actions`)
for (const column of ['overall', ...columns] as const) {
  const groups = new Map<string, Record<string, number>>()
  for (const row of rows) {
    const key = column === 'overall' ? 'All pages' : row[column]
    if (column === 'placement' && key === 'none') continue
    const totals = groups.get(key) ?? { page_view: 0, demo_completed: 0, download_click: 0 }
    totals[row.action] += Number(row.total)
    groups.set(key, totals)
  }
  if (!groups.size) continue
  console.table(
    Array.from(groups, ([key, t]) =>
      column === 'placement'
        ? { placement: key, clicks: t.download_click }
        : {
            [column]: key,
            views: t.page_view,
            demos: t.demo_completed,
            clicks: t.download_click,
            'clicks per 100 views': t.page_view
              ? ((100 * t.download_click) / t.page_view).toFixed(1)
              : 'n/a',
          },
    ),
  )
}
if (!rows.length) console.log('No events during this period.')
