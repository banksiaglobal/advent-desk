import { Link } from 'react-router-dom'
import type { Coupon as CouponData } from '../api/types'
import { screenPath } from '../lib/routes'
import { SampleBadge } from './ui'
import './Coupon.css'

/** Bars of a barcode, derived from the code so every coupon has its own */
function barcode(code: string, bars = 26) {
  let seed = [...code].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7)
  return Array.from({ length: bars }, () => {
    seed = (seed * 1103515245 + 12345) >>> 0
    return 1 + ((seed >>> 16) % 3)
  })
}

export function Barcode({ code }: { code: string }) {
  // The stub is upright, so the bars run across it, top to bottom
  const widths = barcode(code)
  let y = 0
  return (
    <svg className="barcode" viewBox={`0 0 30 ${widths.reduce((a, w) => a + w + 1.5, 0)}`} preserveAspectRatio="none" aria-hidden>
      {widths.map((w, i) => {
        const rect = <rect key={i} x={0} y={y} width={30} height={w} />
        y += w + 1.5
        return rect
      })}
    </svg>
  )
}

const SOURCE_LABEL: Record<CouponData['source'], string> = {
  'sco-kpi': 'SCO KPI',
  sql: 'SQL',
  model: 'Model',
  weather: 'Open-Meteo',
}

/** A coupon of the Today screen: stub with barcode and code, body with the number */
export function Coupon({ coupon, sample }: { coupon: CouponData; sample?: boolean }) {
  const source = SOURCE_LABEL[coupon.source]
  return (
    <Link to={screenPath(coupon.target)} className={`coupon coupon--${coupon.status}`}>
      <span className="coupon__stub">
        <Barcode code={coupon.code} />
        <span className="coupon__code mono">{coupon.code}</span>
      </span>
      <span className="coupon__body">
        <span className="coupon__label">{coupon.label}</span>
        <span className="coupon__value num">{coupon.display}</span>
        <span className="coupon__note">{coupon.note}</span>
        <span className="coupon__foot">
          <span className="coupon__source mono" title={coupon.kpi ? `SCO Business KPI ${coupon.kpi}` : undefined}>{source}</span>
          {sample && <SampleBadge />}
          <span className="coupon__go" aria-hidden>→</span>
        </span>
      </span>
    </Link>
  )
}
