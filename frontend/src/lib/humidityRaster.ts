// The humidity grid of GET /humidity/grid as one picture for the map. The points lie on
// a regular grid (rows × columns, stepDegrees apart), so the picture is the grid with
// the values between the points eased between theirs, in one hue: air drier than the
// floor is clear, damp air a mist that whitens toward saturation, so the picture
// shows patches of damp air and not the rectangle of the grid. A point without a
// value leaves a hole. Toward the outer points the picture fades out over a step.

import type { HumidityGrid } from '../api/types'

export interface Raster {
  url: string
  north: number
  south: number
  west: number
  east: number
}

/** Below it nothing is drawn: drier air is no risk to the goods */
export const HUMIDITY_FLOOR = 60

/** Clear at the floor, a grey-blue haze past it, white mist when saturated */
export function humidityColor(pct: number): [number, number, number, number] {
  const t = Math.min(Math.max((pct - HUMIDITY_FLOOR) / (100 - HUMIDITY_FLOOR), 0), 1)
  const from = [110, 130, 170]
  const to = [255, 255, 255]
  const rgb = from.map((c, i) => Math.round(c + (to[i] - c) * t)) as [number, number, number]
  // From nothing at the floor, so a patch has a soft edge
  return [...rgb, 0.78 * t ** 1.5]
}

/** A CSS gradient of the same ramp, for the legend */
export function humidityGradient() {
  const stops = [HUMIDITY_FLOOR, 70, 80, 90, 100].map((p) => {
    const [r, g, b, a] = humidityColor(p)
    return `rgba(${r}, ${g}, ${b}, ${Math.max(a, 0.04).toFixed(2)}) ${(((p - HUMIDITY_FLOOR) / (100 - HUMIDITY_FLOOR)) * 100).toFixed(0)}%`
  })
  return `linear-gradient(90deg, ${stops.join(', ')})`
}

/** Smoothstep: 0 and 1 stay, the way between them eases in and out */
const ease = (f: number) => f * f * (3 - 2 * f)

export function humidityRaster(g: HumidityGrid, pixelsPerStep = 14): Raster | null {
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
  const at = (c: number, r: number) => value[r * cols + c]

  const w = cols * pixelsPerStep
  const h = rows * pixelsPerStep
  const canvas = document.createElement('canvas')
  canvas.width = w
  canvas.height = h
  const ctx = canvas.getContext('2d')
  if (!ctx) return null
  const img = ctx.createImageData(w, h)
  for (let y = 0; y < h; y++) {
    // Grid units from the south-west point; the picture starts half a step outside
    const gy = rows - 0.5 - (y + 0.5) / pixelsPerStep
    for (let x = 0; x < w; x++) {
      const gx = (x + 0.5) / pixelsPerStep - 0.5
      const c0 = Math.min(Math.max(Math.floor(gx), 0), cols - 1)
      const r0 = Math.min(Math.max(Math.floor(gy), 0), rows - 1)
      const c1 = Math.min(c0 + 1, cols - 1)
      const r1 = Math.min(r0 + 1, rows - 1)
      // Eased between the points: no diamonds where four values meet
      const fx = ease(Math.min(Math.max(gx - c0, 0), 1))
      const fy = ease(Math.min(Math.max(gy - r0, 0), 1))
      let sum = 0
      let weight = 0
      for (const [c, r, k] of [[c0, r0, (1 - fx) * (1 - fy)], [c1, r0, fx * (1 - fy)], [c0, r1, (1 - fx) * fy], [c1, r1, fx * fy]]) {
        const v = at(c, r)
        if (!Number.isNaN(v) && k > 0) { sum += v * k; weight += k }
      }
      if (weight < 0.25) continue
      const [red, green, blue, alpha] = humidityColor(sum / weight)
      // Out to nothing toward the end of the grid: two steps across, one and a half up
      // and down, multiplied, so the corners round off and no straight edge is left
      const fade = (d: number, over: number) => ease(Math.min(Math.max(d / over, 0), 1))
      const edge = fade(Math.min(gx + 0.5, cols - 0.5 - gx), 2.2) * fade(Math.min(gy + 0.5, rows - 0.5 - gy), 1.6)
      const i = (y * w + x) * 4
      img.data[i] = red
      img.data[i + 1] = green
      img.data[i + 2] = blue
      img.data[i + 3] = Math.round(255 * alpha * Math.min(Math.max(edge, 0), 1))
    }
  }
  ctx.putImageData(img, 0, 0)
  return { url: canvas.toDataURL('image/png'), north: north + step / 2, south: south - step / 2, west: west - step / 2, east: east + step / 2 }
}
