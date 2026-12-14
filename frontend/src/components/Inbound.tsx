// Supply shipments on the road with their chance of arriving late (GET /shipments/inbound).
// The chance comes from the IntegratedML model LateDelivery. A row opens to what the
// truck costs if it is late (GET /shipments/{id}/delay).

import { Fragment, useEffect, useId, useState } from 'react'
import { Link } from 'react-router-dom'
import { useShipmentDelay } from '../api/hooks'
import type { InboundShipmentList, ShipmentDelay } from '../api/types'
import { fmtDay, fmtInt, plural } from '../lib/format'
import { ImpactExplain, ImpactFigure } from './Impact'
import { ErrorState, Loading, SampleBadge } from './ui'
import './Inbound.css'

type Shipment = InboundShipmentList['shipments'][number]
type Model = NonNullable<InboundShipmentList['model']>

function Chance({ s }: { s: Shipment }) {
  if (s.pastDue) return <span className="chance chance--late">Past due</span>
  if (s.lateChancePct == null) return <span className="chance chance--none" title="The model has not scored this shipment yet">not scored</span>
  const pct = s.lateChancePct
  return (
    <span className={`chance ${s.likelyLate ? 'chance--likely' : ''}`} title={s.scoredAt ? `Scored ${s.scoredAt}` : undefined}>
      <span className="chance__bar"><i style={{ width: `${pct}%` }} /></span>
      <span className="chance__pct num mono">{pct}%</span>
    </span>
  )
}

export function InboundTable({ shipments, showSupplier = true, limit, opened }: {
  shipments: Shipment[]
  showSupplier?: boolean
  limit?: number
  /** A truck to open at once, with its price if late: the one an alert is about */
  opened?: string
}) {
  const rows = limit ? shipments.slice(0, limit) : shipments
  // One truck open at a time: its answer is asked for when it opens
  const [open, setOpen] = useState<string | null>(opened ?? null)
  // The truck an alert is about is brought into view
  useEffect(() => {
    if (opened) document.querySelector(`[data-shipment="${CSS.escape(opened)}"]`)?.scrollIntoView({ block: 'center' })
  }, [opened])
  const cols = {
    ['--cols' as string]: showSupplier
      ? '1.6fr 0.8fr 0.7fr 0.7fr 1.6fr 1.3fr 96px'
      : '0.8fr 0.7fr 0.7fr 2fr 1.3fr 96px',
  }
  if (shipments.length === 0) return <p className="muted">Nothing on the road right now.</p>
  return (
    <div className="grid-table inbound">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        {showSupplier && <span>Supplier</span>}
        <span>Carrier</span>
        <span>ETA</span>
        <span>Promised</span>
        <span>Brings</span>
        <span>Chance of late</span>
        <span />
      </div>
      {rows.map((s) => (
        <Fragment key={s.id}>
          {/* data-shipment: the tour "Monday, 7:45" points at the truck to ask about */}
          <div className={`grid-table__row ${s.pastDue ? 'inbound__row--past' : ''} ${open === s.id ? 'inbound__row--open' : ''}`} style={cols} data-shipment={s.id}>
            {showSupplier && (
              <Link to={`/suppliers/${encodeURIComponent(s.supplierId)}`} className="inbound__supplier">{s.supplierName}</Link>
            )}
            <span className="muted">{s.carrier ?? '–'}</span>
            <span>{fmtDay(s.eta)}</span>
            <span>{fmtDay(s.committedDeliveryDate)}</span>
            <span className="inbound__lines">
              {s.lines.map((l) => `${l.itemName} × ${fmtInt(l.quantity)}`).join(', ')}
            </span>
            <Chance s={s} />
            <button
              type="button"
              className="inbound__if"
              aria-expanded={open === s.id}
              aria-controls={`delay-${s.id}`}
              onClick={() => setOpen(open === s.id ? null : s.id)}
            >
              If late <span aria-hidden>{open === s.id ? '▴' : '▾'}</span>
            </button>
          </div>
          {open === s.id && <Delay id={s.id} />}
        </Fragment>
      ))}
    </div>
  )
}

/**
 * What the truck costs if it is late. The plan is counted to the horizon, not day by
 * day: up to slackDays late costs nothing, one day more costs what not arriving costs,
 * so one answer is enough for every day of the slider.
 */
function Delay({ id }: { id: string }) {
  const delay = useShipmentDelay(id, true)
  return (
    <section className="delay" id={`delay-${id}`} aria-label="What if this truck is late">
      {delay.isPending ? <Loading what="Counting the baskets" />
        : delay.isError ? <ErrorState error={delay.error} title="No answer for this truck" />
        : <DelayAnswer data={delay.data.data} sample={delay.data.sample} />}
    </section>
  )
}

function DelayAnswer({ data, sample }: { data: ShipmentDelay; sample: boolean }) {
  const notHere = data.options[data.options.length - 1]
  const slack = data.slackDays
  // The slider reaches a few days past the edge, so the edge itself is visible
  const max = slack == null ? 0 : Math.min(60, Math.max(7, slack + 3))
  const [days, setDays] = useState(1)
  const sliderId = useId()
  const lost = slack != null && days > slack

  return (
    <>
      <p className="delay__slack">
        <strong>{data.slack}</strong>
        {sample && <> <SampleBadge /></>}
      </p>

      {slack != null && (
        <div className="delay__slider">
          <label htmlFor={sliderId}>If it is</label>
          <input
            id={sliderId}
            type="range"
            min={1}
            max={max}
            value={days}
            onChange={(e) => setDays(Number(e.target.value))}
          />
          <output htmlFor={sliderId} className="delay__days">{plural(days, 'day')} late</output>
          <span className="delay__then" aria-live="polite">
            {lost
              ? <>not here by {fmtDay(data.horizon)}: <ImpactFigure impact={notHere.impact} /></>
              : <>still here by {fmtDay(data.horizon)}: <span className="delay__free">no baskets lost</span></>}
          </span>
        </div>
      )}

      <details className="delay__how">
        <summary>{notHere.label}: {notHere.impact.display}</summary>
        <ImpactExplain impact={notHere.impact} />
      </details>
    </>
  )
}

/** One line about the model, so the judges see where the chance comes from */
export function ModelNote({ model, accuracy = false }: { model: InboundShipmentList['model']; accuracy?: boolean }) {
  if (!model) return <p className="model-note muted">The late-delivery model is not trained yet.</p>
  const m: Model = model
  return (
    <p className="model-note muted">
      Chance from the {m.integratedML ? 'IntegratedML' : ''} model <span className="mono">{m.trainedModel ?? m.name}</span>,
      trained on {fmtInt(m.trainedOn)} deliveries.
      {m.holdout?.accuracyPct != null && (
        <> Right on {m.holdout.accuracyPct}% of held-out shipments, against {m.holdout.baselineAccuracyPct}% for always guessing “on time”{m.holdout.auc != null && <> (AUC {m.holdout.auc})</>}.</>
      )}
      {/* On a supplier: the trucks of every supplier show how right the chances were */}
      {accuracy && <> <Link to="/suppliers" state={{ show: 'model-accuracy' }}>Was it right last week? →</Link></>}
    </p>
  )
}
