import type { Status } from '../api/types'

/**
 * Traffic light of an on-time share against the thresholds of the SCO Business KPI
 * (watching and warning). The higher the share the better.
 */
export function onTimeStatus(pct: number, kpi?: { watchingThreshold?: number | null; warningThreshold?: number | null }): Status {
  const warning = kpi?.warningThreshold ?? 50
  const watching = kpi?.watchingThreshold ?? 75
  if (pct < warning) return 'warning'
  if (pct < watching) return 'watching'
  return 'ok'
}
