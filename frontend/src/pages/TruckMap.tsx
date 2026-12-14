// The trucks on the road, big (GET /shipments/map): the map, the trucks to watch first
// beside it and the card of the one chosen. ?truck=<id> chooses one, so a link can.

import { useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useShipmentMap } from '../api/hooks'
import type { MapTruck, TruckMap } from '../api/types'
import { LayerToggles, START_LAYERS, TONE_LABEL, TruckMapView, truckTone, type Layers } from '../components/TruckMap'
import { ErrorState, Loading, PageHeader, Stat } from '../components/ui'
import { fmtDay, fmtInt, fmtMoment, plural } from '../lib/format'
import { screenPath } from '../lib/routes'
import type { Screen } from '../api/types'
import './TruckMap.css'

const ORDER = { late: 0, risk: 1, ok: 2 }

/** Late first, then likely late, then the rest; within each the one due first */
export const watchOrder = (trucks: MapTruck[]) =>
  [...trucks].sort((a, b) =>
    ORDER[truckTone(a)] - ORDER[truckTone(b)] || (a.expectedArrival ?? '').localeCompare(b.expectedArrival ?? ''))

export function TruckMapPage() {
  const map = useShipmentMap()
  const [params, setParams] = useSearchParams()
  const chosen = params.get('truck')
  const [layers, setLayers] = useState<Layers>(START_LAYERS)

  if (map.isPending) return <div className="page"><Loading what="Finding the trucks" /></div>
  if (map.isError) return <div className="page"><PageHeader code="MAP" title="Trucks on the road" /><ErrorState error={map.error} /></div>

  const { data: m, sample } = map.data
  // The page stays where it is scrolled: only the address remembers the truck
  const choose = (id: string | null) => setParams(id ? { truck: id } : {}, { replace: true, preventScrollReset: true })
  const truck = chosen ? m.trucks.find((t) => t.id === chosen) ?? null : null

  return (
    <div className="page map-page">
      <PageHeader code="MAP" title="Trucks on the road" sample={sample}>
        Where every truck to the warehouse is now by the forecast, and which ones the plan waits for.
        Click a truck for what it carries and what is lost if it is late.
      </PageHeader>

      <section className="stat-strip">
        <Stat label="On the road" value={fmtInt(m.counts.onTheRoad)} sub={`from ${plural(m.suppliers.length, 'place')}`} status="ok" />
        <Stat label="Past due" value={fmtInt(m.counts.pastDue)} sub="past the committed date" status={m.counts.pastDue ? 'warning' : 'ok'} />
        <Stat label="At risk" value={fmtInt(m.counts.atRisk)} sub="the plan waits for them" status={m.counts.atRisk ? 'watching' : 'ok'} />
      </section>

      <div className="map-page__body">
        <section className="panel map-page__map">
          <LayerToggles data={m} layers={layers} onChange={setLayers} />
          <TruckMapView data={m} layers={layers} selected={chosen} onSelect={(id) => choose(id === chosen ? null : id)} popup={(t) => <TruckBrief truck={t} />} />
          {m.map?.state === 'no-key' && (
            <p className="map-page__nokey muted">The server has no key of Google Maps, so this is a plain chart of the coordinates.</p>
          )}
          <MapNotes map={m} />
        </section>

        <aside className="panel map-page__side" aria-label="Trucks">
          {truck ? (
            <TruckCard truck={truck} onClose={() => choose(null)} />
          ) : (
            <>
          <div className="section-title"><h2>Watch first</h2><span className="hint">Late first</span></div>
              <ul className="map-list">
                {watchOrder(m.trucks.filter((t) => layers[truckTone(t)])).map((t) => (
                  <li key={t.id}>
                    <button type="button" aria-pressed={t.id === chosen}
                      className={`map-list__item map-list__item--${truckTone(t)}${t.id === chosen ? ' is-on' : ''}`}
                      onClick={() => choose(t.id === chosen ? null : t.id)}>
                      <span className="map-list__dot" aria-hidden />
                      <span className="map-list__who">
                        <strong>{t.supplierName}</strong>
                        <span className="muted">{t.origin?.city ?? 'No place'} · due {fmtDay(t.committedDeliveryDate)}</span>
                      </span>
                      <span className="map-list__tone">{TONE_LABEL[truckTone(t)]}</span>
                    </button>
                  </li>
                ))}
              </ul>
            </>
          )}
        </aside>
      </div>
    </div>
  )
}

