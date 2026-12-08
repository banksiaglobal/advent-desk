// The house of the advent calendar, drawn in three layers so it can tilt in 3D: the
// trees behind it, the house itself and the snow and trees in front. The 24 windows
// are buttons laid over the house (Advent.tsx); windowBox says where each one goes.
//
// Every layer is a 1200 x 1000 drawing. The house: two towers with pointed roofs
// (x 90..330 and 870..1110), the middle part with a gable (x 330..870), a chimney.
// Day 1 is the round window of the gable, the 24th is the front door.

export const HOUSE = { width: 1200, height: 1000 }

export type WindowShape = 'round' | 'arch' | 'square' | 'door'

export interface WindowBox {
  x: number
  y: number
  w: number
  h: number
  shape: WindowShape
  /** The side a single door hangs on: the right tower opens away from the middle */
  hinge: 'left' | 'right'
}

const W = 118
const H = 104
const ROWS = [382, 522, 662, 802]
const TOWER_L = 151
const TOWER_R = 931
const MIDDLE = [343, 475, 607, 739]

/** Where the window of a day sits in the drawing */
export function windowBox(day: number): WindowBox {
  if (day === 1) return { x: 543, y: 168, w: 114, h: 114, shape: 'round', hinge: 'left' }
  if (day === 24) return { x: 497, y: 790, w: 206, h: 140, shape: 'door', hinge: 'left' }
  // Rows of six from day 2: tower, four in the middle, tower. The bottom row has the
  // door in the middle, so it holds only days 20 to 23.
  if (day >= 20) {
    const slot = [TOWER_L, MIDDLE[0], MIDDLE[3], TOWER_R][day - 20]
    return { x: slot, y: ROWS[3], w: W, h: H, shape: slot === TOWER_L || slot === TOWER_R ? 'arch' : 'square', hinge: slot === TOWER_R ? 'right' : 'left' }
  }
  const i = day - 2
  const row = Math.floor(i / 6)
  const col = i % 6
  const x = [TOWER_L, ...MIDDLE, TOWER_R][col]
  return { x, y: ROWS[row], w: W, h: H, shape: col === 0 || col === 5 ? 'arch' : 'square', hinge: col === 5 ? 'right' : 'left' }
}

/** Firs and hills behind the house */
export function HouseBack() {
  return (
    <svg viewBox={`0 0 ${HOUSE.width} ${HOUSE.height}`} className="adv-layer__art" aria-hidden>
      <path d="M0 900 Q200 820 420 870 T820 860 T1200 850 V1000 H0 Z" fill="#1e2656" />
      {[
        [40, 930, 170], [130, 920, 230], [1080, 925, 220], [1160, 935, 160], [240, 930, 140], [970, 930, 150],
      ].map(([x, base, h]) => (
        <Fir key={x} x={x} base={base} h={h} color="#243068" snow="#56609c" />
      ))}
    </svg>
  )
}

