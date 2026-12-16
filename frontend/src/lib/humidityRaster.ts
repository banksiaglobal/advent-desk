// The humidity grid of GET /humidity/grid as one picture for the map, in levels, as on
// a climate map: the points lie on a regular grid (rows × columns, stepDegrees apart),
// the values between them are drawn as a smooth surface (Catmull-Rom), and the surface
// is cut into bands of humidity, each a denser and brighter turquoise. The fill is a
// picture, its edges smoothed over about a pixel. The lines where one band meets the
// next are not in the picture: they are traced on the same surface (marching squares)
// and drawn as lines of the map, so they stay thin at every zoom. Air drier than the
// first band is clear, so the picture shows zones of damp air.
//
// The grid is a rectangle, and the air does not end with it: past the last points the
// surface goes on a few steps, falling from the nearest point to dry air along an
// uneven edge (a noise tied to the place, so it does not move as the moment does).
// So the levels close by themselves instead of being cut along the rectangle. That
// part is drawn, not measured: the legend says so.

import type { HumidityGrid } from '../api/types'

/** A piece of a line between two levels: latitude, longitude; fainter toward the end of the grid */
export interface Isoline {
  level: number
  points: [number, number][]
  opacity: number
}

export interface Raster {
  url: string
  /** The lines between the levels, for the map to draw as lines */
  lines: Isoline[]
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
  [78, 139, 145, 0.18],
  [89, 162, 162, 0.28],
  [107, 184, 180, 0.4],
  [149, 213, 206, 0.52],
]
/** The fine line where a level meets a drier one */
export const HUMIDITY_LINE = { color: '#c2e6e1', opacity: 0.7 }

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

/** Steps of the grid the surface goes on past its last points */
const BEYOND = 6
/** Where it ends up there: drier than the first level, so every level closes before the end */
const DRY = 40

/** A number from -1 to 1 for a place of the grid, the same every time */
function noise(c: number, r: number, seed: number) {
  let h = Math.imul(c, 374761393) ^ Math.imul(r, 668265263) ^ Math.imul(seed, 2147483647)
  h = Math.imul(h ^ (h >>> 13), 1274126177)
  return ((h ^ (h >>> 16)) >>> 0) / 2147483647.5 - 1
}

export function humidityRaster(g: HumidityGrid, pixelsPerStep = 48): Raster | null {
  const step = g.grid?.stepDegrees
  if (!step || !g.features.length) return null
  const lons = g.features.map((f) => f.geometry.coordinates[0])
  const lats = g.features.map((f) => f.geometry.coordinates[1])
  const [west0, east0, south0, north0] = [Math.min(...lons), Math.max(...lons), Math.min(...lats), Math.max(...lats)]
  const dataCols = Math.round((east0 - west0) / step) + 1
  const dataRows = Math.round((north0 - south0) / step) + 1
  const measured = new Float32Array(dataCols * dataRows).fill(NaN)
  for (const f of g.features) {
    const [lon, lat] = f.geometry.coordinates
    const c = Math.round((lon - west0) / step)
    const r = Math.round((lat - south0) / step)
    if (f.properties.humidityPct != null) measured[r * dataCols + c] = f.properties.humidityPct
  }
  // The grid with a band of BEYOND steps around it
  const [west, east, south, north] = [west0 - BEYOND * step, east0 + BEYOND * step, south0 - BEYOND * step, north0 + BEYOND * step]
  const cols = dataCols + 2 * BEYOND
  const rows = dataRows + 2 * BEYOND
  const value = new Float32Array(cols * rows)
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const dc = c - BEYOND
      const dr = r - BEYOND
      const nc = Math.min(Math.max(dc, 0), dataCols - 1)
      const nr = Math.min(Math.max(dr, 0), dataRows - 1)
      const far = Math.hypot(dc - nc, dr - nr)
      if (far === 0) {
        value[r * cols + c] = measured[nr * dataCols + nc]
        continue
      }
      // The air at the edge nearby, not of one point: a single point would be drawn on
      // straight out as a stripe
      let sum = 0
      let n = 0
      for (let er = nr - 2; er <= nr + 2; er++) {
        for (let ec = nc - 2; ec <= nc + 2; ec++) {
          if (er < 0 || ec < 0 || er >= dataRows || ec >= dataCols) continue
          const v = measured[er * dataCols + ec]
          if (!Number.isNaN(v)) { sum += v; n++ }
        }
      }
      if (n === 0) {
        value[r * cols + c] = NaN
        continue
      }
      const near = sum / n
      // The place on the earth, so the edge stays where it is from one moment to the next
      const pc = Math.round(west / step) + c
      const pr = Math.round(south / step) + r
      // Dry within two to five steps, a different reach from place to place
      const reach = 3.5 + 1.5 * noise(pc, pr, 1)
      const k = ease(Math.min(far / reach, 1))
      value[r * cols + c] = Math.max(near + (Math.min(near, DRY) - near) * k + 3 * noise(pc, pr, 2), 0)
    }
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

  // Out to nothing at the very end, past where the air has turned dry already
  const fade = (d: number, over: number) => ease(Math.min(Math.max(d / over, 0), 1))
  const outAt = (gx: number, gy: number) => fade(Math.min(gx + 0.5, cols - 0.5 - gx), 1.5) * fade(Math.min(gy + 0.5, rows - 0.5 - gy), 1.5)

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
      const [red, green, blue, alpha] = lo.map((c, j) => c + (hi[j] - c) * k)
      const out = outAt((x + 0.5) / pixelsPerStep - 0.5, gy)
      const i = (y * w + x) * 4
      img.data[i] = red
      img.data[i + 1] = green
      img.data[i + 2] = blue
      img.data[i + 3] = Math.round(255 * alpha * out)
    }
  }
  ctx.putImageData(img, 0, 0)
  const lines = isolines(surface, outAt, cols, rows).map((l) => ({
    ...l,
    points: l.points.map(([gx, gy]) => [south + gy * step, west + gx * step] as [number, number]),
  }))
  return { url: canvas.toDataURL('image/png'), lines, north: north + step / 2, south: south - step / 2, west: west - step / 2, east: east + step / 2 }
}

