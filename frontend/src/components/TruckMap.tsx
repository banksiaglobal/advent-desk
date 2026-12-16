// The trucks on the road on a map (GET /shipments/map): the warehouse, the suppliers they
// left from, their ways and where each one is by the forecast. With the key of Google Maps
// handed by the server (map.browserKey) it is a Google map; without it, or when Google
// refuses the key, a plain chart of the same coordinates. A road of the Routes API
// (route.source google-routes) is drawn on the Google map only, as its terms say.

import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { useShipmentMap } from '../api/hooks'
import type { HumidityGrid, MapPlace, MapTruck, TruckMap } from '../api/types'
import { HUMIDITY_LINE, humidityRaster, type Raster } from '../lib/humidityRaster'
import { plural } from '../lib/format'
import { ErrorState, Loading } from './ui'
import { loadGoogleMaps, NIGHT_STYLE, onMapsAuthFailure } from '../lib/googleMaps'
import './TruckMap.css'

export type Tone = 'late' | 'risk' | 'ok'

/** Past due or past its forecast is late; a model chance over the line is at risk */
export const truckTone = (t: MapTruck): Tone => (t.pastDue || t.overdue ? 'late' : t.likelyLate ? 'risk' : 'ok')

export const TONE_LABEL: Record<Tone, string> = { late: 'Past due', risk: 'Likely late', ok: 'On time' }

/** What can be switched on and off on the big map: trucks by state, plan against forecast, suppliers, humidity */
export type Layer = Tone | 'plan' | 'suppliers' | 'humidity'
export type Layers = Record<Layer, boolean>
export const START_LAYERS: Layers = { late: true, risk: true, ok: true, plan: false, suppliers: true, humidity: true }

const COLOR: Record<Tone, string> = { late: '#ff4d5e', risk: '#ffc861', ok: '#7fe0b5' }

type Point = [number, number]

type MapSupplier = TruckMap['suppliers'][number]
const placeKey = (s: MapSupplier) => `${s.supplierId}@${s.locationId}`

/** A road of Google Maps Platform may be drawn on a Google map only */
const isRoad = (t: MapTruck) => t.route?.source === 'google-routes'

/** The way of a truck on the plain chart: the arc only, a road is not drawn there */
const arcOf = (t: MapTruck): Point[] => (t.route && !isRoad(t) ? (t.route.points as Point[]) : [])

/** The whole road of each place the trucks left from, decoded once per answer */
function roadsOf(data: TruckMap): Map<string, google.maps.LatLng[]> {
  const roads = new Map<string, google.maps.LatLng[]>()
  for (const s of data.suppliers) {
    const line = s.route?.source === 'google-routes' ? s.route.encodedPolyline : null
    if (line) roads.set(placeKey(s), google.maps.geometry.encoding.decodePath(line))
  }
  return roads
}

/** On a forecast, a truck at the dock by then is drawn as a count on the warehouse, not as a dot on it */
const atDock = (data: TruckMap, t: MapTruck) => !!data.forecast && !!t.arrived?.expected
const dockText = (n: number) => `${plural(n, 'truck')} at the dock`

const whereNow = (t: MapTruck) => (t.position?.expected ?? t.position?.planned ?? null) as Point | null

/** Where it should be by its plan, when that is not where the forecast puts it */
function planGap(t: MapTruck): [Point, Point] | null {
  const planned = t.position?.planned as Point | null | undefined
  const expected = t.position?.expected as Point | null | undefined
  if (!planned || !expected || (planned[0] === expected[0] && planned[1] === expected[1])) return null
  return [planned, expected]
}

type Select = (id: string | null) => void
type Anchor = (at: Point | null) => void

