import { useEffect, useRef, useSyncExternalStore } from 'react'

/* Dasher, the reindeer of Reindeer Run. He waits in front of Santa's motorbike,
   and when a run starts he leaps across the screen onto the game field.
   drawDeer draws him on a canvas, facing right, feet at (x, feet) to (x + 55, feet). */

const DEER = {
  snow: '#eef2ff',
  coral: '#ff7a5c',
  red: '#ff4d5e',
  deer: '#b9825a',
  deerDark: '#7b5038',
  belly: '#ecc9a4',
  antler: '#f1d3ae',
}

/* Where Dasher is: with Santa, in the air, or on the game field */
export type ReindeerSpot = 'santa' | 'flying' | 'field'

let spot: ReindeerSpot = 'santa'
const listeners = new Set<() => void>()

export function setReindeerSpot(next: ReindeerSpot) {
  if (next === spot) return
  spot = next
  for (const listener of listeners) listener()
}

export function useReindeerSpot(): ReindeerSpot {
  return useSyncExternalStore(
    (listener) => {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },
    () => spot,
  )
}

/* The box Dasher is drawn in, in CSS pixels: the drawing is 60 x 64, feet at 62 */
export const DEER_BOX = { width: 60, height: 64, feet: 62, x: 2 }

const reducedMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches

/* Dasher in front of Santa, galloping to the left with him */
export function ParkedReindeer() {
  const here = useReindeerSpot() === 'santa'
  const ref = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const canvas = ref.current
    const ctx = canvas?.getContext('2d')
    if (!canvas || !ctx || !here) return
    // CSS sets the size next to Santa; the drawing is scaled to it, sharp on every screen
    const scale = canvas.clientWidth / DEER_BOX.width || 1
    const ratio = (window.devicePixelRatio || 1) * scale
    canvas.width = Math.round(DEER_BOX.width * ratio)
    canvas.height = Math.round(DEER_BOX.height * ratio)
    const still = reducedMotion()
    let frame = 0
    const paint = (now: number) => {
      ctx.setTransform(ratio, 0, 0, ratio, 0, 0)
      ctx.clearRect(0, 0, DEER_BOX.width, DEER_BOX.height)
      ctx.translate(DEER_BOX.width, 0)
      ctx.scale(-1, 1)
      drawDeer(ctx, DEER_BOX.x, DEER_BOX.feet, true, still ? 0 : (now / 1000) * 20, false)
      if (!still) frame = requestAnimationFrame(paint)
    }
    paint(performance.now())
    return () => cancelAnimationFrame(frame)
  }, [here])

  return <canvas ref={ref} className={`santa__deer${here ? '' : ' santa__deer--away'}`} data-reindeer-parked aria-hidden />
}

export interface DeerRect { left: number; top: number; width: number; height: number }

/* The leap from Santa to the game field, on a canvas over the whole window.
   Dasher runs off to the left, flies on an arc with a trail of sparks and turns
   to face right as he lands. Resolves when he is at `to`. */
