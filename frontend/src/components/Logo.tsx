/** The logo of the desk: the same drawing as public/favicon.svg */
export function Logo({ size }: { size: number }) {
  return (
    <svg viewBox="0 0 1024 1024" width={size} height={size} aria-hidden>
      <rect width="1024" height="1024" rx="236" fill="#101530" />
      <path d="M224 448H800V688L656 832H270Q224 832 224 786Z" fill="#fff4ec" />
      <path d="M464 448H560V832H464Z" fill="#ff7a5c" />
      <path d="M656 688H800L656 832Z" fill="#ff7a5c" />
      <rect x="176" y="303" width="672" height="145" rx="45" fill="#ff7a5c" />
      <circle cx="296" cy="375" r="35" fill="#101530" />
      <circle cx="728" cy="375" r="35" fill="#101530" />
      <path d="M328 178Q328 142 360 158L486 240L468 322L358 342Q328 348 328 318Z" fill="#fff4ec" />
      <path d="M696 178Q696 142 664 158L538 240L556 322L666 342Q696 348 696 318Z" fill="#fff4ec" />
      <circle cx="512" cy="288" r="56" fill="#fff4ec" />
    </svg>
  )
}