export function TruckMapView({ data, selected, onSelect, compact = false, popup, layers = START_LAYERS, humidity }: {
  data: TruckMap
  layers?: Layers
  /** The humidity forecast at the same moment, drawn under everything while its layer is on */
  humidity?: HumidityGrid | null
  selected?: string | null
  /** A truck clicked, or null when the popup is closed */
  onSelect?: Select
  /** A preview: no controls, nothing to click on the map itself */
  compact?: boolean
  /** What the popup beside the chosen truck shows */
  popup?: (truck: MapTruck) => ReactNode
}) {
  // Where the chosen truck or supplier is, in pixels of the map, for the popup beside it
  const [anchor, setAnchor] = useState<Point | null>(null)
  const truck = selected ? data.trucks.find((t) => t.id === selected) ?? null : null
  const shownTruck = truck && layers[truckTone(truck)] ? truck : null
  // A supplier is chosen on the map only, not in the address
  const [supplierKey, setSupplierKey] = useState<string | null>(null)
  const supplier = supplierKey && layers.suppliers ? data.suppliers.find((s) => placeKey(s) === supplierKey) ?? null : null
  useEffect(() => { if (selected) setSupplierKey(null) }, [selected])
  const select: Select = (id) => { setSupplierKey(null); onSelect?.(id) }
  const pickSupplier = (k: string) => { if (selected) onSelect?.(null); setSupplierKey((was) => (was === k ? null : k)) }
  const focus = useMemo<Point | null>(
    () => (supplier ? [supplier.lat, supplier.lon] : shownTruck ? whereNow(shownTruck) : null),
    [supplier, shownTruck])
  const key = data.map?.state === 'ready' ? data.map.browserKey : null
  const [failed, setFailed] = useState(false)
  const onGoogle = !!key && !failed
  const raster = useMemo(() => (layers.humidity && humidity ? humidityRaster(humidity) : null), [layers.humidity, humidity])
  return (
    <div className="truck-map-wrap">
      {onGoogle
        ? <GoogleTruckMap data={data} layers={layers} raster={raster} mapsKey={key} selected={selected} focus={focus} onSelect={select} onSupplier={pickSupplier} onAnchor={setAnchor} compact={compact} onFail={() => setFailed(true)} />
        : <SchemeMap data={data} layers={layers} raster={raster} selected={selected} focus={focus} onSelect={select} onSupplier={pickSupplier} onAnchor={setAnchor} compact={compact} />}
      {focus && anchor && (supplier
        ? <MapPopup key={supplierKey} label="Supplier" at={anchor} onClose={() => setSupplierKey(null)}><SupplierBrief supplier={supplier} trucks={data.trucks} /></MapPopup>
        : shownTruck && popup && <MapPopup key={shownTruck.id} label="Truck" at={anchor} onClose={() => onSelect?.(null)}>{popup(shownTruck)}</MapPopup>)}
    </div>
  )
}

/** The popup beside a supplier: its trucks on the road by state */
function SupplierBrief({ supplier: s, trucks }: { supplier: MapSupplier; trucks: MapTruck[] }) {
  const own = trucks.filter((t) => t.supplierId === s.supplierId && t.origin?.locationId === s.locationId)
  return (
    <div className="supplier-brief">
      <span className="supplier-brief__kind">Supplier</span>
      <strong className="supplier-brief__who">{s.supplierName}</strong>
      <span className="muted">{s.city}, {s.region}</span>
      <span>{plural(s.trucks, 'truck')} on the road</span>
      <ul className="supplier-brief__tones">
        {(['late', 'risk', 'ok'] as Tone[]).map((tone) => {
          const n = own.filter((t) => truckTone(t) === tone).length
          return n > 0 && <li key={tone}><i className={`is-${tone}`} />{TONE_LABEL[tone]} <span className="num">{n}</span></li>
        })}
      </ul>
      <Link className="btn btn-small" to={`/suppliers/${encodeURIComponent(s.supplierId)}`}>Open the supplier →</Link>
    </div>
  )
}

const GAP = 16
const EDGE = 8

