// The questions the desk sent suppliers and what came of them (GET /supplier-requests),
// "I am the supplier" (POST /supplier-requests/demo) and who keeps their word
// (GET /suppliers/word). ?status= filters the list.

import { Link, useSearchParams } from 'react-router-dom'
import { useDemoRequest, useSupplierRequests, useSupplierWord } from '../api/hooks'
import { replyPage, replyToken } from '../api/door'
import type { Screen, SupplierAnswer, SupplierRequest, SupplierRequestList, SupplierRequestStarted, SupplierWord } from '../api/types'
import { ErrorState, Loading, PageHeader, Stat } from '../components/ui'
import { fmtDay, fmtMoment, fmtPct } from '../lib/format'
import { usePreviewDay } from '../lib/preview'
import { screenPath } from '../lib/routes'
import './Requests.css'

const STATUSES = ['all', 'waiting', 'answered', 'escalated', 'closed', 'failed'] as const
const STATUS_LABEL: Record<SupplierRequest['status'] | 'all', string> = {
  all: 'All',
  waiting: 'Waiting',
  answered: 'Answered',
  escalated: 'Needs a call',
  closed: 'Closed',
  failed: 'Failed',
}

export const ANSWER_TEXT: Record<SupplierAnswer, string> = {
  'on-time': 'On time',
  'new-date': 'Another day',
  'not-coming': 'Not coming',
  'dont-know': 'Does not know',
}

const GRADE_LABEL: Record<SupplierWord['grade'], string> = {
  'keeps-word': 'Keeps its word',
  mixed: 'Mixed',
  'breaks-word': 'Breaks its word',
  'no-record': 'No record yet',
}

export function RequestsPage() {
  const [params, setParams] = useSearchParams()
  const status = params.get('status') ?? 'all'
  const list = useSupplierRequests(status)

  if (list.isPending && !list.data) return <div className="page"><Loading what="Reading the questions" /></div>
  if (list.isError) return <div className="page"><PageHeader code="ASK" title="Questions to suppliers" /><ErrorState error={list.error} /></div>

  const { data: l, sample } = list.data
  const c = l.counts
  const setStatus = (s: string) => setParams(s === 'all' ? {} : { status: s }, { replace: true, preventScrollReset: true })

  return (
    <div className="page requests">
      <PageHeader code="ASK" title="Questions to suppliers" sample={sample}>
        When a truck is late or likely late, the desk asks its supplier when it comes. A named day becomes a
        promise and SCO counts what it costs. No answer, or no good one, leaves a call for the warehouse
        manager, but only when baskets wait for the truck: otherwise no call is needed.
      </PageHeader>

      <Settings list={l} />

      <section className="stat-strip stat-strip--4 stat-strip--5">
        <Stat label="Waiting" value={String(c.waiting)} sub="for the answer" status={c.waiting ? 'watching' : 'ok'} />
        <Stat label="Answered" value={String(c.answered)} sub="a day named or on time" status="ok" />
        <Stat label="Need a call" value={String(c.needCall)} sub="silent or no good answer" status={c.needCall ? 'warning' : 'ok'} />
        <Stat label="No call needed" value={String(c.noCall ?? 0)} sub="no basket waits for the truck" status="ok" />
        <Stat label="Left today" value={String(l.settings.remainingToday)} sub="questions the desk may still ask" status="ok" />
      </section>

      <Demo />

      <section className="panel" aria-label="Questions">
        <div className="section-title"><h2>The questions</h2><span className="hint">Newest first · <Link to="/tasks">Calls to make →</Link></span></div>
        <div className="req-filter" role="group" aria-label="Status">
          {STATUSES.map((s) => (
            <button key={s} type="button" aria-pressed={status === s}
              className={`pf-chip${status === s ? ' is-on' : ''}`} onClick={() => setStatus(s)}>
              {STATUS_LABEL[s]}
              {s !== 'all' && <span className="req-filter__n num"> {s === 'escalated' ? c.escalated : c[s]}</span>}
            </button>
          ))}
        </div>
        {l.requests.length ? (
          <ul className="req-list">{l.requests.map((r) => <li key={r.id}><RequestCard request={r} /></li>)}</ul>
        ) : (
          <p className="muted">{status === 'all' ? 'The desk has asked no supplier yet.' : 'No question in this state.'}</p>
        )}
      </section>

      <Word />
    </div>
  )
}

/** How the desk asks on this server, and whether the answers are real */
function Settings({ list: { settings: s } }: { list: SupplierRequestList }) {
  return (
    <div className={`req-settings${s.simulator ? ' is-simulated' : ''}`}>
      {s.simulator && <strong className="req-settings__sim">The answers come from a simulator, not from suppliers.</strong>}
      <span>{s.note}</span>
      <span className="muted">
        {s.autoAsk ? 'The desk asks by itself about every truck at risk.' : 'The desk asks when told to.'}
        {` It waits ${s.waitMinutes} minutes for an answer; a link is good for ${s.linkHours} hours.`}
      </span>
    </div>
  )
}

