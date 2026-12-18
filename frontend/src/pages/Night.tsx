// The night shift (GET /night, POST /night/run, POST /night/actions/{id}/approve|reject|cancel,
// PUT /night/policy): what the desk did by itself while it was closed, what it prepared
// for a signature, and what it may do by itself, kind by kind.

import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useNight, useNightDecision, useNightPolicy, useRunNight, useSetNightPolicy } from '../api/hooks'
import type { NightAction, NightKind, NightLevel, NightPolicy, NightReport, Screen } from '../api/types'
import { ErrorState, Loading, PageHeader, Stat } from '../components/ui'
import { fmtDay, fmtMoment, plural } from '../lib/format'
import { usePreviewDay } from '../lib/preview'
import { screenPath } from '../lib/routes'
import './Night.css'

export const KIND_LABEL: Record<NightKind, string> = {
  'truck.issue': 'Issue for a truck',
  'truck.ask': 'Question to a supplier',
  'lot.writeoff': 'Write-off',
  'store.letter': 'Letter to a store',
}

const STATUS_LABEL: Record<NightAction['status'], string> = {
  done: 'Done by the desk',
  awaiting: 'Waits for a signature',
  approved: 'Signed',
  rejected: 'Rejected',
  cancelled: 'Taken back',
  failed: 'Failed',
  planned: 'Would be made',
}

const LEVEL_LABEL: Record<NightLevel, string> = {
  auto: 'By itself',
  sign: 'With a signature',
  off: 'Off',
}

export function NightPage() {
  const night = useNight()

  if (night.isPending) return <div className="page"><Loading what="Reading the night" /></div>
  if (night.isError) return <div className="page"><PageHeader code="NGT" title="Night shift" /><ErrorState error={night.error} /></div>

  const { data: n, sample } = night.data
  const waiting = n.actions.filter((a) => a.status === 'awaiting')
  const journal = n.actions.filter((a) => a.status !== 'awaiting')
  const c = n.counts

  return (
    <div className="page night">
      <PageHeader code="NGT" title="Night shift" sample={sample}>
        While the desk is closed it looks at the day and acts: some things by itself, the rest
        prepared for a person to sign. Nothing it does is hidden: every action is in the journal with
        why it was made and whether it can be taken back.
      </PageHeader>

      <RunBar report={n} />

      <section className="stat-strip stat-strip--4">
        {n.preview ? (
          <Stat label="Would be made" value={String(c.planned)} sub="on the day you look at" status={c.planned ? 'watching' : 'ok'} />
        ) : (
          <Stat label="Done by the desk" value={String(c.done)} sub="by itself, in the journal" status="ok" />
        )}
        <Stat label="Wait for a signature" value={String(c.awaiting)} sub="approve or reject" status={c.awaiting ? 'watching' : 'ok'} />
        <Stat label="Signed" value={String(c.approved)} sub={c.failed ? `${c.failed} failed` : 'done on a signature'} status={c.failed ? 'warning' : 'ok'} />
        <Stat label="Rejected or taken back" value={String(c.rejected + c.cancelled)} sub="not proposed again" status="ok" />
      </section>

      <div className="night__body">
        <div className="night__actions">
          {waiting.length > 0 && (
            <section className="panel" aria-label="Waits for a signature">
              <div className="section-title"><h2>Waits for your signature</h2><span className="hint">{plural(waiting.length, 'action')}</span></div>
              <ul className="night-list">{waiting.map((a, i) => <li key={a.id ?? i}><ActionCard action={a} /></li>)}</ul>
            </section>
          )}
          <section className="panel" aria-label="Journal">
            <div className="section-title">
              <h2>{n.preview ? 'What the desk would do' : 'The journal of the night'}</h2>
              <span className="hint">{fmtDay(n.night)}, in the order made</span>
            </div>
            {journal.length ? (
              <ul className="night-list">{journal.map((a, i) => <li key={a.id ?? i}><ActionCard action={a} /></li>)}</ul>
            ) : (
              <p className="muted night__empty">{n.actions.length ? 'Everything of the night waits for a signature above.' : n.headline}</p>
            )}
          </section>
        </div>
        <Policy preview={n.preview} />
      </div>
    </div>
  )
}

/** The night in a sentence, when it ran, and a run by hand */
function RunBar({ report: n }: { report: NightReport }) {
  const run = useRunNight()
  const preview = !!usePreviewDay() || n.preview
  const added = run.data?.data.run
  return (
    <div className={`night__run${n.preview ? ' is-preview' : ''}`}>
      <div>
        <p className="night__headline">{n.headline}</p>
        <p className="muted night__ran">
          {n.preview
            ? 'A look ahead: nothing is stored for a day that is only looked at.'
            : n.ranAt ? `Last ran ${fmtMoment(n.ranAt)}. It runs by itself every night, after the daily feed.` : 'It runs by itself every night, after the daily feed.'}
        </p>
        {added && (
          <p className="night__added" role="status">
            {added.made ? `This run added ${plural(added.made, 'action')}: ${added.done} done, ${added.awaiting} for a signature${added.failed ? `, ${added.failed} failed` : ''}.` : 'This run found nothing new: every cause is in the journal already.'}
            {added.closed > 0 && ` ${plural(added.closed, 'issue')} closed: the truck arrived.`}
          </p>
        )}
        {run.isError && <p className="night__error" role="alert">{run.error.message}</p>}
      </div>
      {!preview && (
        <button type="button" className="btn btn-small" disabled={run.isPending} onClick={() => run.mutate()}>
          {run.isPending ? 'Running…' : 'Run now'}
        </button>
      )}
    </div>
  )
}

