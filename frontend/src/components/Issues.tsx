// Issues of SCO Issue Management: the form that logs one and the card that shows one.
// The supplier card and the Issues screen both use them.

import { useId, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../api/client'
import { useCreateIssue, useResolveIssue, useSimilarIssues } from '../api/hooks'
import type { Issue, NewIssue, Severity } from '../api/types'
import { fmtMoment } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import { ErrorState, Loading, SampleBadge } from './ui'
import './Issues.css'

const SEVERITIES: { value: Severity; label: string }[] = [
  { value: 'high', label: 'High' },
  { value: 'medium', label: 'Medium' },
  { value: 'low', label: 'Low' },
]

function SeverityTag({ severity }: { severity: Severity }) {
  return <span className={`sev-tag sev-tag--${severity}`}>{severity}</span>
}

/** An error of a write, in Sam's words when the backend has not built it yet */
function WriteError({ error, title }: { error: unknown; title: string }) {
  if (error instanceof ApiError && error.status === 501) {
    return (
      <ErrorState
        title={title}
        error={new Error('The backend does not take issues yet. The form works, SCO will store them soon.')}
      />
    )
  }
  return <ErrorState title={title} error={error} />
}

/**
 * Log an issue. `draft` holds what the screen already knows (source, the object it
 * is about, a suggested title); Sam can change the title and the severity.
 */
export function IssueForm({ draft, onCancel, onDone, tone = 'paper' }: {
  draft: NewIssue
  onCancel?: () => void
  /** Called once the issue is logged; without it the form shows where to find it */
  onDone?: () => void
  tone?: 'paper' | 'night'
}) {
  const create = useCreateIssue()
  const ahead = !!usePreviewDay()
  const [title, setTitle] = useState(draft.title)
  const [severity, setSeverity] = useState<Severity>(draft.severity)
  const titleId = useId()

  if (create.isSuccess && !onDone) {
    const issue = create.data.data
    return (
      <div className={`issue-form issue-form--${tone} issue-form--done`} role="status">
        <strong>
          {issueNumber(issue) ? <>Logged as <span className="mono">{issueNumber(issue)}</span></> : 'Logged'} in Supply Chain Orchestrator.
        </strong>
        <span>
          <Link to="/issues">Open issues →</Link>
        </span>
      </div>
    )
  }

  function submit(e: FormEvent) {
    e.preventDefault()
    if (!title.trim()) return
    create.mutate({ ...draft, title: title.trim(), severity }, { onSuccess: () => onDone?.() })
  }

  return (
    <form className={`issue-form issue-form--${tone}`} onSubmit={submit}>
      <label htmlFor={titleId} className="issue-form__label">What went wrong</label>
      <input
        id={titleId}
        className="issue-form__title"
        value={title}
        onChange={(e) => setTitle(e.target.value)}
        maxLength={250}
        required
      />
      <fieldset className="issue-form__severity">
        <legend className="issue-form__label">Severity</legend>
        {SEVERITIES.map((s) => (
          <label key={s.value} className={`sev-choice sev-choice--${s.value}`}>
            <input
              type="radio"
              name={`${titleId}-severity`}
              value={s.value}
              checked={severity === s.value}
              onChange={() => setSeverity(s.value)}
            />
            {s.label}
          </label>
        ))}
      </fieldset>
      {create.isError && <WriteError error={create.error} title="The issue was not logged" />}
      <div className="issue-form__actions">
        <button
          type="submit"
          className="btn btn-primary"
          disabled={create.isPending || !title.trim() || ahead}
          title={ahead ? PREVIEW_LOCKED : undefined}
        >
          {create.isPending ? 'Logging…' : 'Log to SCO'}
        </button>
        {onCancel && (
          <button type="button" className="btn issue-form__cancel" onClick={onCancel} disabled={create.isPending}>
            Cancel
          </button>
        )}
      </div>
    </form>
  )
}

/**
 * The number Sam can say out loud: ISS-1001 for an issue logged from the desk. An
 * issue SCO raised from a KPI has a GUID instead, which tells Sam nothing: null.
 */
export function issueNumber(issue: Issue): string | null {
  return /^ISS-\d+$/.test(issue.id) ? issue.id : null
}

/** Where the issue points to, as a link when the app has a screen for it */
function Impacted({ issue }: { issue: Issue }) {
  const { impactedObjectType: type, impactedObjectId: id } = issue
  if (!type) return null
  if (type === 'Supplier' && id) return <Link to={`/suppliers/${encodeURIComponent(id)}`}>Supplier {id}</Link>
  if (type === 'ProductInventory') return <Link to="/writeoff">{id ? 'Lot' : 'Lots'} in the warehouse</Link>
  if (type === 'Product' && id) return <Link to={`/baskets/${encodeURIComponent(id)}`}>Basket {id}</Link>
  if (type === 'HumidityDay') return <Link to="/humidity">Humidity forecast</Link>
  return <span>{type}</span>
}

export function IssueCard({ issue, marked = false }: { issue: Issue; marked?: boolean }) {
  const resolve = useResolveIssue()
  const ahead = !!usePreviewDay()
  const [closing, setClosing] = useState(false)
  const [comment, setComment] = useState('')
  const commentId = useId()
  const open = issue.status === 'open'

  function submit(e: FormEvent) {
    e.preventDefault()
    resolve.mutate({ issue, comment: comment.trim() || undefined }, { onSuccess: () => setClosing(false) })
  }

  return (
    <article
      id={`issue-${issue.id}`}
      className={`issue paper issue--${issue.severity} ${open ? '' : 'issue--closed'} ${marked ? 'issue--marked' : ''}`}
    >
      <header className="issue__head">
        <SeverityTag severity={issue.severity} />
        <span className="issue__source">{issue.sourceLabel}</span>
        {issueNumber(issue) && <span className="issue__id mono">{issueNumber(issue)}</span>}
      </header>

      <h3 className="issue__title">{issue.title}</h3>

      <p className="issue__meta">
        <span>Logged {fmtMoment(issue.createdAt)}</span>
        {!open && <span>Closed {fmtMoment(issue.closedAt)}</span>}
        <Impacted issue={issue} />
        {issue.kpi && <span className="mono">KPI {issue.kpi}</span>}
      </p>

      {issue.recommendation && (
        <p className="issue__advice"><strong>SCO suggests:</strong> {issue.recommendation}</p>
      )}

      {open && <SimilarCases issueId={issue.id} />}

      {open && !closing && (
        <button
          type="button"
          className="btn btn-small issue__resolve"
          onClick={() => setClosing(true)}
          disabled={ahead}
          title={ahead ? PREVIEW_LOCKED : undefined}
        >
          Resolve
        </button>
      )}

      {open && closing && (
        <form className="issue__close" onSubmit={submit}>
          <label htmlFor={commentId} className="issue-form__label">What was done (optional)</label>
          <input
            id={commentId}
            className="issue-form__title"
            value={comment}
            onChange={(e) => setComment(e.target.value)}
            placeholder="Pulled and donated."
            maxLength={500}
          />
          {resolve.isError && <WriteError error={resolve.error} title="The issue is still open" />}
          <div className="issue-form__actions">
            <button type="submit" className="btn btn-primary btn-small" disabled={resolve.isPending}>
              {resolve.isPending ? 'Closing…' : 'Close issue'}
            </button>
            <button
              type="button"
              className="btn btn-small issue-form__cancel"
              onClick={() => { setClosing(false); resolve.reset() }}
              disabled={resolve.isPending}
            >
              Cancel
            </button>
          </div>
        </form>
      )}
    </article>
  )
}

/** "Dec 2025" from the YYYY-MM of a past case */
function fmtMonth(when: string) {
  const [y, m] = when.split('-').map(Number)
  if (!y || !m) return when
  return new Date(Date.UTC(y, m - 1, 1)).toLocaleDateString('en-US', { month: 'short', year: 'numeric', timeZone: 'UTC' })
}

/**
 * The past cases most like an issue (GET /issues/{id}/similar, IRIS Vector Search),
 * with what was done about them. Asked for when Sam opens them, not for every card.
 */
function SimilarCases({ issueId }: { issueId: string }) {
  const [shown, setShown] = useState(false)
  const similar = useSimilarIssues(issueId, shown)
  const panelId = useId()

  return (
    <div className="similar">
      <button
        type="button"
        className="similar__toggle"
        aria-expanded={shown}
        aria-controls={panelId}
        onClick={() => setShown(!shown)}
      >
        {shown ? '▾' : '▸'} Seen this before?
      </button>
      {shown && (
        <div id={panelId} className="similar__panel">
          {similar.isPending ? (
            <Loading what="Looking through past cases" />
          ) : similar.isError ? (
            <ErrorState error={similar.error} title="No past cases" />
          ) : similar.data.data.cases.length === 0 ? (
            <p className="similar__none">Nothing like this before. A first time for everything.</p>
          ) : (
            <>
              <ol className="similar__list">
                {similar.data.data.cases.map((c, i) => (
                  <li key={i} className="similar__case">
                    <span className="similar__meta">
                      <span className="similar__pct num mono">{c.similarityPct}% alike</span>
                      <span>{fmtMonth(c.when)}</span>
                      <span>{c.source === 'issue' ? `closed issue${c.issueId?.startsWith('ISS-') ? ` ${c.issueId}` : ''}` : 'casebook'}</span>
                    </span>
                    <span className="similar__what">{c.what}</span>
                    <span className="similar__fix"><strong>What worked:</strong> {c.fix}</span>
                  </li>
                ))}
              </ol>
              <p className="similar__note">
                Found by IRIS Vector Search among earlier seasons and issues closed with a comment.
                {similar.data.sample && <> <SampleBadge /></>}
              </p>
            </>
          )}
        </div>
      )}
    </div>
  )
}
