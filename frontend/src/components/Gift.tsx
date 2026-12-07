import './Gift.css'

// A gift at the bottom left, opposite Santa, in the colours of his scooter. For now
// it only stands there and lifts its lid under the pointer: what it opens comes later.

export function Gift() {
  return (
    <span className="gift" aria-hidden>
      <svg className="gift__art" viewBox="0 0 120 106">
        {/* Coral with a deeper coral edge and peach trim, like Santa's scooter */}
        <rect x="18" y="46" width="84" height="57" rx="4" fill="var(--coral)" stroke="var(--coral-deep)" strokeWidth="3" />
        <rect x="19.5" y="47.5" width="81" height="7" fill="var(--coral-deep)" />
        <rect x="54" y="47" width="12" height="54.5" fill="var(--peach)" />

        {/* The lid and the bow lift when the pointer comes */}
        <g className="gift__lid">
          <rect x="12" y="34" width="96" height="16" rx="3" fill="var(--coral)" stroke="var(--coral-deep)" strokeWidth="3" />
          <rect x="54" y="35.5" width="12" height="13" fill="var(--peach)" />
          <path d="M60 34 C46 18 30 22 36 30 C40 35 52 35 60 34 Z" fill="var(--peach)" stroke="var(--coral-deep)" strokeWidth="2" strokeLinejoin="round" />
          <path d="M60 34 C74 18 90 22 84 30 C80 35 68 35 60 34 Z" fill="var(--peach)" stroke="var(--coral-deep)" strokeWidth="2" strokeLinejoin="round" />
          <circle cx="60" cy="33" r="5" fill="var(--coral-deep)" />
        </g>
      </svg>
    </span>
  )
}