export function flyReindeer(from: DeerRect, to: DeerRect): Promise<void> {
  if (reducedMotion()) return Promise.resolve()
  return new Promise((resolve) => {
    const canvas = document.createElement('canvas')
    canvas.className = 'deer-flight'
    canvas.setAttribute('aria-hidden', 'true')
    document.body.appendChild(canvas)
    const ratio = window.devicePixelRatio || 1
    const vw = window.innerWidth
    const vh = window.innerHeight
    canvas.width = Math.round(vw * ratio)
    canvas.height = Math.round(vh * ratio)
    const ctx = canvas.getContext('2d')
    if (!ctx) {
      canvas.remove()
      resolve()
      return
    }

    const DURATION = 1100
    const FADE = 450
    const lift = Math.min(from.top, to.top) - 150
    const control = { x: (from.left + to.left) / 2, y: Math.max(20, lift) }
    const sparks: { x: number; y: number; vx: number; vy: number; age: number; color: string }[] = []
    const startedAt = performance.now()
    let landed = false
    let last = startedAt

    const frame = (now: number) => {
      const dt = Math.min(0.05, (now - last) / 1000)
      last = now
      const p = Math.min(1, (now - startedAt) / DURATION)
      ctx.setTransform(ratio, 0, 0, ratio, 0, 0)
      ctx.clearRect(0, 0, vw, vh)

      for (const s of sparks) {
        s.age += dt
        s.x += s.vx * dt
        s.y += s.vy * dt
      }
      while (sparks.length && sparks[0].age > 0.6) sparks.shift()
      for (const s of sparks) {
        const r = 2.6 * (1 - s.age / 0.6)
        ctx.globalAlpha = 1 - s.age / 0.6
        ctx.fillStyle = s.color
        ctx.beginPath()
        ctx.moveTo(s.x, s.y - r * 2)
        ctx.lineTo(s.x + r * 0.6, s.y)
        ctx.lineTo(s.x, s.y + r * 2)
        ctx.lineTo(s.x - r * 0.6, s.y)
        ctx.closePath()
        ctx.moveTo(s.x - r * 2, s.y)
        ctx.lineTo(s.x, s.y + r * 0.6)
        ctx.lineTo(s.x + r * 2, s.y)
        ctx.lineTo(s.x, s.y - r * 0.6)
        ctx.closePath()
        ctx.fill()
      }
      ctx.globalAlpha = 1

      if (!landed) {
        // Ease in and out along a curve from Santa, up over the page, down to the field
        const e = p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2
        const u = 1 - e
        const left = u * u * from.left + 2 * u * e * control.x + e * e * to.left
        const top = u * u * from.top + 2 * u * e * control.y + e * e * to.top
        const scale = (from.width + (to.width - from.width) * e) / DEER_BOX.width
        // Facing left all the way, turning round in the last part of the leap
        const facing = p < 0.82 ? -1 : -1 + 2 * ((p - 0.82) / 0.18)
        const running = p < 0.12 || p > 0.96
        ctx.save()
        ctx.translate(left + (DEER_BOX.width * scale) / 2, top)
        ctx.scale(scale * facing, scale)
        ctx.translate(-DEER_BOX.width / 2, 0)
        drawDeer(ctx, DEER_BOX.x, DEER_BOX.feet, running, (now / 1000) * 22, false)
        ctx.restore()

        if (p > 0.08 && p < 0.97) {
          const tailX = left + DEER_BOX.width * scale * (facing < 0 ? 0.85 : 0.15)
          const tailY = top + DEER_BOX.height * scale * 0.55
          for (let i = 0; i < 2; i++) {
            sparks.push({
              x: tailX + (Math.random() - 0.5) * 10,
              y: tailY + (Math.random() - 0.5) * 10,
              vx: (Math.random() - 0.5) * 40,
              vy: 20 + Math.random() * 40,
              age: 0,
              color: Math.random() < 0.5 ? '#ffc861' : '#8fd3ff',
            })
          }
        }

        if (p >= 1) {
          landed = true
          resolve()
        }
      }

      if (landed && now - startedAt > DURATION + FADE) {
        canvas.remove()
        return
      }
      requestAnimationFrame(frame)
    }
    requestAnimationFrame(frame)
  })
}