/**
 * The lines between the levels, traced on the surface sampled a few times per step
 * (marching squares; a saddle is split by the value at its middle). The pieces of a
 * cell are joined into lines, and a line is cut where its fading toward the end of
 * the grid changes, so each piece has one opacity. Points are in grid units.
 */
function isolines(surface: (gx: number, gy: number) => number, outAt: (gx: number, gy: number) => number,
  cols: number, rows: number, perStep = 8) {
  const nx = cols * perStep + 1
  const ny = rows * perStep + 1
  const gxOf = (i: number) => i / perStep - 0.5
  const gyOf = (j: number) => j / perStep - 0.5
  const s = new Float32Array(nx * ny)
  for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) s[j * nx + i] = surface(gxOf(i), gyOf(j))
  const val = (i: number, j: number) => s[j * nx + i]

  const out: { level: number; points: [number, number][]; opacity: number }[] = []
  for (const level of HUMIDITY_BANDS) {
    // Where the line crosses an edge of a cell: h edges run east, v edges run north
    const cross = (key: string): [number, number] => {
      const [kind, a, b] = key.split(',')
      const i = +a, j = +b
      const [i2, j2] = kind === 'h' ? [i + 1, j] : [i, j + 1]
      const v1 = val(i, j), v2 = val(i2, j2)
      const t = (level - v1) / (v2 - v1)
      return [gxOf(i + (i2 - i) * t), gyOf(j + (j2 - j) * t)]
    }
    const segments: [string, string][] = []
    for (let j = 0; j < ny - 1; j++) {
      for (let i = 0; i < nx - 1; i++) {
        const a = val(i, j), b = val(i + 1, j), c = val(i + 1, j + 1), d = val(i, j + 1)
        if ([a, b, c, d].some(Number.isNaN)) continue
        const bottom = `h,${i},${j}`, top = `h,${i},${j + 1}`, left = `v,${i},${j}`, right = `v,${i + 1},${j}`
        const on = (p: number, q: number) => (p >= level) !== (q >= level)
        const edges = [on(a, b) && bottom, on(b, c) && right, on(d, c) && top, on(a, d) && left].filter(Boolean) as string[]
        if (edges.length === 2) segments.push([edges[0], edges[1]])
        else if (edges.length === 4) {
          const middle = (a + b + c + d) / 4 >= level
          // The corners on the side the middle is not on are cut off
          if ((a >= level) === middle) segments.push([bottom, right], [top, left])
          else segments.push([bottom, left], [top, right])
        }
      }
    }
    // Pieces that share an edge are one line
    const byEdge = new Map<string, number[]>()
    segments.forEach(([p, q], n) => {
      for (const e of [p, q]) byEdge.set(e, [...(byEdge.get(e) ?? []), n])
    })
    const used = new Uint8Array(segments.length)
    const walk = (from: string, n: number) => {
      const chain: string[] = []
      let edge = from
      let at = n
      for (;;) {
        used[at] = 1
        const [p, q] = segments[at]
        edge = p === edge ? q : p
        chain.push(edge)
        const next = (byEdge.get(edge) ?? []).find((m) => !used[m])
        if (next == null) return chain
        at = next
      }
    }
    for (let n = 0; n < segments.length; n++) {
      if (used[n]) continue
      const [p, q] = segments[n]
      used[n] = 1
      const ahead = (byEdge.get(q) ?? []).find((m) => !used[m])
      const forward = ahead == null ? [] : walk(q, ahead)
      const behind = (byEdge.get(p) ?? []).find((m) => !used[m])
      const backward = behind == null ? [] : walk(p, behind)
      const keys = [...backward.reverse(), p, q, ...forward]
      const points = keys.map(cross)
      // Cut where the fading changes by a tenth: one opacity per piece. A line fades
      // sooner than the fill, so it never ends on its own at the end of the grid
      let piece: [number, number][] = []
      let shade = -1
      for (const pt of points) {
        const raw = outAt(pt[0], pt[1]) ** 2
        const o = raw < 0.12 ? 0 : Math.round(raw * 10) / 10
        if (o !== shade && piece.length) {
          piece.push(pt)
          if (shade > 0 && piece.length > 1) out.push({ level, points: piece, opacity: shade })
          piece = []
        }
        shade = o
        piece.push(pt)
      }
      if (shade > 0 && piece.length > 1) out.push({ level, points: piece, opacity: shade })
    }
  }
  return out
}
