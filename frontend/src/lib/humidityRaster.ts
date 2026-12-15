// The humidity grid of GET /humidity/grid as one picture for the map, in levels, as on
// a climate map: the points lie on a regular grid (rows × columns, stepDegrees apart),
// the values between them are drawn as a smooth surface (Catmull-Rom), and the surface
// is cut into bands of humidity, each a denser and brighter turquoise, with a fine
// line where one band meets the next. The edges are smoothed over about a pixel: how
// far a pixel is from an edge is its distance in humidity over how fast the humidity
// changes there, so the lines stay thin and even when the map stretches the picture. Air drier than the first band is clear, so the
// picture shows zones of damp air and not the rectangle of the grid. One band ends at
// the threshold of the humidity alert. Toward the outer points the picture fades out.

import type { HumidityGrid } from '../api/types'

export interface Raster {
  url: string
  north: number
  south: number
  west: number
  east: number
}

/** The levels: from each of these up to the next, the last one up to 100 */
export const HUMIDITY_BANDS = [60, 70, 80, 90] as const
/** Below the first level nothing is drawn: drier air is no risk to the goods */
export const HUMIDITY_FLOOR = HUMIDITY_BANDS[0]

/** A thin turquoise for the first level, a dense bright one for the last */
const BAND_COLOR: [number, number, number, number][] = [
  [38, 150, 160, 0.2],
  [40, 172, 172, 0.32],
  [56, 196, 188, 0.46],
  [110, 226, 214, 0.6],
]
/** The fine line where a level meets a drier one */
const LINE: [number, number, number, number] = [175, 245, 236, 0.8]

/** The level a humidity falls in, -1 below the first */
export function humidityBand(pct: number) {
  let band = -1
  HUMIDITY_BANDS.forEach((from, i) => { if (pct >= from) band = i })
  return band
}

/** A CSS gradient with a hard stop per level, for the legend */
export function humidityGradient() {
  const span = 100 - HUMIDITY_FLOOR
  const stops = HUMIDITY_BANDS.map((from, i) => {
    const to = HUMIDITY_BANDS[i + 1] ?? 100
    const [r, g, b, a] = BAND_COLOR[i]
    const css = `rgba(${r}, ${g}, ${b}, ${a})`
    return `${css} ${((from - HUMIDITY_FLOOR) / span) * 100}%, ${css} ${((to - HUMIDITY_FLOOR) / span) * 100}%`
  })
  return `linear-gradient(90deg, ${stops.join(', ')})`
}

/** Smoothstep: 0 and 1 stay, the way between them eases in and out */
const ease = (f: number) => f * f * (3 - 2 * f)

/** Catmull-Rom through four values a step apart, at t between the second and the third */
const spline = (p0: number, p1: number, p2: number, p3: number, t: number) =>
  0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t * t * t)