/** The popup beside a truck on the map: who, where to, when; the rest is beside the map */
function TruckBrief({ truck: t }: { truck: MapTruck }) {
  const tone = truckTone(t)
  return (
    <div className="truck-brief">
      <span className={`truck-card__tone truck-card__tone--${tone}`}>{TONE_LABEL[tone]}</span>
      <strong className="truck-brief__who">{t.supplierName}</strong>
      <span className="muted">{t.origin?.city ?? 'No place'} → {t.destination?.city ?? 'warehouse'}</span>
      <span>
        Expected {fmtMoment(t.expectedArrival)}
        {t.expectedDelayHours != null && t.expectedDelayHours > 0 && <span className="truck-card__late"> +{fmtInt(Math.round(t.expectedDelayHours))} h</span>}
      </span>
    </div>
  )
}

/** Everything about the truck chosen, beside the map */
/** A road says its length and driving time; an arc is only as the crow flies */
function wayText(r: NonNullable<MapTruck['route']>) {
  const km = `${fmtInt(Math.round(r.distanceKm))} km`
  if (r.kind !== 'road') return `${km} as the crow flies`
  const h = r.durationHours
  return h == null ? `${km} by road` : `${km} by road · ${h < 1 ? '< 1' : fmtInt(Math.round(h))} h driving`
}

function TruckCard({ truck: t, onClose }: { truck: MapTruck; onClose: () => void }) {
  const tone = truckTone(t)
  return (
    <div className={`truck-card truck-card--${tone}`}>
      <div className="truck-card__head">
        <div>
          <span className={`truck-card__tone truck-card__tone--${tone}`}>{TONE_LABEL[tone]}{t.lateChancePct != null && ` · ${t.lateChancePct}% chance late`}</span>
          <h2>{t.supplierName}</h2>
          <span className="muted">{t.origin?.city ?? 'No place'} → {t.destination?.city ?? 'warehouse'}{t.carrier && ` · ${t.carrier}`}</span>
        </div>
        <button type="button" className="truck-card__close" aria-label="Back to the list" onClick={onClose}>×</button>
      </div>

      {t.risk && <p className="truck-card__risk">{t.risk}</p>}

      <dl className="truck-card__facts">
        <dt>Left</dt><dd>{fmtMoment(t.departedAt)}</dd>
        <dt>Planned</dt><dd>{fmtMoment(t.plannedArrival)}</dd>
        <dt>Expected</dt>
        <dd>
          {fmtMoment(t.expectedArrival)}
          {t.expectedDelayHours != null && t.expectedDelayHours > 0 && <span className="truck-card__late"> +{fmtInt(Math.round(t.expectedDelayHours))} h</span>}
        </dd>
        <dt>Due</dt><dd>{fmtDay(t.committedDeliveryDate)}</dd>
        {t.route && <><dt>Way</dt><dd>{wayText(t.route)}</dd></>}
      </dl>

      <h3>Carries</h3>
      <ul className="truck-card__cargo">
        {t.cargo.map((c) => <li key={c.item}><span>{c.itemName}</span><span className="num">{fmtInt(c.quantity)}</span></li>)}
      </ul>

      <div className="truck-card__lost">
        <span className="muted">If it is not here in time</span>
        <strong>{t.notHere.display}</strong>
        <span className="muted">{t.notHere.summary}</span>
      </div>

      <Link className="btn" to={screenPath(t.target as Screen, t.params)}>Open the truck →</Link>
    </div>
  )
}

/** What on the map is data and what is drawn */
function MapNotes({ map: m }: { map: TruckMap }) {
  const n = m.notes
  return (
    <details className="map-notes">
      <summary>What is drawn</summary>
      <ul>
        <li>{n.coordinates}</li>
        <li>{m.map?.routesNote ?? n.route}</li>
        <li>{n.position}</li>
        <li>{n.forecast}</li>
        <li>{n.price}</li>
        {m.counts.withoutPlace > 0 && <li>{plural(m.counts.withoutPlace, 'truck')} without a place: in the list, not on the map.</li>}
        <li>Positions for {fmtMoment(m.at)}.{m.map?.attribution && ` ${m.map.attribution}`}</li>
      </ul>
    </details>
  )
}
