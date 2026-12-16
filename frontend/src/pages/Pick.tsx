import { Link, useParams } from 'react-router-dom'
import { useItems, useNextLot } from '../api/hooks'
import type { NextLot } from '../api/types'
import { pickUrl, Qr } from '../components/Qr'
import { ErrorState, Loading, SampleBadge } from '../components/ui'
import { fmtDayYear, fmtInt, plural } from '../lib/format'
import './Pick.css'

// The screens of the warehouse floor, made for a phone in one hand: which part, then
// which lot to take. A QR label on the shelf opens the second one straight away
// (#/labels prints them). Sam hands them over from Pick next lot; the storekeeper gets
// here by the QR, so they are not in the menu.

/** Above the floor screens: who they are for */
function ForTheFloor({ text = 'This is what the storekeeper sees, by the QR on the shelf.' }: { text?: string }) {
  return <p className="pick__for" role="note">{text}</p>
}

/** #/pick: every part as a big button */
export function PickPage() {
  const items = useItems()

  return (
    <div className="page pick pick--parts">
      <ForTheFloor />
      <div className="pick__head">
        <div>
          <h1>What are you picking?</h1>
          <p className="pick__lead">Tap a part, or scan the QR label on its shelf.</p>
        </div>
        <Link to="/labels" className="btn btn-small pick__labels">▦ QR labels</Link>
      </div>

      {items.isPending ? <Loading /> : items.isError ? <ErrorState error={items.error} /> : (
        <>
          {items.data.sample && <p className="pick__sample"><SampleBadge /> Example parts from the API contract.</p>}
          <ul className="pick__parts">
            {items.data.data.items.map((i) => (
              <li key={i.id}>
                <Link to={`/pick/${encodeURIComponent(i.id)}`} className="pick__part">
                  <span className="pick__part-name">{i.name}</span>
                  <span className="pick__part-meta">
                    <span className="mono">{i.id}</span> · {fmtInt(i.usableQuantity)} can ship
                  </span>
                  <span className="pick__part-go" aria-hidden>→</span>
                </Link>
              </li>
            ))}
          </ul>
        </>
      )}

      <p className="pick__foot">
        <Link to="/labels">Print QR labels for the shelves</Link>
        <span aria-hidden> · </span>
        <Link to="/">The desk</Link>
      </p>
    </div>
  )
}

/** #/pick/:item: the lot to take, as big as a phone allows */
export function PickItemPage() {
  const { item = '' } = useParams()
  const next = useNextLot(item)

  return (
    <div className="page pick">
      <ForTheFloor />
      <Link to="/pick" className="pick__back">← All parts</Link>
      {next.isPending ? <Loading what="Finding the lot" /> : next.isError ? <ErrorState error={next.error} /> : (
        <PickCard next={next.data.data} asked={item} sample={next.data.sample} />
      )}
    </div>
  )
}

function PickCard({ next, asked, sample }: { next: NextLot; asked: string; sample: boolean }) {
  const { lot, skipped } = next
  const reasons = [
    skipped.expired > 0 && `${plural(skipped.expired, 'lot')} expired`,
    skipped.tooCloseToShip > 0 && `${plural(skipped.tooCloseToShip, 'lot')} under ${next.shipWindowDays} days to the date`,
    skipped.empty > 0 && `${plural(skipped.empty, 'lot')} empty`,
  ].filter(Boolean) as string[]

  return (
    <>
      <p className="pick__item">
        {next.itemName} <span className="mono">{next.item}</span>
        {sample && <> <SampleBadge /></>}
      </p>
      {sample && next.item !== asked && (
        <p className="pick__sample">The contract has an example only for {next.item}, so every part shows it.</p>
      )}

      {lot ? (
        <section className="pick-lot paper" aria-label="The lot to take">
          <span className="pick-lot__eyebrow">Take this lot</span>
          <span className="pick-lot__code mono">{lot.lotCode}</span>
          <dl className="pick-lot__facts">
            <div><dt>On the shelf</dt><dd className="num">{fmtInt(lot.quantity)}</dd><small>{lot.uom.toLowerCase()}</small></div>
            <div><dt>Good until</dt><dd className="num">{fmtDayYear(lot.expirationDate)}</dd><small>{lot.daysLeft == null ? '' : `${plural(lot.daysLeft, 'day')} left`}</small></div>
          </dl>
        </section>
      ) : (
        <section className="pick-lot pick-lot--none paper" aria-label="No lot to take">
          <span className="pick-lot__eyebrow">Nothing to take</span>
          <span className="pick-lot__none">
            {next.reason === 'no lots in stock' || reasons.length === 0 ? 'There is no stock of this part.' : 'No lot can reach a store in time.'}
          </span>
        </section>
      )}

      {reasons.length > 0 && (
        <p className="pick__skip">
          <strong>Leave on the shelf:</strong> {reasons.join(', ')}.
        </p>
      )}

      <p className="pick__foot">
        <Link to={`/lots?item=${encodeURIComponent(next.item)}`}>Every lot of this part</Link>
      </p>
    </>
  )
}

/** #/labels: a sheet of QR labels, one per part, to print and stick on the shelves */
export function LabelsPage() {
  const items = useItems()

  return (
    <div className="page labels">
      <ForTheFloor text="These go on the shelves: the storekeeper scans one and sees the lot to take." />
      <div className="labels__head">
        <div>
          <h1>Shelf labels</h1>
          <p className="pick__lead">
            One per part. A phone that scans it opens the lot to take, on this desk.
          </p>
        </div>
        <div className="labels__actions">
          <Link to="/lots" className="btn">← Pick next lot</Link>
          <button type="button" className="btn btn-primary" onClick={() => window.print()}>Print</button>
        </div>
      </div>

      {items.isPending ? <Loading /> : items.isError ? <ErrorState error={items.error} /> : (
        <ul className="labels__sheet">
          {items.data.data.items.map((i) => (
            <li key={i.id} className="label">
              <Qr text={pickUrl(i.id)} label={`QR code: the pick screen of ${i.name}`} size={132} />
              <span className="label__text">
                <span className="label__name">{i.name}</span>
                <span className="label__id mono">{i.id}</span>
                <span className="label__hint">Scan: which lot to take</span>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
