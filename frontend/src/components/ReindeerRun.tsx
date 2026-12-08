import { useEffect, useRef, useState } from 'react'
import type { KeyboardEvent, PointerEvent } from 'react'
import { HangingGarland } from './Garland'
import { DEER_BOX, drawDeer, flyReindeer, setReindeerSpot } from './Reindeer'
import type { DeerRect } from './Reindeer'
import './ReindeerRun.css'

/* Reindeer Run: a small endless runner above the coupons. Dasher, one of the
   reindeer of Santa, jumps over fir trees and snow houses and catches gifts and
   candy canes in the sky. Everything is drawn on one canvas; React only keeps the
   status and the scores. */

type Status = 'idle' | 'arriving' | 'running' | 'over'
type ObstacleKind = 'tree' | 'tall' | 'pair' | 'house' | 'igloo'
type TreatKind = 'gift' | 'cane'

interface Obstacle { kind: ObstacleKind; x: number; w: number; h: number }
interface Treat { kind: TreatKind; x: number; y: number; phase: number }
interface Pop { x: number; y: number; text: string; age: number }
interface Box { x: number; y: number; w: number; h: number }

interface World {
  width: number
  time: number
  speed: number
  dist: number
  bonus: number
  feet: number
  vy: number
  onGround: boolean
  fastFall: boolean
  crashed: boolean
  obstacles: Obstacle[]
  treats: Treat[]
  pops: Pop[]
  nextObstacle: number
  nextTreat: number
}

const HEIGHT = 190
const GROUND = 162
const DEER_X = 56
const GRAVITY = 2500
const JUMP = 680
const JUMP_CUT = 300
const START_SPEED = 330
const MAX_SPEED = 760
const ACCEL = 9
const PX_PER_POINT = 40

const SIZES: Record<ObstacleKind, { w: number; h: number }> = {
  tree: { w: 26, h: 40 },
  tall: { w: 32, h: 56 },
  pair: { w: 50, h: 46 },
  house: { w: 54, h: 40 },
  igloo: { w: 50, h: 30 },
}
const POINTS: Record<TreatKind, number> = { gift: 25, cane: 10 }
const CAUSE: Record<ObstacleKind, string> = {
  tree: 'a fir tree',
  tall: 'a tall fir tree',
  pair: 'two fir trees',
  house: 'a snow house',
  igloo: 'an igloo',
}

const COLORS = {
  ink: '#f4f1ff',
  inkSoft: '#bcc1e6',
  line: 'rgba(196, 204, 255, 0.35)',
  snow: '#eef2ff',
  coral: '#ff7a5c',
  peach: '#ffd2b3',
  amber: '#ffc861',
  red: '#ff4d5e',
  fir: '#2f9a76',
  firDark: '#1f6f55',
  trunk: '#7a4b34',
  wall: '#5b4470',
}

const STORAGE_KEY = 'advent-desk:reindeer-run'

function loadScores(): { best: number; last: number | null } {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) ?? '{}')
    return { best: Number(saved.best) || 0, last: typeof saved.last === 'number' ? saved.last : null }
  } catch {
    return { best: 0, last: null }
  }
}

function saveScores(best: number, last: number) {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify({ best, last }))
  } catch {
    // Private mode or full storage: the scores live until the page is closed
  }
}

function newWorld(width: number): World {
  return {
    width,
    time: 0,
    speed: START_SPEED,
    dist: 0,
    bonus: 0,
    feet: GROUND,
    vy: 0,
    onGround: true,
    fastFall: false,
    crashed: false,
    obstacles: [],
    treats: [],
    pops: [],
    nextObstacle: Math.max(320, width * 0.6),
    nextTreat: 520,
  }
}

const score = (w: World) => Math.floor(w.dist / PX_PER_POINT) + w.bonus

const hit = (a: Box, b: Box) => a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y

function deerBoxes(feet: number): Box[] {
  return [
    { x: DEER_X + 6, y: feet - 34, w: 34, h: 32 },
    { x: DEER_X + 34, y: feet - 50, w: 20, h: 16 },
  ]
}

