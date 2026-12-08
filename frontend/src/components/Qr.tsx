import { create } from 'qrcode'

/**
 * A QR code as an SVG of its dark modules, drawn in the browser: nothing to fetch.
 * Error correction M, so a label that got a little dirty on the shelf still scans.
 */
export function Qr({ text, size = 160, label }: { text: string; size?: number; label: string }) {
  const { modules } = create(text, { errorCorrectionLevel: 'M' })
  const n = modules.size
  // The quiet zone around the code: four modules, as the standard asks
  const quiet = 4
  let path = ''
  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      if (modules.get(x, y)) path += `M${x + quiet} ${y + quiet}h1v1h-1z`
    }
  }
  const full = n + 2 * quiet
  return (
    <svg
      className="qr"
      width={size}
      height={size}
      viewBox={`0 0 ${full} ${full}`}
      shapeRendering="crispEdges"
      role="img"
      aria-label={label}
    >
      <rect width={full} height={full} fill="#fff" />
      <path d={path} fill="#000" />
    </svg>
  )
}

/** The address a label on the shelf opens: the pick screen of its part, on this desk */
export function pickUrl(item: string) {
  return `${location.origin}${location.pathname}#/pick/${encodeURIComponent(item)}`
}