/** The house: walls, roofs with snow, chimney with smoke, garland, sign, door frame */
export function HouseFacade() {
  return (
    <svg viewBox={`0 0 ${HOUSE.width} ${HOUSE.height}`} className="adv-layer__art" aria-hidden>
      <defs>
        <pattern id="adv-tiles" width="36" height="22" patternUnits="userSpaceOnUse">
          <rect width="36" height="22" fill="#d42f43" />
          <path d="M0 0 Q9 18 18 0 Q27 18 36 0" fill="none" stroke="#a8263a" strokeWidth="3" />
          <path d="M-18 11 Q-9 29 0 11 Q9 29 18 11 Q27 29 36 11 Q45 29 54 11" fill="none" stroke="#a8263a" strokeWidth="3" />
        </pattern>
        <pattern id="adv-boards" width="40" height="28" patternUnits="userSpaceOnUse">
          <rect width="40" height="28" fill="#2c2f6e" />
          <path d="M0 27.5 H40" stroke="#262a63" strokeWidth="2" />
        </pattern>
        <pattern id="adv-boards-light" width="40" height="28" patternUnits="userSpaceOnUse">
          <rect width="40" height="28" fill="#3d3f8a" />
          <path d="M0 27.5 H40" stroke="#34367c" strokeWidth="2" />
        </pattern>
      </defs>

      {/* Chimney and its smoke, behind the roof */}
      <g className="adv-smoke">
        <circle cx="742" cy="92" r="16" />
        <circle cx="752" cy="92" r="20" />
        <circle cx="746" cy="92" r="13" />
      </g>
      <rect x="712" y="104" width="62" height="150" fill="#b3453a" />
      <path d="M712 134 H774 M712 164 H774 M712 194 H774 M743 104 V134 M727 134 V164 M759 134 V164 M743 164 V194" stroke="#8f3329" strokeWidth="3" />
      <rect x="704" y="94" width="78" height="16" rx="3" fill="#8f3329" />
      <path d="M702 96 Q712 80 742 84 Q772 78 784 96 Z" fill="#fff7ee" />

      {/* The middle part with its gable */}
      <polygon points="600,96 316,340 884,340" fill="url(#adv-boards)" />
      <rect x="330" y="336" width="540" height="594" fill="url(#adv-boards)" />

      {/* The towers */}
      <rect x="90" y="340" width="240" height="590" fill="url(#adv-boards-light)" />
      <rect x="870" y="340" width="240" height="590" fill="url(#adv-boards-light)" />
      <rect x="326" y="340" width="8" height="590" fill="#1e2656" />
      <rect x="866" y="340" width="8" height="590" fill="#1e2656" />

      {/* Roofs: the middle one first, so the towers cover where its eaves end */}
      <path d="M290 354 L600 76 L910 354" fill="none" stroke="#d42f43" strokeWidth="40" strokeLinejoin="round" />
      <path d="M290 354 L600 76 L910 354" fill="none" stroke="#a8263a" strokeWidth="40" strokeDasharray="2 20" strokeLinejoin="round" />
      <path d="M268 360 L600 62 L932 360" fill="none" stroke="#fff7ee" strokeWidth="16" strokeLinecap="round" strokeLinejoin="round" />
      {/* The towers: tiles, a dark eave and snow on top */}
      <polygon points="210,112 58,356 362,356" fill="url(#adv-tiles)" />
      <polygon points="990,112 838,356 1142,356" fill="url(#adv-tiles)" />
      <path d="M58 356 H362 M838 356 H1142" stroke="#8a1f30" strokeWidth="10" />
      <path d="M52 360 L210 104 L368 360 M832 360 L990 104 L1148 360" fill="none" stroke="#fff7ee" strokeWidth="16" strokeLinecap="round" strokeLinejoin="round" />
      {/* Snow drips along the eaves */}
      <path d="M62 362 H358 Q350 382 338 364 Q326 392 312 364 Q296 380 282 364 Q262 388 248 364 Q230 378 214 364 Q196 394 180 364 Q164 380 148 364 Q128 386 112 364 Q96 378 84 364 Q74 376 62 362 Z" fill="#fff7ee" />
      <path d="M842 362 H1138 Q1130 382 1118 364 Q1106 392 1092 364 Q1076 380 1062 364 Q1042 388 1028 364 Q1010 378 994 364 Q976 394 960 364 Q944 380 928 364 Q908 386 892 364 Q876 378 864 364 Q854 376 842 362 Z" fill="#fff7ee" />
      {/* Lights along the roofs and down the corners of the towers */}
      <Lights points={[[352, 318], [600, 104], [848, 318]]} />
      <Lights points={[[78, 340], [210, 134], [342, 340]]} start={1} />
      <Lights points={[[858, 340], [990, 134], [1122, 340]]} start={2} />
      <Lights points={[[100, 372], [100, 920]]} step={40} start={3} />
      <Lights points={[[1100, 372], [1100, 920]]} step={40} />
      <circle cx="210" cy="96" r="12" fill="#ffc861" />
      <circle cx="990" cy="96" r="12" fill="#ffc861" />

      {/* The sign under the gable */}
      <rect x="490" y="300" width="220" height="38" rx="6" fill="#151c42" stroke="#ffd2b3" strokeWidth="3" />
      <text x="600" y="326" textAnchor="middle" className="adv-sign">CRUNCHCO · DOCK 1</text>

      {/* The garland across the middle part */}
      <path d="M336 364 Q370 384 404 366 Q438 386 472 366 Q506 386 540 366 Q574 386 608 366 Q642 386 676 366 Q710 386 744 366 Q778 386 812 366 Q840 382 864 364" fill="none" stroke="#151c42" strokeWidth="3" />
      <g className="adv-bulbs">
        {[370, 404, 438, 472, 506, 540, 574, 608, 642, 676, 710, 744, 778, 812, 846].map((x, i) => (
          <ellipse key={x} cx={x} cy={i % 2 ? 368 : 378} rx="6" ry="8" fill={['#ff7a5c', '#ffc861', '#8fd3ff', '#7fe0b5'][i % 4]} />
        ))}
      </g>

      {/* The porch over the door of the 24th */}
      <path d="M476 786 L600 744 L724 786" fill="none" stroke="#fff7ee" strokeWidth="12" strokeLinecap="round" strokeLinejoin="round" />
      <path d="M484 786 L600 750 L716 786 Z" fill="#d42f43" />
      <rect x="486" y="786" width="10" height="146" fill="#fff7ee" />
      <rect x="704" y="786" width="10" height="146" fill="#fff7ee" />

      {/* Ground line */}
      <rect x="80" y="928" width="1040" height="10" fill="#151c42" />
      <rect x="470" y="928" width="260" height="14" rx="3" fill="#c9c3d6" />
    </svg>
  )
}