function obstacleBox(o: Obstacle): Box {
  if (o.kind === 'house' || o.kind === 'igloo') return { x: o.x + 5, y: GROUND - o.h + 6, w: o.w - 10, h: o.h - 6 }
  return { x: o.x + o.w * 0.2, y: GROUND - o.h + 8, w: o.w * 0.6, h: o.h - 8 }
}

function pickObstacle(time: number): ObstacleKind {
  const r = Math.random()
  if (time < 5) return r < 0.6 ? 'tree' : 'igloo'
  if (r < 0.3) return 'tree'
  if (r < 0.5) return 'tall'
  if (r < 0.65) return 'pair'
  if (r < 0.83) return 'house'
  return 'igloo'
}

function step(w: World, dt: number): ObstacleKind | null {
  w.time += dt
  w.speed = Math.min(MAX_SPEED, START_SPEED + w.time * ACCEL)
  const dx = w.speed * dt
  w.dist += dx

  if (!w.onGround) {
    w.vy += GRAVITY * dt * (w.fastFall ? 2.4 : 1)
    w.feet += w.vy * dt
    if (w.feet >= GROUND) {
      w.feet = GROUND
      w.vy = 0
      w.onGround = true
    }
  }

  for (const o of w.obstacles) o.x -= dx
  for (const t of w.treats) t.x -= dx
  w.obstacles = w.obstacles.filter((o) => o.x + o.w > -20)
  w.treats = w.treats.filter((t) => t.x > -30)
  for (const p of w.pops) p.age += dt
  w.pops = w.pops.filter((p) => p.age < 0.8)

  w.nextObstacle -= dx
  if (w.nextObstacle <= 0) {
    const kind = pickObstacle(w.time)
    const size = SIZES[kind]
    w.obstacles.push({ kind, x: w.width + 20, ...size })
    // Room to land and jump again, more of it at a higher speed
    w.nextObstacle = size.w + w.speed * (0.75 + Math.random() * 0.95) + 60
  }

  w.nextTreat -= dx
  if (w.nextTreat <= 0) {
    w.treats.push({
      kind: Math.random() < 0.4 ? 'gift' : 'cane',
      x: w.width + 20,
      y: 42 + Math.random() * 46,
      phase: Math.random() * Math.PI * 2,
    })
    w.nextTreat = w.speed * (1.1 + Math.random() * 1.9)
  }

  const deer = deerBoxes(w.feet)
  w.treats = w.treats.filter((t) => {
    const box = { x: t.x - 13, y: t.y - 13, w: 26, h: 26 }
    if (!deer.some((d) => hit(d, box))) return true
    w.bonus += POINTS[t.kind]
    w.pops.push({ x: t.x, y: t.y - 10, text: `+${POINTS[t.kind]}`, age: 0 })
    return false
  })

  for (const o of w.obstacles) {
    const box = obstacleBox(o)
    if (deer.some((d) => hit(d, box))) {
      w.crashed = true
      return o.kind
    }
  }
  return null
}

/* Drawing */

interface Star { x: number; y: number; r: number; p: number }

function makeStars(width: number): Star[] {
  const stars: Star[] = []
  const count = Math.round(width / 26)
  for (let i = 0; i < count; i++) {
    stars.push({ x: Math.random() * width, y: 8 + Math.random() * (GROUND - 70), r: Math.random() < 0.2 ? 1.6 : 1, p: Math.random() * 6 })
  }
  return stars
}

