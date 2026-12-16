// The trucks on the road, big (GET /shipments/map): the map, the trucks to watch first
// beside it and the card of the one chosen. ?truck=<id> chooses one, so a link can.

import { useCallback, useEffect, useMemo, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useHumidityGrid, useShipmentMap } from '../api/hooks'
import type { HumidityGrid, MapTruck, TruckMap } from '../api/types'
import { HUMIDITY_BANDS, HUMIDITY_FLOOR, humidityGradient } from '../lib/humidityRaster'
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
  // A moment ahead, as the server takes it; null is now
  const [at, setAt] = useState<string | null>(null)
  const map = useShipmentMap(at)
  // A moment the server refused: the map goes back to now and the slider says why
  const [refused, setRefused] = useState<string | null>(null)
  const refusedNow = at && map.isError ? (map.error instanceof Error ? map.error.message : String(map.error)) : null
  useEffect(() => {
    if (!refusedNow) return
    setRefused(refusedNow)
    setAt(null)
  }, [refusedNow])
  const ask = useCallback((next: string | null) => { setRefused(null); setAt(next) }, [])
  const [params, setParams] = useSearchParams()
  const chosen = params.get('truck')
  const [layers, setLayers] = useState<Layers>(START_LAYERS)
  // The humidity of the same moment as the trucks, only while its layer is on
  const grid = useHumidityGrid(at, layers.humidity)
  const answer = map.data?.data
  // Another day of the desk has another range of moments: back to now
  const today = answer?.today
  useEffect(() => setAt(null), [today])

  if (map.isError && !at) return <div className="page"><PageHeader code="MAP" title="Trucks on the road" /><ErrorState error={map.error} /></div>
  if (!map.data) return <div className="page"><Loading what="Finding the trucks" /></div>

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
          <MomentSlider map={m} at={at} onChange={ask} busy={map.isFetching && map.isPlaceholderData} refused={refused} />
          <LayerToggles data={m} layers={layers} onChange={setLayers} />
          <TruckMapView data={m} layers={layers} humidity={grid.data?.data} selected={chosen} onSelect={(id) => choose(id === chosen ? null : id)} popup={(t) => <TruckBrief truck={t} />} />
          {layers.humidity && (
            grid.isError ? <p className="map-humidity map-humidity--off muted" role="alert">No humidity for this moment: {grid.error.message}</p>
              : grid.data ? <HumidityLegend grid={grid.data.data} />
              : <p className="map-humidity muted">Reading the humidity…</p>
          )}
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
                      <span className="map-list__tone">
                        {TONE_LABEL[truckTone(t)]}
                        {m.forecast && <ByThen truck={t} />}
                      </span>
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

const STEP = 6 * 3600_000

/** The moments a map can be asked for: now, then every 6 hours of the clock to the end of the horizon */
function momentsOf(asOf: string, horizon: string): (string | null)[] {
  const now = new Date(asOf).getTime()
  const end = new Date(`${horizon}T23:59:59Z`).getTime()
  const first = new Date(now)
  first.setMinutes(0, 0, 0)
  first.setHours(Math.floor(first.getHours() / 6) * 6 + 6)
  const out: (string | null)[] = [null]
  for (let t = first.getTime(); t <= end; t += STEP) out.push(new Date(t).toISOString().replace('.000Z', 'Z'))
  return out
}

