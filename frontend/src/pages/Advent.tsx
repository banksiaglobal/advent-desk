import { useRef, useState, type CSSProperties, type PointerEvent } from 'react'
import { Link } from 'react-router-dom'
import { useAdvent, useMeta } from '../api/hooks'
import type { AdventWindow } from '../api/types'
import { HOUSE, HouseBack, HouseFacade, HouseFront, windowBox } from '../components/AdventHouse'
import { ErrorState, Loading, PageHeader, SampleBadge } from '../components/ui'
import { fmtInt, fmtLongDay, fmtMoney, parseDay } from '../lib/format'
import './Advent.css'

// The advent calendar: a house with 24 windows, December 1 to 24 (the drawing is in
// components/AdventHouse.tsx). Past days tell how the deliveries went, today glows, a
// future window can be opened early to see what expires that day and how many trucks
// are due. The house leans after the pointer, in three layers, so it looks 3D.

type State = AdventWindow['state']

/** Position of a window in percent of the drawing */
function windowStyle(day: number): CSSProperties {
  const b = windowBox(day)
  return {
    left: `${(b.x / HOUSE.width) * 100}%`,
    top: `${(b.y / HOUSE.height) * 100}%`,
    width: `${(b.w / HOUSE.width) * 100}%`,
    height: `${(b.h / HOUSE.height) * 100}%`,
  }
}

/** The wrapping paper of a closed window: six patterns, by day */
const WRAPS = 6

/** Where a day stands against the application date, for days the API sent nothing about */
function stateOf(day: number, today: string): State {
  const d = parseDay(today)
  if (d.getUTCMonth() !== 11) return d.getUTCMonth() < 11 ? 'future' : 'past'
  const t = d.getUTCDate()
  return day < t ? 'past' : day === t ? 'today' : 'future'
}

const CAPTIONS: Record<AdventWindow['flag'], string[]> = {
  expiring: [
    'Something on the shelf turns into a pumpkin today.',
    'Last call for a few lots. Pack them or say goodbye.',
    'The best-before date is having its moment.',
  ],
  supply: [
    'The trucks are dragging their hooves.',
    'Some deliveries got lost in the snow.',
    'Call ahead: not every truck will make it.',
  ],
  none: [
    'A quiet one. Enjoy the cocoa.',
    'Nothing on fire. Suspicious, but nice.',
    'A good day to count candy canes.',
  ],
}

export function AdventPage() {
  const meta = useMeta()
  const advent = useAdvent()
  const [selected, setSelected] = useState<number | null>(null)
  const [opened, setOpened] = useState<Set<number>>(new Set())
  const scene = useRef<HTMLDivElement>(null)

  // The house leans a few degrees towards the pointer
  const lean = (e: PointerEvent<HTMLDivElement>) => {
    const el = scene.current
    if (!el || e.pointerType === 'touch') return
    const r = el.getBoundingClientRect()
    el.style.setProperty('--ry', `${((e.clientX - r.left) / r.width - 0.5) * 10}deg`)
    el.style.setProperty('--rx', `${(0.5 - (e.clientY - r.top) / r.height) * 6}deg`)
  }
  const straighten = () => {
    scene.current?.style.setProperty('--ry', '0deg')
    scene.current?.style.setProperty('--rx', '0deg')
  }

  if (advent.isError) return <div className="page"><ErrorState error={advent.error} /></div>
  if (meta.isError && !advent.data) return <div className="page"><ErrorState error={meta.error} /></div>
  if (advent.isPending || meta.isPending) return <div className="page"><Loading what="Unlocking the windows" /></div>

  const { data, sample } = advent.data
  // The application date comes from /meta. A sample from the contract carries the
  // date of the example, which is not today once the real calendar moves on.
  const today = meta.data?.data.today ?? data.today
  const byDay = new Map(data.windows.map((w) => [w.day, w]))
  /** Where a day stands: from the API, unless the answer is a sample */
  const stateFor = (day: number): State => (!sample && byDay.get(day)?.state) || stateOf(day, today)
  const t = parseDay(today)
  const year = t.getUTCFullYear()
  const todayDay = t.getUTCMonth() === 11 && t.getUTCDate() <= 24 ? t.getUTCDate() : null
  const current = selected ?? todayDay

  const isOpen = (day: number) => {
    return stateFor(day) !== 'future' || opened.has(day)
  }

  const choose = (day: number) => {
    setSelected(day)
    if (!isOpen(day)) setOpened(new Set(opened).add(day))
  }

  return (
    <div className="page">
      <PageHeader />

      <div className="adv-layout">
        <div className="adv-scene" ref={scene} onPointerMove={lean} onPointerLeave={straighten}>
          <div className="adv-house">
            <div className="adv-layer adv-layer--back"><HouseBack /></div>
            <div className="adv-layer adv-layer--facade"><HouseFacade /></div>
            <div className="adv-layer adv-layer--windows">
              {Array.from({ length: 24 }, (_, i) => i + 1).map((day) => {
                const w = byDay.get(day)
                const state = stateFor(day)
                const { shape, hinge } = windowBox(day)
                return (
                  <button
                    key={day}
                    type="button"
                    className={[
                      'adv-window',
                      `adv-window--${shape}`,
                      hinge === 'right' ? 'adv-window--hinge-right' : '',
                      `adv-window--${state}`,
                      `adv-wrap--${day % WRAPS}`,
                      isOpen(day) ? 'adv-window--open' : '',
                      current === day ? 'adv-window--selected' : '',
                    ].join(' ')}
                    style={windowStyle(day)}
                    onClick={() => choose(day)}
                    aria-label={windowLabel(day, state, w)}
                    aria-pressed={current === day}
                  >
                    <span className="adv-window__inside">
                      <span className="adv-window__day">{day}</span>
                      {w && w.flag !== 'none' && <span className={`adv-dot adv-dot--${w.flag}`} />}
                      <WindowGlance w={w} state={state} />
                    </span>
                    {/* A square window has two shutters, the others one door */}
                    {shape === 'square' ? (
                      <>
                        <span className="adv-window__door adv-window__door--left" aria-hidden />
                        <span className="adv-window__door adv-window__door--right" aria-hidden />
                      </>
                    ) : (
                      <span className="adv-window__door" aria-hidden />
                    )}
                    <span className="adv-window__number" aria-hidden>{day}</span>
                  </button>
                )
              })}
            </div>
            <div className="adv-layer adv-layer--front"><HouseFront /></div>
          </div>
        </div>

        <aside className="adv-detail">
          <section className="adv-card paper">
            <div className="adv-intro">
              <h1 className="adv-intro__title">Advent calendar {sample && <SampleBadge />}</h1>
              <p>
                Every window is a day of December. Past days show how the deliveries went, a future window can
                be opened early.
              </p>
              <p className="adv-intro__legend">
                <span><span className="adv-dot adv-dot--expiring" /> stock expires</span>
                <span><span className="adv-dot adv-dot--supply" /> trucks missing or likely late</span>
              </p>
            </div>
            {current ? (
              <Detail year={year} day={current} w={byDay.get(current)} state={stateFor(current)} />
            ) : (
              <p className="muted">Pick a window.</p>
            )}
          </section>
        </aside>
      </div>
    </div>
  )
}