function drawSky(ctx: CanvasRenderingContext2D, w: World, stars: Star[], clock: number) {
  for (const s of stars) {
    const x = (((s.x - w.dist * 0.03) % w.width) + w.width) % w.width
    ctx.globalAlpha = 0.35 + 0.35 * Math.sin(clock * 1.7 + s.p)
    ctx.fillStyle = COLORS.ink
    ctx.beginPath()
    ctx.arc(x, s.y, s.r, 0, Math.PI * 2)
    ctx.fill()
  }
  ctx.globalAlpha = 1

  // Moon, under the score
  const mx = w.width - 46
  const my = 66
  ctx.save()
  ctx.shadowColor = 'rgba(255, 210, 179, 0.7)'
  ctx.shadowBlur = 22
  ctx.fillStyle = COLORS.peach
  ctx.beginPath()
  ctx.arc(mx, my, 15, 0, Math.PI * 2)
  ctx.fill()
  ctx.restore()
  ctx.fillStyle = 'rgba(214, 160, 130, 0.45)'
  ctx.beginPath()
  ctx.arc(mx - 5, my - 4, 3, 0, Math.PI * 2)
  ctx.arc(mx + 5, my + 5, 2.2, 0, Math.PI * 2)
  ctx.fill()
}

/* The winter forest behind the run: snowy hills and two rows of firs, each layer
   moving slower than the ground, so the far ones look far. They are dark
   silhouettes, never the bright green of the trees to jump over. */

// A number from 0 to 1 that is always the same for the same n
const noise = (n: number) => {
  const v = Math.sin(n * 127.1 + 311.7) * 43758.5453
  return v - Math.floor(v)
}

function drawAurora(ctx: CanvasRenderingContext2D, w: World, clock: number) {
  const band = ctx.createLinearGradient(0, 10, 0, 70)
  band.addColorStop(0, 'rgba(127, 224, 181, 0)')
  band.addColorStop(0.5, 'rgba(127, 224, 181, 0.13)')
  band.addColorStop(1, 'rgba(143, 211, 255, 0)')
  ctx.fillStyle = band
  ctx.beginPath()
  const wave = (x: number, k: number) =>
    Math.sin(x * 0.006 + clock * 0.35 + k) * 10 + Math.sin(x * 0.017 - clock * 0.2) * 5
  ctx.moveTo(0, 30 + wave(0, 0))
  for (let x = 0; x <= w.width; x += 16) ctx.lineTo(x, 30 + wave(x, 0))
  for (let x = w.width; x >= 0; x -= 16) ctx.lineTo(x, 62 + wave(x, 1.3))
  ctx.closePath()
  ctx.fill()
}

function drawHills(ctx: CanvasRenderingContext2D, w: World) {
  const shift = w.dist * 0.06
  const ridge = (x: number) => {
    const u = x + shift
    return GROUND - 52 - Math.sin(u * 0.004) * 14 - Math.sin(u * 0.011 + 1.7) * 7
  }
  const fill = ctx.createLinearGradient(0, GROUND - 80, 0, GROUND)
  fill.addColorStop(0, 'rgba(214, 222, 255, 0.2)')
  fill.addColorStop(1, 'rgba(120, 130, 200, 0.08)')
  ctx.fillStyle = fill
  ctx.beginPath()
  ctx.moveTo(0, GROUND)
  for (let x = 0; x <= w.width + 12; x += 12) ctx.lineTo(x, ridge(x))
  ctx.lineTo(w.width, GROUND)
  ctx.closePath()
  ctx.fill()
}

function drawFirSilhouette(ctx: CanvasRenderingContext2D, cx: number, base: number, h: number, color: string, snow: string | null) {
  const w = h * 0.55
  ctx.fillStyle = color
  ctx.beginPath()
  for (let i = 0; i < 3; i++) {
    const half = (w / 2) * (1 - i * 0.25)
    const b = base - i * h * 0.26
    ctx.moveTo(cx - half, b)
    ctx.lineTo(cx + half, b)
    ctx.lineTo(cx, b - h * 0.5)
    ctx.closePath()
  }
  ctx.rect(cx - h * 0.04, base - 1, h * 0.08, 3)
  ctx.fill()
  if (snow) {
    // Snow on the tip and on the left edge of the lower tiers
    ctx.fillStyle = snow
    const tip = base - 2 * h * 0.26 - h * 0.5
    ctx.beginPath()
    ctx.moveTo(cx - h * 0.07, tip + h * 0.14)
    ctx.lineTo(cx + h * 0.07, tip + h * 0.14)
    ctx.lineTo(cx, tip)
    ctx.closePath()
    for (let i = 0; i < 2; i++) {
      const half = (w / 2) * (1 - i * 0.25)
      const b = base - i * h * 0.26
      ctx.moveTo(cx - half, b)
      ctx.lineTo(cx - half * 0.3, b - h * 0.06)
      ctx.lineTo(cx - half * 0.3, b - h * 0.02)
      ctx.closePath()
    }
    ctx.fill()
  }
}

