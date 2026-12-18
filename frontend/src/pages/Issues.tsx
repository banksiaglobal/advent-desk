import { useEffect, useState, useSyncExternalStore } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useIssues } from '../api/hooks'
import type { Issue } from '../api/types'
import { IssueCard, IssueForm } from '../components/Issues'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import './Issues.css'

type Filter = 'open' | 'closed' | 'all'
const FILTERS: Filter[] = ['open', 'closed', 'all']

// As the API gives them (newest first), or the most severe first and the newest
// first within a severity
type Order = 'newest' | 'severity'
const ORDERS: { order: Order; label: string }[] = [
  { order: 'newest', label: 'Newest first' },
  { order: 'severity', label: 'Most severe first' },
]
const SEVERITY_RANK: Record<Issue['severity'], number> = { high: 0, medium: 1, low: 2 }

function bySeverity(issues: Issue[]) {
  // The sort is stable: the order of the API stays within a severity
  return [...issues].sort((a, b) => SEVERITY_RANK[a.severity] - SEVERITY_RANK[b.severity])
}

// Two columns from this width on (Issues.css has the same number)
const TWO_COLUMNS = '(min-width: 900px)'
const wide = () => window.matchMedia(TWO_COLUMNS).matches
function watchWidth(change: () => void) {
  const query = window.matchMedia(TWO_COLUMNS)
  query.addEventListener('change', change)
  return () => query.removeEventListener('change', change)
}

/**
 * The open issues of expired lots are many and alike, one per lot: with two or more
 * they stand as one card, folded, where the first of them would stand.
 */
type Entry = { issue: Issue } | { expired: Issue[] }

function withExpiredFolded(issues: Issue[]): Entry[] {
  const expired = issues.filter((i) => i.source === 'expiry' && i.status === 'open')
  if (expired.length < 2) return issues.map((issue) => ({ issue }))
  const entries: Entry[] = []
  for (const issue of issues) {
    if (issue === expired[0]) entries.push({ expired })
    else if (!expired.includes(issue)) entries.push({ issue })
  }
  return entries
}

function ExpiredGroup({ issues, focus }: { issues: Issue[]; focus: string | null }) {
  const count = issues.length
  return (
    <details className="panel iss-expired" open={issues.some((i) => i.id === focus)}>
      <summary>
        <span className="iss-expired__title">{count} expired lots still on the shelves</span>
        <span className="iss-expired__hint">One issue per lot, raised by the expiry rule. Open to see them, or write them off at once.</span>
      </summary>
      <p className="iss-expired__go"><Link to="/writeoff">Write-off list →</Link></p>
      <div className="iss-expired__list">
        {issues.map((issue) => <IssueCard key={issue.id} issue={issue} marked={issue.id === focus} />)}
      </div>
    </details>
  )
}

/**
 * The cards in two columns that grow each on its own, so opening the past cases of
 * one card moves nothing in the other. The first card goes left, the second right,
 * and so on: the most urgent stay at the top. A narrow screen has one column.
 */
function IssueColumns({ issues, focus }: { issues: Issue[]; focus: string | null }) {
  const two = useSyncExternalStore(watchWidth, wide)
  const entries = withExpiredFolded(issues)
  const card = (e: Entry) =>
    'issue' in e
      ? <IssueCard key={e.issue.id} issue={e.issue} marked={e.issue.id === focus} />
      : <ExpiredGroup key="expired" issues={e.expired} focus={focus} />
  if (!two) return <div className="iss-list">{entries.map(card)}</div>
  return (
    <div className="iss-list iss-list--two">
      {[0, 1].map((side) => (
        <div key={side} className="iss-list__column">
          {entries.filter((_, i) => i % 2 === side).map(card)}
        </div>
      ))}
    </div>
  )
}

/** Issues from SCO Issue Management: open ones first, Sam closes them here */
export function Issues() {
  const issues = useIssues()
  const [params, setParams] = useSearchParams()
  const filter: Filter = FILTERS.includes(params.get('status') as Filter) ? (params.get('status') as Filter) : 'open'
  const order: Order = params.get('sort') === 'severity' ? 'severity' : 'newest'
  // One choice changes, the other stays; the default is left out of the address
  const choose = (key: 'status' | 'sort', value: string | null) => {
    const next = new URLSearchParams(params)
    next.delete('issue')
    if (value) next.set(key, value)
    else next.delete(key)
    setParams(next, { replace: true })
  }
  const [logging, setLogging] = useState(false)
  const ahead = !!usePreviewDay()
  // The issue a note of the desk led here to (LiveEvents): shown and marked
  const focus = params.get('issue')

  useEffect(() => {
    if (!focus || !issues.data) return
    document.getElementById(`issue-${focus}`)?.scrollIntoView({ block: 'center', behavior: 'smooth' })
  }, [focus, issues.data])

  if (issues.isPending) return <div className="page"><Loading /></div>
  if (issues.isError) return <div className="page"><ErrorState error={issues.error} /></div>

  const { data, sample } = issues.data
  const count = {
    open: data.issues.filter((i) => i.status === 'open').length,
    closed: data.issues.filter((i) => i.status === 'closed').length,
    all: data.issues.length,
  }
  const filtered = data.issues.filter((i) => filter === 'all' || i.status === filter)
  const shown = order === 'severity' ? bySeverity(filtered) : filtered

  return (
    <div className="page">
      <PageHeader code="ISS" title="Issues" sample={sample}>
        Problems the screens and the SCO rules logged in Supply Chain Orchestrator. Close one when
        it is dealt with: SCO keeps the history.
      </PageHeader>

      <div className="iss-bar">
        <div className="iss-filter" role="group" aria-label="Show issues">
          {FILTERS.map((f) => (
            <button
              key={f}
              type="button"
              className={`iss-filter__btn ${filter === f ? 'iss-filter__btn--on' : ''}`}
              aria-pressed={filter === f}
              onClick={() => choose('status', f === 'open' ? null : f)}
            >
              {f[0].toUpperCase() + f.slice(1)} <span className="num">{count[f]}</span>
            </button>
          ))}
        </div>
        <div className="iss-filter iss-filter--order" role="group" aria-label="Order of issues">
          {ORDERS.map(({ order: o, label }) => (
            <button
              key={o}
              type="button"
              className={`iss-filter__btn ${order === o ? 'iss-filter__btn--on' : ''}`}
              aria-pressed={order === o}
              onClick={() => choose('sort', o === 'newest' ? null : o)}
            >
              {label}
            </button>
          ))}
        </div>
        {!logging && (
          <button
            type="button"
            className="btn btn-primary"
            onClick={() => setLogging(true)}
            disabled={ahead}
            title={ahead ? PREVIEW_LOCKED : undefined}
          >
            Log an issue
          </button>
        )}
      </div>

      {logging && (
        <div className="iss-new">
          <IssueForm
            tone="night"
            draft={{ title: '', source: 'manual', severity: 'medium', impactedObjectType: null, impactedObjectId: null }}
            onCancel={() => setLogging(false)}
            onDone={() => setLogging(false)}
          />
        </div>
      )}

      {shown.length === 0 ? (
        <div className="panel iss-empty">
          {filter === 'open' ? 'No open issues. Time for a cookie.' : 'Nothing here yet.'}
        </div>
      ) : (
        <IssueColumns issues={shown} focus={focus} />
      )}
    </div>
  )
}
