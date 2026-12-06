import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useAdvent, useMeta } from '../api/hooks'
import type { AdventWindow } from '../api/types'
import facade from '../assets/warehouse.svg'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtInt, fmtLongDay, fmtMoney, parseDay } from '../lib/format'
import './Advent.css'

// The advent calendar: the warehouse facade with 24 windows, December 1 to 24.
// Past days tell how the deliveries went, today glows, a future window can be opened
// early to see what expires that day and how many trucks are due.
//
// The windows sit over the empty wall of the facade (#calendar-area in
// assets/warehouse.svg): x 150..1050, y 340..800 of a 1200 x 900 drawing.

const AREA = { x: 150, y: 340, w: 900, h: 460, gap: 14 }
const COLS = 6
const ROWS = 4

type State = AdventWindow['state']

/** Position of a window in percent of the drawing */
function windowBox(day: number) {
  const i = day - 1
  const col = i % COLS
  const row = Math.floor(i / COLS)
  const cw = (AREA.w - AREA.gap * (COLS + 1)) / COLS
  const ch = (AREA.h - AREA.gap * (ROWS + 1)) / ROWS
  return {
    left: `${((AREA.x + AREA.gap + col * (cw + AREA.gap)) / 1200) * 100}%`,
    top: `${((AREA.y + AREA.gap + row * (ch + AREA.gap)) / 900) * 100}%`,
    width: `${(cw / 1200) * 100}%`,
    height: `${(ch / 900) * 100}%`,
  }
}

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
      <PageHeader title="Advent calendar" sample={sample}>
        Every window is a day of December. Past days show how the deliveries went, future windows can be
        opened early. A <span className="adv-dot adv-dot--expiring" /> red dot means stock expires that day, a{' '}
        <span className="adv-dot adv-dot--supply" /> yellow one means trucks are missing or likely late.
      </PageHeader>

      <div className="adv-layout">
        <div className="adv-house">
          <img src={facade} alt="" className="adv-house__facade" />
          {Array.from({ length: 24 }, (_, i) => i + 1).map((day) => {
            const w = byDay.get(day)
            const state = stateFor(day)
            return (
              <button
                key={day}
                type="button"
                className={[
                  'adv-window',
                  `adv-window--${state}`,
                  isOpen(day) ? 'adv-window--open' : '',
                  current === day ? 'adv-window--selected' : '',
                ].join(' ')}
                style={windowBox(day)}
                onClick={() => choose(day)}
                aria-label={windowLabel(day, state, w)}
                aria-pressed={current === day}
              >
                <span className="adv-window__inside">
                  <span className="adv-window__day">{day}</span>
                  {w && w.flag !== 'none' && <span className={`adv-dot adv-dot--${w.flag}`} />}
                  <WindowGlance w={w} state={state} />
                </span>
                <span className="adv-window__door" aria-hidden>
                  <span className="adv-window__number">{day}</span>
                </span>
              </button>
            )
          })}
        </div>

        <aside className="adv-detail">
          {current ? (
            <Detail year={year} day={current} w={byDay.get(current)} state={stateFor(current)} />
          ) : (
            <div className="panel"><p className="muted">Pick a window.</p></div>
          )}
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
    <section className={`adv-card paper adv-card--${w?.flag ?? 'none'}`}>
      <span className="adv-card__eyebrow">
        {state === 'today' ? 'Today' : state === 'past' ? 'How it went' : 'Opened early'}
      </span>
      <h2 className="adv-card__date">{fmtLongDay(date)}</h2>
      <p className="adv-card__caption">{caption}</p>

      {!w ? (
        <p className="adv-card__empty">No numbers for this day yet. They come with the calendar endpoint of the backend.</p>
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
    </section>
  )
}