function drawForestRow(
  ctx: CanvasRenderingContext2D,
  w: World,
  row: { speed: number; spacing: number; minH: number; maxH: number; base: number; color: string; snow: string | null; seed: number },
) {
  const offset = w.dist * row.speed
  const first = Math.floor(offset / row.spacing) - 1
  const last = Math.ceil((offset + w.width) / row.spacing) + 1
  for (let n = first; n <= last; n++) {
    const r = noise(n + row.seed)
    // Leave a clearing now and then
    if (r < 0.18) continue
    const x = n * row.spacing - offset + (noise(n * 3.1 + row.seed) - 0.5) * row.spacing * 0.8
    const h = row.minH + (row.maxH - row.minH) * noise(n * 7.7 + row.seed)
    drawFirSilhouette(ctx, x, row.base + noise(n * 5.3) * 3, h, row.color, row.snow)
  }
}

function drawBackdrop(ctx: CanvasRenderingContext2D, w: World, clock: number) {
  drawAurora(ctx, w, clock)
  drawHills(ctx, w)
  drawForestRow(ctx, w, { speed: 0.12, spacing: 15, minH: 18, maxH: 34, base: GROUND - 14, color: '#2b3570', snow: 'rgba(238, 242, 255, 0.3)', seed: 11 })
  // Mist between the rows
  const mist = ctx.createLinearGradient(0, GROUND - 40, 0, GROUND)
  mist.addColorStop(0, 'rgba(143, 160, 230, 0)')
  mist.addColorStop(1, 'rgba(143, 160, 230, 0.12)')
  ctx.fillStyle = mist
  ctx.fillRect(0, GROUND - 40, w.width, 40)
  drawForestRow(ctx, w, { speed: 0.3, spacing: 34, minH: 34, maxH: 62, base: GROUND, color: '#0c1132', snow: 'rgba(238, 242, 255, 0.45)', seed: 47 })
}

function drawGround(ctx: CanvasRenderingContext2D, w: World) {
  ctx.fillStyle = 'rgba(238, 242, 255, 0.07)'
  ctx.fillRect(0, GROUND, w.width, HEIGHT - GROUND)
  ctx.strokeStyle = COLORS.line
  ctx.lineWidth = 1.5
  ctx.beginPath()
  ctx.moveTo(0, GROUND + 0.5)
  ctx.lineTo(w.width, GROUND + 0.5)
  ctx.stroke()

  // Snow crumbs that run past
  ctx.fillStyle = 'rgba(238, 242, 255, 0.4)'
  const spacing = 23
  const shift = w.dist % spacing
  for (let i = 0; i * spacing < w.width + spacing; i++) {
    const n = i + Math.floor(w.dist / spacing)
    const x = i * spacing - shift + ((n * 13) % 9)
    const y = GROUND + 6 + ((n * 7) % 4) * 4
    ctx.fillRect(x, y, 2 + (n % 3) * 2, 1.5)
  }
}

