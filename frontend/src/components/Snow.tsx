import { useMemo } from 'react'

/** Soft snow falling in the header. Positions are fixed per render, CSS animates them. */
export function Snow({ flakes = 48 }: { flakes?: number }) {
  const items = useMemo(
    () =>
      Array.from({ length: flakes }, (_, i) => {
        // deterministic spread, no Math.random: same snow on every render
        const x = (i * 37.3) % 100
        const size = 2 + ((i * 7) % 4)
        const duration = 9 + ((i * 13) % 10)
        const delay = -((i * 3.7) % duration)
        const drift = ((i % 5) - 2) * 8
        return { x, size, duration, delay, drift, opacity: 0.35 + ((i * 11) % 6) / 10 }
      }),
    [flakes],
  )
  return (
    <div className="snow" aria-hidden>
      {items.map((f, i) => (
        <span
          key={i}
          style={{
            left: `${f.x}%`,
            width: f.size,
            height: f.size,
            opacity: f.opacity,
            animationDuration: `${f.duration}s`,
            animationDelay: `${f.delay}s`,
            ['--drift' as string]: `${f.drift}px`,
          }}
        />
      ))}
    </div>
  )
}
