import { useEffect, useState } from 'react'
import { Link, useLocation, useNavigate } from 'react-router-dom'
import { useInbound, useSuppliers } from '../api/hooks'
import type { SupplierList } from '../api/types'
import { Garland } from '../components/charts'
import { InboundTable, ModelNote } from '../components/Inbound'
import { ModelAccuracy } from '../components/ModelAccuracy'
import { MapPreview } from '../components/TruckMap'
import { ErrorState, Loading, PageHeader, Stat, StatusDot } from '../components/ui'
import { fmtInt, fmtPct } from '../lib/format'
import { onTimeStatus } from '../lib/status'
import './Suppliers.css'

/** Shipments on the road shown before "show all": the daily feed keeps adding them */
const INBOUND_ROWS = 15

export function SuppliersPage() {
  const suppliers = useSuppliers()
  const inbound = useInbound()
  const [showAll, setShowAll] = useState(false)
  // Come from "Was it right?" of a supplier: straight to the comparison
  const show = (useLocation().state as { show?: string } | null)?.show
  const loaded = suppliers.isSuccess
  useEffect(() => {
    if (!show || !loaded) return
    const frame = requestAnimationFrame(() => document.getElementById(show)?.scrollIntoView({ block: 'start' }))
    return () => cancelAnimationFrame(frame)
  }, [show, loaded])

  if (suppliers.isPending) return <div className="page"><Loading /></div>
  if (suppliers.isError) return <div className="page"><ErrorState error={suppliers.error} /></div>

  const { data, sample } = suppliers.data
  const { totals, week, kpi } = data
  const likelyLate = data.suppliers.reduce((a, s) => a + (s.likelyLate ?? 0), 0)
  const onRoad = data.suppliers.reduce((a, s) => a + s.inbound, 0)

  return (
    <div className="page">
      <PageHeader code="SUP" title="Suppliers" sample={sample}>
        On time means delivered on the committed day or earlier.
        {kpi && <> Below {kpi.watchingThreshold ?? 75}% is worth watching, below {kpi.warningThreshold ?? 50}% is a problem, by the thresholds of SCO.</>}
        {data.orderKpi && totals.ordersOnTimePct != null && <> An order is on time when every shipment that carried it was{data.orderKpi.source === 'sql' && ', counted by SQL while SCO has no answer'}.</>}
      </PageHeader>

      <section className={`stat-strip${totals.ordersOnTimePct != null ? ' stat-strip--4' : ''}`}>
        <Stat label="On time, all deliveries" value={fmtPct(totals.onTimePct)} sub={`${fmtInt(totals.onTime)} of ${fmtInt(totals.deliveries)}`} status={onTimeStatus(totals.onTimePct, kpi)}>
          <Garland pct={totals.onTimePct} status={onTimeStatus(totals.onTimePct, kpi)} bulbs={25} />
        </Stat>
        <Stat label={`On time, ${week.name} (${week.label})`} value={fmtPct(totals.weekOnTimePct)} sub={`${fmtInt(totals.weekOnTime)} of ${fmtInt(totals.weekDeliveries)}`} status={onTimeStatus(totals.weekOnTimePct, kpi)}>
          <Garland pct={totals.weekOnTimePct} status={onTimeStatus(totals.weekOnTimePct, kpi)} bulbs={25} />
        </Stat>
        {totals.ordersOnTimePct != null && (
          <Stat label="Orders on time" value={fmtPct(totals.ordersOnTimePct)} sub={`${fmtInt(totals.ordersOnTime ?? 0)} of ${fmtInt(totals.orders ?? 0)} closed orders`} status={onTimeStatus(totals.ordersOnTimePct, data.orderKpi ?? kpi)}>
            <Garland pct={totals.ordersOnTimePct} status={onTimeStatus(totals.ordersOnTimePct, data.orderKpi ?? kpi)} bulbs={25} />
          </Stat>
        )}
        <Stat label="On the road now" value={fmtInt(onRoad)} sub={`${fmtInt(likelyLate)} past due or likely late`} status={likelyLate > onRoad / 2 ? 'warning' : likelyLate > 0 ? 'watching' : 'ok'} />
      </section>

      <section className="panel">
        <div className="section-title">
          <h2>Who delivers</h2>
          <span className="hint">Click a supplier for the weekly chart</span>
        </div>
        <SupplierTable list={data} />
      </section>

      <section className="panel sup-map">
        <div className="section-title">
          <h2>On the map</h2>
          <span className="hint">Where the trucks are by the forecast</span>
        </div>
        <MapPreview />
      </section>

      <section className="panel sup-inbound">
        <div className="section-title">
          <h2>On the road</h2>
          <span className="hint">By the day they were promised for, soonest first · <Link to="/requests">Questions to suppliers →</Link></span>
        </div>
        {inbound.isPending ? <Loading /> : inbound.isError ? <ErrorState error={inbound.error} /> : (
          <>
            <InboundTable shipments={inbound.data.data.shipments} limit={showAll ? undefined : INBOUND_ROWS} />
            {!showAll && inbound.data.data.shipments.length > INBOUND_ROWS && (
              <button type="button" className="btn btn-small sup-more" onClick={() => setShowAll(true)}>
                Show all {inbound.data.data.shipments.length} shipments
              </button>
            )}
            <ModelNote model={inbound.data.data.model} />
          </>
        )}
      </section>

      {/* Right after the chances: how right such chances turned out */}
      <ModelAccuracy />
    </div>
  )
}