function drawFir(ctx: CanvasRenderingContext2D, x: number, w: number, h: number, star: boolean) {
  const cx = x + w / 2
  ctx.fillStyle = COLORS.trunk
  ctx.fillRect(cx - 3, GROUND - 7, 6, 7)
  const body = h - 7
  for (let i = 0; i < 3; i++) {
    const half = (w / 2) * (1 - i * 0.24)
    const base = GROUND - 6 - i * body * 0.27
    const top = base - body * 0.46
    ctx.fillStyle = i % 2 ? COLORS.firDark : COLORS.fir
    ctx.beginPath()
    ctx.moveTo(cx - half, base)
    ctx.lineTo(cx + half, base)
    ctx.lineTo(cx, top)
    ctx.closePath()
    ctx.fill()
    // Snow along the edge of each tier
    ctx.strokeStyle = COLORS.snow
    ctx.lineWidth = 2
    ctx.beginPath()
    ctx.moveTo(cx - half + 2, base - 1)
    ctx.lineTo(cx - half * 0.35, base - 3)
    ctx.stroke()
  }
  const tip = GROUND - 6 - 2 * body * 0.27 - body * 0.46
  if (star) {
    ctx.save()
    ctx.fillStyle = COLORS.amber
    ctx.shadowColor = COLORS.amber
    ctx.shadowBlur = 8
    ctx.beginPath()
    for (let i = 0; i < 10; i++) {
      const r = i % 2 ? 2 : 5
      const a = -Math.PI / 2 + (i * Math.PI) / 5
      ctx.lineTo(cx + r * Math.cos(a), tip - 2 + r * Math.sin(a))
    }
    ctx.closePath()
    ctx.fill()
    ctx.restore()
  } else {
    ctx.fillStyle = COLORS.snow
    ctx.beginPath()
    ctx.moveTo(cx - 4, tip + 6)
    ctx.lineTo(cx + 4, tip + 6)
    ctx.lineTo(cx, tip)
    ctx.closePath()
    ctx.fill()
  }
}

function drawHouse(ctx: CanvasRenderingContext2D, o: Obstacle) {
  const left = o.x + 6
  const right = o.x + o.w - 6
  const wallTop = GROUND - o.h * 0.58
  ctx.fillStyle = COLORS.wall
  ctx.fillRect(left, wallTop, right - left, GROUND - wallTop)
  // A warm window and a door
  ctx.save()
  ctx.fillStyle = COLORS.amber
  ctx.shadowColor = COLORS.amber
  ctx.shadowBlur = 10
  ctx.fillRect(left + 6, wallTop + 6, 10, 9)
  ctx.restore()
  ctx.fillStyle = '#2b2140'
  ctx.fillRect(right - 15, wallTop + 8, 9, GROUND - wallTop - 8)
  // A thick roof of snow that hangs over the walls
  ctx.fillStyle = COLORS.snow
  ctx.beginPath()
  ctx.moveTo(o.x, wallTop + 3)
  ctx.quadraticCurveTo(o.x + o.w / 2, GROUND - o.h - 10, o.x + o.w, wallTop + 3)
  ctx.lineTo(o.x + o.w - 3, wallTop + 6)
  ctx.quadraticCurveTo(o.x + o.w - 8, wallTop + 9, o.x + o.w - 12, wallTop + 5)
  ctx.quadraticCurveTo(o.x + o.w / 2, wallTop + 9, o.x + 10, wallTop + 6)
  ctx.quadraticCurveTo(o.x + 6, wallTop + 10, o.x + 3, wallTop + 6)
  ctx.closePath()
  ctx.fill()
  // Drift at the foot
  ctx.beginPath()
  ctx.ellipse(o.x + 12, GROUND, 12, 4, 0, Math.PI, 0)
  ctx.fill()
}