/** Now to the end of the horizon: ahead of now the map is a forecast and says so */
function MomentSlider({ map: m, at, onChange, busy, refused }: {
  map: TruckMap
  at: string | null
  onChange: (at: string | null) => void
  busy: boolean
  /** Why the server did not give the last moment asked for */
  refused: string | null
}) {
  const asOf = m.asOf ?? m.at
  const moments = useMemo(() => momentsOf(asOf, m.horizon), [asOf, m.horizon])
  const index = Math.max(0, moments.indexOf(at))
  // The slider moves at once; the server is asked when it rests
  const [draft, setDraft] = useState(index)
  useEffect(() => setDraft(index), [index])
  useEffect(() => {
    if (draft === index) return
    const wait = setTimeout(() => onChange(moments[draft] ?? null), 250)
    return () => clearTimeout(wait)
  }, [draft, index, moments, onChange])
  const shown = moments[draft]
  const forecast = !!m.forecast && !!at
  return (
    <div className={`map-moment${forecast ? ' is-forecast' : ''}`}>
      <div className="map-moment__head">
        <span className="map-moment__when">
          {shown ? fmtMoment(shown) : 'Now'}
          {shown && <span className="map-moment__tag">Forecast</span>}
          {busy && <span className="muted"> · counting…</span>}
        </span>
        {at && <button type="button" className="btn btn-small" onClick={() => onChange(null)}>Back to now</button>}
      </div>
      <input type="range" className="map-moment__range" aria-label="Moment of the map"
        aria-valuetext={shown ? fmtMoment(shown) : 'Now'}
        min={0} max={moments.length - 1} step={1} value={draft}
        onChange={(e) => setDraft(Number(e.target.value))} />
      <div className="map-moment__ends muted"><span>Now</span><span>{fmtDay(m.horizon)}</span></div>
      {forecast && m.moment && <p className="map-moment__summary">{m.moment.summary}</p>}
      {forecast && m.notes.moment && <p className="map-moment__note muted">{m.notes.moment}</p>}
      {refused && <p className="map-moment__refused" role="alert">The server did not give that moment: {refused}</p>}
    </div>
  )
}

/** Where a truck is by then, when the map is a forecast */
function ByThen({ truck: t }: { truck: MapTruck }) {
  if (t.departed === false) return <span className="map-list__then">Not left yet</span>
  if (t.arrived?.expected) return <span className="map-list__then is-here">At the dock</span>
  if (t.arrived?.planned) return <span className="map-list__then is-late">Due, still on the road</span>
  return null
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

      {t.slack && (
        <p className={`truck-card__slack${t.slackDays != null && t.slackDays <= 3 ? ' is-tight' : ''}`}>
          {t.slackDays != null && <strong className="num">{plural(t.slackDays, 'day')} to spare</strong>}
          <span>{t.slack}</span>
        </p>
      )}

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

/** What the blue over the map means, and when there is none, why */
function HumidityLegend({ grid: g }: { grid: HumidityGrid }) {
  if (g.state !== 'ready' || !g.features.length) {
    return <p className="map-humidity map-humidity--off muted">{g.notes.state}</p>
  }
  const s = g.summary
  const at = (p: number) => `${((p - HUMIDITY_FLOOR) / (100 - HUMIDITY_FLOOR)) * 100}%`
  return (
    <div className="map-humidity" aria-label="Humidity legend">
      <div className="map-humidity__scale">
        <span className="muted">Humidity {g.forecast ? 'forecast' : 'now'}</span>
        <span className="map-humidity__bar" style={{ background: humidityGradient() }}>
          {g.threshold > HUMIDITY_FLOOR && <i style={{ left: at(g.threshold) }} title={`Alert threshold ${g.threshold}%`} />}
        </span>
        <span className="map-humidity__ends muted">
          <span>{HUMIDITY_FLOOR}%</span>
          {/* Every level its edge; the threshold of the alert stands out */}
          {[...new Set([...HUMIDITY_BANDS.slice(1), g.threshold])].filter((p) => p > HUMIDITY_FLOOR && p < 100).map((p) => (
            <span key={p} className={`map-humidity__mark${p === g.threshold ? ' is-threshold' : ''}`} style={{ left: at(p) }}>{p}%</span>
          ))}
          <span>100%</span>
        </span>
      </div>
      <p className="muted">
        {s.above} of {s.points} points above {g.threshold}%
        {s.minPct != null && s.maxPct != null && `, ${Math.round(s.minPct)}–${Math.round(s.maxPct)}%`}.
        {' '}Weather around the ways of the trucks, not the alert of the warehouse. Past the points of the grid the levels fade out freehand: drawn, not measured. {g.attribution}
      </p>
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
