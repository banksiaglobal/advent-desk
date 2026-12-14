// The stops of the tour "Monday, 7:45": the five decisions Sam makes before the
// huddle, each on its real screen with the record that is most urgent right now.
// Nothing here is fixed: the supplier, the truck, the item, the basket and the
// issue are chosen from the answers of the API, the same ones the screens show,
// and the captions are written from their numbers.

import type {
  BasketDetail, BasketList, Humidity, InboundShipmentList, Issue, IssueList, ItemList, NextLot, SupplierList, Today,
} from '../api/types'
import { fmtDay, fmtInt, fmtPct, plural } from '../lib/format'

export interface Stop {
  /** The decision this stop belongs to, 1 to 5 */
  step: number
  /** The decision, as Sam would ask it */
  title: string
  /** The screen, with the record already chosen */
  route: string
  /** What matters: a CSS selector on that screen. The ring goes around all it finds */
  target: string
  /** What has to be on the screen before the stop begins, when it is not the target */
  ready?: string
  /** A button of the screen the tour presses for Sam, and the state it has to end in */
  press?: { button: string; pressed: boolean }
  /** One or two plain sentences: what Sam decides here */
  text: string
  /** What is behind it, in one quiet line */
  behind: string
  /** How long the stop stays when the tour plays by itself */
  ms: number
}

/** What the tour reads. Any of it may be missing: its stop then shows the screen as it is. */
export interface TourData {
  today?: Today
  suppliers?: SupplierList
  inbound?: InboundShipmentList
  items?: ItemList
  nextLot?: NextLot
  humidity?: Humidity
  storm?: Humidity
  stormToday?: Today
  baskets?: BasketList
  basket?: BasketDetail
  issues?: IssueList
}

export const STEPS = 5

type Supplier = SupplierList['suppliers'][number]
type Shipment = InboundShipmentList['shipments'][number]
type Basket = BasketList['baskets'][number]

const todo = (today: Today | undefined, target: string) => today?.todos.find((t) => t.target === target)

/** "a", "a and b", "a, b and c" */
function list(parts: (string | false | 0 | null | undefined)[]) {
  const said = parts.filter((p): p is string => !!p)
  return said.length < 2 ? said.join('') : `${said.slice(0, -1).join(', ')} and ${said[said.length - 1]}`
}

/** The supplier to call: the one the to-do list names, else the worst week */
export function urgentSupplier(today?: Today, suppliers?: SupplierList): Supplier | undefined {
  const all = suppliers?.suppliers ?? []
  const named = todo(today, 'suppliers')?.params?.supplier
  return (
    all.find((s) => s.id === named) ??
    [...all].filter((s) => s.weekDeliveries > 0).sort((a, b) => a.weekOnTimePct - b.weekOnTimePct)[0] ??
    all[0]
  )
}

/**
 * The truck of a supplier to ask about: the one on the road with the highest chance
 * of arriving late by the model, else one that is past due already.
 */
export function riskiestTruck(inbound: InboundShipmentList | undefined, supplier: string | undefined): Shipment | undefined {
  const trucks = (inbound?.shipments ?? []).filter((s) => s.supplierId === supplier)
  const scored = trucks.filter((s) => !s.pastDue && s.lateChancePct != null)
  return scored.sort((a, b) => (b.lateChancePct ?? 0) - (a.lateChancePct ?? 0))[0] ?? trucks.find((s) => s.pastDue)
}

/** The item to pack: the one the to-do list names, else the first of the warehouse */
export function urgentItem(today?: Today, items?: ItemList): string | undefined {
  const all = items?.items ?? []
  const named = todo(today, 'lots')?.params?.item
  return (all.find((i) => i.id === named) ?? all[0])?.id ?? named
}

/** The basket at risk: the one the to-do list names, else the one that is most short */
export function urgentBasket(today?: Today, baskets?: BasketList): Basket | undefined {
  const all = baskets?.baskets ?? []
  const named = todo(today, 'baskets')?.params?.basket
  return (
    all.find((b) => b.id === named) ??
    [...all].filter((b) => b.status === 'short').sort((a, b) => b.short - a.short)[0] ??
    all.find((b) => b.status === 'trucks') ??
    all[0]
  )
}

const SEVERITY_RANK: Record<Issue['severity'], number> = { high: 0, medium: 1, low: 2 }

/** The open issue to read first: the most severe one that SCO has advice for */
export function urgentIssue(issues?: IssueList): Issue | undefined {
  // The sort is stable: the order of the API (newest first) stays within a severity
  const open = (issues?.issues ?? [])
    .filter((i) => i.status === 'open')
    .sort((a, b) => SEVERITY_RANK[a.severity] - SEVERITY_RANK[b.severity])
  return open.find((i) => i.recommendation) ?? open[0]
}

const attr = (name: string, value: string) => `[${name}="${CSS.escape(value)}"]`

