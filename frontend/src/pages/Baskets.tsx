import { Link, useNavigate, useParams } from 'react-router-dom'
import { useBasket, useBaskets } from '../api/hooks'
import type { BasketDetail, BasketList, Status } from '../api/types'
import { BasketOrders, DeskOrders, OrderNow } from '../components/BasketOrder'
import { ErrorState, Loading, PageHeader, Stat, StatusDot } from '../components/ui'
import { fmtDay, fmtInt, plural } from '../lib/format'
import '../components/Inbound.css'
import './Baskets.css'

// Baskets at risk (GET /baskets, GET /baskets/{id}): can the warehouse build what the
// demand plan asks for before the horizon, from the shelf, with the trucks on the road,
// or not even then.

type BasketStatus = BasketList['baskets'][number]['status']

const STATUS_OF: Record<BasketStatus, Status> = { short: 'warning', trucks: 'watching', covered: 'ok' }
const STATUS_LABEL: Record<BasketStatus, string> = {
  short: 'Short',
  trucks: 'Waits for trucks',
  covered: 'Covered',
}

function BasketTag({ status }: { status: BasketStatus }) {
  return <span className={`bsk-tag bsk-tag--${status}`}>{STATUS_LABEL[status]}</span>
}

/** One sentence on a row of the board: what holds the basket back */
function holdsBack(b: BasketList['baskets'][number]) {
  if (b.status === 'covered' || !b.limitingItemName) return 'Every part is on the shelf.'
  const shared = b.limitingItemShared ? ', which other baskets need too' : ''
  if (b.status === 'short' && (b.limitingItemOnOrder ?? 0) > 0) {
    return `Not enough ${b.limitingItemName} even with every truck; ${fmtInt(b.limitingItemOnOrder ?? 0)} on order.`
  }
  return b.status === 'short'
    ? `Not enough ${b.limitingItemName} even with every truck${shared}.`
    : `Needs the trucks with ${b.limitingItemName}${shared}.`
}

/**
 * Demand as one bar: what the shelf covers, what the trucks on the road add and what
 * is missing even then. The three parts always add up to the demand.
 */
function BuildBar({ demand, canBuild, withTrucks, label }: {
  demand: number
  canBuild: number
  withTrucks: number
  label: string
}) {
  const shelf = Math.min(canBuild, demand)
  const road = Math.max(0, Math.min(withTrucks, demand) - shelf)
  const missing = Math.max(0, demand - shelf - road)
  const pct = (n: number) => (demand > 0 ? `${(n / demand) * 100}%` : '0%')
  return (
    <span
      className="bsk-bar"
      role="img"
      aria-label={`${label}: ${fmtInt(shelf)} from the shelf, ${fmtInt(road)} with the trucks, ${fmtInt(missing)} missing, of ${fmtInt(demand)}`}
    >
      <i className="bsk-bar__shelf" style={{ width: demand > 0 ? pct(shelf) : '100%' }} />
      <i className="bsk-bar__road" style={{ width: pct(road) }} />
      <i className="bsk-bar__missing" style={{ width: pct(missing) }} />
    </span>
  )
}

function Legend() {
  return (
    <span className="bsk-legend">
      <span><i className="bsk-bar__shelf" />from the shelf</span>
      <span><i className="bsk-bar__road" />with the trucks</span>
      <span><i className="bsk-bar__missing" />missing</span>
    </span>
  )
}