function drawIgloo(ctx: CanvasRenderingContext2D, o: Obstacle) {
  const cx = o.x + o.w / 2
  const r = o.w / 2
  ctx.fillStyle = COLORS.snow
  ctx.beginPath()
  ctx.ellipse(cx, GROUND, r, o.h, 0, Math.PI, 0)
  ctx.fill()
  // Ice blocks
  ctx.strokeStyle = 'rgba(63, 167, 230, 0.45)'
  ctx.lineWidth = 1
  for (const k of [0.35, 0.68]) {
    ctx.beginPath()
    ctx.ellipse(cx, GROUND, r * Math.sqrt(1 - k * k) + 0.5, o.h * (1 - k) + 0.5, 0, Math.PI, 0)
    ctx.stroke()
  }
  ctx.beginPath()
  ctx.moveTo(cx - 12, GROUND - o.h * 0.35)
  ctx.lineTo(cx - 12, GROUND - o.h * 0.67)
  ctx.moveTo(cx + 9, GROUND - o.h * 0.68)
  ctx.lineTo(cx + 9, GROUND - o.h * 0.92)
  ctx.stroke()
  // Entrance
  ctx.fillStyle = '#1b2350'
  ctx.beginPath()
  ctx.ellipse(o.x + o.w - 14, GROUND, 8, 12, 0, Math.PI, 0)
  ctx.fill()
}

function drawObstacle(ctx: CanvasRenderingContext2D, o: Obstacle) {
  switch (o.kind) {
    case 'tree':
      drawFir(ctx, o.x, o.w, o.h, false)
      break
    case 'tall':
      drawFir(ctx, o.x, o.w, o.h, true)
      break
    case 'pair':
      drawFir(ctx, o.x, 28, o.h, false)
      drawFir(ctx, o.x + 24, 26, o.h - 10, false)
      break
    case 'house':
      drawHouse(ctx, o)
      break
    case 'igloo':
      drawIgloo(ctx, o)
      break
  }
}

function drawTreat(ctx: CanvasRenderingContext2D, t: Treat, clock: number) {
  const y = t.y + Math.sin(clock * 4 + t.phase) * 3
  ctx.save()
  ctx.translate(t.x, y)
  if (t.kind === 'gift') {
    ctx.shadowColor = 'rgba(255, 122, 92, 0.6)'
    ctx.shadowBlur = 10
    ctx.fillStyle = COLORS.coral
    ctx.fillRect(-9, -7, 18, 15)
    ctx.shadowBlur = 0
    ctx.fillStyle = COLORS.peach
    ctx.fillRect(-2, -7, 4, 15)
    ctx.fillRect(-9, -1, 18, 3)
    ctx.strokeStyle = COLORS.peach
    ctx.lineWidth = 2
    ctx.beginPath()
    ctx.ellipse(-4, -10, 4, 2.6, -0.4, 0, Math.PI * 2)
    ctx.ellipse(4, -10, 4, 2.6, 0.4, 0, Math.PI * 2)
    ctx.stroke()
  } else {
    ctx.rotate(0.25)
    ctx.lineCap = 'round'
    ctx.lineWidth = 4.5
    const cane = () => {
      ctx.beginPath()
      ctx.moveTo(2, 11)
      ctx.lineTo(2, -4)
      ctx.arc(-3, -4, 5, 0, Math.PI, true)
      ctx.stroke()
    }
    ctx.strokeStyle = COLORS.snow
    cane()
    ctx.lineCap = 'butt'
    ctx.setLineDash([3.5, 3.5])
    ctx.strokeStyle = COLORS.red
    cane()
  }
  ctx.restore()
}
function drawScene(ctx: CanvasRenderingContext2D, w: World, stars: Star[], clock: number, deerHere: boolean) {
  ctx.clearRect(0, 0, w.width, HEIGHT)
  drawSky(ctx, w, stars, clock)
  drawBackdrop(ctx, w, clock)
  drawGround(ctx, w)
  for (const o of w.obstacles) drawObstacle(ctx, o)
  for (const t of w.treats) drawTreat(ctx, t, clock)
  const run = w.time === 0 ? 0 : w.dist / 14
  if (deerHere) drawDeer(ctx, DEER_X, w.feet, w.onGround, run, w.crashed)

  ctx.textAlign = 'center'
  ctx.font = '600 13px "IBM Plex Mono", ui-monospace, monospace'
  for (const p of w.pops) {
    ctx.globalAlpha = 1 - p.age / 0.8
    ctx.fillStyle = COLORS.amber
    ctx.fillText(p.text, p.x, p.y - p.age * 30)
  }
  ctx.globalAlpha = 1

  ctx.textAlign = 'right'
  ctx.font = '500 15px "IBM Plex Mono", ui-monospace, monospace'
  ctx.fillStyle = COLORS.inkSoft
  ctx.fillText(String(score(w)).padStart(5, '0'), w.width - 14, 24)
}