export function buildStops(d: TourData): Stop[] {
  const stops: Stop[] = []

  // 1. Whom to call
  const supplier = urgentSupplier(d.today, d.suppliers)
  const week = d.suppliers?.week
  const supplierKpi = d.suppliers?.kpi?.name
  stops.push({
    step: 1,
    title: 'Whom to call',
    route: supplier ? `/suppliers/${encodeURIComponent(supplier.id)}` : '/suppliers',
    target: supplier ? '.verdict' : '.sup-table',
    text: !supplier
      ? 'Every supplier with its share of deliveries on time. The lowest one gets the first call.'
      : supplier.weekDeliveries > 0
        ? `${supplier.name} delivered ${fmtInt(supplier.weekOnTime)} of ${fmtInt(supplier.weekDeliveries)} on time ${week?.name ?? 'this week'}. That is the first call of the morning.`
        : `${supplier.name} is on time with ${fmtPct(supplier.onTimePct)} of its deliveries. That is the first call of the morning.`,
    behind: supplierKpi
      ? `SCO Business KPI ${supplierKpi}, on a cube over the SCO data model`
      : 'The deliveries of the SCO data model',
    ms: 8000,
  })
  const truck = riskiestTruck(d.inbound, supplier?.id)
  if (supplier && truck) {
    const trucks = (d.inbound?.shipments ?? []).filter((s) => s.supplierId === supplier.id).length
    const model = d.inbound?.model
    stops.push({
      step: 1,
      title: 'Whom to call, and about which truck',
      route: `/suppliers/${encodeURIComponent(supplier.id)}`,
      target: attr('data-shipment', truck.id),
      text:
        `Of its ${plural(trucks, 'truck')} on the road, the one promised for ${fmtDay(truck.committedDeliveryDate)} ` +
        (truck.pastDue || truck.lateChancePct == null
          ? 'is past due already. Sam asks about that one first.'
          : `is ${truck.lateChancePct}% likely to arrive late. Sam asks about that one by name.`),
      behind: model
        ? `${model.integratedML ? 'IntegratedML model' : 'Model'} ${model.name}: every shipment gets its chance within seconds of being shipped`
        : 'The committed dates of the SCO data model',
      ms: 9000,
    })
  }

  // 2. Which lot to pack first
  const item = urgentItem(d.today, d.items)
  const next = d.nextLot
  const skipped = next && list([
    next.skipped.expired > 0 && `${fmtInt(next.skipped.expired)} expired`,
    next.skipped.tooCloseToShip > 0 && `${fmtInt(next.skipped.tooCloseToShip)} too close to their date to reach a store`,
    next.skipped.empty > 0 && `${fmtInt(next.skipped.empty)} empty`,
  ])
  stops.push({
    step: 2,
    title: 'Which lot to pack first',
    route: item ? `/lots?item=${encodeURIComponent(item)}` : '/lots',
    target: '.next-lot',
    text: !next
      ? 'The lot to pack next, and the lots the rule skipped on the way to it.'
      : !next.lot
        ? `No lot of ${next.itemName} can reach a store in time${skipped ? `: ${skipped}` : ''}. Nothing of it goes into a box today.`
        : `Pack ${next.lot.lotCode} of ${next.itemName} first. ${skipped ? `Skipped on the way: ${skipped}.` : 'It is the oldest lot on the shelf and has time to reach a store.'}`,
    behind: 'The next-lot rule over the lots of the SCO data model, contest task 2',
    ms: 11000,
  })

  // 3. Which days are too damp for the dock
  const forecast = d.humidity
  const damp = forecast?.forecast.filter((day) => day.above) ?? []
  stops.push({
    step: 3,
    title: 'Which days are too damp for the dock',
    route: '/humidity',
    target: '.fc-alert, .fc-week',
    press: { button: '.fc-play button', pressed: false },
    text: !forecast || forecast.forecast.length === 0
      ? 'The week ahead at the loading dock, against the line Sam drew for damp air.'
      : damp.length
        ? `${plural(damp.length, 'day')} of the next ${forecast.forecast.length} ${damp.length === 1 ? 'is' : 'are'} too damp for the dock: ${list(damp.map((day) => day.label))}. Soft goods stay off it then.`
        : `No day of the next ${forecast.forecast.length} is above ${forecast.threshold}% at the dock. Nothing to move this week.`,
    behind: `Open-Meteo forecast, read every hour by the SCO production. The line is the SCO Business KPI ${forecast?.kpi?.name ?? 'WarehouseHumidityHigh'}`,
    ms: 7000,
  })
  // A desk that is switched to the storm scenario shows the storm week already
  if (forecast && forecast.scenario !== 'storm' && d.storm) {
    const stormDamp = d.storm.forecast.filter((day) => day.above).length
    const dock = todo(d.stormToday, 'humidity')
    const play = { button: '.fc-play button', pressed: true }
    stops.push({
      step: 3,
      title: 'And when a damp week comes',
      route: '/humidity',
      target: '.fc-alert, .fc-week',
      ready: '.fc-would__list',
      press: play,
      text:
        `The storm week, played: ${plural(stormDamp, 'damp day')}${d.storm.peak?.humidityPct != null ? `, ${d.storm.peak.humidityPct}% at the peak` : ''}. ` +
        'A preview only: nothing is stored and SCO raises no issue.',
      behind: 'The damp week of the own dataset, asked for with ?scenario=storm',
      ms: 7000,
    })
    stops.push({
      step: 3,
      title: 'What the desk would do then',
      route: '/humidity',
      target: '.fc-would',
      ready: '.fc-would__list',
      press: play,
      text:
        (dock ? `It would put “${dock.title}” on the to-do list, turn the coupon red` : 'It would turn the coupon of the dock') +
        `${stormDamp > 0 ? `, and SCO would raise an issue for ${stormDamp === 1 ? 'the damp day' : 'each damp day'}` : ''}.`,
      behind: 'GET /today?scenario=storm: the code of the real morning, asked about the played week',
      ms: 9000,
    })
  }

  // 4. Which baskets cannot be built by Christmas Eve
  const board = d.baskets
  const by = board ? fmtDay(board.horizon) : 'Christmas Eve'
  stops.push({
    step: 4,
    title: 'Which baskets cannot be built in time',
    route: '/baskets',
    target: '.stat-strip',
    text: !board
      ? 'Every basket of the demand plan: covered by the shelf, waiting for trucks, or short even then.'
      : board.summary.short > 0
        ? `${fmtInt(board.summary.short)} of ${plural(board.summary.total, 'basket')} cannot be built by ${by} even if every truck arrives.${board.summary.dependOnTrucks > 0 ? ` ${fmtInt(board.summary.dependOnTrucks)} more wait for trucks.` : ''}`
        : `Every basket can be built by ${by}. ${fmtInt(board.summary.dependOnTrucks)} of ${fmtInt(board.summary.total)} wait for trucks.`,
    behind: 'The demand plan against the recipes, the shelves and the trucks on the road, all in the SCO data model',
    ms: 7000,
  })
  const basket = urgentBasket(d.today, board)
  if (basket) {
    const detail = d.basket?.id === basket.id ? d.basket : undefined
    const trucks = detail?.trucks ?? []
    const late = trucks.filter((t) => t.pastDue || (t.lateChancePct ?? 0) >= 50).length
    const waits = basket.limitingItemName
      ? ` It waits for ${basket.limitingItemName}${detail ? `: ${plural(trucks.length, 'truck')} on the road${late ? `, ${fmtInt(late)} past due or likely late` : ''}` : ''}.`
      : ''
    stops.push({
      step: 4,
      title: 'And what they wait for',
      route: `/baskets/${encodeURIComponent(basket.id)}`,
      target: detail && basket.limitingItemName ? '.bsk-trucks' : '.bsk-verdict',
      text:
        (basket.status === 'short'
          ? `${basket.name} is ${fmtInt(basket.short)} short by ${by}.`
          : basket.status === 'trucks'
            ? `${basket.name} can be built by ${by} only if the trucks arrive.`
            : `${basket.name} is covered by the shelf.`) + waits,
      behind: 'Each truck has its chance from the IntegratedML model. A short basket is an SCO issue, raised from the KPI BasketsShort',
      ms: 9000,
    })
  }

  // 5. The open issues
  const issue = urgentIssue(d.issues)
  const open = d.issues?.issues.filter((i) => i.status === 'open').length ?? 0
  const card = issue ? attr('id', `issue-${issue.id}`) : '.iss-list'
  stops.push({
    step: 5,
    title: 'What is still open',
    route: '/issues?sort=severity',
    target: card,
    press: issue && { button: `${card} .similar__toggle`, pressed: false },
    text: !issue
      ? 'No issue is open in Supply Chain Orchestrator. Time for a cookie.'
      : `${plural(open, 'issue')} ${open === 1 ? 'is' : 'are'} open, the most severe first. ` +
        (issue.kpi
          ? `SCO raised this one by itself${issue.recommendation ? ' and wrote what to do about it.' : ', and it stays until Sam closes it.'}`
          : `Sam logged this one${issue.recommendation ? ', and SCO wrote what to do about it.' : ', and it stays until he closes it.'}`),
    behind: `SCO Issue Management${issue?.kpi ? `, raised from the Business KPI ${issue.kpi}` : ''}. The advice is written by a process of the SCO production`,
    ms: 8000,
  })
  if (issue) {
    stops.push({
      step: 5,
      title: 'Seen this before?',
      route: '/issues?sort=severity',
      target: `${card} .similar`,
      ready: `${card} .similar__list, ${card} .similar__none, ${card} .similar .state--error`,
      press: { button: `${card} .similar__toggle`, pressed: true },
      text: 'One press brings the past cases most like this issue, each with what worked then.',
      behind: 'IRIS Vector Search over the casebook of the own dataset and the issues closed with a comment',
      ms: 10000,
    })
  }

  return stops
}
