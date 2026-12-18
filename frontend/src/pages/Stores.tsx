import { Link } from 'react-router-dom'
import { useStores } from '../api/hooks'
import type { StoreList } from '../api/types'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtInt, fmtPct } from '../lib/format'
import './Stores.css'

/** A store this many points above the average late share stands out */
const STANDS_OUT_POINTS = 5

export function StoresPage() {
  const stores = useStores()

  if (stores.isPending) return <div className="page"><Loading /></div>
  if (stores.isError) return <div className="page"><ErrorState error={stores.error} /></div>

  const { data, sample } = stores.data
  return (
    <div className="page">
      <PageHeader code="STR" title="Store deliveries" sample={sample}>
        A delivery is late when it reaches the store after the date promised to the store.
      </PageHeader>

      <section className="str-top">
        <div className="str-total paper">
          <span className="str-total__eyebrow">Late deliveries</span>
          <span className="str-total__value num">{fmtInt(data.totals.late)}</span>
          <span>{fmtPct(data.totals.latePct)} of {fmtInt(data.totals.delivered)} delivered</span>
          {/* Another count than the share above: orders, not deliveries */}
          <span className="str-total__orders">By order, not by delivery: {fmtInt(data.totals.lateOrders)} store orders late or still open past their date</span>
        </div>
        <Conclusion list={data} />
      </section>

      <section className="panel">
        <div className="section-title">
          <h2>By store</h2>
          <span className="hint">Largest share of late deliveries first. The line is the average.</span>
        </div>
        <StoreTable list={data} />
      </section>
    </div>
  )
}

function Conclusion({ list }: { list: StoreList }) {
  if (list.stores.length === 0) return null
  const pcts = list.stores.map((s) => s.latePct)
  const worst = list.stores.reduce((a, s) => (s.latePct > a.latePct ? s : a))
  const even = worst.latePct - list.totals.latePct < STANDS_OUT_POINTS
  return (
    <div className="str-conclusion panel">
      <h2>{even ? 'It is not one store.' : `${worst.name} stands out.`}</h2>
      {even ? (
        <p>
          Every store gets {fmtPct(Math.min(...pcts))} to {fmtPct(Math.max(...pcts))} of its deliveries late. When the lateness
          is spread this evenly, the cause is upstream: boxes leave the warehouse late because supplies arrive late.
          Start with the suppliers.
        </p>
      ) : (
        <p>
          {fmtPct(worst.latePct)} of its deliveries are late, against {fmtPct(list.totals.latePct)} on average. Look at its
          route and carrier before blaming the suppliers.
        </p>
      )}
      {even && <Link to="/suppliers" className="btn">See the suppliers →</Link>}
    </div>
  )
}

function StoreTable({ list }: { list: StoreList }) {
  const max = Math.max(1, ...list.stores.map((s) => s.latePct))
  const scale = Math.max(max, list.totals.latePct) * 1.15
  const cols = { ['--cols' as string]: '1.6fr 2.2fr 0.8fr 0.7fr 0.8fr 0.8fr' }
  return (
    <div className="grid-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span>Store</span>
        <span>Late share</span>
        <span className="right">Delivered</span>
        <span className="right">Late</span>
        <span className="right">Avg late</span>
        <span className="right">Worst</span>
      </div>
      {list.stores.map((s) => (
        <div key={s.id} className="grid-table__row" style={cols}>
          <span className="str-name">{s.name}<small className="mono muted">{s.id}</small></span>
          <span className="str-bar">
            <span className="str-bar__track">
              <i style={{ width: `${(s.latePct / scale) * 100}%` }} />
              <b style={{ left: `${(list.totals.latePct / scale) * 100}%` }} title={`Average ${fmtPct(list.totals.latePct)}`} />
            </span>
            <span className="num mono">{fmtPct(s.latePct)}</span>
          </span>
          <span className="right num">{fmtInt(s.delivered)}</span>
          <span className="right num">{fmtInt(s.late)}</span>
          <span className="right num">{s.avgDaysLate.toFixed(1)} d</span>
          <span className="right num">{s.worstDaysLate} d</span>
        </div>
      ))}
    </div>
  )
}