/** Beside the truck where the map has room, as the popup of a coupon; Esc closes it */
function MapPopup({ at, label, onClose, children }: { at: Point; label: string; onClose: () => void; children: ReactNode }) {
  const box = useRef<HTMLDivElement>(null)
  const [place, setPlace] = useState<{ left: number; top: number } | null>(null)
  const close = useRef(onClose)
  close.current = onClose

  useLayoutEffect(() => {
    const el = box.current
    const wrap = el?.parentElement
    if (!el || !wrap) return
    const [x, y] = at
    const W = wrap.clientWidth
    const H = wrap.clientHeight
    const w = el.offsetWidth
    const h = el.offsetHeight
    const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(v, hi))
    if (x + GAP + w <= W - EDGE) setPlace({ left: x + GAP, top: clamp(y - 28, EDGE, H - h - EDGE) })
    else if (x - GAP - w >= EDGE) setPlace({ left: x - GAP - w, top: clamp(y - 28, EDGE, H - h - EDGE) })
    // A narrow map: under the truck, across
    else setPlace({ left: clamp(x - w / 2, EDGE, W - w - EDGE), top: y + GAP })
  }, [at])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && close.current()
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [])

  return (
    <div ref={box} className="map-popup" role="dialog" aria-label={label}
      style={place ? { left: place.left, top: place.top } : { visibility: 'hidden', left: 0, top: 0 }}>
      <button type="button" className="map-popup__close" aria-label="Close" onClick={onClose}>×</button>
      {children}
    </div>
  )
}

/* ---------------- Google ---------------- */