/** Snow and trees in front of the house, with a few presents by the door */
export function HouseFront() {
  return (
    <svg viewBox={`0 0 ${HOUSE.width} ${HOUSE.height}`} className="adv-layer__art" aria-hidden>
      <path d="M20 1000 Q30 944 140 934 Q260 926 380 946 Q520 966 600 950 Q720 928 880 946 Q1040 962 1100 936 Q1176 930 1180 1000 Z" fill="#fff7ee" />
      <path d="M60 1000 Q120 966 300 974 Q520 990 700 974 Q900 958 1060 972 Q1130 980 1140 1000 Z" fill="#f6eadb" />
      <Fir x={52} base={968} h={250} color="#2a8f66" snow="#fff7ee" />
      <Fir x={1148} base={968} h={230} color="#2a8f66" snow="#fff7ee" />
      <Present x={392} y={918} w={46} h={36} box="#ff7a5c" ribbon="#ffd2b3" />
      <Present x={430} y={928} w={34} h={26} box="#3fa7e6" ribbon="#fff7ee" />
      <Present x={760} y={922} w={40} h={32} box="#ffc861" ribbon="#d42f43" />
    </svg>
  )
}

const BULBS = ['#ff7a5c', '#ffc861', '#8fd3ff', '#7fe0b5']

/**
 * A string of lights along a line of points: the wire sags a little between each
 * pair of bulbs, the bulbs hang from it and twinkle (.adv-bulbs in Advent.css).
 */
function Lights({ points, step = 40, sag = 8, start = 0 }: {
  points: [number, number][]
  step?: number
  sag?: number
  start?: number
}) {
  let wire = ''
  const bulbs: { x: number; y: number }[] = []
  for (let k = 0; k + 1 < points.length; k++) {
    const [ax, ay] = points[k]
    const [bx, by] = points[k + 1]
    const len = Math.hypot(bx - ax, by - ay)
    const n = Math.max(1, Math.round(len / step))
    // The side the wire sags to: down, or outwards on a vertical line
    let nx = -(by - ay) / len
    let ny = (bx - ax) / len
    if (ny < 0 || (Math.abs(ny) < 0.01 && nx * (ax - 600) < 0)) { nx = -nx; ny = -ny }
    for (let i = 0; i < n; i++) {
      const x0 = ax + ((bx - ax) * i) / n
      const y0 = ay + ((by - ay) * i) / n
      const x1 = ax + ((bx - ax) * (i + 1)) / n
      const y1 = ay + ((by - ay) * (i + 1)) / n
      const mx = (x0 + x1) / 2 + nx * sag
      const my = (y0 + y1) / 2 + ny * sag
      wire += `${i === 0 && k === 0 ? `M${x0} ${y0}` : ''} Q${mx + nx * sag} ${my + ny * sag} ${x1} ${y1}`
      bulbs.push({ x: mx + nx * 8, y: my + ny * 8 })
    }
  }
  return (
    <g>
      <path d={wire} fill="none" stroke="#151c42" strokeWidth="3" />
      <g className="adv-bulbs">
        {bulbs.map((b, i) => (
          <ellipse key={i} cx={b.x} cy={b.y} rx="7" ry="9.5" fill={BULBS[(i + start) % BULBS.length]} />
        ))}
      </g>
    </g>
  )
}

function Fir({ x, base, h, color, snow }: { x: number; base: number; h: number; color: string; snow: string }) {
  const w = h * 0.62
  const tiers = [0, 0.3, 0.58]
  return (
    <g>
      <rect x={x - h * 0.04} y={base - h * 0.12} width={h * 0.08} height={h * 0.12} fill="#5b3a2e" />
      {tiers.map((t, i) => {
        const top = base - h + t * h
        const bottom = base - h * 0.1 - (2 - i) * h * 0.22
        const half = (w / 2) * (0.6 + i * 0.2)
        return (
          <g key={t}>
            <polygon points={`${x},${top} ${x - half},${bottom} ${x + half},${bottom}`} fill={color} />
            <path
              d={`M${x - half} ${bottom} Q${x - half / 2} ${bottom - h * 0.05} ${x} ${bottom - h * 0.02} Q${x + half / 2} ${bottom - h * 0.06} ${x + half} ${bottom}`}
              fill="none"
              stroke={snow}
              strokeWidth={h * 0.03}
              strokeLinecap="round"
            />
          </g>
        )
      })}
      <circle cx={x} cy={base - h - 4} r={h * 0.03} fill="#ffc861" />
    </g>
  )
}

function Present({ x, y, w, h, box, ribbon }: { x: number; y: number; w: number; h: number; box: string; ribbon: string }) {
  return (
    <g>
      <rect x={x} y={y} width={w} height={h} rx="3" fill={box} />
      <rect x={x + w / 2 - 4} y={y} width="8" height={h} fill={ribbon} />
      <rect x={x} y={y + h / 2 - 3} width={w} height="6" fill={ribbon} />
      <path d={`M${x + w / 2} ${y} q-12 -14 -14 -2 q4 4 14 2 q10 2 14 -2 q-2 -12 -14 2`} fill={ribbon} />
    </g>
  )
}
