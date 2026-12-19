// Order now, on the card of a basket that stays short even if every truck arrives
// (GET and POST /baskets/{id}/order), and the open purchase orders of the desk that
// carry its parts, each of them can be taken back (POST /orders/{id}/cancel).
// The screen counts nothing: the units, the supplier, the price and the days come
// from the server, and the only thing Sam adds is a note.

import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { useCancelOrder, useOrderProposal, useOrders, usePlaceOrder } from '../api/hooks'
import type { BasketDetail, DeskOrder, OrderPlaced } from '../api/types'
import { fmtDay, fmtInt, fmtMoney } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import { SampleBadge } from './ui'
import './BasketOrder.css'

// A unit costs cents: $3.25, not $3
const unitPrice = (n: number, currency: string) =>
  new Intl.NumberFormat('en-US', { style: 'currency', currency, minimumFractionDigits: 2 }).format(n)

/** The button, the window that confirms it, and what came of it */
export function OrderNow({ basket }: { basket: BasketDetail }) {
  const [open, setOpen] = useState(false)
  const [placed, setPlaced] = useState<OrderPlaced | null>(null)
  const ahead = !!usePreviewDay()

  // Only a short basket whose short part is not on an open order of the desk already
  if (basket.status !== 'short' || (basket.limitingItemOnOrder ?? 0) > 0) {
    return placed ? <Placed placed={placed} /> : null
  }
  return (
    <div className="order-now">
      <button
        type="button"
        className="btn btn-primary"
        onClick={() => setOpen(true)}
        disabled={ahead}
        title={ahead ? PREVIEW_LOCKED : 'See what the desk would order, then confirm'}
      >
        Order now
      </button>
      {placed && <Placed placed={placed} />}
      {open && <OrderDialog basket={basket} onClose={() => setOpen(false)} onPlaced={(p) => { setPlaced(p); setOpen(false) }} />}
    </div>
  )
}

function Placed({ placed }: { placed: OrderPlaced }) {
  const ids = placed.orders.map((o) => o.orderId)
  return (
    <p className="order-now__placed" role="status">
      Purchase {ids.length === 1 ? 'order' : 'orders'} <span className="mono">{ids.join(', ')}</span> {ids.length === 1 ? 'is' : 'are'} in SCO.
    </p>
  )
}

function OrderDialog({ basket, onClose, onPlaced }: { basket: BasketDetail; onClose: () => void; onPlaced: (p: OrderPlaced) => void }) {
  const dialog = useRef<HTMLDialogElement>(null)
  const proposal = useOrderProposal(basket.id, true)
  const place = usePlaceOrder(basket.id)
  const [note, setNote] = useState('')

  useEffect(() => {
    dialog.current?.showModal()
  }, [])

  const p = proposal.data?.data
  return (
    <dialog
      ref={dialog}
      className="order-dialog"
      aria-labelledby="order-title"
      onClose={onClose}
      // Esc waits while SCO places the order: its answer is the confirmation
      onCancel={(e) => place.isPending && e.preventDefault()}
    >
      <h2 id="order-title">Order for {basket.name}</h2>
      {proposal.isPending ? (
        <p className="muted">Counting what to order…</p>
      ) : proposal.isError ? (
        <p className="order-dialog__error" role="alert">{proposal.error.message}</p>
      ) : p && (
        <>
          <p className="order-dialog__summary">
            {p.summary}
            {proposal.data.sample && <> <SampleBadge /></>}
          </p>
          {p.orders.map((o) => (
            <section key={o.supplierId} className="order-dialog__order" aria-label={`Order from ${o.supplierName}`}>
              <div className="order-dialog__who">
                <Link to={`/suppliers/${encodeURIComponent(o.supplierId)}`}>{o.supplierName}</Link>
                <span className="num">{fmtMoney(o.value, o.currency)}</span>
              </div>
              <ul className="order-dialog__lines">
                {o.lines.map((l) => (
                  <li key={l.item}>
                    <span className="num">{fmtInt(l.units)}</span> {l.itemName} <span className="muted">at {unitPrice(l.unitPrice, o.currency)}</span>
                  </li>
                ))}
              </ul>
              <p className="muted">
                Ships {fmtDay(o.requestedShipDate)}, requested for {fmtDay(o.requestedDeliveryDate)}
                {o.arrivesByHorizon ? `, before ${fmtDay(p.horizon)}.` : `: after ${fmtDay(p.horizon)}, too late for this plan.`}
              </p>
              <p className="order-dialog__why">{o.why}</p>
            </section>
          ))}
          {p.saves && <p className="order-dialog__saves"><strong>Saves {p.saves.display}.</strong> {p.saves.summary}</p>}
          {!p.orderable && p.reason && <p className="order-dialog__error" role="alert">{p.reason}</p>}

          {p.orderable && (
            <label className="order-dialog__note">
              Note <span className="muted">(optional, goes into SCO with the order)</span>
              <input type="text" maxLength={200} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Agreed with purchasing by phone." />
            </label>
          )}
          <p className="muted order-dialog__limits">
            The desk places {fmtInt(p.limits.remaining)} more of its {fmtInt(p.limits.daily)} purchase orders today.
          </p>
        </>
      )}
      {place.isError && <p className="order-dialog__error" role="alert">{place.error.message}</p>}
      <div className="order-dialog__actions">
        <button type="button" className="btn" disabled={place.isPending} onClick={() => dialog.current?.close()}>Cancel</button>
        <button
          type="button"
          className="btn btn-primary"
          disabled={!p?.orderable || place.isPending}
          onClick={() => place.mutate(note, { onSuccess: ({ data }) => onPlaced(data) })}
        >
          {place.isPending ? 'Placing…' : 'Place the order in SCO'}
        </button>
      </div>
    </dialog>
  )
}