function SupplierTable({ list }: { list: SupplierList }) {
  const navigate = useNavigate()
  // Orders on time only when the server counts them
  const orders = list.suppliers.some((s) => s.ordersOnTimePct != null)
  const cols = { ['--cols' as string]: `16px 1.8fr 1.7fr${orders ? ' 1fr' : ''} 1.2fr 0.8fr 0.7fr 0.7fr 0.8fr` }
  return (
    <div className="grid-table sup-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span />
        <span>Supplier</span>
        <span>On time</span>
        {orders && <span>Orders</span>}
        <span>{list.week.label}</span>
        <span className="right">Avg late</span>
        <span className="right">Open POs</span>
        <span className="right">On road</span>
        <span className="right">Likely late</span>
      </div>
      {list.suppliers.map((s) => (
        // The whole row answers the mouse; the keyboard and screen readers use the
        // link on the name, so there is one tab stop per supplier
        <div
          key={s.id}
          className="grid-table__row grid-table__row--link sup-table__row"
          style={cols}
          onClick={() => navigate(`/suppliers/${encodeURIComponent(s.id)}`)}
        >
          <StatusDot status={s.status} />
          <span className="grid-table__name">
            <Link to={`/suppliers/${encodeURIComponent(s.id)}`} onClick={(e) => e.stopPropagation()}>{s.name}</Link>
            <em>{s.verdict}</em>
          </span>
          <span className="sup-table__pct">
            <Garland pct={s.onTimePct} status={onTimeStatus(s.onTimePct, list.kpi)} bulbs={16} />
            <span className="num mono">{fmtPct(s.onTimePct)}</span>
          </span>
          {orders && (
            <span className="sup-table__week">
              <span className={`num mono sup-table__week-pct sup-table__week-pct--${onTimeStatus(s.ordersOnTimePct ?? 0, list.orderKpi ?? list.kpi)}`}>{s.ordersOnTimePct != null ? fmtPct(s.ordersOnTimePct) : '–'}</span>
              <span className="muted">{s.ordersOnTime ?? 0} of {s.orders ?? 0}</span>
            </span>
          )}
          {/* Too few deliveries in the reported days: the share says nothing, so it is not coloured */}
          <span className={`sup-table__week${s.weekJudged === false ? ' sup-table__week--unjudged' : ''}`}>
            <span className={`num mono sup-table__week-pct sup-table__week-pct--${s.weekJudged === false ? 'unjudged' : onTimeStatus(s.weekOnTimePct, list.kpi)}`}>{fmtPct(s.weekOnTimePct)}</span>
            <span className="muted">{s.weekOnTime} of {s.weekDeliveries}{s.weekJudged === false && ', too few to judge'}</span>
          </span>
          <span className="right num">{s.avgDaysLate.toFixed(1)} d</span>
          <span className="right num">{fmtInt(s.openOrders)}</span>
          <span className="right num">{fmtInt(s.inbound)}</span>
          <span className={`right num ${s.likelyLate ? 'sup-table__likely' : 'muted'}`}>{s.likelyLate ?? '–'}</span>
        </div>
      ))}
    </div>
  )
}
