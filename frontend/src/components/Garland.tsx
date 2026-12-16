// Strings of Christmas lights: the ones on the advent house, and a garland to hang
// along the top edge of a panel (the game on Today).

import { useEffect, useId, useRef, useState, type CSSProperties } from 'react'
import './Garland.css'

export const BULBS = ['#ff7a5c', '#ffc861', '#8fd3ff', '#7fe0b5']

/**
 * A string of lights along a line of points: the wire sags a little between each
 * pair of bulbs, the bulbs hang from it and twinkle (Garland.css). Each bulb glows as
 * the points on the map do: glass with a bright spot up left, a halo of its colour.
 */
export function Lights({ points, step = 40, sag = 8, start = 0, middle = 600 }: {
  points: [number, number][]
  step?: number
  sag?: number
  start?: number
  // On a vertical line the wire sags away from this x (the middle of the advent house)
  middle?: number
}) {
  let wire = ''
  const bulbs: { x: number; y: number }[] = []
  for (let k = 0; k + 1 < points.length; k++) {
    const [ax, ay] = points[k]
    const [bx, by] = points[k + 1]
    const len = Math.hypot(bx - ax, by - ay)
    const n = Math.max(1, Math.round(len / step))
    // The side the wire sags to: down, or outwards on a vertical line
    let nx = -(by - ay) / len
    let ny = (bx - ax) / len
    if (ny < 0 || (Math.abs(ny) < 0.01 && nx * (ax - middle) < 0)) { nx = -nx; ny = -ny }
    for (let i = 0; i < n; i++) {
      const x0 = ax + ((bx - ax) * i) / n
      const y0 = ay + ((by - ay) * i) / n
      const x1 = ax + ((bx - ax) * (i + 1)) / n
      const y1 = ay + ((by - ay) * (i + 1)) / n
      const mx = (x0 + x1) / 2 + nx * sag
      const my = (y0 + y1) / 2 + ny * sag
      wire += `${i === 0 && k === 0 ? `M${x0} ${y0}` : ''} Q${mx + nx * sag} ${my + ny * sag} ${x1} ${y1}`
      bulbs.push({ x: mx + nx * 8, y: my + ny * 8 })
    }
  }
  // An id fit for url(#…): React's has colons in it
  const id = `bulb${useId().replace(/[^\w-]/g, '')}`
  return (
    <g>
      <defs>
        {BULBS.map((c, k) => (
          <radialGradient key={c} id={`${id}-${k}`} cx="35%" cy="30%" r="70%">
            <stop offset="12%" stopColor="#fff" />
            <stop offset="55%" stopColor={c} />
          </radialGradient>
        ))}
      </defs>
      <path d={wire} fill="none" stroke="#151c42" strokeWidth="3" />
      <g className="bulbs">
        {bulbs.map((b, i) => {
          const k = (i + start) % BULBS.length
          return (
            <ellipse
              key={i}
              cx={b.x}
              cy={b.y}
              rx="7"
              ry="9.5"
              fill={`url(#${id}-${k})`}
              style={{ '--bulb': BULBS[k] } as CSSProperties}
            />
          )
        })}
      </g>
    </g>
  )
}

/**
 * A garland along the top edge of its parent, which needs `position: relative`.
 * As wide as the parent: the number of swags follows its width.
 */
export function HangingGarland({ step = 46, sag = 7 }: { step?: number; sag?: number }) {
  const ref = useRef<HTMLDivElement>(null)
  const [width, setWidth] = useState(0)

  useEffect(() => {
    const el = ref.current
    if (!el) return
    const observer = new ResizeObserver(([entry]) => setWidth(Math.round(entry.contentRect.width)))
    observer.observe(el)
    return () => observer.disconnect()
  }, [])

  return (
    <div ref={ref} className="hanging-garland" aria-hidden>
      {width > 0 && (
        <svg width={width} height={40} viewBox={`0 0 ${width} 40`}>
          <Lights points={[[-4, 2], [width + 4, 2]]} step={step} sag={sag} />
        </svg>
      )}
    </div>
  )
}