function GoogleTruckMap({ data, layers, raster, mapsKey, selected, focus, onSelect, onSupplier, onAnchor, compact, onFail }: {
  data: TruckMap
  raster: Raster | null
  layers: Layers
  mapsKey: string
  selected?: string | null
  focus: Point | null
  onSelect?: Select
  onSupplier: (key: string) => void
  onAnchor: Anchor
  compact: boolean
  onFail: () => void
}) {
  const box = useRef<HTMLDivElement>(null)
  const [map, setMap] = useState<google.maps.Map | null>(null)
  const pick = useRef(onSelect)
  pick.current = onSelect
  const pickSupplier = useRef(onSupplier)
  pickSupplier.current = onSupplier
  // Pixels of the chosen truck, again whenever the map moves
  const overlay = useRef<google.maps.OverlayView | null>(null)
  const place = useRef(() => {})
  place.current = () => {
    const at = focus
    const px = at && overlay.current?.getProjection()?.fromLatLngToContainerPixel(new google.maps.LatLng(at[0], at[1]))
    onAnchor(px ? [px.x, px.y] : null)
  }

  useEffect(() => {
    let gone = false
    const stop = onMapsAuthFailure(onFail)
    loadGoogleMaps(mapsKey)
      .then(() => {
        if (gone || !box.current) return
        const m = new google.maps.Map(box.current, {
          styles: NIGHT_STYLE,
          backgroundColor: '#0a0f26',
          disableDefaultUI: true,
          zoomControl: !compact,
          gestureHandling: compact ? 'none' : 'cooperative',
          keyboardShortcuts: !compact,
          clickableIcons: false,
        })
        const o = new google.maps.OverlayView()
        o.onAdd = () => {}
        o.onRemove = () => {}
        o.draw = () => place.current()
        o.setMap(m)
        overlay.current = o
        m.addListener('bounds_changed', () => place.current())
        // A click on the map itself closes the popup
        if (!compact) m.addListener('click', () => pick.current?.(null))
        setMap(m)
      })
      .catch(onFail)
    return () => { gone = true; stop() }
  }, [mapsKey, compact])

  // The bounds only when the answer changes, so a click does not move the map
  useEffect(() => {
    if (!map) return
    const bounds = new google.maps.LatLngBounds()
    const add = (p: MapPlace | null) => p && bounds.extend({ lat: p.lat, lng: p.lon })
    add(data.warehouse)
    data.suppliers.forEach(add)
    // A phone has no width to spare around the country
    const narrow = (box.current?.clientWidth ?? 0) < 520
    if (!bounds.isEmpty()) map.fitBounds(bounds, compact || narrow ? 16 : 48)
  }, [map, data, compact])

  useEffect(() => {
    if (!map) return
    const drawn: { setMap(m: google.maps.Map | null): void }[] = []
    const bulbs: Bulb[] = []

    const roads = roadsOf(data)
    for (const t of data.trucks) {
      const tone = truckTone(t)
      if (!layers[tone] || atDock(data, t)) continue
      const on = t.id === selected
      // The whole road of its place; its 48 points when the place has none
      const road = isRoad(t) && t.origin ? roads.get(`${t.supplierId}@${t.origin.locationId}`) : undefined
      const way = road ?? ((t.route?.points ?? []) as Point[]).map(([lat, lng]) => ({ lat, lng }))
      if (way.length > 1) {
        drawn.push(new google.maps.Polyline({
          map, path: way, clickable: false,
          strokeColor: COLOR[tone], strokeOpacity: on ? 0.95 : selected ? 0.18 : 0.45, strokeWeight: on ? 4 : 2, zIndex: on ? 5 : 1,
        }))
      }
      const at = whereNow(t)
      if (at) {
        bulbs.push({
          key: t.id, at, kind: tone, on, title: `${t.supplierName}: ${TONE_LABEL[tone]}`,
          z: on ? 50 : tone === 'ok' ? 10 : 20, onClick: compact ? undefined : () => pick.current?.(t.id),
        })
      }
      const gap = layers.plan && planGap(t)
      if (gap) {
        const [[pl, pn], [el, en]] = gap
        // Hollow where the plan puts it, dashed to where the forecast does
        drawn.push(new google.maps.Marker({
          map, position: { lat: pl, lng: pn }, title: `${t.supplierName}: by its plan`, clickable: false, zIndex: 8,
          icon: { path: google.maps.SymbolPath.CIRCLE, scale: 5, fillOpacity: 0, strokeColor: COLOR[tone], strokeOpacity: 0.9, strokeWeight: 2 },
        }))
        drawn.push(new google.maps.Polyline({
          map, path: [{ lat: pl, lng: pn }, { lat: el, lng: en }], clickable: false, strokeOpacity: 0, zIndex: 4,
          icons: [{ icon: { path: 'M 0,-1 0,1', strokeColor: COLOR[tone], strokeOpacity: 0.9, scale: 2 }, offset: '0', repeat: '8px' }],
        }))
      }
    }
    if (layers.suppliers) {
      // No names on a phone: they lie on each other; a tap on the dot says it
      const named = !compact && (box.current?.clientWidth ?? 0) >= 520
      for (const s of data.suppliers) {
        bulbs.push({
          key: placeKey(s), at: [s.lat, s.lon], kind: 'supplier', z: 5,
          title: `${s.supplierName}, ${s.city}: ${s.trucks} on the road`,
          label: named ? `${s.city} · ${s.trucks}` : undefined,
          onClick: compact ? undefined : () => pickSupplier.current(placeKey(s)),
        })
      }
    }
    if (data.warehouse) {
      const w = data.warehouse
      const docked = data.trucks.filter((t) => layers[truckTone(t)] && atDock(data, t)).length
      bulbs.push({
        key: 'warehouse', at: [w.lat, w.lon], kind: 'warehouse', z: 100,
        title: `${w.name}, ${w.city}${docked ? `: ${dockText(docked)} by then` : ''}`,
        label: docked && !compact ? dockText(docked) : undefined,
      })
    }
    drawn.push(bulbLayer(map, bulbs))
    return () => drawn.forEach((d) => d.setMap(null))
  }, [map, data, layers, selected, compact])

  // Humidity under everything else, its own overlay: the trucks redraw without it
  useEffect(() => {
    if (!map || !raster) return
    const layer = new google.maps.GroundOverlay(raster.url,
      { north: raster.north, south: raster.south, west: raster.west, east: raster.east }, { clickable: false })
    layer.setMap(map)
    // The lines between the levels as lines of the map: thin at every zoom
    const lines = raster.lines.map((l) => new google.maps.Polyline({
      map, path: l.points.map(([lat, lng]) => ({ lat, lng })), clickable: false, zIndex: 0,
      strokeColor: HUMIDITY_LINE.color, strokeOpacity: HUMIDITY_LINE.opacity * l.opacity, strokeWeight: 1.25,
    }))
    return () => { layer.setMap(null); lines.forEach((l) => l.setMap(null)) }
  }, [map, raster])

  // The truck chosen in the list comes into view
  useEffect(() => {
    const at = focus
    if (map && at && !map.getBounds()?.contains({ lat: at[0], lng: at[1] })) map.panTo({ lat: at[0], lng: at[1] })
    place.current()
  }, [map, focus])

  return <div ref={box} className={`truck-map truck-map--google${compact ? ' truck-map--compact' : ''}`} role="region" aria-label="Map of the trucks on the road" />
}

