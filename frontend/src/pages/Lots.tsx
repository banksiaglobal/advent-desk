import { useEffect, useId, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useItems, useLots, useNextLot } from '../api/hooks'
import type { LotList, NextLot } from '../api/types'
import { Garland } from '../components/charts'
import { pickUrl, Qr } from '../components/Qr'
import { ErrorState, Loading, LotTag, PageHeader } from '../components/ui'
import { fmtDay, fmtDayYear, fmtInt, plural } from '../lib/format'
import './Lots.css'

const DEFAULT_ITEM = 'PART003'

export function LotsPage() {
  const [params, setParams] = useSearchParams()
  const items = useItems()
  // Without ?item= wait for the item list, so the screen does not show one item and
  // then jump to another. Butter Sugar Cookies first when the warehouse has them.
  const list = items.data?.data.items
  const item = params.get('item') ?? (list ? (list.find((i) => i.id === DEFAULT_ITEM) ?? list[0])?.id : undefined)
  const next = useNextLot(item)
  const lots = useLots(item)
  const sample = !!(next.data?.sample || lots.data?.sample)
  // A sample is the one example of the contract, whatever item was asked for
  const sampleItem = next.data?.sample && next.data.data.item !== item ? next.data.data : null

  if (!item) {
    return (
      <div className="page">
        {items.isError ? <ErrorState error={items.error} /> : list ? <p className="muted">The warehouse keeps no items.</p> : <Loading />}
      </div>
    )
  }

  return (
    <div className="page">
      <PageHeader code="LOT" title="Pick next lot" sample={sample}>
        The lot to pack next is the one that expires first among lots that can still reach a store:
        expired lots and lots too close to their date are skipped.
      </PageHeader>

      <div className="lots__picker">
        <label htmlFor="item" className="muted">Item</label>
        <select
          id="item"
          value={item}
          onChange={(e) => setParams({ item: e.target.value }, { replace: true })}
          disabled={!items.data}
        >
          {(list ?? [{ id: item, name: item, lots: 0, usableQuantity: 0 }]).map((i) => (
            <option key={i.id} value={i.id}>
              {i.name} · {i.id}
            </option>
          ))}
        </select>
      </div>
      {sampleItem && (
        <p className="lots__sample-note" role="note">
          Sample data: the contract has an example only for {sampleItem.itemName} ({sampleItem.item}),
          so every item shows it. With the real API each item shows its own lots.
        </p>
      )}

      <div className="lots__layout">
        <div className="lots__main">
          {next.isPending ? <Loading /> : next.isError ? <ErrorState error={next.error} /> : <NextLotCard next={next.data.data} />}
          <section className="panel">
            <div className="section-title">
              <h2>All lots</h2>
              {lots.data && <span className="hint">{plural(lots.data.data.lots.length, 'lot')}, earliest expiration first</span>}
            </div>
            {lots.isPending ? <Loading /> : lots.isError ? <ErrorState error={lots.error} /> : <LotTable list={lots.data.data} />}
          </section>
        </div>

        <aside className="lots__side">
          {lots.data && <StockPanel list={lots.data.data} />}
        </aside>
      </div>
    </div>
  )
}

function NextLotCard({ next }: { next: NextLot }) {
  const { lot, skipped } = next
  const skippedTotal = skipped.expired + skipped.tooCloseToShip + skipped.empty
  if (!lot) {
    return (
      <section className="next-lot next-lot--none paper">
        <span className="next-lot__eyebrow">Pack next · {next.itemName}</span>
        <span className="next-lot__code">Nothing to ship</span>
        <p>
          {skippedTotal === 0
            ? 'There is no stock of this item in the warehouse.'
            : `No lot can reach a store in time: ${[
                skipped.expired && `${skipped.expired} expired`,
                skipped.tooCloseToShip && `${skipped.tooCloseToShip} within ${next.shipWindowDays} days of their date`,
                skipped.empty && `${skipped.empty} empty`,
              ].filter(Boolean).join(', ')}.`}
        </p>
        <HandToFloor next={next} />
      </section>
    )
  }
  return (
    <section className="next-lot paper">
      <span className="next-lot__eyebrow">Pack next · {next.itemName}</span>
      <span className="next-lot__code mono">{lot.lotCode}</span>
      <div className="next-lot__facts">
        <div><span className="num">{fmtInt(lot.quantity)}</span><small>{lot.uom.toLowerCase()} on the shelf</small></div>
        <div><span>{fmtDayYear(lot.expirationDate)}</span><small>good until</small></div>
        <div><span className="num">{lot.daysLeft ?? '–'}</span><small>days left</small></div>
      </div>
      <p className="next-lot__why">
        {skippedTotal === 0
          ? 'It is the oldest lot on the shelf and has time to reach a store.'
          : `Skipped ${[
              skipped.expired && `${skipped.expired} expired`,
              skipped.tooCloseToShip && `${skipped.tooCloseToShip} too close to ship (under ${next.shipWindowDays} days)`,
              skipped.empty && `${skipped.empty} empty`,
            ].filter(Boolean).join(', ')}.`}
      </p>
      <HandToFloor next={next} />
    </section>
  )
}

