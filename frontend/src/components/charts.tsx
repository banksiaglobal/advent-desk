// Garland: a horizontal bar where as many bulbs glow as the percentage says.
// Lollipops: a column chart, the stick is the value, the candy is blue when normal
// and red when it crosses the threshold.

import type { Status } from '../api/types'
import './charts.css'

export function Garland({ pct, status = 'ok', bulbs = 20, label }: {
  pct: number
  status?: Status
  bulbs?: number
  label?: string
}) {
  const lit = Math.round((Math.max(0, Math.min(100, pct)) / 100) * bulbs)
  return (
    <span className={`garland garland--${status}`} role="img" aria-label={label ?? `${pct}%`}>
      <svg viewBox={`0 0 ${bulbs * 10} 16`} preserveAspectRatio="none" className="garland__wire" aria-hidden>
        <path d={`M0 4 ${Array.from({ length: bulbs }, (_, i) => `Q${i * 10 + 5} 9 ${i * 10 + 10} 4`).join(' ')}`} />
      </svg>
      {Array.from({ length: bulbs }, (_, i) => (
        <i key={i} className={i < lit ? 'on' : undefined} style={{ animationDelay: `${(i % 5) * 0.4}s` }} />
      ))}
    </span>
  )
}

export interface LollipopPoint {
  label: string
  value: number
  /** Shown above the candy, defaults to the value */
  text?: string
  /** Second line under the label */
  sub?: string
  /** Tooltip */
  hint?: string
  alarm?: boolean
}

export function Lollipops({ points, max = 100, threshold, height = 200, unit = '%', label = 'Chart' }: {
  points: LollipopPoint[]
  /** What the chart shows, for screen readers */
  label?: string
  max?: number
  threshold?: number
  height?: number
  unit?: string
}) {
  // A fixed drawing width, so text keeps its size whatever the number of points
  const width = 640
  const w = width / Math.max(1, points.length)
  const top = 28
  const bottom = points.some((p) => p.sub) ? 44 : 28
  const plot = height - top - bottom
  const y = (v: number) => top + plot - (Math.max(0, Math.min(max, v)) / max) * plot

  return (
    <svg className="lollipops" viewBox={`0 0 ${width} ${height}`} role="img" aria-label={`${label}: ${points.map((p) => `${p.label} ${p.text ?? p.value + unit}`).join(', ')}`}>
      <line x1={0} x2={width} y1={top + plot} y2={top + plot} className="lollipops__base" />
      {threshold !== undefined && (
        <g className="lollipops__threshold">
          <line x1={0} x2={width} y1={y(threshold)} y2={y(threshold)} />
          <text x={width - 4} y={y(threshold) - 5} textAnchor="end">{threshold}{unit}</text>
        </g>
      )}
      {points.map((p, i) => {
        const cx = i * w + w / 2
        const cy = y(p.value)
        return (
          <g key={p.label} className={p.alarm ? 'lollipops__item lollipops__item--alarm' : 'lollipops__item'}>
            <title>{`${p.label}: ${p.text ?? p.value + unit}${p.hint ? `, ${p.hint}` : ''}`}</title>
            <line x1={cx} x2={cx} y1={top + plot} y2={cy} className="lollipops__stick" />
            <circle cx={cx} cy={cy} r={11} className="lollipops__candy" />
            <path d={`M${cx - 7} ${cy - 4} q7 -6 14 0 M${cx - 8} ${cy + 3} q8 -6 16 0`} className="lollipops__swirl" />
            <text x={cx} y={cy - 17} textAnchor="middle" className="lollipops__value">{p.text ?? `${p.value}${unit}`}</text>
            <text x={cx} y={top + plot + 20} textAnchor="middle" className="lollipops__label">{p.label}</text>
            {p.sub && <text x={cx} y={top + plot + 36} textAnchor="middle" className="lollipops__sub">{p.sub}</text>}
          </g>
        )
      })}
    </svg>
  )
}
