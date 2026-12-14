// The call sheet (GET /suppliers/{id}/call-sheet): what Sam has in hand when calling a
// supplier. Every truck of it on the road, the dearest first, with its slack and what
// it costs if it does not come; the promise made about it, or a form to write one down
// (POST /suppliers/{id}/promises). The desk checks a promise the day after and
// says whether it was kept. The sheet prints on paper, without the forms.

import { useState, type FormEvent } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useCallSheet, useMakePromise } from '../api/hooks'
import type { CallSheet, SupplierPromise } from '../api/types'
import { ImpactExplain, ImpactFigure } from '../components/Impact'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtDay, fmtInt, plural } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import { screenPath } from '../lib/routes'
import './CallSheet.css'

type Truck = CallSheet['trucks'][number]

const NOTE_MAX = 500

export function CallSheetPage() {
  const { id } = useParams()
  const sheet = useCallSheet(id)

  if (sheet.isPending) return <div className="page"><Loading what="Writing the call sheet" /></div>
  if (sheet.isError) return <div className="page"><ErrorState error={sheet.error} /></div>

  const { data, sample } = sheet.data
  const s = data.supplier
  return (
    <div className="page call">
      <PageHeader code="SUP" title={`Call ${s.name}`} sample={sample}>
        <div className="call__actions">
          <Link to={`/suppliers/${encodeURIComponent(s.id)}`} className="back-link">← {s.name}</Link>
          <button type="button" className="btn btn-small" onClick={() => window.print()}>Print</button>
        </div>
      </PageHeader>

      <section className="panel call__head">
        <p className="call__headline">{data.headline}</p>
        <p className="call__total">
          At stake if none of them comes by {fmtDay(data.horizon)}: <ImpactFigure impact={data.impact} />
        </p>
        <p className="call__record">{data.history.record}</p>
        <details className="call__how">
          <summary>What depends on these trucks</summary>
          <ImpactExplain impact={data.impact} />
        </details>
      </section>

      <section className="panel">
        <div className="section-title">
          <h2>Trucks to ask about</h2>
          <span className="hint">{plural(data.trucks.length, 'truck')}, the dearest first</span>
        </div>
        {data.trucks.length === 0
          ? <p className="muted">Nothing of {s.name} is on the road.</p>
          : <ol className="call__trucks">{data.trucks.map((t) => <TruckLine key={t.id} truck={t} supplier={s.id} />)}</ol>}
      </section>

      <Promises open={data.openPromises} recent={data.history.recent} />
    </div>
  )
}

function TruckLine({ truck: t, supplier }: { truck: Truck; supplier: string }) {
  const [writing, setWriting] = useState(false)
  const [made, setMade] = useState<SupplierPromise | null>(null)
  const promise = made ?? t.promise
  // One open promise per truck: a new one only after it was broken
  const canPromise = !promise || promise.status === 'broken'

  return (
    <li className={`call-truck ${t.pastDue ? 'call-truck--past' : ''}`}>
      <div className="call-truck__main">
        <p className="call-truck__when">
          <strong>Promised for {fmtDay(t.committedDeliveryDate)}</strong>
          {t.daysOverdue > 0 && <span className="call-truck__overdue">{plural(t.daysOverdue, 'day')} overdue</span>}
          {!t.pastDue && t.lateChancePct != null && (
            <span className={`call-truck__chance ${t.likelyLate ? 'call-truck__chance--likely' : ''}`}>{t.lateChancePct}% chance of late</span>
          )}
        </p>
        <p className="call-truck__lines">{t.lines.map((l) => `${l.itemName} × ${fmtInt(l.quantity)}`).join(', ')}</p>
        <p className="call-truck__meta">
          {t.carrier ?? 'Carrier unknown'}
          {t.shipDate && <>, shipped {fmtDay(t.shipDate)}</>}
          {t.purchaseOrders.length > 0 && <>. {t.purchaseOrders.length === 1 ? 'Order' : 'Orders'} <span className="mono">{t.purchaseOrders.join(', ')}</span></>}
        </p>
        <p className="call-truck__slack">{t.slack}</p>
      </div>
      <div className="call-truck__price">
        <span className="call-truck__label">{t.notHere.label}</span>
        <ImpactFigure impact={t.notHere.impact} />
      </div>

      {promise && <PromiseLine promise={promise} />}
      {canPromise && (writing
        ? <PromiseForm truck={t} supplier={supplier} onDone={(p) => { setMade(p); setWriting(false) }} onCancel={() => setWriting(false)} />
        : <PromiseButton onClick={() => setWriting(true)} again={!!promise} />)}
    </li>
  )
}

