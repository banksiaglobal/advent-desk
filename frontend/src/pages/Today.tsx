import { useEffect, useRef, useState } from 'react'
import { downloadReport } from '../api/client'
import { Link } from 'react-router-dom'
import { useToday } from '../api/hooks'
import type { Today as TodayData } from '../api/types'
import { Coupon } from '../components/Coupon'
import { WhileAway } from '../components/Alerts'
import { ImpactExplain, ImpactFigure } from '../components/Impact'
import { ReindeerRun } from '../components/ReindeerRun'
import { ErrorState, Loading, SampleBadge, StatusDot } from '../components/ui'
import { fmtLongDay, fmtMoney, plural } from '../lib/format'
import { screenPath } from '../lib/routes'
import { tourSeen, welcome, welcomed } from '../lib/tour'
import './Today.css'

export function TodayPage() {
  const today = useToday()

  if (today.isPending) return <div className="page"><Loading what="Opening the desk" /></div>
  if (today.isError) return <div className="page"><ErrorState error={today.error} /></div>

  const { data, sample } = today.data
  return (
    <div className="page today">
      <div className="today__intro">
        <div>
          <h1>Good morning, Sam.</h1>
          <p className="today__lead">
            {fmtLongDay(data.today)}. Here is what needs you before the trucks come in.
            {sample && <> <SampleBadge /></>}
          </p>
        </div>
        <div className="today__actions">
          <TourButton />
          <Link to="/pick" className="btn">On the floor →</Link>
          <ReportButton />
        </div>
      </div>

      {/* What the desk raised since Sam was last here, above everything else */}
      <WhileAway />

      <ReindeerRun />

      <section className="today__coupons" aria-label="Key numbers">
        {data.coupons.map((c) => <Coupon key={c.code} coupon={c} sample={sample} />)}
      </section>

      <div className="today__columns">
        <Huddle todos={data.todos} order={data.todoOrder} />
        <Revenue baskets={data.revenueByBasket} />
      </div>
    </div>
  )
}

/**
 * The way into the tour. It glows until this browser has watched it once, and on the
 * very first visit the rest of the screen dims around it, until a click elsewhere.
 */
function TourButton() {
  const [spot, setSpot] = useState(() => !welcomed())
  const link = useRef<HTMLAnchorElement>(null)
  const done = () => {
    welcome()
    setSpot(false)
  }
  useEffect(() => {
    if (!spot) return
    link.current?.focus()
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && done()
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [spot])

  return (
    <>
      {spot && <div className="today__spot" onClick={done} aria-hidden />}
      <div className={`today__tour-box${spot ? ' today__tour-box--spot' : ''}`}>
        <Link
          ref={link}
          to="/tour"
          onClick={welcome}
          className={`btn btn-primary today__tour${tourSeen() ? '' : ' today__tour--new'}`}
          title="Monday, 7:45: the morning of the desk on its real screens. It plays by itself and only reads."
        >
          <span aria-hidden>▶</span> See how it works <span className="today__tour-time">90 s</span>
        </Link>
        {spot && (
          <p className="today__spot-note">
            New here? The desk shows itself in 90 seconds, on its real screens.{' '}
            <button type="button" className="today__spot-skip" onClick={done}>Not now</button>
          </p>
        )}
      </div>
    </>
  )
}

/**
 * The morning report on paper: GET /report.pdf, fetched with the account and saved
 * as a file (a plain link would not be signed in). It is made on the server, which
 * takes a few seconds.
 */
function ReportButton() {
  const [state, setState] = useState<'idle' | 'busy' | Error>('idle')

  async function download() {
    setState('busy')
    try {
      await downloadReport()
      setState('idle')
    } catch (e) {
      setState(e instanceof Error ? e : new Error(String(e)))
    }
  }

  return (
    <div className="today__report">
      <button type="button" className="btn" onClick={download} disabled={state === 'busy'}>
        <span aria-hidden>⤓</span> {state === 'busy' ? 'Making the PDF…' : 'Download PDF'}
      </button>
      {state instanceof Error && <span className="today__report-error" role="alert">{state.message}</span>}
    </div>
  )
}

/** A line that asks Sam to call a supplier opens its call sheet too */
const isCall = (t: TodayData['todos'][number]) => t.target === 'suppliers' && !!t.params.supplier && /^call\b/i.test(t.title)

function Huddle({ todos, order }: { todos: TodayData['todos']; order?: string }) {
  return (
    <section className="panel huddle">
      <div className="section-title">
        <h2>Before the 9 a.m. huddle</h2>
        <span className="hint">{plural(todos.length, 'thing')}{order ? ', by what is at stake' : ', most urgent first'}</span>
      </div>
      {/* The order is the server's: the rule comes with it, so the words cannot go stale */}
      {order && <p className="huddle__order">{order}</p>}
      {todos.length === 0 ? (
        <p className="muted">Nothing urgent. Enjoy the coffee while it is hot.</p>
      ) : (
        <ol className="huddle__list">
          {todos.map((t) => (
            <li key={t.rank} className="huddle__line">
              <Link to={screenPath(t.target, t.params)} className="huddle__item">
                <span className="huddle__rank num">{t.rank}</span>
                <span className="huddle__text">
                  <span className="huddle__title">{t.title}</span>
                  <span className="huddle__why">{t.why}</span>
                </span>
                <span className="huddle__end">
                  {t.impact && <ImpactFigure impact={t.impact} />}
                  <StatusDot status={t.status} />
                </span>
              </Link>
              {/* Outside the link: a disclosure inside a link would be a link too */}
              {(t.impact || isCall(t)) && (
                <div className="huddle__more">
                  {isCall(t) && (
                    <Link to={`/suppliers/${encodeURIComponent(t.params.supplier!)}/call`} className="huddle__call">☎ Call sheet</Link>
                  )}
                  {t.impact && (
                    <details className="huddle__how">
                      <summary>What depends on it</summary>
                      <ImpactExplain impact={t.impact} />
                    </details>
                  )}
                </div>
              )}
            </li>
          ))}
        </ol>
      )}
    </section>
  )
}

function Revenue({ baskets }: { baskets: TodayData['revenueByBasket'] }) {
  const max = Math.max(1, ...baskets.map((b) => b.revenue))
  const total = baskets.reduce((a, b) => a + b.revenue, 0)
  return (
    <section className="panel revenue">
      <div className="section-title">
        <h2>Revenue by basket</h2>
        <span className="hint">{fmtMoney(total)} in store orders</span>
      </div>
      <ul className="revenue__list">
        {baskets.map((b) => (
          <li key={b.productId}>
            <span className="revenue__name">{b.name}</span>
            <span className="revenue__bar"><i style={{ width: `${(b.revenue / max) * 100}%` }} /></span>
            <span className="revenue__value num mono">{fmtMoney(b.revenue, b.currency)}</span>
          </li>
        ))}
      </ul>
    </section>
  )
}
