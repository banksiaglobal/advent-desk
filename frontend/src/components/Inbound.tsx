// Supply shipments on the road with their chance of arriving late (GET /shipments/inbound).
// The chance comes from the IntegratedML model LateDelivery. A row opens to what the
// truck costs if it is late (GET /shipments/{id}/delay).

import { Fragment, useEffect, useId, useState } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../api/client'
import { replyPage, replyToken } from '../api/door'
import { useAskScenario, useAskSupplier, useShipmentDelay, useSupplierRequests } from '../api/hooks'
import type { InboundShipmentList, ShipmentDelay } from '../api/types'
import { fmtDay, fmtInt, fmtMoment, plural } from '../lib/format'
import { ImpactExplain, ImpactFigure } from './Impact'
import { ErrorState, Loading, SampleBadge } from './ui'
import { usePreviewDay } from '../lib/preview'
import { ReplyLink } from '../pages/Requests'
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
          {open === s.id && <Delay id={s.id} supplier={s.supplierId} />}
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
function Delay({ id, supplier }: { id: string; supplier: string }) {
  const delay = useShipmentDelay(id, true)
  return (
    <section className="delay" id={`delay-${id}`} aria-label="What if this truck is late">
      {delay.isPending ? <Loading what="Counting the baskets" />
        : delay.isError ? <ErrorState error={delay.error} title="No answer for this truck" />
        : <>
            <DelayAnswer data={delay.data.data} sample={delay.data.sample} />
            <ScenarioBlock id={id} data={delay.data.data} />
          </>}
      <AskSupplier shipment={id} supplier={supplier} />
    </section>
  )
}

/**
 * Who counted the figures above, and SCO's own count: its scenario analysis builds a
 * snapshot per delay and counts each (POST /shipments/{id}/scenario). The answer is
 * queued; the delay of the truck is read again until SCO has counted.
 */
function ScenarioBlock({ id, data }: { id: string; data: ShipmentDelay }) {
  const ask = useAskScenario(id)
  const preview = !!usePreviewDay()
  const sc = data.scenario
  const bySco = data.source === 'sco-scenario-analysis'
  return (
    <div className="delay__sco">
      <p className="delay__source">
        <span className={`delay__badge${bySco ? ' is-sco' : ''}`}>{bySco ? 'Counted by SCO' : 'Counted by the desk'}</span>
        {bySco && sc ? `Scenario analysis of SCO, issue ${sc.issueId}${sc.completedAt ? `, ${fmtMoment(sc.completedAt)}` : ''}.`
          : 'The plan to the horizon, counted by the desk. SCO can count the same in its scenario analysis.'}
      </p>
      {sc?.status === 'queued' && <p className="delay__sco-wait" role="status">SCO is counting it (issue {sc.issueId}): a snapshot per delay, usually within a minute…</p>}
      {sc?.status === 'failed' && <p className="delay__error">SCO could not count it{sc.message ? `: ${sc.message}` : '.'}</p>}
      {sc?.status === 'complete' && (
        <>
          <ul className="delay__options">
            {sc.options.map((o) => (
              <li key={o.option} className={o.recommended ? 'is-recommended' : undefined}>
                <span>{o.days == null ? 'Does not arrive' : `${plural(o.days, 'day')} late`}</span>
                <strong>{o.display}</strong>
                {o.recommended && <em>SCO recommends acting on this one</em>}
              </li>
            ))}
          </ul>
          {sc.followUp === 'task' && sc.task && (
            <p className="delay__sco-next">
              {sc.task.status === 'open' ? 'SCO made a task to call the supplier: ' : 'The call is done: '}
              <Link to="/tasks">{sc.task.subject} →</Link>
            </p>
          )}
          {sc.followUp === 'none' && <p className="delay__sco-next muted">No delay loses a basket: the issue is closed.</p>}
        </>
      )}
      {!preview && sc?.status !== 'queued' && (
        <button type="button" className="btn btn-small delay__ask-sco" disabled={ask.isPending} onClick={() => ask.mutate(undefined)}>
          {ask.isPending ? 'Asking SCO…' : sc ? 'Ask SCO again' : 'Ask SCO to count it'}
        </button>
      )}
      {ask.isError && <p className="delay__error" role="alert">{ask.error.message}</p>}
    </div>
  )
}

/**
 * Ask the supplier when the truck comes (POST /shipments/{id}/request). A truck is
 * asked once at a time. On a server with no way to reach a supplier the question can
 * still be made with its link held, to answer it on the supplier's page.
 */
function AskSupplier({ shipment, supplier }: { shipment: string; supplier: string }) {
  const list = useSupplierRequests(undefined, supplier)
  const ask = useAskSupplier()
  const preview = !!usePreviewDay()
  const asked = list.data?.data.requests.find((r) => r.shipmentId === shipment)
  const open = asked && (asked.status === 'waiting' || asked.status === 'escalated')
  const made = ask.data?.data
  const noWay = ask.error instanceof ApiError && ask.error.status === 409
  const token = asked?.status === 'waiting' ? replyToken(asked.replyUrl) : null
  return (
    <div className="delay__ask">
      {made ? <ReplyLink request={made} /> : asked && (
        <p className="delay__asked">
          {asked.summary}
          {token && <> <a href={replyPage(token)} target="_blank" rel="noopener noreferrer">Answer as the supplier ↗</a></>}
          {' '}<Link to="/requests">All questions →</Link>
        </p>
      )}
      {!made && !open && !preview && (
        <span className="delay__ask-do">
          {noWay ? (
            <button type="button" className="btn btn-small" disabled={ask.isPending} onClick={() => ask.mutate({ shipment, hold: true })}>
              Make the question, I hold the link
            </button>
          ) : (
            <button type="button" className="btn btn-small" disabled={ask.isPending} onClick={() => ask.mutate({ shipment, hold: false })}>
              {ask.isPending ? 'Asking…' : asked ? 'Ask the supplier again' : 'Ask the supplier when it comes'}
            </button>
          )}
        </span>
      )}
      {ask.isError && <p className={noWay ? 'delay__note' : 'delay__error'} role="alert">{ask.error.message}</p>}
    </div>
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
