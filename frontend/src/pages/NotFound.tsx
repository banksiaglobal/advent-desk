import { Link } from 'react-router-dom'
import { PageHeader } from '../components/ui'

/** An address the desk has no screen for */
export function NotFound() {
  return (
    <div className="page">
      <PageHeader title="Nothing here" />
      <div className="panel">
        <p className="muted">
          This address is not a screen of the desk. <Link to="/">Back to today</Link>, everything starts there.
        </p>
      </div>
    </div>
  )
}