export function drawDeer(ctx: CanvasRenderingContext2D, x: number, feet: number, onGround: boolean, run: number, crashed: boolean) {
  const f = feet

  // Legs: a gallop on the ground, tucked in the air
  ctx.strokeStyle = DEER.deerDark
  ctx.lineWidth = 3.5
  ctx.lineCap = 'round'
  const legs: [number, number][] = [[12, 0], [17, Math.PI], [30, Math.PI * 0.5], [35, Math.PI * 1.5]]
  for (const [hx, offset] of legs) {
    let fx: number
    let fy: number
    if (!onGround) {
      fx = x + hx + (hx > 24 ? 7 : -7)
      fy = f - 7
    } else if (run === 0) {
      fx = x + hx
      fy = f
    } else {
      const swing = Math.sin(run + offset)
      fx = x + hx + swing * 7
      fy = f - Math.max(0, Math.cos(run + offset)) * 4
    }
    ctx.beginPath()
    ctx.moveTo(x + hx, f - 18)
    ctx.lineTo(fx, fy)
    ctx.stroke()
  }

  // Tail and body
  ctx.fillStyle = DEER.snow
  ctx.beginPath()
  ctx.arc(x + 5, f - 28, 3.2, 0, Math.PI * 2)
  ctx.fill()
  ctx.fillStyle = DEER.deer
  ctx.beginPath()
  ctx.ellipse(x + 23, f - 25, 18, 10, 0, 0, Math.PI * 2)
  ctx.fill()
  ctx.fillStyle = DEER.belly
  ctx.beginPath()
  ctx.ellipse(x + 24, f - 19, 12, 4, 0, 0, Math.PI * 2)
  ctx.fill()

  // Neck and head
  ctx.fillStyle = DEER.deer
  ctx.beginPath()
  ctx.moveTo(x + 31, f - 31)
  ctx.lineTo(x + 36, f - 46)
  ctx.lineTo(x + 43, f - 44)
  ctx.lineTo(x + 40, f - 26)
  ctx.closePath()
  ctx.fill()
  ctx.beginPath()
  ctx.ellipse(x + 41, f - 45, 7, 5.5, -0.2, 0, Math.PI * 2)
  ctx.fill()
  ctx.beginPath()
  ctx.ellipse(x + 47, f - 42, 5.5, 3.6, 0.1, 0, Math.PI * 2)
  ctx.fill()
  ctx.beginPath()
  ctx.ellipse(x + 35, f - 48, 3.5, 1.8, -0.6, 0, Math.PI * 2)
  ctx.fill()

  // Antlers
  ctx.strokeStyle = DEER.antler
  ctx.lineWidth = 2.2
  ctx.beginPath()
  ctx.moveTo(x + 38, f - 49)
  ctx.lineTo(x + 34, f - 60)
  ctx.moveTo(x + 36, f - 55)
  ctx.lineTo(x + 30, f - 57)
  ctx.moveTo(x + 42, f - 50)
  ctx.lineTo(x + 45, f - 61)
  ctx.moveTo(x + 43, f - 56)
  ctx.lineTo(x + 49, f - 58)
  ctx.stroke()

  // Scarf in the colour of the app
  ctx.strokeStyle = DEER.coral
  ctx.lineWidth = 3.5
  ctx.beginPath()
  ctx.moveTo(x + 32, f - 33)
  ctx.lineTo(x + 40, f - 31)
  ctx.stroke()
  ctx.lineWidth = 3
  ctx.beginPath()
  ctx.moveTo(x + 33, f - 32)
  ctx.lineTo(x + 25 - (onGround ? Math.sin(run * 1.3) * 2 : 4), f - 36 + (onGround ? Math.cos(run) * 2 : -3))
  ctx.stroke()

  // Eye
  if (crashed) {
    ctx.strokeStyle = '#2b1b14'
    ctx.lineWidth = 1.4
    ctx.beginPath()
    ctx.moveTo(x + 40, f - 48)
    ctx.lineTo(x + 44, f - 44)
    ctx.moveTo(x + 44, f - 48)
    ctx.lineTo(x + 40, f - 44)
    ctx.stroke()
  } else {
    ctx.fillStyle = '#2b1b14'
    ctx.beginPath()
    ctx.arc(x + 42, f - 46.5, 1.5, 0, Math.PI * 2)
    ctx.fill()
  }

  // The red nose glows
  ctx.save()
  ctx.fillStyle = DEER.red
  ctx.shadowColor = DEER.red
  ctx.shadowBlur = 10
  ctx.beginPath()
  ctx.arc(x + 52.5, f - 42, 3.2, 0, Math.PI * 2)
  ctx.fill()
  ctx.restore()
}