/** "I am the supplier": a question whose link is ours, to answer it on the supplier's page */
function Demo() {
  const demo = useDemoRequest()
  const preview = !!usePreviewDay()
  const made = demo.data?.data
  return (
    <section className="panel req-demo" aria-label="I am the supplier">
      <div>
        <h2>I am the supplier</h2>
        <p className="muted">
          The desk asks about the truck that would cost the most and gives you the link it would send.
          Answer it as the supplier, then watch the answer, the promise or the call appear below.
        </p>
      </div>
      <button type="button" className="btn btn-primary" disabled={demo.isPending || preview} onClick={() => demo.mutate()}>
        {demo.isPending ? 'Asking…' : 'Ask as a demo'}
      </button>
      {made && <ReplyLink request={made} />}
      {demo.isError && <p className="req-error" role="alert">{demo.error.message}</p>}
    </section>
  )
}

/** The link of a question whose answer is ours to give */
export function ReplyLink({ request: r }: { request: SupplierRequest | SupplierRequestStarted }) {
  const token = replyToken(r.replyUrl)
  return (
    <div className="req-link" role="status">
      <span>{'started' in r && !r.started ? 'Already asked: ' : ''}{r.summary}</span>
      {token && (
        <span className="req-link__go">
          <a className="btn btn-small" href={replyPage(token)} target="_blank" rel="noopener noreferrer">Open the supplier's page ↗</a>
          {r.replyCode && <span className="muted">code <span className="mono">{r.replyCode}</span></span>}
        </span>
      )}
    </div>
  )
}

function RequestCard({ request: r }: { request: SupplierRequest }) {
  const token = r.status === 'waiting' ? replyToken(r.replyUrl) : null
  return (
    <article className={`req-card req-card--${r.status}`}>
      <header className="req-card__head">
        <Link to={`/suppliers/${encodeURIComponent(r.supplierId)}`} className="req-card__who">{r.supplierName}</Link>
        <span className={`req-card__status req-card__status--${r.noCall ? 'nocall' : r.status}`}>{r.noCall ? 'No call needed' : STATUS_LABEL[r.status]}</span>
        {r.price && <span className="req-card__price">{r.price.display}</span>}
      </header>
      <p className="req-card__summary">{r.summary}</p>
      {r.answer && (
        <p className="req-card__answer">
          <strong>{ANSWER_TEXT[r.answer]}</strong>
          {r.promisedDate && ` · arrives ${fmtDay(r.promisedDate)}`}
          {r.note && <> · <q>{r.note}</q></>}
          <span className="muted">{r.via && ` · by ${r.via}`}{r.answeredLate && ' · after the desk stopped waiting'}</span>
        </p>
      )}
      {r.price && <p className="req-card__line muted">The desk counts: {r.price.summary}</p>}
      {r.scenario && (
        <p className="req-card__line muted">
          SCO scenario analysis{r.scenario.issueId && ` (${r.scenario.issueId})`}: {r.scenario.status === 'complete' ? r.scenario.display : r.scenario.status === 'queued' ? 'counting…' : 'could not count it'}
        </p>
      )}
      <footer className="req-card__foot">
        <span className="muted">
          Asked {fmtMoment(r.askedAt)}{r.askedBy && ` by ${r.askedBy}`}
          {r.status === 'waiting' && r.waitUntil && <> · waits until {fmtMoment(r.waitUntil)}</>}
        </span>
        {token && <a href={replyPage(token)} target="_blank" rel="noopener noreferrer">Answer as the supplier ↗</a>}
        {r.needsCall && <Link to={`/suppliers/${encodeURIComponent(r.supplierId)}/call`}>Call sheet →</Link>}
        <Link to={screenPath(r.target as Screen, r.params)}>The truck →</Link>
      </footer>
    </article>
  )
}

/** Who keeps their word: the promises and answers of every supplier, in a sentence */
function Word() {
  const word = useSupplierWord()
  return (
    <section className="panel req-word" aria-label="Who keeps their word">
      <div className="section-title"><h2>Who keeps their word</h2><span className="hint">Kept promises first</span></div>
      {word.isPending ? <Loading /> : word.isError ? <ErrorState error={word.error} /> : (
        <>
          <ul className="req-word__list">
            {word.data.data.suppliers.map((w) => (
              <li key={w.supplierId}>
                <Link to={`/suppliers/${encodeURIComponent(w.supplierId)}`}>{w.supplierName}</Link>
                <span className={`req-word__grade req-word__grade--${w.grade}`}>
                  {GRADE_LABEL[w.grade]}{w.keptPct != null && ` · ${fmtPct(w.keptPct)} kept`}
                </span>
                <p className="muted">{w.verdict}</p>
              </li>
            ))}
          </ul>
          <p className="muted req-word__note">{word.data.data.note}</p>
        </>
      )}
    </section>
  )
}
