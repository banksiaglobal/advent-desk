import { useState } from 'react'
import { downloadReport } from '../api/client'
import { Link } from 'react-router-dom'
import { useSummary, useToday } from '../api/hooks'
import type { Today as TodayData } from '../api/types'
import { Coupon } from '../components/Coupon'
import { WhileAway } from '../components/Alerts'
import { AskDesk } from '../components/Ask'
import { ImpactExplain, ImpactFigure } from '../components/Impact'
import { ReindeerRun } from '../components/ReindeerRun'
import { ErrorState, Loading, SampleBadge, StatusDot } from '../components/ui'
import { fmtLongDay, fmtMoney, plural } from '../lib/format'
import { screenPath } from '../lib/routes'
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
          <Link to="/tour" className="btn btn-primary today__tour" title="Five decisions on their real screens. It plays by itself and only reads.">
            <span aria-hidden>▶</span> Monday, 7:45 in 90 seconds
          </Link>
          <Link to="/pick" className="btn">On the floor →</Link>
          <ReportButton />
        </div>
      </div>

      {/* What the desk raised since Sam was last here, above everything else */}
      <WhileAway />

      <ReindeerRun />

      <Brief />

      <section className="today__coupons" aria-label="Key numbers">
        {data.coupons.map((c) => <Coupon key={c.code} coupon={c} sample={sample} />)}
      </section>

      <div className="today__columns">
        <Huddle todos={data.todos} order={data.todoOrder} />
        <Revenue baskets={data.revenueByBasket} />
      </div>

      {/* After the list of the morning: a question it does not answer */}
      <div className="today__ask">
        <AskDesk />
      </div>

      <MondayTest coupons={data.coupons.map((c) => c.code)} />
    </div>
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

/**
 * The morning brief of GET /summary: three sentences on the numbers below. It is
 * asked for apart from the rest of the screen, because a language model may need a
 * few seconds for it, and it is left out when it fails: the desk works without it.
 */
function Brief() {
  const brief = useSummary()
  if (brief.isError) return null
  return (
    <section className="brief" aria-label="Morning brief">
      <h2 className="brief__label">Morning brief</h2>
      {brief.isPending ? (
        <p className="brief__text brief__text--pending">Reading the numbers…</p>
      ) : (
        <>
          <p className="brief__text">{brief.data.data.sentences.join(' ')}</p>
          <p className="brief__by">
            {brief.data.data.source === 'llm'
              ? 'Written by AI from the numbers below. Every number in it was checked against them.'
              : 'Put together from the numbers below.'}
            {brief.data.sample && <> <SampleBadge /></>}
          </p>
          {/* What the desk did while it was closed: its own line, not one of the sentences */}
          {brief.data.data.night && (
            <p className="brief__night">
              <Link to="/night">{brief.data.data.night} <span aria-hidden>→</span></Link>
            </p>
          )}
        </>
      )}
    </section>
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

const SAM_SAYS = [
  'Tell me which lot to pack and I will stop arguing with the label printer.',
  'If North Pole Confections is late again, I am telling the reindeer.',
  'Fewer spreadsheets, more cookies. That was the deal.',
  'I read the coupons before my coffee. Then I read them again after.',
  'A cookie that went soft on the dock is a cookie nobody buys.',
  'Expired is expired. Pull it, log it, move on.',
]

// `so far` is a screen that already shows something before its coupon arrives
const CHECKS: { code: string; text: string; soFar?: { to: string; text: string } }[] = [
  { code: 'LOT', text: 'I know which lot to pack first' },
  { code: 'SUP', text: 'I know which supplier to call' },
  { code: 'EXP', text: 'I know what comes off the shelves' },
  { code: 'HUM', text: 'I know if the dock gets damp this week', soFar: { to: '/humidity', text: 'the history so far →' } },
  { code: 'STR', text: 'I know which stores got their boxes late' },
  { code: 'BSK', text: 'I know which baskets we cannot build' },
]

function MondayTest({ coupons }: { coupons: string[] }) {
  const [line, setLine] = useState(0)
  const passed = CHECKS.filter((c) => coupons.includes(c.code)).length
  return (
    <section className="monday paper">
      <div className="monday__text">
        <h2>Monday-morning test</h2>
        <p className="monday__sub">
          Would Sam use this on Monday at 7:45? Sam's own checklist, or{' '}
          <Link to="/tour" className="monday__tour">watch that Monday in 90 seconds →</Link>
        </p>
        <ul className="monday__checks">
          {CHECKS.map((c) => {
            const ok = coupons.includes(c.code)
            return (
              <li key={c.code} className={ok ? 'ok' : 'todo'}>
                <span className="monday__box" aria-hidden>{ok ? '✓' : ''}</span>
                {c.text}
                {!ok && <span className="monday__soon">coming soon</span>}
                {!ok && c.soFar && <Link to={c.soFar.to} className="monday__so-far">{c.soFar.text}</Link>}
              </li>
            )
          })}
          <li className="ok"><span className="monday__box" aria-hidden>✓</span>I did not open a single spreadsheet</li>
        </ul>
      </div>
      <div className="monday__sam">
        <div className={`monday__stamp ${passed >= 4 ? '' : 'monday__stamp--pending'}`}>
          <span>Sam approved</span>
          <small>after coffee #2</small>
        </div>
        <blockquote className="monday__quote">“{SAM_SAYS[line]}”</blockquote>
        <button type="button" className="btn btn-small monday__ask" onClick={() => setLine((line + 1) % SAM_SAYS.length)}>
          Ask Sam again
        </button>
      </div>
    </section>
  )
}
