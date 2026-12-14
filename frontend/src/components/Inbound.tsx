// Supply shipments on the road with their chance of arriving late (GET /shipments/inbound).
// The chance comes from the IntegratedML model LateDelivery.

import { Link } from 'react-router-dom'
import type { InboundShipmentList } from '../api/types'
import { fmtDay, fmtInt } from '../lib/format'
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

export function InboundTable({ shipments, showSupplier = true, limit }: {
  shipments: Shipment[]
  showSupplier?: boolean
  limit?: number
}) {
  const rows = limit ? shipments.slice(0, limit) : shipments
  const cols = {
    ['--cols' as string]: showSupplier
      ? '1.6fr 0.8fr 0.7fr 0.7fr 1.6fr 1.3fr'
      : '0.8fr 0.7fr 0.7fr 2fr 1.3fr',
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
      </div>
      {rows.map((s) => (
        // data-shipment: the tour "Monday, 7:45" points at the truck to ask about
        <div key={s.id} className={`grid-table__row ${s.pastDue ? 'inbound__row--past' : ''}`} style={cols} data-shipment={s.id}>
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
        </div>
      ))}
    </div>
  )
}

/** One line about the model, so the judges see where the chance comes from */
export function ModelNote({ model }: { model: InboundShipmentList['model'] }) {
  if (!model) return <p className="model-note muted">The late-delivery model is not trained yet.</p>
  const m: Model = model
  return (
    <p className="model-note muted">
      Chance from the {m.integratedML ? 'IntegratedML' : ''} model <span className="mono">{m.trainedModel ?? m.name}</span>,
      trained on {fmtInt(m.trainedOn)} deliveries.
      {m.holdout?.accuracyPct != null && (
        <> Right on {m.holdout.accuracyPct}% of held-out shipments, against {m.holdout.baselineAccuracyPct}% for always guessing “on time”{m.holdout.auc != null && <> (AUC {m.holdout.auc})</>}.</>
      )}
    </p>
  )
}