/** The open purchase orders of the desk with parts of this basket, and the way to take one back */
export function BasketOrders({ basket }: { basket: BasketDetail }) {
  const orders = basket.orders ?? []
  const cancel = useCancelOrder()
  const ahead = !!usePreviewDay()
  if (orders.length === 0) return null
  return (
    <section className="panel basket-orders" aria-label="On order">
      <div className="section-title">
        <h2>On order</h2>
        <span className="hint">
          {basket.limitingItemOnOrder ? `${fmtInt(basket.limitingItemOnOrder)} ${basket.limitingItemName} on order · ` : ''}
          Not counted in the figures above until the order ships
        </span>
      </div>
      <ul className="basket-orders__list">
        {orders.map((o) => (
          <li key={o.orderId} className="basket-orders__order">
            <div>
              <strong className="mono">{o.orderId}</strong> · <Link to={`/suppliers/${encodeURIComponent(o.supplierId)}`}>{o.supplierName}</Link>
              <p className="muted">
                {o.lines.map((l) => `${fmtInt(l.units)} ${l.itemName}`).join(', ')}, requested for {fmtDay(o.requestedDeliveryDate)}
                {o.arrivesByHorizon ? '' : ', after the horizon'}. Placed {fmtDay(o.placedOn)} by {o.placedBy}
                {o.placedFor !== basket.id && <> for <Link to={`/baskets/${encodeURIComponent(o.placedFor)}`}>{o.placedForName}</Link></>}.
              </p>
            </div>
            <button
              type="button"
              className="btn btn-small"
              disabled={ahead || cancel.isPending}
              title={ahead ? PREVIEW_LOCKED : 'Cancel the purchase order in SCO while it has not shipped'}
              onClick={() => cancel.mutate(o.orderId)}
            >
              {cancel.isPending && cancel.variables === o.orderId ? 'Taking back…' : 'Take back'}
            </button>
          </li>
        ))}
      </ul>
      {cancel.isError && <p className="order-dialog__error" role="alert">{cancel.error.message}</p>}
      {cancel.isSuccess && <p className="order-now__placed" role="status">{cancel.data.data.order.summary}</p>}
    </section>
  )
}

const STATE_LABEL: Record<DeskOrder['state'], string> = {
  open: 'Open',
  shipped: 'On the road',
  delivered: 'Delivered',
  cancelled: 'Taken back',
  missing: 'Gone from SCO',
}

/**
 * The journal of the "Order now" button (GET /orders): every purchase order the desk
 * placed, where it stands in SCO now, and the way to take back one that has not shipped.
 */
export function DeskOrders() {
  const orders = useOrders()
  const cancel = useCancelOrder()
  const ahead = !!usePreviewDay()
  if (!orders.data || orders.data.data.orders.length === 0) return null
  const { summary, limits } = orders.data.data
  const counts = (['open', 'shipped', 'delivered', 'cancelled', 'missing'] as const).filter((k) => summary[k] > 0)
  return (
    <section className="panel desk-orders" aria-label="Purchase orders of the desk">
      <div className="section-title">
        <h2>Purchase orders of the desk</h2>
        <span className="hint">
          {counts.map((k) => `${fmtInt(summary[k])} ${STATE_LABEL[k].toLowerCase()}`).join(' · ')}
          {' · '}{fmtInt(limits.remaining)} of {fmtInt(limits.daily)} left today
          {orders.data.sample && <> <SampleBadge /></>}
        </span>
      </div>
      <ul className="basket-orders__list">
        {orders.data.data.orders.map((o) => (
          <li key={o.orderId} className="basket-orders__order">
            <div>
              <strong className="mono">{o.orderId}</strong>{' '}
              <span className={`desk-orders__state desk-orders__state--${o.state}`}>{STATE_LABEL[o.state]}</span>{' '}
              <span className="muted">· saves {o.saves.display}</span>
              <p className="muted">
                {o.summary} Placed {fmtDay(o.placedOn)}
                {o.note && <> · <q>{o.note}</q></>}
                {' · '}<Link to={`/baskets/${encodeURIComponent(o.basketId)}`}>{o.basketName} →</Link>
              </p>
            </div>
            {o.cancellable && (
              <button
                type="button"
                className="btn btn-small"
                disabled={ahead || cancel.isPending}
                title={ahead ? PREVIEW_LOCKED : 'Cancel the purchase order in SCO while it has not shipped'}
                onClick={() => cancel.mutate(o.orderId)}
              >
                {cancel.isPending && cancel.variables === o.orderId ? 'Taking back…' : 'Take back'}
              </button>
            )}
          </li>
        ))}
      </ul>
      {cancel.isError && <p className="order-dialog__error" role="alert">{cancel.error.message}</p>}
    </section>
  )
}
