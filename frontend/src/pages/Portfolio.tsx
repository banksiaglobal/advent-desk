// What to pay for tonight (GET /portfolio, GET /portfolio/curve, POST /portfolio/run):
// with so much money to spend, which trucks to bring in on time and which parts to
// rush-order. The server weighs every set over 300 scenarios at night and keeps the
// answer; this screen reads it. ?budget= is the budget asked about, none the set that
// leaves the most after its own cost.

import { useEffect, useMemo, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { usePortfolio, usePortfolioCurve, useRunPortfolio } from '../api/hooks'
import type { PortfolioAction, PortfolioChoice, PortfolioCurve } from '../api/types'
import { ErrorState, Loading, PageHeader, Stat } from '../components/ui'
import { fmtDay, fmtInt, fmtMoment, fmtMoney, plural } from '../lib/format'
import { usePreviewDay } from '../lib/preview'
import './Portfolio.css'

const MAX_BUDGET = 100_000_000

export function PortfolioPage() {
  const [params, setParams] = useSearchParams()
  const raw = params.get('budget')
  const budget = raw != null && raw !== '' && Number.isFinite(Number(raw)) ? Math.min(Math.max(Number(raw), 0), MAX_BUDGET) : null
  const choice = usePortfolio(budget)
  const curve = usePortfolioCurve()
  const setBudget = (b: number | null) =>
    setParams(b == null ? {} : { budget: String(Math.round(b * 100) / 100) }, { replace: true, preventScrollReset: true })

  if (choice.isPending) return <div className="page"><Loading what="Weighing what to pay for" /></div>
  if (choice.isError) return <div className="page"><PageHeader code="BUY" title="What to pay for tonight" /><ErrorState error={choice.error} /></div>

  const { data: c, sample } = choice.data
  const cv = curve.data?.data

  return (
    <div className="page portfolio">
      <PageHeader code="BUY" title="What to pay for tonight" sample={sample}>
        A truck brought in on time or a rush order of a short part: with the money there is tonight,
        which of them save the most gift baskets to {fmtDay(c.horizon)}. Weighed over {fmtInt(c.scenarios.count)} ways the days can go.
        The desk orders nothing and pays for nothing: it only counts.
      </PageHeader>

      <Stale choice={c} />

      <section className="stat-strip">
        <Stat label="At stake" value={fmtMoney(c.baseline.lost, c.currency)} sub="lost with nothing paid for" status={c.baseline.lost > 0 ? 'warning' : 'ok'} />
        <Stat label="Spend" value={fmtMoney(c.recommended.cost, c.currency)} sub={c.budget == null ? 'the best value' : `of ${fmtMoney(c.budget, c.currency)}`} status="ok" />
        <Stat label="Saves" value={fmtMoney(c.recommended.saved.expected, c.currency)} sub={`about ${plural(Math.round(c.recommended.saved.baskets), 'basket')}`} status={c.recommended.saved.expected > 0 ? 'ok' : 'watching'} />
        <Stat label="Left after its cost" value={fmtMoney(c.recommended.net, c.currency)} sub="saved less spent" status={c.recommended.net > 0 ? 'ok' : 'watching'} />
      </section>

      <BudgetBar choice={c} curve={cv} budget={budget} onBudget={setBudget} busy={choice.isFetching && choice.isPlaceholderData} />

      <div className="portfolio__body">
        <section className="panel portfolio__pick" aria-label="The set to take">
          <Recommendation choice={c} onBudget={setBudget} />
        </section>
        <section className="panel portfolio__curve" aria-label="What every budget saves">
          <div className="section-title"><h2>What every budget saves</h2></div>
          {curve.isPending && <Loading what="Drawing the curve" />}
          {curve.isError && <ErrorState error={curve.error} />}
          {cv && <CurveView curve={cv} budget={c.budget} spent={c.recommended.cost} onBudget={setBudget} />}
          {/* Why the curve looks as it does: one part, no truck worth paying for */}
          {cv?.shapeNote && <p className="muted portfolio__baseline">{cv.shapeNote}</p>}
          {cv?.trucksNote && <p className="muted portfolio__baseline">{cv.trucksNote}</p>}
          <p className="muted portfolio__baseline">
            With nothing paid for the shelf and the trucks build {fmtMoney(c.baseline.expected, c.currency)} of
            the {fmtMoney(c.baseline.asked, c.currency)} the stores ask for. No set can save more than {fmtMoney(c.baseline.lost, c.currency)}.
          </p>
        </section>
      </div>

      {/* Never hidden: what an expedite and a rush order cost is not in the data */}
      {cv && <Assumptions curve={cv} />}

      <HowCounted choice={c} curve={cv} />
    </div>
  )
}

/** The data has changed since the night: count it again */
function Stale({ choice: c }: { choice: PortfolioChoice }) {
  const run = useRunPortfolio()
  const preview = !!usePreviewDay()
  return (
    <div className={`portfolio__counted${c.stale ? ' is-stale' : ''}`}>
      <span>
        {c.stale
          ? c.staleNote ?? 'The data has changed since this was counted.'
          : `Counted ${fmtMoment(c.computedAt)}${preview ? ' for the day you look at' : ''}.`}
      </span>
      {c.stale && !preview && (
        <button type="button" className="btn btn-small" disabled={run.isPending} onClick={() => run.mutate()}>
          {run.isPending ? 'Counting…' : 'Count again'}
        </button>
      )}
      {run.isError && <span className="portfolio__error" role="alert">{run.error.message}</span>}
    </div>
  )
}

/** The budget: typed, or one of the steps of the curve, or the best value */
function BudgetBar({ choice: c, curve, budget, onBudget, busy }: {
  choice: PortfolioChoice
  curve?: PortfolioCurve
  budget: number | null
  onBudget: (b: number | null) => void
  busy: boolean
}) {
  const [text, setText] = useState(budget == null ? '' : String(budget))
  useEffect(() => setText(budget == null ? '' : String(budget)), [budget])
  // Asked when the typing rests
  useEffect(() => {
    const n = text.trim() === '' ? null : Number(text)
    if (n === budget || (n != null && (!Number.isFinite(n) || n < 0 || n > MAX_BUDGET))) return
    const wait = setTimeout(() => onBudget(n), 400)
    return () => clearTimeout(wait)
  }, [text, budget, onBudget])
  const steps = (curve?.points ?? []).filter((p) => p.cost > 0).slice(0, 6)
  return (
    <div className="portfolio__budget">
      <label className="portfolio__field">
        <span>Budget tonight</span>
        <span className="portfolio__money">
          <i aria-hidden>$</i>
          <input type="number" inputMode="decimal" min={0} max={MAX_BUDGET} step={50} placeholder="any"
            value={text} onChange={(e) => setText(e.target.value)} aria-label="Budget tonight in dollars" />
        </span>
      </label>
      <div className="portfolio__steps" role="group" aria-label="Budgets to try">
        <button type="button" className={`pf-chip${budget == null ? ' is-on' : ''}`} aria-pressed={budget == null} onClick={() => onBudget(null)}>
          Best value
        </button>
        {steps.map((p) => {
          const b = Math.ceil(p.cost)
          return (
            <button key={p.cost} type="button" className={`pf-chip${budget === b ? ' is-on' : ''}`} aria-pressed={budget === b} onClick={() => onBudget(b)}>
              {fmtMoney(b, c.currency)}
            </button>
          )
        })}
      </div>
      {busy && <span className="muted portfolio__busy">Weighing…</span>}
    </div>
  )
}

/** The set to take, what it saves and what is left out */
function Recommendation({ choice: c, onBudget }: { choice: PortfolioChoice; onBudget: (b: number | null) => void }) {
  const r = c.recommended
  return (
    <>
      <div className="section-title">
        <h2>{r.actions.length ? 'Pay for this' : 'Nothing to pay for'}</h2>
        {r.actions.length > 0 && <span className="hint">{plural(r.actions.length, 'action')}</span>}
      </div>
      <p className="portfolio__summary">{r.summary}</p>
      {c.warning && <p className="portfolio__warning" role="note">{c.warning}</p>}
      {c.method.name === 'greedy' && (
        <p className="portfolio__warning" role="note">Too many actions to weigh every set: this one was built step by step, and nothing proves that no better set exists. {c.method.note}</p>
      )}

      <ul className="portfolio__actions">
        {r.actions.map((a) => <ActionCard key={a.id} action={a} currency={c.currency} />)}
      </ul>

      {c.next && (
        <div className="portfolio__next">
          <span>{c.next.note}</span>
          <button type="button" className="btn btn-small" onClick={() => onBudget(Math.ceil(c.next!.budget))}>
            Try {fmtMoney(Math.ceil(c.next.budget), c.currency)} →
          </button>
        </div>
      )}

      {c.notChosen.length > 0 && (
        <>
          <h3 className="portfolio__h3">Left out</h3>
          <ul className="portfolio__left">
            {c.notChosen.map((n) => (
              <li key={n.id}>
                <span className="portfolio__left-title">{n.title}</span>
                <span className="num">{fmtMoney(n.cost, c.currency)}</span>
                <span className="muted">{n.note}</span>
              </li>
            ))}
          </ul>
        </>
      )}
    </>
  )
}

function ActionCard({ action: a, currency }: { action: PortfolioAction; currency: string }) {
  const truck = a.kind === 'expedite'
  return (
    <li className={`portfolio-action portfolio-action--${a.kind}`}>
      <div className="portfolio-action__head">
        <span className="portfolio-action__kind">{truck ? 'Truck on time' : 'Rush order'}</span>
        <strong className="num">{fmtMoney(a.cost, currency)}</strong>
      </div>
      <strong className="portfolio-action__title">{a.title}</strong>
      <span className="portfolio-action__alone">
        Alone it saves {fmtMoney(a.alone.expected, currency)}, about {plural(Math.round(a.alone.baskets), 'basket')}
      </span>
      <span className="muted">{a.why}</span>
      <span className="muted portfolio-action__cost">{a.costHow}</span>
      {truck && a.supplier?.id && (
        <Link className="portfolio-action__link" to={`/suppliers/${encodeURIComponent(a.supplier.id)}${a.shipmentId ? `?shipment=${encodeURIComponent(a.shipmentId)}` : ''}`}>
          {a.supplier.name ?? 'The supplier'}{a.committed && `, due ${fmtDay(a.committed)}`} →
        </Link>
      )}
    </li>
  )
}

/* ---------------- The curve: budget against saved revenue ---------------- */

const CH = 260
const PAD = { l: 56, r: 16, t: 16, b: 34 }

/** Budget against what it saves on average, the band of eight scenarios of ten behind it.
 *  A budget between two points buys the lower one, so the line steps */
function CurveView({ curve: cv, budget, spent, onBudget }: { curve: PortfolioCurve; budget: number | null; spent: number; onBudget: (b: number | null) => void }) {
  const box = useRef<HTMLDivElement>(null)
  const [hover, setHover] = useState<number | null>(null)
  // As wide as it is drawn, so the labels keep their size on a phone
  const [CW, setCW] = useState(640)
  useEffect(() => {
    const el = box.current
    if (!el) return
    const watch = new ResizeObserver(() => setCW(Math.max(280, el.clientWidth)))
    watch.observe(el)
    return () => watch.disconnect()
  }, [])
  const pts = cv.points
  const geo = useMemo(() => {
    const last = pts[pts.length - 1]
    const xMax = Math.max(budget ?? 0, last?.cost ?? 0, 1) * 1.08
    const yMax = Math.max(...pts.map((p) => p.saved.p90), 1) * 1.08
    const x = (v: number) => PAD.l + (v / xMax) * (CW - PAD.l - PAD.r)
    const y = (v: number) => CH - PAD.b - (v / yMax) * (CH - PAD.t - PAD.b)
    return { xMax, yMax, x, y }
  }, [pts, budget, CW])

  if (cv.degenerate || pts.length < 2) {
    return <p className="portfolio__flat">{cv.degenerateNote ?? 'There is no curve to draw.'}</p>
  }

  const { xMax, yMax, x, y } = geo
  const end = xMax
  // The step line and band: each point holds until the next one
  const step = (val: (i: number) => number) =>
    pts.map((p, i) => `${i ? 'L' : 'M'}${x(p.cost).toFixed(1)},${y(val(i)).toFixed(1)} H${x(i < pts.length - 1 ? pts[i + 1].cost : end).toFixed(1)}`).join(' ')
  const line = step((i) => pts[i].saved.expected)
  const top = pts.map((p, i) => `${i ? 'L' : 'M'}${x(p.cost).toFixed(1)},${y(p.saved.p90).toFixed(1)} H${x(i < pts.length - 1 ? pts[i + 1].cost : end).toFixed(1)}`).join(' ')
  const bottom = [...pts].reverse().map((p, k) => {
    const i = pts.length - 1 - k
    return `L${x(i < pts.length - 1 ? pts[i + 1].cost : end).toFixed(1)},${y(p.saved.p10).toFixed(1)} H${x(p.cost).toFixed(1)}`
  }).join(' ')
  const ticks = (max: number) => [0, 1, 2, 3].map((k) => (max / 1.08) * (k / 3))
  const best = pts[cv.best]
  const h = hover != null ? pts[hover] : null
  const money = (n: number) => fmtMoney(n, cv.currency)

  return (
    <div className="pf-curve" ref={box}>
      <svg viewBox={`0 0 ${CW} ${CH}`} role="img" aria-label={`Budget against revenue saved: ${cv.bestNote}`} onMouseLeave={() => setHover(null)}>
        {ticks(yMax).map((v) => (
          <g key={`y${v}`} className="pf-curve__grid">
            <line x1={PAD.l} x2={CW - PAD.r} y1={y(v)} y2={y(v)} />
            <text x={PAD.l - 8} y={y(v) + 4} textAnchor="end">{money(v)}</text>
          </g>
        ))}
        {ticks(xMax).map((v) => (
          <text key={`x${v}`} className="pf-curve__xtick" x={x(v)} y={CH - PAD.b + 18} textAnchor="middle">{money(v)}</text>
        ))}
        <path className="pf-curve__band" d={`${top} ${bottom} Z`} />
        <path className="pf-curve__line" d={line} />
        {budget != null && <line className="pf-curve__budget" x1={x(budget)} x2={x(budget)} y1={PAD.t} y2={CH - PAD.b} />}
        {pts.map((p, i) => {
          const on = Math.abs(p.cost - spent) < 0.005
          return (
            <g key={i}>
              <circle className={`pf-curve__dot${on ? ' is-on' : ''}${p.best ? ' is-best' : ''}`} cx={x(p.cost)} cy={y(p.saved.expected)} r={on ? 7 : 5} />
              {/* A target larger than the dot */}
              <circle className="pf-curve__hit" cx={x(p.cost)} cy={y(p.saved.expected)} r={16}
                onMouseEnter={() => setHover(i)} onClick={() => onBudget(i === 0 ? 0 : Math.ceil(p.cost))}>
                <title>{`${money(p.cost)}: saves ${money(p.saved.expected)}`}</title>
              </circle>
            </g>
          )
        })}
        {best && cv.best > 0 && (
          <text className="pf-curve__best" x={x(best.cost)} y={y(best.saved.expected) - 14} textAnchor="middle">Best value</text>
        )}
      </svg>
      {h && hover != null && (
        <div className="pf-curve__tip" style={{
          left: `${(x(h.cost) / CW) * 100}%`,
          top: `${(y(h.saved.expected) / CH) * 100}%`,
          transform: x(h.cost) > CW * 0.6 ? 'translate(calc(-100% - 12px), -50%)' : 'translate(12px, -50%)',
        }}>
          <strong>{money(h.cost)}</strong>
          <span>Saves {money(h.saved.expected)}, {money(h.saved.p10)}–{money(h.saved.p90)}</span>
          <span className="muted">{h.step ?? 'Nothing paid for'}</span>
        </div>
      )}
      <p className="muted pf-curve__note">
        <i className="pf-curve__key-line" aria-hidden /> on average · <i className="pf-curve__key-band" aria-hidden /> eight scenarios of ten. {cv.bestNote}
      </p>
      <details className="pf-curve__table">
        <summary>As a table</summary>
        <table>
          <thead><tr><th>Budget</th><th>Saves</th><th>Range</th><th>Left after cost</th></tr></thead>
          <tbody>
            {pts.map((p, i) => (
              <tr key={i} className={p.best ? 'is-best' : undefined}>
                <td className="num">{money(p.cost)}</td>
                <td className="num">{money(p.saved.expected)}</td>
                <td className="num">{money(p.saved.p10)}–{money(p.saved.p90)}</td>
                <td className="num">{money(p.net)}{p.best && ' · best'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </details>
    </div>
  )
}

/** The figures the data of SCO does not hold, named with their values */
function Assumptions({ curve: cv }: { curve: PortfolioCurve }) {
  return (
    <section className="panel portfolio__assumptions" aria-label="Assumptions">
      <div className="section-title">
        <h2>Assumptions</h2>
        <span className="hint">not in the data of SCO, so the desk names them</span>
      </div>
      <dl className="portfolio__assume">
        {cv.assumptions.map((a) => (
          <div key={a.name}>
            <dt><span className="num">{fmtInt(a.value)}</span> {a.unit}</dt>
            <dd>{a.about}</dd>
          </div>
        ))}
      </dl>
    </section>
  )
}

/** Where the numbers come from */
function HowCounted({ choice: c, curve: cv }: { choice: PortfolioChoice; curve?: PortfolioCurve }) {
  return (
    <details className="panel portfolio__how">
      <summary>How it is counted</summary>
      <p>{c.rule}</p>
      <p>{c.scenarios.note}</p>
      <p>{c.method.note}</p>
      <ul>{c.notes.filter((n) => n !== cv?.shapeNote && n !== cv?.trucksNote).map((n) => <li key={n}>{n}</li>)}</ul>
      {cv && (
        <>
          {cv.interactions.length > 0 && (
            <>
              <h3 className="portfolio__h3">Together and apart</h3>
              <p className="muted">{cv.interactionsNote}</p>
              <ul>{cv.interactions.map((i) => <li key={i.actions.join('+')}>{i.note}</li>)}</ul>
            </>
          )}
          {cv.leftOut.length > 0 && (
            <>
              <h3 className="portfolio__h3">Not weighed</h3>
              <ul>{cv.leftOut.map((l) => <li key={l.id}>{l.note}</li>)}</ul>
            </>
          )}
          <h3 className="portfolio__h3">From the data</h3>
          <ul>{cv.fromData.map((f) => <li key={f}>{f}</li>)}</ul>
        </>
      )}
    </details>
  )
}