/* ---------------- The bulbs of the garland ---------------- */

type BulbKind = Tone | 'supplier' | 'warehouse'
interface Bulb {
  key: string
  at: Point
  kind: BulbKind
  title: string
  z: number
  on?: boolean
  label?: string
  onClick?: () => void
}

/** The dots of the map as lit bulbs: HTML over the Google map, since a marker of
 *  Google cannot glow. A bulb that can be clicked is a button */
function bulbLayer(map: google.maps.Map, bulbs: Bulb[]): google.maps.OverlayView {
  const layer = new google.maps.OverlayView()
  const els: { bulb: Bulb; el: HTMLElement }[] = []
  layer.onAdd = () => {
    const pane = layer.getPanes()?.overlayMouseTarget
    if (!pane) return
    for (const bulb of bulbs) {
      const el = document.createElement(bulb.onClick ? 'button' : 'span')
      el.className = `map-bulb map-bulb--${bulb.kind}${bulb.on ? ' is-on' : ''}${bulb.onClick ? '' : ' is-still'}`
      el.title = bulb.title
      el.style.zIndex = String(bulb.z)
      const light = document.createElement('i')
      light.className = 'map-bulb__light'
      el.appendChild(light)
      if (bulb.label) {
        const label = document.createElement('span')
        label.className = 'map-bulb__label'
        label.textContent = bulb.label
        el.appendChild(label)
      }
      if (bulb.onClick) {
        const button = el as HTMLButtonElement
        button.type = 'button'
        button.setAttribute('aria-label', bulb.title)
        button.addEventListener('click', (e) => { e.stopPropagation(); bulb.onClick?.() })
        google.maps.OverlayView.preventMapHitsAndGesturesFrom(button)
      }
      pane.appendChild(el)
      els.push({ bulb, el })
    }
  }
  layer.draw = () => {
    const projection = layer.getProjection()
    if (!projection) return
    for (const { bulb, el } of els) {
      const px = projection.fromLatLngToDivPixel(new google.maps.LatLng(bulb.at[0], bulb.at[1]))
      if (px) el.style.transform = `translate(${px.x}px, ${px.y}px)`
    }
  }
  layer.onRemove = () => { els.forEach(({ el }) => el.remove()); els.length = 0 }
  layer.setMap(map)
  return layer
}

/* ---------------- Plain chart of the coordinates ---------------- */

const W = 1000