function PromiseButton({ onClick, again }: { onClick: () => void; again: boolean }) {
  const ahead = !!usePreviewDay()
  return (
    <button
      type="button"
      className="btn btn-small call-truck__promise-btn"
      onClick={onClick}
      disabled={ahead}
      title={ahead ? PREVIEW_LOCKED : undefined}
    >
      {again ? 'Write down a new promise' : 'Write down a promise'}
    </button>
  )
}

function PromiseForm({ truck, supplier, onDone, onCancel }: {
  truck: Truck
  supplier: string
  onDone: (p: SupplierPromise) => void
  onCancel: () => void
}) {
  const make = useMakePromise(supplier)
  const [date, setDate] = useState(truck.committedDeliveryDate && !truck.pastDue ? truck.committedDeliveryDate : '')
  const [note, setNote] = useState('')

  function submit(e: FormEvent) {
    e.preventDefault()
    make.mutate(
      { shipmentId: truck.id, promisedDate: date, note: note.trim() || null },
      { onSuccess: ({ data }) => onDone(data) },
    )
  }

  return (
    <form className="call-promise-form" onSubmit={submit} aria-label="A promise about this truck">
      <label>
        <span>Here on</span>
        <input type="date" required value={date} onChange={(e) => setDate(e.target.value)} />
      </label>
      <label className="call-promise-form__note">
        <span>What was said <small>{note.length}/{NOTE_MAX}</small></span>
        <textarea rows={2} maxLength={NOTE_MAX} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Dispatcher: leaves the depot on the 15th, at our dock on the 16th." />
      </label>
      <div className="call-promise-form__go">
        <button type="submit" className="btn btn-small btn-primary" disabled={!date || make.isPending}>
          {make.isPending ? 'Saving…' : 'Save the promise'}
        </button>
        <button type="button" className="btn btn-small" onClick={onCancel}>Cancel</button>
      </div>
      {/* The server words its refusals for a person: past date, a promise open already… */}
      {make.isError && <p className="call-promise-form__error" role="alert">{(make.error as Error).message}</p>}
    </form>
  )
}

const STATUS_LABEL: Record<SupplierPromise['status'], string> = { open: 'Open', kept: 'Kept', broken: 'Broken' }

function PromiseLine({ promise: p, withTruck = false }: { promise: SupplierPromise; withTruck?: boolean }) {
  return (
    <div className={`call-promise call-promise--${p.status}`}>
      <span className="call-promise__status">{STATUS_LABEL[p.status]}</span>
      <div className="call-promise__text">
        <p className="call-promise__verdict">{p.verdict}</p>
        {withTruck && <p className="call-promise__truck">{p.lines.map((l) => `${l.itemName} × ${fmtInt(l.quantity)}`).join(', ')}</p>}
        {p.note && <p className="call-promise__note">“{p.note}”</p>}
        <p className="call-promise__meta">
          Written down on {fmtDay(p.madeOn)}
          {p.issueId && <>, in <Link to={screenPath('issues', { issue: p.issueId })}>its issue in SCO</Link></>}
        </p>
      </div>
    </div>
  )
}

function Promises({ open, recent }: { open: SupplierPromise[]; recent: SupplierPromise[] }) {
  if (open.length === 0 && recent.length === 0) return null
  return (
    <section className="panel call__promises">
      {open.length > 0 && (
        <>
          <div className="section-title">
            <h2>Open promises</h2>
            <span className="hint">The desk checks each the day after</span>
          </div>
          <div className="call__promise-list">{open.map((p) => <PromiseLine key={p.id} promise={p} withTruck />)}</div>
        </>
      )}
      {recent.length > 0 && (
        <>
          <div className="section-title">
            <h2>Kept and broken</h2>
            <span className="hint">The last five</span>
          </div>
          <div className="call__promise-list">{recent.map((p) => <PromiseLine key={p.id} promise={p} withTruck />)}</div>
        </>
      )}
    </section>
  )
}