export function ReindeerRun() {
  const stageRef = useRef<HTMLDivElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const worldRef = useRef<World>(newWorld(800))
  const starsRef = useRef<Star[]>([])
  const statusRef = useRef<Status>('idle')
  const frameRef = useRef(0)
  const endedAtRef = useRef(0)
  // The field starts empty: Dasher is with Santa until the first run brings him
  const deerHereRef = useRef(false)
  const mountedRef = useRef(true)

  const [status, setStatus] = useState<Status>('idle')
  const [scores, setScores] = useState(loadScores)
  const [cause, setCause] = useState('')
  const [newBest, setNewBest] = useState(false)

  const draw = () => {
    const ctx = canvasRef.current?.getContext('2d')
    if (ctx) drawScene(ctx, worldRef.current, starsRef.current, performance.now() / 1000, deerHereRef.current)
  }

  // The canvas follows the width of the strip, sharp on every screen
  useEffect(() => {
    const stage = stageRef.current
    const canvas = canvasRef.current
    if (!stage || !canvas) return
    const fit = () => {
      const width = Math.max(280, Math.round(stage.clientWidth))
      const ratio = window.devicePixelRatio || 1
      canvas.width = Math.round(width * ratio)
      canvas.height = Math.round(HEIGHT * ratio)
      canvas.style.width = `${width}px`
      canvas.style.height = `${HEIGHT}px`
      canvas.getContext('2d')?.setTransform(ratio, 0, 0, ratio, 0, 0)
      if (Math.abs(worldRef.current.width - width) > 1 || starsRef.current.length === 0) {
        worldRef.current.width = width
        starsRef.current = makeStars(width)
      }
      draw()
    }
    fit()
    const observer = new ResizeObserver(fit)
    observer.observe(stage)
    return () => observer.disconnect()
  }, [])

  // Stop the loop when the page goes away; Dasher goes back to Santa
  useEffect(() => {
    mountedRef.current = true
    return () => {
      mountedRef.current = false
      cancelAnimationFrame(frameRef.current)
      setReindeerSpot('santa')
    }
  }, [])

  const finish = (kind: ObstacleKind) => {
    const final = score(worldRef.current)
    statusRef.current = 'over'
    endedAtRef.current = performance.now()
    setStatus('over')
    setCause(CAUSE[kind])
    const best = Math.max(scores.best, final)
    setNewBest(final > scores.best)
    setScores({ best, last: final })
    saveScores(best, final)
  }

  const start = () => {
    worldRef.current = newWorld(worldRef.current.width)
    statusRef.current = 'running'
    setStatus('running')
    setNewBest(false)
    let previous = performance.now()
    const tick = (now: number) => {
      // A hidden tab pauses the frames; do not jump ahead when it comes back
      const dt = Math.min(0.033, (now - previous) / 1000)
      previous = now
      const crashedInto = step(worldRef.current, dt)
      draw()
      if (crashedInto) finish(crashedInto)
      else frameRef.current = requestAnimationFrame(tick)
    }
    cancelAnimationFrame(frameRef.current)
    frameRef.current = requestAnimationFrame(tick)
  }

  // Dasher leaps from Santa onto the field, then the run starts
  const arrive = async () => {
    const stage = stageRef.current
    if (!stage) return
    statusRef.current = 'arriving'
    setStatus('arriving')
    setReindeerSpot('flying')
    const field = stage.getBoundingClientRect()
    const to: DeerRect = {
      left: field.left + DEER_X - DEER_BOX.x,
      top: field.top + GROUND - DEER_BOX.feet,
      width: DEER_BOX.width,
      height: DEER_BOX.height,
    }
    // From Santa when he is on the screen, otherwise from the bottom right corner
    const parked = document.querySelector('[data-reindeer-parked]')?.getBoundingClientRect()
    const seen = parked && parked.width > 0 && parked.bottom > 0 && parked.top < window.innerHeight
    const from: DeerRect = seen
      ? { left: parked.left, top: parked.top, width: parked.width, height: parked.height }
      : { left: window.innerWidth + 10, top: window.innerHeight - 90, width: DEER_BOX.width, height: DEER_BOX.height }
    await flyReindeer(from, to)
    if (!mountedRef.current) return
    deerHereRef.current = true
    setReindeerSpot('field')
    start()
  }

  const press = () => {
    if (statusRef.current === 'arriving') return
    if (statusRef.current !== 'running') {
      // A short pause after a crash, so a held key does not start the next run
      if (statusRef.current === 'over' && performance.now() - endedAtRef.current < 400) return
      if (deerHereRef.current) start()
      else void arrive()
      return
    }
    const w = worldRef.current
    if (w.onGround) {
      w.vy = -JUMP
      w.onGround = false
      w.fastFall = false
    }
  }

  const release = () => {
    const w = worldRef.current
    if (statusRef.current === 'running' && w.vy < -JUMP_CUT) w.vy = -JUMP_CUT
  }

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === ' ' || e.key === 'ArrowUp' || e.key === 'Enter') {
      e.preventDefault()
      if (!e.repeat) press()
    } else if (e.key === 'ArrowDown' && statusRef.current === 'running') {
      e.preventDefault()
      worldRef.current.fastFall = true
    }
  }

  const onKeyUp = (e: KeyboardEvent) => {
    if (e.key === ' ' || e.key === 'ArrowUp' || e.key === 'Enter') release()
    if (e.key === 'ArrowDown') worldRef.current.fastFall = false
  }

  const onPointerDown = (e: PointerEvent) => {
    e.preventDefault()
    stageRef.current?.focus()
    press()
  }

  return (
    <section className="rr panel" aria-label="Help Dasher deliver the gifts, a small game">
      <HangingGarland />
      <div
        ref={stageRef}
        className="rr__stage"
        tabIndex={0}
        role="application"
        aria-roledescription="game"
        aria-label="Help Dasher deliver the gifts. Space, arrow up or a tap to jump, arrow down to land faster."
        data-state={status}
        onKeyDown={onKeyDown}
        onKeyUp={onKeyUp}
        onPointerDown={onPointerDown}
        onPointerUp={release}
        onPointerCancel={release}
      >
        <canvas ref={canvasRef} className="rr__canvas" aria-hidden />
        {(status === 'idle' || status === 'over') && (
          <div className="rr__hint" aria-live="polite">
            {status === 'idle' ? (
              <>
                <strong>Help Dasher deliver the gifts</strong>
                <span>
                  Click or press Space to call Dasher.
                  <span className="rr__more"> Jump over the trees and snow houses, catch gifts and candy canes.</span>
                </span>
              </>
            ) : (
              <>
                <strong>{newBest ? 'New best!' : 'Bump!'}</strong>
                <span>Dasher ran into {cause}. Space or a click to run again.</span>
              </>
            )}
          </div>
        )}
      </div>
      <aside className="rr__board" aria-label="Scores">
        <div className="rr__score">
          <span className="rr__label">Best</span>
          <span className="rr__value rr__value--best num mono" data-testid="rr-best">{scores.best}</span>
        </div>
        <div className="rr__score">
          <span className="rr__label">Last</span>
          <span className="rr__value num mono" data-testid="rr-last">{scores.last ?? '—'}</span>
        </div>
        <p className="rr__legend">
          <span><i className="rr__swatch rr__swatch--gift" aria-hidden />gift +{POINTS.gift}</span>
          <span><i className="rr__swatch rr__swatch--cane" aria-hidden />candy cane +{POINTS.cane}</span>
        </p>
      </aside>
    </section>
  )
}