export function BasketsPage() {
  const baskets = useBaskets()

  if (baskets.isPending) return <div className="page"><Loading /></div>
  if (baskets.isError) return <div className="page"><ErrorState error={baskets.error} /></div>

  const { data, sample } = baskets.data
  const { summary } = data
  const by = fmtDay(data.horizon)

  return (
    <div className="page">
      <PageHeader code="BSK" title="Baskets at risk" sample={sample}>
        Can the warehouse build every basket the demand plan asks for by {by}? The parts come from
        the shelf first, then from the trucks on the road.
      </PageHeader>

      <section className="stat-strip">
        <Stat
          status={STATUS_OF.short}
          label={STATUS_LABEL.short}
          value={fmtInt(summary.short)}
          sub={summary.onOrder ? `short even if every truck arrives; ${fmtInt(summary.onOrder)} with the part on order` : 'short even if every truck arrives'}
        />
        <Stat status={STATUS_OF.trucks} label={STATUS_LABEL.trucks} value={fmtInt(summary.dependOnTrucks)} sub="can be built only if the trucks arrive" />
        <Stat status={STATUS_OF.covered} label={STATUS_LABEL.covered} value={fmtInt(summary.covered)} sub="covered by the shelf alone" />
      </section>

      {/* What money can do about the short ones */}
      <Link to="/portfolio" className="bsk-spend panel">
        <span>
          <strong>What to pay for tonight</strong>
          <span className="muted">Trucks to bring in on time and parts to rush-order, weighed under a budget.</span>
        </span>
        <span className="btn btn-small">Open →</span>
      </Link>

      <section className="panel">
        <div className="section-title">
          <h2>{plural(summary.total, 'basket')} by {by}</h2>
          <Legend />
        </div>
        <BasketTable list={data} />
      </section>

      <DeskOrders />
    </div>
  )
}

function BasketTable({ list }: { list: BasketList }) {
  const navigate = useNavigate()
  const cols = { ['--cols' as string]: '16px 2.2fr 1.8fr 0.7fr 0.7fr 0.8fr 0.7fr' }
  return (
    <div className="grid-table bsk-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span />
        <span>Basket</span>
        <span>Demand</span>
        <span className="right">Needed</span>
        <span className="right">Shelf</span>
        <span className="right">With trucks</span>
        <span className="right">Short</span>
      </div>
      {list.baskets.map((b) => (
        // The whole row answers the mouse; the keyboard uses the link on the name
        <div
          key={b.id}
          className="grid-table__row grid-table__row--link bsk-table__row"
          style={cols}
          onClick={() => navigate(`/baskets/${encodeURIComponent(b.id)}`)}
        >
          <StatusDot status={STATUS_OF[b.status]} />
          <span className="grid-table__name">
            <Link to={`/baskets/${encodeURIComponent(b.id)}`} onClick={(e) => e.stopPropagation()}>{b.name}</Link>
            <em>{holdsBack(b)}</em>
          </span>
          <BuildBar demand={b.demand} canBuild={b.canBuild} withTrucks={b.withTrucks} label={b.name} />
          <span className="right num">{fmtInt(b.demand)}</span>
          <span className="right num">{fmtInt(b.canBuild)}</span>
          <span className="right num">{fmtInt(b.withTrucks)}</span>
          <span className={`right num ${b.short > 0 ? 'bsk-table__short' : 'muted'}`}>{b.short > 0 ? fmtInt(b.short) : '–'}</span>
        </div>
      ))}
    </div>
  )
}

export function BasketPage() {
  const { id } = useParams()
  const basket = useBasket(id)
  // The board carries the horizon
  const list = useBaskets()

  if (basket.isPending) return <div className="page"><Loading /></div>
  if (basket.isError) return <div className="page"><ErrorState error={basket.error} /></div>

  const { data: b, sample } = basket.data
  const by = list.data ? fmtDay(list.data.data.horizon) : 'the horizon'

  return (
    <div className="page">
      <PageHeader code="BSK" title={b.name} sample={sample}>
        <Link to="/baskets" className="back-link">← All baskets</Link>
      </PageHeader>

      <div className="card-layout">
        <section className={`verdict paper verdict--${STATUS_OF[b.status]} bsk-verdict`}>
          <span className="verdict__eyebrow"><StatusDot status={STATUS_OF[b.status]} /> {STATUS_LABEL[b.status]}</span>
          <p className="verdict__text">{b.verdict}</p>
          <BuildBar demand={b.demand} canBuild={b.canBuild} withTrucks={b.withTrucks} label={b.name} />
          <dl className="verdict__facts">
            <div><dt>Needed by {by}</dt><dd className="num">{fmtInt(b.demand)}</dd><small>baskets in the demand plan</small></div>
            <div><dt>From the shelf</dt><dd className="num">{fmtInt(b.canBuild)}</dd><small>can be built today</small></div>
            <div><dt>With the trucks</dt><dd className="num">{fmtInt(b.withTrucks)}</dd><small>if every truck arrives</small></div>
            <div><dt>Short</dt><dd className="num">{fmtInt(b.short)}</dd><small>even then</small></div>
          </dl>
          <OrderNow key={b.id} basket={b} />
        </section>

        <section className="panel">
          <div className="section-title">
            <h2>Parts</h2>
            <span className="hint">Needed counts every basket that uses the part</span>
          </div>
          <PartTable parts={b.parts} />
        </section>
      </div>

      <BasketOrders basket={b} />

      {b.limitingItemName && (
        <section className="panel bsk-trucks">
          <div className="section-title">
            <h2>Trucks with {b.limitingItemName}</h2>
            <span className="hint">Soonest first</span>
          </div>
          <TruckTable trucks={b.trucks} />
        </section>
      )}
    </div>
  )
}

