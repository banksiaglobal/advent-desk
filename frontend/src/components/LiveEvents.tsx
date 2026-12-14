import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { useQueryClient } from '@tanstack/react-query'
import { listenToEvents, useEventsLink } from '../api/events'
import type { DeskEvent } from '../api/types'
import { notifyIfAway } from '../lib/notify'
import { screenPath } from '../lib/routes'
import './LiveEvents.css'

// What happens on the desk while Sam looks at a screen: a note at the bottom of the
// page for every event, and the numbers on the screen read again.

// A note stays this long, unless the pointer or the keyboard rests on it
const SHOW_MS = 10_000
// More at once would cover the page: the oldest go first
const MAX_NOTES = 3

/**
 * A broken promise comes twice in a row with one title: promise.broken, then the
 * alert.raised it causes. One note is enough, so a title already shown is skipped.
 */
function withoutRepeats(old: DeskEvent[], events: DeskEvent[]) {
  const seen = new Set(old.map((e) => e.title))
  return events.filter((e) => (seen.has(e.title) ? false : (seen.add(e.title), true)))
}

export function LiveEvents() {
  const client = useQueryClient()
  const navigate = useNavigate()
  const [notes, setNotes] = useState<DeskEvent[]>([])

  useEffect(
    () =>
      listenToEvents((events) => {
        setNotes((old) => [...old, ...withoutRepeats(old, events)].slice(-MAX_NOTES))
        // Every event changes some number: whatever is on the screen is read again,
        // the bell in the header too
        client.invalidateQueries()
        // An alert while the tab is in the background: a notification of the browser
        for (const e of events) {
          if (e.type === 'alert.raised') notifyIfAway(e.title, 'Advent Desk', () => navigate(screenPath(e.target, e.params)))
        }
      }),
    [client, navigate],
  )

  const dismiss = (id: number) => setNotes((old) => old.filter((n) => n.id !== id))

  // The list is there when empty too: a screen reader reads what comes into a live
  // region it already knows, and may miss a region that comes with its first note
  return (
    <ol className="live-events" aria-live="polite" aria-label="What just happened">
      {notes.map((e) => <EventNote key={e.id} event={e} onClose={() => dismiss(e.id)} />)}
    </ol>
  )
}

function EventNote({ event, onClose }: { event: DeskEvent; onClose: () => void }) {
  const [resting, setResting] = useState(false)
  const close = useRef(onClose)
  close.current = onClose

  useEffect(() => {
    if (resting) return
    const timer = setTimeout(() => close.current(), SHOW_MS)
    return () => clearTimeout(timer)
  }, [resting])

  const kind = event.type.split('.')[0]
  return (
    <li
      className={`live-event live-event--${kind}`}
      data-type={event.type}
      onMouseEnter={() => setResting(true)}
      onMouseLeave={() => setResting(false)}
      onFocus={() => setResting(true)}
      onBlur={() => setResting(false)}
    >
      {/* The title says what it is ("New issue: …", "Closed: …"): the colour of the edge tells the kind */}
      <span className="live-event__title">{event.title}</span>
      <Link to={screenPath(event.target, event.params)} className="live-event__go" onClick={onClose}>
        Open →
      </Link>
      <button type="button" className="live-event__close" aria-label="Close" onClick={onClose}>×</button>
    </li>
  )
}

/** In the header: whether the desk tells this screen what happens, and how */
export function EventsLinkBadge() {
  const link = useEventsLink()
  if (link === 'off') return null
  return link === 'socket' ? (
    <span className="header__live" title="Events arrive as they happen, over a WebSocket">live</span>
  ) : (
    <span
      className="header__live header__live--polling"
      title="Every place for a live connection is taken: the desk is asked for news every 15 seconds"
    >
      every 15 s
    </span>
  )
}