function SchemeMap({ data, layers, raster, selected, focus, onSelect, onSupplier, onAnchor, compact }: {
  data: TruckMap
  raster: Raster | null
  layers: Layers
  selected?: string | null
  focus: Point | null
  onSelect?: Select
  onSupplier: (key: string) => void
  onAnchor: Anchor
  compact: boolean
}) {
  const svg = useRef<SVGSVGElement>(null)
  // Longitude shrunk by the middle latitude, so the country keeps its shape
  const frame = useMemo(() => {
    const pts: Point[] = []
    if (data.warehouse) pts.push([data.warehouse.lat, data.warehouse.lon])
    data.suppliers.forEach((s) => pts.push([s.lat, s.lon]))
    data.trucks.forEach((t) => pts.push(...arcOf(t)))
    if (!pts.length) return null
    const lats = pts.map((p) => p[0])
    const lons = pts.map((p) => p[1])
    const [south, north, west, east] = [Math.min(...lats), Math.max(...lats), Math.min(...lons), Math.max(...lons)]
    const k = Math.cos((((south + north) / 2) * Math.PI) / 180)
    const pad = 40
    const spanX = Math.max((east - west) * k, 1e-6)
    const spanY = Math.max(north - south, 1e-6)
    const scale = (W - 2 * pad) / spanX
    const h = Math.min(Math.max(spanY * scale + 2 * pad, 320), 640)
    const scaleY = Math.min(scale, (h - 2 * pad) / spanY)
    const s = Math.min(scale, scaleY)
    const offX = (W - spanX * s) / 2
    const offY = (h - spanY * s) / 2
    return { h, xy: ([lat, lon]: Point): Point => [offX + (lon - west) * k * s, offY + (north - lat) * s] }
  }, [data])

  // Pixels of the chosen truck in the drawing as it is shown, again on resize
  useLayoutEffect(() => {
    const at = focus
    const el = svg.current
    if (!frame || !at || !el) return onAnchor(null)
    const measure = () => {
      const m = el.getScreenCTM()
      const wrap = el.parentElement?.getBoundingClientRect()
      if (!m || !wrap) return
      const p = new DOMPoint(...frame.xy(at)).matrixTransform(m)
      onAnchor([p.x - wrap.left, p.y - wrap.top])
    }
    measure()
    window.addEventListener('resize', measure)
    return () => window.removeEventListener('resize', measure)
  }, [focus, frame, onAnchor])

  if (!frame) return <div className="truck-map truck-map--empty muted">No truck on the road has a place on the map.</div>
  const { h, xy } = frame
  const line = (pts: Point[]) => pts.map((p) => xy(p).map((n) => n.toFixed(1)).join(',')).join(' ')
  // The chosen one is drawn last, on top
  const shown = data.trucks.filter((t) => layers[truckTone(t)])
  const docked = shown.filter((t) => atDock(data, t)).length
  const trucks = shown.filter((t) => !atDock(data, t)).sort((a, b) => Number(a.id === selected) - Number(b.id === selected))

  return (
    <svg ref={svg} onClick={compact || !onSelect ? undefined : () => onSelect(null)} className={`truck-map truck-map--scheme${compact ? ' truck-map--compact' : ''}`} viewBox={`0 0 ${W} ${h}`} role="img" aria-label="Map of the trucks on the road">
      {raster && (() => {
        const [x1, y1] = xy([raster.north, raster.west])
        const [x2, y2] = xy([raster.south, raster.east])
        return (
          <>
            <image className="truck-map__humidity" href={raster.url} x={x1} y={y1} width={x2 - x1} height={y2 - y1} preserveAspectRatio="none" />
            {raster.lines.map((l, n) => (
              <polyline key={n} className="truck-map__isoline" points={line(l.points)} fill="none"
                stroke={HUMIDITY_LINE.color} strokeOpacity={HUMIDITY_LINE.opacity * l.opacity} strokeWidth={1.25} vectorEffect="non-scaling-stroke" />
            ))}
          </>
        )
      })()}
      {trucks.map((t) => {
        const way = arcOf(t)
        return way.length > 1 && (
          <polyline key={`w-${t.id}`} points={line(way)}
            className={`truck-map__way truck-map__way--${truckTone(t)}${t.id === selected ? ' is-on' : selected ? ' is-dim' : ''}`} />
        )
      })}
      {layers.plan && trucks.map((t) => {
        const gap = planGap(t)
        if (!gap) return null
        const [[x1, y1], [x2, y2]] = gap.map(xy)
        return (
          <g key={`p-${t.id}`} className={`truck-map__plan truck-map__plan--${truckTone(t)}`}>
            <line x1={x1} y1={y1} x2={x2} y2={y2} />
            <circle cx={x1} cy={y1} r={6}><title>{`${t.supplierName}: by its plan`}</title></circle>
          </g>
        )
      })}
      {layers.suppliers && data.suppliers.map((s) => {
        const [x, y] = xy([s.lat, s.lon])
        return (
          <g key={placeKey(s)} className="truck-map__supplier"
            onClick={compact ? undefined : (e) => { e.stopPropagation(); onSupplier(placeKey(s)) }}>
            <circle cx={x} cy={y} r={7}><title>{`${s.supplierName}, ${s.city}: ${s.trucks} on the road`}</title></circle>
            {!compact && <text x={x} y={y - 14}>{`${s.city} · ${s.trucks}`}</text>}
          </g>
        )
      })}
      {trucks.map((t) => {
        const at = whereNow(t)
        if (!at) return null
        const [x, y] = xy(at)
        const tone = truckTone(t)
        const on = t.id === selected
        return (
          <circle key={`t-${t.id}`} cx={x} cy={y} r={on ? 11 : 7}
            className={`truck-map__truck truck-map__truck--${tone}${on ? ' is-on' : ''}`}
            onClick={compact || !onSelect ? undefined : (e) => { e.stopPropagation(); onSelect(t.id) }}>
            <title>{`${t.supplierName}: ${TONE_LABEL[tone]}`}</title>
          </circle>
        )
      })}
      {data.warehouse && (() => {
        const [x, y] = xy([data.warehouse.lat, data.warehouse.lon])
        return (
          <g className="truck-map__warehouse">
            <circle cx={x} cy={y} r={11}><title>{`${data.warehouse.name}, ${data.warehouse.city}${docked ? `: ${dockText(docked)} by then` : ''}`}</title></circle>
            {!compact && <text x={x} y={y + 30}>{data.warehouse.city}{docked ? ` · ${dockText(docked)}` : ''}</text>}
          </g>
        )
      })()}
    </svg>
  )
}

