import { PageHeader } from '../components/ui'

/** A screen that is on the plan but not built yet */
export function Placeholder({ code, title, stage }: { code?: string; title: string; stage: string }) {
  return (
    <div className="page">
      <PageHeader code={code} title={title} />
      <div className="panel">
        <p className="muted">This screen is being wrapped. It arrives in {stage}.</p>
      </div>
    </div>
  )
}