/**
 * The decision, handed to the shelf: the QR of this part, which the storekeeper scans
 * to see the lot to take on a phone, or the sheet of labels for every shelf. The floor
 * screens open from here only: the storekeeper gets them by the QR, not by the menu.
 */
function HandToFloor({ next }: { next: NextLot }) {
  const [open, setOpen] = useState(false)
  const [qr, setQr] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const id = useId()

  // The list closes on Escape and on a click anywhere else
  useEffect(() => {
    if (!open) return
    const away = (e: PointerEvent) => !box.current?.contains(e.target as Node) && setOpen(false)
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    document.addEventListener('pointerdown', away)
    document.addEventListener('keydown', esc)
    return () => {
      document.removeEventListener('pointerdown', away)
      document.removeEventListener('keydown', esc)
    }
  }, [open])
  // Another item: another QR
  useEffect(() => setQr(false), [next.item])

  return (
    <div className="floor" ref={box}>
      <button
        type="button"
        className="btn btn-primary floor__button"
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen((o) => !o)}
      >
        Hand to the floor <span aria-hidden>▾</span>
      </button>
      {open && (
        <ul className="floor__menu" id={id}>
          <li>
            <button type="button" onClick={() => { setQr(true); setOpen(false) }}>
              Show the QR of this part
              <small>The storekeeper scans it and sees the lot to take</small>
            </button>
          </li>
          <li>
            <Link to="/labels">
              Print the shelf labels
              <small>One QR per part, to stick on the shelves</small>
            </Link>
          </li>
        </ul>
      )}
      {qr && (
        <section className="floor__qr" aria-label={`QR of ${next.itemName}`}>
          <Qr text={pickUrl(next.item)} label={`QR code: the pick screen of ${next.itemName}`} size={148} />
          <div className="floor__qr-text">
            <strong>{next.itemName} <span className="mono">{next.item}</span></strong>
            <span>
              A phone that scans it opens {next.lot ? <>the lot to take, <span className="mono">{next.lot.lotCode}</span></> : 'this part: nothing to take today'}.
            </span>
            <Link to={`/pick/${encodeURIComponent(next.item)}`}>See it as the storekeeper does →</Link>
            <button type="button" className="floor__close" onClick={() => setQr(false)}>Hide the QR</button>
          </div>
        </section>
      )}
    </div>
  )
}

function LotTable({ list }: { list: LotList }) {
  const cols = { ['--cols' as string]: '1.3fr 1fr 1fr 0.8fr 1.3fr' }
  return (
    <div className="grid-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span>Lot</span><span className="right">Quantity</span><span>Expires</span><span className="right">Days left</span><span>Status</span>
      </div>
      {list.lots.map((l) => (
        <div key={l.lotId} className={`grid-table__row ${l.status === 'pack-next' ? 'grid-table__row--hi' : ''}`} style={cols}>
          <span className="mono" title={l.lotId}>{l.lotCode}</span>
          <span className="right num">{fmtInt(l.quantity)}</span>
          <span>{fmtDay(l.expirationDate)}</span>
          <span className="right num">{l.daysLeft ?? '–'}</span>
          <span><LotTag status={l.status} /></span>
        </div>
      ))}
    </div>
  )
}

function StockPanel({ list }: { list: LotList }) {
  const reorder = list.reorderPoint ?? 0
  const upper = list.upperThreshold ?? Math.max(list.usableQuantity, reorder * 2, 1)
  const pct = Math.min(100, (list.usableQuantity / upper) * 100)
  const low = list.usableQuantity < reorder
  return (
    <section className="panel">
      <h3>Stock you can ship</h3>
      <div className="lots__stock">
        <span className="lots__stock-value num">{fmtInt(list.usableQuantity)}</span>
        <span className="muted">units, reorder at {fmtInt(list.reorderPoint)}</span>
      </div>
      <Garland pct={pct} status={low ? 'warning' : 'ok'} label={`${fmtInt(list.usableQuantity)} of ${fmtInt(upper)}`} />
      <p className="muted lots__stock-note">
        {low ? 'Below the reorder point. Order more today.' : 'Above the reorder point.'}
      </p>

      <h3 className="lots__baskets-title">Goes into</h3>
      <ul className="lots__baskets">
        {list.usedInBaskets.map((b) => (
          <li key={b.productId}>
            <span>{b.name}</span>
            <span className="mono muted">× {b.quantityPerBasket}</span>
          </li>
        ))}
        {list.usedInBaskets.length === 0 && <li className="muted">No basket uses this item.</li>}
      </ul>
    </section>
  )
}
