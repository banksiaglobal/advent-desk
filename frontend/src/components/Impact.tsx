// The price of a decision (`impact` of a to-do line of GET /today, and of an option of
// GET /shipments/{id}/delay): the gift baskets of the plan that depend on it, and the
// rows behind the figure. A safety line or one without a recipe to count carries no
// basket figure: it says what it protects instead, never a zero it does not mean.

import { Link } from 'react-router-dom'
import type { Impact, StockValue } from '../api/types'
import { fmtDay, fmtInt, fmtMoney } from '../lib/format'
import './Impact.css'

/** The figure in a few words, for the right side of a line */
export function ImpactFigure({ impact }: { impact: Impact }) {
  const zero = impact.kind === 'revenue' && !impact.baskets
  return (
    <span className={`impact-figure impact-figure--${zero ? 'zero' : impact.kind}`} title={impact.summary}>
      {impact.display}
    </span>
  )
}

/**
 * What goods cost to buy (`stock` of an impact or of the LOT coupon): the parts
 * behind the value, the largest first. A figure of its own, never basket revenue.
 */
export function StockTable({ stock, className = 'impact__table' }: { stock: StockValue; className?: string }) {
  if (stock.parts.length === 0) return null
  return (
    <table className={className}>
      <caption>Stock at purchase price: {stock.display}</caption>
      <thead>
        <tr><th>Part</th><th className="num">Units</th><th className="num">A unit</th><th className="num">Value</th></tr>
      </thead>
      <tbody>
        {stock.parts.map((p) => (
          <tr key={p.item}>
            <td><Link to={`/lots?item=${encodeURIComponent(p.item)}`}>{p.itemName}</Link></td>
            <td className="num">{fmtInt(p.units)}</td>
            <td className="num">{p.unitCost == null ? 'no price' : unitCost(p.unitCost, stock.currency)}</td>
            <td className="num"><strong>{p.value == null ? '–' : fmtMoney(p.value, stock.currency)}</strong></td>
          </tr>
        ))}
      </tbody>
    </table>
  )
}

const unitCost = (n: number, currency: string) =>
  new Intl.NumberFormat('en-US', { style: 'currency', currency, minimumFractionDigits: 2 }).format(n)

/** What the figure means and how it is counted, with the baskets, parts and trucks behind it */
export function ImpactExplain({ impact }: { impact: Impact }) {
  const { steps, baskets, parts, trucks } = impact.explain
  const late = impact.late
  return (
    <div className="impact">
      <p className="impact__summary">{impact.summary}</p>
      {impact.protects && <p className="impact__protects">{impact.protects}</p>}
      {late && late.baskets > 0 && (
        <p className="impact__late">
          Of these, {fmtInt(late.baskets)} baskets ({fmtMoney(late.revenue, impact.currency)}) wait for trucks past their date or likely late.
        </p>
      )}

      {steps.length > 0 && (
        <ol className="impact__steps">
          {steps.map((s, i) => <li key={i}>{s}</li>)}
        </ol>
      )}

      {baskets.length > 0 && (
        <table className="impact__table">
          <caption>Baskets that change</caption>
          <thead>
            <tr><th>Basket</th><th className="num">With</th><th className="num">Without</th><th className="num">Baskets</th><th className="num">Revenue</th></tr>
          </thead>
          <tbody>
            {baskets.map((b) => (
              <tr key={b.id}>
                <td><Link to={`/baskets/${encodeURIComponent(b.id)}`}>{b.name}</Link></td>
                <td className="num">{fmtInt(b.with)}</td>
                <td className="num">{fmtInt(b.without)}</td>
                <td className="num"><strong>{fmtInt(b.baskets)}</strong></td>
                <td className="num">{b.revenue == null ? '–' : fmtMoney(b.revenue, impact.currency)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {parts.length > 0 && (
        <table className="impact__table">
          <caption>Parts behind it</caption>
          <thead>
            <tr><th>Part</th><th className="num">Plan needs</th><th className="num">On shelf</th><th className="num">On the road</th><th className="num">In question</th></tr>
          </thead>
          <tbody>
            {parts.map((p) => (
              <tr key={p.item}>
                <td><Link to={`/lots?item=${encodeURIComponent(p.item)}`}>{p.itemName}</Link></td>
                <td className="num">{fmtInt(p.needed)}</td>
                <td className="num">{fmtInt(p.onShelf)}</td>
                <td className="num">{fmtInt(p.onRoad)}</td>
                <td className="num"><strong>{fmtInt(p.units)}</strong></td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {impact.stock && <StockTable stock={impact.stock} />}

      {trucks.length > 0 && (
        <table className="impact__table">
          <caption>Trucks on the road</caption>
          <thead>
            <tr><th>Supplier</th><th>Promised</th><th>Brings</th><th className="num">Chance of late</th></tr>
          </thead>
          <tbody>
            {trucks.map((t, i) => (
              <tr key={`${t.shipmentId}-${t.item}-${i}`}>
                <td><Link to={`/suppliers/${encodeURIComponent(t.supplierId)}`}>{t.supplierName}</Link></td>
                <td>{fmtDay(t.committedDeliveryDate)}</td>
                <td>{t.itemName} × {fmtInt(t.quantity)}</td>
                <td className="num">{t.pastDue ? 'past due' : t.lateChancePct == null ? '–' : `${t.lateChancePct}%`}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      <p className="impact__how"><strong>How it is counted.</strong> {impact.how}</p>
    </div>
  )
}