/** One action: what, why, what it is worth, what came of it, and what a person can do with it */
function ActionCard({ action: a }: { action: NightAction }) {
  const decide = useNightDecision()
  const [taking, setTaking] = useState(false)
  const busy = decide.isPending
  const go = (how: 'approve' | 'reject' | 'cancel') => a.id != null && decide.mutate({ id: a.id, how }, { onSuccess: () => setTaking(false) })
  return (
    <article className={`night-card night-card--${a.status}`}>
      <header className="night-card__head">
        <span className="night-card__kind">{KIND_LABEL[a.kind]}</span>
        <span className={`night-card__status night-card__status--${a.status}`}>{STATUS_LABEL[a.status]}</span>
        {a.impact?.display && <span className="night-card__impact">{a.impact.display}</span>}
      </header>
      <h3 className="night-card__what">{a.what}</h3>
      <p className="night-card__why">{a.why}</p>
      {a.result && <p className="night-card__result">{a.result}</p>}
      {a.request && (
        <p className="night-card__request muted">
          {a.request.summary}
          {a.request.status === 'waiting' && a.request.waitUntil && <> The desk waits until {fmtMoment(a.request.waitUntil)}.</>}{' '}
          <Link to="/requests">Questions →</Link>
        </p>
      )}
      {a.letter && (
        <details className="night-card__letter">
          <summary>The letter: {a.letter.subject}</summary>
          <pre>{a.letter.text}</pre>
          <p className="muted">{a.letter.sent ? 'Sent by e-mail.' : 'A draft: it has not left this server.'}</p>
        </details>
      )}
      <p className="night-card__who muted">
        {a.status === 'planned' ? 'Only planned' : `Made ${fmtMoment(a.at)} by ${a.by}`}
        {a.decidedBy && ` · ${a.status === 'rejected' ? 'rejected' : 'signed'} by ${a.decidedBy} ${fmtMoment(a.decidedAt)}`}
        {a.cancelledBy && ` · taken back by ${a.cancelledBy} ${fmtMoment(a.cancelledAt)}`}
      </p>

      <div className="night-card__foot">
        {a.can.approve && <button type="button" className="btn btn-small btn-primary" disabled={busy} onClick={() => go('approve')}>Approve</button>}
        {a.can.reject && <button type="button" className="btn btn-small" disabled={busy} onClick={() => go('reject')}>Reject</button>}
        {a.can.cancel && !taking && <button type="button" className="btn btn-small" disabled={busy} onClick={() => setTaking(true)}>Take back</button>}
        {taking && (
          <span className="night-card__confirm">
            Take it back?
            <button type="button" className="btn btn-small btn-primary" disabled={busy} onClick={() => go('cancel')}>Yes, take back</button>
            <button type="button" className="btn btn-small" disabled={busy} onClick={() => setTaking(false)}>No</button>
          </span>
        )}
        <Link className="night-card__open" to={screenPath(a.target as Screen, a.params)}>Open →</Link>
      </div>
      {(a.can.approve || a.can.cancel || taking) && <p className="night-card__undo muted">{a.undo}</p>}
      {decide.isError && <p className="night__error" role="alert">{decide.error.message}</p>}
    </article>
  )
}

/** What the desk may do by itself, kind by kind */
function Policy({ preview }: { preview: boolean }) {
  const policy = useNightPolicy()
  const looking = !!usePreviewDay() || preview
  return (
    <aside className="panel night__policy" aria-label="What the desk may do">
      <div className="section-title"><h2>What the desk may do</h2></div>
      {policy.isPending && <Loading what="Reading the policy" />}
      {policy.isError && <ErrorState error={policy.error} />}
      {policy.data && <PolicyKinds policy={policy.data.data} looking={looking} />}
    </aside>
  )
}

function PolicyKinds({ policy: p, looking }: { policy: NightPolicy; looking: boolean }) {
  const set = useSetNightPolicy()
  return (
    <>
      <ul className="night-policy">
        {p.kinds.map((k) => (
          <li key={k.kind}>
            <strong>{KIND_LABEL[k.kind]}</strong>
            <p className="muted">{k.what}</p>
            <div className="night-policy__levels" role="radiogroup" aria-label={KIND_LABEL[k.kind]}>
              {k.allowed.map((level) => (
                <button key={level} type="button" role="radio" aria-checked={k.level === level}
                  className={`night-policy__level${k.level === level ? ' is-on' : ''}`}
                  disabled={looking || set.isPending}
                  onClick={() => k.level !== level && set.mutate({ [k.kind]: level })}>
                  {LEVEL_LABEL[level]}
                </button>
              ))}
            </div>
            {k.never && <p className="night-policy__never">{k.never}</p>}
            {k.level !== k.default && (
              <button type="button" className="night-policy__reset" disabled={looking || set.isPending} onClick={() => set.mutate({ [k.kind]: null })}>
                Back to {LEVEL_LABEL[k.default].toLowerCase()}, the default
              </button>
            )}
          </li>
        ))}
      </ul>
      <p className="muted night-policy__letters">{p.letters.note}</p>
      {looking && <p className="muted night-policy__letters">The policy is changed on the day of the desk, not on a day looked at.</p>}
      {set.isError && <p className="night__error" role="alert">{set.error.message}</p>}
    </>
  )
}