export function humidityRaster(g: HumidityGrid, pixelsPerStep = 48): Raster | null {
  const step = g.grid?.stepDegrees
  if (!step || !g.features.length) return null
  const lons = g.features.map((f) => f.geometry.coordinates[0])
  const lats = g.features.map((f) => f.geometry.coordinates[1])
  const [west, east, south, north] = [Math.min(...lons), Math.max(...lons), Math.min(...lats), Math.max(...lats)]
  const cols = Math.round((east - west) / step) + 1
  const rows = Math.round((north - south) / step) + 1
  const value = new Float32Array(cols * rows).fill(NaN)
  for (const f of g.features) {
    const [lon, lat] = f.geometry.coordinates
    const c = Math.round((lon - west) / step)
    const r = Math.round((lat - south) / step)
    if (f.properties.humidityPct != null) value[r * cols + c] = f.properties.humidityPct
  }
  const clampC = (c: number) => Math.min(Math.max(c, 0), cols - 1)
  const clampR = (r: number) => Math.min(Math.max(r, 0), rows - 1)
  const at = (c: number, r: number) => value[clampR(r) * cols + clampC(c)]

  /** The surface at a place of the grid; NaN where a point next to it has no value */
  const surface = (gx: number, gy: number) => {
    const c = Math.floor(gx)
    const r = Math.floor(gy)
    const fx = gx - c
    const fy = gy - r
    const row = (rr: number) => {
      const p = [at(c - 1, rr), at(c, rr), at(c + 1, rr), at(c + 2, rr)]
      return p.some(Number.isNaN) ? NaN : spline(p[0], p[1], p[2], p[3], fx)
    }
    const v = spline(row(r - 1), row(r), row(r + 1), row(r + 2), fy)
    return Number.isNaN(v) ? NaN : Math.min(Math.max(v, 0), 100)
  }

  const w = cols * pixelsPerStep
  const h = rows * pixelsPerStep
  // The humidity of every pixel first: how fast it changes gives the width of an edge
  const vals = new Float32Array(w * h)
  for (let y = 0; y < h; y++) {
    // Grid units from the south-west point; the picture starts half a step outside
    const gy = rows - 0.5 - (y + 0.5) / pixelsPerStep
    for (let x = 0; x < w; x++) vals[y * w + x] = surface((x + 0.5) / pixelsPerStep - 0.5, gy)
  }

  const canvas = document.createElement('canvas')
  canvas.width = w
  canvas.height = h
  const ctx = canvas.getContext('2d')
  if (!ctx) return null
  const img = ctx.createImageData(w, h)
  const fade = (d: number, over: number) => ease(Math.min(Math.max(d / over, 0), 1))
  const clear: [number, number, number, number] = [...BAND_COLOR[0].slice(0, 3), 0] as [number, number, number, number]
  const below = (i: number) => (i === 0 ? clear : BAND_COLOR[i - 1])
  for (let y = 0; y < h; y++) {
    const gy = rows - 0.5 - (y + 0.5) / pixelsPerStep
    for (let x = 0; x < w; x++) {
      const v = vals[y * w + x]
      if (Number.isNaN(v) || v < HUMIDITY_FLOOR - 3) continue
      // How much the humidity changes from one pixel to the next, here
      const vx = vals[y * w + Math.min(x + 1, w - 1)] - vals[y * w + Math.max(x - 1, 0)]
      const vy = vals[Math.min(y + 1, h - 1) * w + x] - vals[Math.max(y - 1, 0) * w + x]
      const slope = Math.max(Number.isNaN(vx) || Number.isNaN(vy) ? 0 : Math.hypot(vx, vy) / 2, 1e-3)
      // The edge nearest to the pixel, and how far it is, in pixels
      let edge = 0
      for (let i = 1; i < HUMIDITY_BANDS.length; i++) if (Math.abs(v - HUMIDITY_BANDS[i]) < Math.abs(v - HUMIDITY_BANDS[edge])) edge = i
      const away = (v - HUMIDITY_BANDS[edge]) / slope
      // The fill: the level below the edge on one side, the one above on the other
      const k = Math.min(Math.max(0.5 + away, 0), 1)
      const lo = below(edge)
      const hi = BAND_COLOR[edge]
      let [red, green, blue, alpha] = lo.map((c, j) => c + (hi[j] - c) * k)
      // The line on the edge, a pixel and a half wide, soft at both sides
      const line = LINE[3] * (1 - Math.min(Math.max((Math.abs(away) - 0.35) / 0.9, 0), 1))
      if (line > 0) {
        const a = line + alpha * (1 - line)
        red = (LINE[0] * line + red * alpha * (1 - line)) / a
        green = (LINE[1] * line + green * alpha * (1 - line)) / a
        blue = (LINE[2] * line + blue * alpha * (1 - line)) / a
        alpha = a
      }
      // Out to nothing toward the end of the grid, the corners rounded off
      const gx = (x + 0.5) / pixelsPerStep - 0.5
      const out = fade(Math.min(gx + 0.5, cols - 0.5 - gx), 2.2) * fade(Math.min(gy + 0.5, rows - 0.5 - gy), 1.6)
      const i = (y * w + x) * 4
      img.data[i] = red
      img.data[i + 1] = green
      img.data[i + 2] = blue
      img.data[i + 3] = Math.round(255 * alpha * out)
    }
  }
  ctx.putImageData(img, 0, 0)
  return { url: canvas.toDataURL('image/png'), north: north + step / 2, south: south - step / 2, west: west - step / 2, east: east + step / 2 }
}