/** The layers of the big map, as chips that are also its legend */
export function LayerToggles({ data, layers, onChange }: { data: TruckMap; layers: Layers; onChange: (l: Layers) => void }) {
  const count = (tone: Tone) => data.trucks.filter((t) => truckTone(t) === tone).length
  const chips: { layer: Layer; label: string; n?: number }[] = [
    ...(['late', 'risk', 'ok'] as Tone[]).map((tone) => ({ layer: tone, label: TONE_LABEL[tone], n: count(tone) })),
    { layer: 'plan', label: 'Plan vs forecast' },
    { layer: 'suppliers', label: 'Suppliers', n: data.suppliers.length },
    { layer: 'humidity', label: 'Humidity' },
  ]
  return (
    <div className="map-layers" role="group" aria-label="Layers">
      <span className="map-layers__fixed"><i className="is-warehouse" />Warehouse</span>
      {chips.map(({ layer, label, n }) => (
        <button key={layer} type="button" aria-pressed={layers[layer]}
          className={`map-layers__chip${layers[layer] ? ' is-on' : ''}`}
          onClick={() => onChange({ ...layers, [layer]: !layers[layer] })}>
          <i className={`is-${layer}`} />{label}{n != null && <span className="map-layers__n num">{n}</span>}
        </button>
      ))}
    </div>
  )
}

/** The map small, on Suppliers: the whole of it opens the big one */
export function MapPreview() {
  const map = useShipmentMap()
  if (map.isPending) return <Loading what="Finding the trucks" />
  if (map.isError) return <ErrorState error={map.error} />
  const m = map.data.data
  const watch = m.counts.pastDue + m.trucks.filter((t) => !t.pastDue && !t.overdue && t.likelyLate).length
  return (
    <>
      <Link to="/map" className="map-preview" aria-label="Open the map of the trucks">
        <TruckMapView data={m} compact />
      </Link>
      <div className="map-preview__foot">
        <span className="muted">
          {plural(m.counts.onTheRoad, 'truck')} on the road, {plural(watch, 'truck')} past due or likely late
        </span>
        <Link to="/map" className="btn btn-small">Open the map →</Link>
      </div>
    </>
  )
}
