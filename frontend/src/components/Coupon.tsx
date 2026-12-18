import { useEffect, useId, useLayoutEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import type { Coupon as CouponData } from '../api/types'
import { fmtDay, fmtInt, fmtPct } from '../lib/format'
import { screenPath } from '../lib/routes'
import { SampleBadge } from './ui'
import { StockTable } from './Impact'
import './Coupon.css'

/** Bars of a barcode, derived from the code so every coupon has its own */
function barcode(code: string, bars = 26) {
  let seed = [...code].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7)
  return Array.from({ length: bars }, () => {
    seed = (seed * 1103515245 + 12345) >>> 0
    return 1 + ((seed >>> 16) % 3)
  })
}

function Barcode({ code }: { code: string }) {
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

type How = NonNullable<CouponData['how']>

/** Where the card stands against its coupon */
type Place = 'right top' | 'right bottom' | 'left top' | 'left bottom' | 'below' | 'above'

/** Room between the coupon and its card, and to the edge of the screen */
const GAP = 12

/** A coupon of the Today screen: stub with barcode and code, body with the number.
 *  The whole coupon leads to its screen; the "i" beside the link opens how it is counted */
export function Coupon({ coupon, sample }: { coupon: CouponData; sample?: boolean }) {
  const source = SOURCE_LABEL[coupon.source]
  const [open, setOpen] = useState(false)
  const [place, setPlace] = useState<Place>('right top')
  const panelId = useId()
  const box = useRef<HTMLDivElement>(null)
  const button = useRef<HTMLButtonElement>(null)
  const panel = useRef<HTMLElement>(null)

  // Beside the coupon, on the side with room. Down from its top when that fits on the
  // screen, up from its bottom otherwise. A phone has no room beside: under or above
  useLayoutEffect(() => {
    if (!open) return
    const choose = () => {
      const coupon = box.current?.getBoundingClientRect()
      if (!coupon) return
      const width = coupon.width + GAP
      const height = (panel.current?.offsetHeight ?? 0) + GAP
      const side = window.innerWidth - coupon.right >= width ? 'right' : coupon.left >= width ? 'left' : null
      if (side) {
        const down = window.innerHeight - coupon.top >= height || window.innerHeight - coupon.top >= coupon.bottom
        setPlace(`${side} ${down ? 'top' : 'bottom'}`)
      } else {
        setPlace(window.innerHeight - coupon.bottom >= height || window.innerHeight - coupon.bottom >= coupon.top ? 'below' : 'above')
      }
    }
    choose()
    window.addEventListener('scroll', choose, { passive: true })
    window.addEventListener('resize', choose)
    return () => {
      window.removeEventListener('scroll', choose)
      window.removeEventListener('resize', choose)
    }
  }, [open])

  // Closes on a click elsewhere and on Escape
  useEffect(() => {
    if (!open) return
    const away = (e: PointerEvent) => {
      if (!box.current?.contains(e.target as Node)) setOpen(false)
    }
    const key = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setOpen(false)
        button.current?.focus()
      }
    }
    document.addEventListener('pointerdown', away)
    document.addEventListener('keydown', key)
    return () => {
      document.removeEventListener('pointerdown', away)
      document.removeEventListener('keydown', key)
    }
  }, [open])

  return (
    <div className={`coupon-wrap${open ? ' coupon-wrap--open' : ''}`} ref={box}>
      <Link to={screenPath(coupon.target, coupon.params)} className={`coupon coupon--${coupon.status}`}>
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
      {coupon.how && (
        <>
          <button
            ref={button}
            type="button"
            className="coupon__info"
            aria-expanded={open}
            aria-controls={panelId}
            aria-label={`How “${coupon.label}” is counted`}
            onClick={() => setOpen((o) => !o)}
          >
            i
          </button>
          <section ref={panel} id={panelId} className={`coupon-how ${place.split(' ').map((p) => `coupon-how--${p}`).join(' ')}`} hidden={!open} aria-label={`How “${coupon.label}” is counted`}>
            <HowCounted how={coupon.how} unit={coupon.unit} />
            {/* LOT: what the units that can no longer ship cost to buy, part by part */}
            {coupon.stock && <StockTable stock={coupon.stock} className="coupon-how__terms coupon-how__stock" />}
          </section>
        </>
      )}
    </div>
  )
}

const amount = (n: number) => fmtInt(n)

function HowCounted({ how: h, unit }: { how: How; unit: CouponData['unit'] }) {
  const top = h.kind === 'highest' && h.terms.length > 0 ? Math.max(...h.terms.map((t) => t.value)) : null
  const total = h.kind === 'sum' ? h.terms.reduce((a, t) => a + t.value, 0) : null
  return (
    <>
      <h3 className="coupon-how__title">How it is counted</h3>
      <p className="coupon-how__formula">{h.formula}</p>

      {h.kind === 'share' && h.numerator && h.denominator && (
        <div className="coupon-how__share">
          <span className="coupon-how__part"><strong className="num">{amount(h.numerator.value)}</strong> {h.numerator.label}</span>
          <span className="coupon-how__line" aria-hidden />
          <span className="coupon-how__part"><strong className="num">{amount(h.denominator.value)}</strong> {h.denominator.label}</span>
          {h.pct != null && <span className="coupon-how__pct num" aria-label={`equals ${fmtPct(h.pct)}`}>= {fmtPct(h.pct)}</span>}
        </div>
      )}

      {h.terms.length > 0 && (
        <table className="coupon-how__terms">
          {h.kind === 'share' && <caption>Of the {amount(h.numerator?.value ?? 0)}</caption>}
          <tbody>
            {h.terms.map((t) => (
              <tr key={t.label} className={top != null && t.value === top ? 'is-top' : undefined}>
                <th scope="row">{t.label}</th>
                <td className="num">{unit === 'percent' && h.kind === 'highest' ? `${t.value}%` : amount(t.value)}</td>
              </tr>
            ))}
          </tbody>
          {total != null && (
            <tfoot>
              <tr>
                <th scope="row">In all</th>
                <td className="num">{amount(total)}</td>
              </tr>
            </tfoot>
          )}
        </table>
      )}
      {top != null && <p className="coupon-how__note">The highest is the figure on the coupon.</p>}

      <p className="coupon-how__source">
        <span>From {h.source}.</span>
        <span>
          For {fmtDay(h.asOf)}
          {h.period ? <>, {h.period.from === h.period.to ? fmtDay(h.period.from) : <>{fmtDay(h.period.from)} to {fmtDay(h.period.to)}</>}</> : ', as it stands now'}.
        </span>
      </p>
    </>
  )
}
