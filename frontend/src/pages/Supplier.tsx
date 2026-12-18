import { useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { useInbound, useIssues, useSupplier, useSuppliers } from '../api/hooks'
import type { Severity, Status, SupplierDetail } from '../api/types'
import { Lollipops } from '../components/charts'
import { InboundTable, ModelNote } from '../components/Inbound'
import { IssueForm, issueNumber } from '../components/Issues'
import { ErrorState, Loading, PageHeader, StatusDot } from '../components/ui'
import { fmtInt, fmtPct } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import { onTimeStatus } from '../lib/status'
import './Suppliers.css'

export function SupplierPage() {
  const { id } = useParams()
  const supplier = useSupplier(id)
  // The list carries the KPI thresholds and the name of the week
  const list = useSuppliers()
  const inbound = useInbound(id)
  // ?shipment=: the truck an alert is about
  const [params] = useSearchParams()
  const shipment = params.get('shipment') ?? undefined

  // The list names the reported days: wait for it, so no stale "this week" shows first
  if (supplier.isPending || list.isPending) return <div className="page"><Loading /></div>
  if (supplier.isError) return <div className="page"><ErrorState error={supplier.error} /></div>

  const { data: s, sample } = supplier.data
  const kpi = list.data?.data.kpi
  const week = list.data?.data.week

  return (
    <div className="page">
      <PageHeader code="SUP" title={s.name} sample={sample}>
        <div className="sup-head__actions">
          <Link to="/suppliers" className="back-link">← All suppliers</Link>
          {/* The sheet to call with: the trucks, their price and the promises */}
          <Link to={`/suppliers/${encodeURIComponent(s.id)}/call`} className="btn btn-primary btn-small">☎ Call</Link>
        </div>
      </PageHeader>

      <div className="card-layout">
        <Verdict s={s} weekLabel={week ? `${week.name}, ${week.label}` : 'the reported days'} weekShort={week ? `${week.name} (${week.label})` : 'in the reported days'} />

        <section className="panel sup-chart">
          <div className="section-title">
            <h2>On time by week</h2>
            <span className="hint">Red candy: below the {kpi?.warningThreshold ?? 50}% warning line</span>
          </div>
          <Lollipops
            points={s.weeks.map((w) => ({
              label: w.label,
              value: w.onTimePct,
              text: `${Math.round(w.onTimePct)}%`,
              alarm: onTimeStatus(w.onTimePct, kpi) === 'warning',
              hint: `${w.onTime} of ${w.deliveries} on time`,
              sub: `${w.deliveries} del.`,
            }))}
            threshold={kpi?.warningThreshold ?? 50}
            height={230}
            label="On time by week"
          />
        </section>
      </div>

      <section className="panel sup-inbound">
        <div className="section-title">
          <h2>On the road from {s.name}</h2>
          <span className="hint">{s.inbound} shipments, {s.overdue} past due · By the day they were promised for, soonest first</span>
        </div>
        {inbound.isPending ? <Loading /> : inbound.isError ? <ErrorState error={inbound.error} /> : (
          <>
            <InboundTable key={shipment} shipments={inbound.data.data.shipments.filter((x) => x.supplierId === s.id)} showSupplier={false} opened={shipment} />
            <ModelNote model={inbound.data.data.model} accuracy />
          </>
        )}
      </section>
    </div>
  )
}

const SEVERITY_OF: Record<Status, Severity> = { warning: 'high', watching: 'medium', ok: 'low' }

function Verdict({ s, weekLabel, weekShort }: { s: SupplierDetail; weekLabel: string; weekShort: string }) {
  const [logging, setLogging] = useState(false)
  const ahead = !!usePreviewDay()
  // An issue about this supplier that is still open, so Sam does not log it twice
  const issues = useIssues()
  const already = issues.data?.data.issues.find(
    (i) => i.status === 'open' && i.impactedObjectType === 'Supplier' && i.impactedObjectId === s.id,
  )

  return (
    <section className={`verdict paper verdict--${s.status}`}>
      <span className="verdict__eyebrow"><StatusDot status={s.status} /> Verdict</span>
      <p className="verdict__text">{s.verdict}</p>
      <dl className="verdict__facts">
        <div><dt>On time, all</dt><dd className="num">{fmtPct(s.onTimePct)}</dd><small>{fmtInt(s.onTime)} of {fmtInt(s.deliveries)}</small></div>
        <div className={s.weekJudged === false ? 'verdict__unjudged' : undefined}>
          <dt>On time, {weekLabel}</dt>
          <dd className="num">{fmtPct(s.weekOnTimePct)}</dd>
          <small>{s.weekOnTime} of {s.weekDeliveries}{s.weekJudged === false && ', too few to judge'}</small>
        </div>
        <div><dt>When late</dt><dd className="num">{s.avgDaysLate.toFixed(1)}</dd><small>days on average</small></div>
        <div><dt>Open orders</dt><dd className="num">{fmtInt(s.openOrders)}</dd><small>purchase orders</small></div>
        <div><dt>On the road</dt><dd className="num">{fmtInt(s.inbound)}</dd><small>{s.overdue} past due</small></div>
        <div><dt>Likely late</dt><dd className="num">{s.likelyLate ?? '–'}</dd><small>past due or by the model</small></div>
      </dl>
      {already && (
        <p className="sup-verdict__open">
          Already open: <Link to="/issues">{issueNumber(already) ?? 'an issue'}</Link>, {already.title}
        </p>
      )}
      {logging ? (
        <IssueForm
          draft={{
            title: `${s.name}: ${s.weekOnTime} of ${s.weekDeliveries} deliveries on time, ${weekShort}`,
            source: 'supplier',
            severity: SEVERITY_OF[s.status],
            impactedObjectType: 'Supplier',
            impactedObjectId: s.id,
          }}
          onCancel={() => setLogging(false)}
        />
      ) : (
        <button
          type="button"
          className="btn btn-primary sup-verdict__issue"
          onClick={() => setLogging(true)}
          disabled={ahead}
          title={ahead ? PREVIEW_LOCKED : undefined}
        >
          Log a late-delivery issue
        </button>
      )}
    </section>
  )
}
