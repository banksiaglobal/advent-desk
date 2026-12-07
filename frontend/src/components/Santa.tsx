import { Link } from 'react-router-dom'
import { useMeta } from '../api/hooks'
import { parseDay } from '../lib/format'
import santaSvg from '../assets/santa.svg?raw'
import { ParkedReindeer } from './Reindeer'
import './Santa.css'

// The way into the advent calendar: Santa rides in at the bottom right and waves.
// Dasher gallops in front of him until a run of Reindeer Run takes him away.
// The SVG is inlined (it is our own asset) so CSS can animate its groups:
// #santa-arm waves around the shoulder (190, 105), the #santa-wheel-* groups spin.

export function Santa() {
  const meta = useMeta()
  const today = meta.data?.data.today
  if (!today) return null
  const d = parseDay(today)
  const day = d.getUTCDate()
  if (d.getUTCMonth() !== 11 || day > 24) return null

  return (
    <Link to="/advent" className="santa" aria-label={`Open window ${day} of the advent calendar`}>
      <span className="santa__bubble">
        Hurry, Sam! Window <strong>{day}</strong> of the advent calendar is open
      </span>
      <span className="santa__ride">
        <ParkedReindeer />
        <span className="santa__art" aria-hidden dangerouslySetInnerHTML={{ __html: santaSvg }} />
      </span>
    </Link>
  )
}