/** What a screen reader says for a window: the same as the eyes get from it */
function windowLabel(day: number, state: State, w?: AdventWindow) {
  const parts = [`December ${day}`]
  if (state === 'today') parts.push('today')
  if (w?.flag === 'expiring') parts.push('stock expires')
  if (w?.flag === 'supply') parts.push('trucks missing or likely late')
  if (w && state === 'past' && w.supply.onTime != null) parts.push(`${w.supply.onTime} of ${w.supply.due} deliveries on time`)
  if (w && state === 'future') parts.push(`${w.supply.due} trucks due`)
  return parts.join(', ')
}

/** The few words that fit inside an open window */
function WindowGlance({ w, state }: { w?: AdventWindow; state: State }) {
  if (state === 'today') return <span className="adv-window__glance">today</span>
  if (!w) return null
  if (state === 'past' && w.supply.onTime != null) {
    return <span className="adv-window__glance num">{w.supply.onTime}/{w.supply.due}<small>on time</small></span>
  }
  if (state === 'future' && w.supply.likelyLate != null) {
    return <span className="adv-window__glance num">{w.supply.due}<small>{w.supply.likelyLate} likely late</small></span>
  }
  return <span className="adv-window__glance num">{w.supply.due}<small>due</small></span>
}

function Detail({ year, day, w, state }: { year: number; day: number; w?: AdventWindow; state: State }) {
  const date = w?.date ?? `${year}-12-${String(day).padStart(2, '0')}`
  const caption = CAPTIONS[w?.flag ?? 'none'][day % 3]
  return (
    <div className={`adv-day adv-day--${w?.flag ?? 'none'}`}>
      <span className="adv-card__eyebrow">
        {state === 'today' ? 'Today' : state === 'past' ? 'How it went' : 'Opened early'}
      </span>
      <h2 className="adv-card__date">{fmtLongDay(date)}</h2>
      <p className="adv-card__caption">{caption}</p>

      {!w ? (
        <p className="adv-card__empty">No numbers for this day.</p>
      ) : (
        <dl className="adv-card__facts">
          <div>
            <dt>Supply trucks due</dt>
            <dd className="num">{fmtInt(w.supply.due)}</dd>
            <small>
              {state === 'future'
                ? w.supply.likelyLate != null ? `${w.supply.likelyLate} likely late by the model` : 'not scored yet'
                : `${w.supply.onTime ?? 0} on time, ${w.supply.late ?? 0} late${w.supply.missing ? `, ${w.supply.missing} missing` : ''}`}
            </small>
            {w.supply.topSupplier && <small>Most from {w.supply.topSupplier}</small>}
          </div>
          <div>
            <dt>Store orders shipping</dt>
            <dd className="num">{fmtInt(w.storeOrders.shipping)}</dd>
            <small>worth {fmtMoney(w.storeOrders.value, w.storeOrders.currency)}</small>
          </div>
          <div>
            <dt>Expiring</dt>
            <dd className="num">{fmtInt(w.expiring.quantity)}</dd>
            <small>{w.expiring.lots === 0 ? 'nothing expires' : `units in ${w.expiring.lots} ${w.expiring.lots === 1 ? 'lot' : 'lots'}`}</small>
          </div>
          {w.humidityPct != null && (
            <div>
              <dt>Humidity</dt>
              <dd className="num">{w.humidityPct}%</dd>
              <small><Link to="/humidity">forecast</Link></small>
            </div>
          )}
        </dl>
      )}

      {w && w.expiring.items.length > 0 && (
        <ul className="adv-card__items">
          {w.expiring.items.map((i) => (
            <li key={i.item}>
              <span>{i.itemName}</span>
              <span className="num mono">{fmtInt(i.quantity)}</span>
            </li>
          ))}
        </ul>
      )}

      {w?.flag === 'expiring' && state !== 'past' && <Link to="/lots" className="btn btn-small adv-card__go">Pick the lots →</Link>}
      {w?.flag === 'expiring' && state === 'past' && <Link to="/writeoff" className="btn btn-small adv-card__go">Write-off list →</Link>}
      {w?.flag === 'supply' && <Link to="/suppliers" className="btn btn-small adv-card__go">Suppliers →</Link>}
    </div>
  )
}
