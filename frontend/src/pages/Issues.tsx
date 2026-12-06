import { useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useIssues } from '../api/hooks'
import { IssueCard, IssueForm } from '../components/Issues'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import './Issues.css'

type Filter = 'open' | 'closed' | 'all'
const FILTERS: Filter[] = ['open', 'closed', 'all']

/** Issues from SCO Issue Management: open ones first, Sam closes them here */
export function Issues() {
  const issues = useIssues()
  const [params, setParams] = useSearchParams()
  const filter: Filter = FILTERS.includes(params.get('status') as Filter) ? (params.get('status') as Filter) : 'open'
  const [logging, setLogging] = useState(false)

  if (issues.isPending) return <div className="page"><Loading /></div>
  if (issues.isError) return <div className="page"><ErrorState error={issues.error} /></div>

  const { data, sample } = issues.data
  const count = {
    open: data.issues.filter((i) => i.status === 'open').length,
    closed: data.issues.filter((i) => i.status === 'closed').length,
    all: data.issues.length,
  }
  const shown = data.issues.filter((i) => filter === 'all' || i.status === filter)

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
              onClick={() => setParams(f === 'open' ? {} : { status: f }, { replace: true })}
            >
              {f[0].toUpperCase() + f.slice(1)} <span className="num">{count[f]}</span>
            </button>
          ))}
        </div>
        {!logging && (
          <button type="button" className="btn btn-primary" onClick={() => setLogging(true)}>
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
        <div className="iss-list">
          {shown.map((issue) => <IssueCard key={issue.id} issue={issue} />)}
        </div>
      )}
    </div>
  )
}