function PartTable({ parts }: { parts: BasketDetail['parts'] }) {
  // A column for the units on open orders of the desk, only when there are some
  const ordered = parts.some((p) => (p.onOrder ?? 0) > 0)
  const cols = { ['--cols' as string]: `2fr 0.5fr 0.8fr 0.8fr 0.8fr${ordered ? ' 0.8fr' : ''} 1.1fr` }
  return (
    <div className="grid-table bsk-parts">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span>Part</span>
        <span className="right">Each</span>
        <span className="right">Needed</span>
        <span className="right">Shelf</span>
        <span className="right">Road</span>
        {ordered && <span className="right">On order</span>}
        <span />
      </div>
      {parts.map((p) => (
        <div key={p.item} className="grid-table__row" style={cols}>
          <Link to={`/lots?item=${encodeURIComponent(p.item)}`} className="bsk-parts__name">{p.itemName}</Link>
          <span className="right num">× {p.quantityPerBasket}</span>
          <span className="right num">{fmtInt(p.needed)}</span>
          <span className="right num">{fmtInt(p.onShelf)}</span>
          <span className="right num">{fmtInt(p.onRoad)}</span>
          {ordered && <span className={`right num ${p.onOrder ? '' : 'muted'}`}>{p.onOrder ? fmtInt(p.onOrder) : '–'}</span>}
          <span className="right"><BasketTag status={p.status} /></span>
        </div>
      ))}
    </div>
  )
}

function TruckTable({ trucks }: { trucks: BasketDetail['trucks'] }) {
  if (trucks.length === 0) return <p className="muted">No truck on the road brings it.</p>
  const cols = { ['--cols' as string]: '1.8fr 0.8fr 0.8fr 1.3fr' }
  return (
    <div className="grid-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span>Supplier</span>
        <span>Promised</span>
        <span className="right">Brings</span>
        <span>Chance of late</span>
      </div>
      {trucks.map((t) => (
        <div key={t.shipmentId} className={`grid-table__row ${t.pastDue ? 'inbound__row--past' : ''}`} style={cols}>
          <Link to={`/suppliers/${encodeURIComponent(t.supplierId)}`} className="inbound__supplier">{t.supplierName}</Link>
          <span>{fmtDay(t.committedDeliveryDate)}</span>
          <span className="right num">{fmtInt(t.quantity)}</span>
          <TruckChance pastDue={t.pastDue} pct={t.lateChancePct ?? null} />
        </div>
      ))}
    </div>
  )
}

function TruckChance({ pastDue, pct }: { pastDue: boolean; pct: number | null }) {
  if (pastDue) return <span className="chance chance--late">Past due</span>
  if (pct == null) return <span className="chance chance--none">not scored</span>
  return (
    <span className={`chance ${pct >= 50 ? 'chance--likely' : ''}`}>
      <span className="chance__bar"><i style={{ width: `${pct}%` }} /></span>
      <span className="chance__pct num mono">{pct}%</span>
    </span>
  )
}
