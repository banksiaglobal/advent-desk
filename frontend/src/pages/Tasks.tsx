// The Workflow tasks of the warehouse manager in SCO (GET /tasks, POST /tasks/{id}/complete):
// call the supplier about a truck, made by a scenario analysis that found baskets at
// stake or by a question to the supplier that settled nothing. ?status= open, done, all.

import { useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useCompleteTask, useTasks } from '../api/hooks'
import type { Screen, Task, TaskOutcome } from '../api/types'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtDay, fmtMoment } from '../lib/format'
import { usePreviewDay } from '../lib/preview'
import { screenPath } from '../lib/routes'
import './Tasks.css'

const OUTCOME_LABEL: Record<TaskOutcome, string> = {
  'on-time': 'It comes on time',
  'new-date': 'It comes on another day',
  'not-coming': 'It is not coming',
  'no-answer': 'Nobody answered',
}

const STATUSES = [['open', 'To do'], ['done', 'Done'], ['all', 'All']] as const

export function TasksPage() {
  const [params, setParams] = useSearchParams()
  const raw = params.get('status')
  const status = raw === 'done' || raw === 'all' ? raw : 'open'
  const tasks = useTasks(status)

  if (tasks.isPending) return <div className="page"><Loading what="Reading the tasks" /></div>
  if (tasks.isError) return <div className="page"><PageHeader code="TSK" title="Calls to make" /><ErrorState error={tasks.error} /></div>

  const { data: l, sample } = tasks.data
  return (
    <div className="page tasks">
      <PageHeader code="TSK" title="Calls to make" sample={sample}>
        The tasks SCO Workflow holds for the role “{l.role}”: call the supplier of a truck the baskets wait for.
        SCO makes one when its scenario analysis finds baskets at stake, the desk when a supplier left its question unsettled.
        What the supplier says closes the task, and a day named becomes a promise.
      </PageHeader>

      <div className="req-filter" role="group" aria-label="Status">
        {STATUSES.map(([s, label]) => (
          <button key={s} type="button" aria-pressed={status === s} className={`pf-chip${status === s ? ' is-on' : ''}`}
            onClick={() => setParams(s === 'open' ? {} : { status: s }, { replace: true, preventScrollReset: true })}>
            {label}{s !== 'all' && <span className="req-filter__n num"> {l.counts[s]}</span>}
          </button>
        ))}
        <Link to="/requests" className="tasks__aside">Questions to suppliers →</Link>
      </div>

      {l.tasks.length ? (
        <ul className="tasks__list">{l.tasks.map((t) => <li key={t.id}><TaskCard task={t} /></li>)}</ul>
      ) : (
        <p className="muted panel">{status === 'open' ? 'No call to make: every task is answered.' : 'No task here.'}</p>
      )}
    </div>
  )
}

function TaskCard({ task: t }: { task: Task }) {
  const [outcome, setOutcome] = useState<TaskOutcome | null>(null)
  const [date, setDate] = useState('')
  const [note, setNote] = useState('')
  const done = useCompleteTask()
  const preview = !!usePreviewDay()
  const ready = outcome != null && (outcome !== 'new-date' || date !== '') && !done.isPending
  return (
    <article className={`panel task task--${t.status}`}>
      <header className="task__head">
        <span className={`task__kind${t.source === 'sco-scenario-analysis' ? ' is-sco' : ''}`}>
          {t.kind === 'supplier-request' ? 'From a question of the desk' : `SCO scenario analysis${t.issueId ? ` · ${t.issueId}` : ''}`}
        </span>
        <strong className="task__stake">{t.display}</strong>
      </header>
      <h2 className="task__subject">{t.subject}</h2>
      <p className="task__message">{t.message}</p>
      <p className="task__meta muted">
        {t.askedAt ? <>Asked the supplier {fmtMoment(t.askedAt)}, made {fmtMoment(t.createdAt)}</> : <>Made {fmtMoment(t.createdAt)}</>} · <Link to={`/suppliers/${encodeURIComponent(t.supplierId)}/call`}>Call sheet of {t.supplierName} →</Link>
        {' '}· <Link to={screenPath(t.target as Screen, t.params)}>The truck →</Link>
      </p>

      {t.status === 'done' ? (
        <p className="task__answer">
          <strong>{t.outcome ? OUTCOME_LABEL[t.outcome] : 'Answered'}</strong>
          {t.promisedDate && ` · ${fmtDay(t.promisedDate)}`}
          {t.note && <> · <q>{t.note}</q></>}
          <span className="muted">{t.answeredBy && ` · ${t.answeredBy}`}{t.answeredAt && `, ${fmtMoment(t.answeredAt)}`}</span>
        </p>
      ) : (
        <form className="task__form" onSubmit={(e) => { e.preventDefault(); if (ready && outcome) done.mutate({ id: t.id, answer: { outcome, date: outcome === 'new-date' ? date : null, note: note.trim() || null } }) }}>
          <fieldset>
            <legend>What the supplier said</legend>
            {t.outcomes.map((o) => (
              <label key={o} className={`pf-chip task__outcome${outcome === o ? ' is-on' : ''}`}>
                <input type="radio" name={`outcome-${t.id}`} value={o} checked={outcome === o} onChange={() => setOutcome(o)} />
                {OUTCOME_LABEL[o]}
              </label>
            ))}
          </fieldset>
          {outcome === 'new-date' && (
            <label className="task__field">The day <input type="date" required value={date} onChange={(e) => setDate(e.target.value)} /></label>
          )}
          <label className="task__field task__field--note">Note <input type="text" maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="What else was said" /></label>
          <button type="submit" className="btn btn-small btn-primary" disabled={!ready || preview}>{done.isPending ? 'Saving…' : 'Close the task'}</button>
          {done.isError && <p className="task__error" role="alert">{done.error.message}</p>}
        </form>
      )}
    </article>
  )
}
