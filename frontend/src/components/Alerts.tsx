// Alerts of the desk (GET /alerts): the bell in the header with the unread count and
// the latest alerts, and one alert as a card.
// Opening an alert goes to its screen and marks it read for the whole desk.

import { useEffect, useId, useRef, useState } from 'react'
import { Link, useLocation, useNavigate } from 'react-router-dom'
import { useAlerts, useMarkAlertsRead } from '../api/hooks'
import type { Alert } from '../api/types'
import { fmtMoment } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import { screenPath } from '../lib/routes'
import { ImpactFigure } from './Impact'
import { MorningBrief } from './MorningBrief'
import { SampleBadge } from './ui'
import './Alerts.css'

const KIND_LABEL: Record<string, string> = {
  'shipment.likelyLate': 'Truck likely late',
  'lot.tooClose': 'Lot cannot ship',
  'humidity.high': 'Damp air',
  'promise.broken': 'Promise broken',
  'request.unanswered': 'Supplier to call',
}

/** Opens the screen of an alert and marks it read */
export function useOpenAlert() {
  const navigate = useNavigate()
  const mark = useMarkAlertsRead()
  const ahead = !!usePreviewDay()
  return (alert: Alert) => {
    // Looking ahead writes nothing, the read mark included
    if (!alert.read && !ahead) mark.mutate({ ids: [alert.id] })
    navigate(screenPath(alert.target, alert.params))
  }
}

/** One alert: what happened, its price, and the way to its screen */
export function AlertCard({ alert: a, onOpen, full = false }: { alert: Alert; onOpen: (a: Alert) => void; full?: boolean }) {
  return (
    <article className={`alert alert--${a.severity} ${a.read ? 'alert--read' : ''} ${a.noLongerTrue ? 'alert--gone' : ''}`}>
      <div className="alert__head">
        <span className="alert__kind">{KIND_LABEL[a.kind] ?? a.kind}</span>
        <span className="alert__when">{fmtMoment(a.at)}</span>
        {!a.read && !a.noLongerTrue && <span className="alert__new">new</span>}
        {a.noLongerTrue && <span className="alert__gone-tag">No longer true</span>}
      </div>
      <button type="button" className="alert__title" onClick={() => onOpen(a)}>{a.title}</button>
      {/* Taken back by the desk: the title and text stay as raised, the reason says why */}
      {a.noLongerTrue && (
        <p className="alert__gone">
          {a.noLongerTrue.reason} <span className="alert__gone-at">Found {fmtMoment(a.noLongerTrue.at)}.</span>
        </p>
      )}
      {full && <p className="alert__text">{a.text}</p>}
      <div className="alert__foot">
        {a.impact && <ImpactFigure impact={a.impact} />}
        {full && <Delivery delivery={a.delivery} />}
      </div>
    </article>
  )
}

const DELIVERY_LABEL = { pending: 'sending', sent: 'sent', failed: 'not sent', off: 'off' } as const

function Delivery({ delivery }: { delivery: Alert['delivery'] }) {
  const shown = (['email', 'telegram'] as const).filter((c) => delivery[c] !== 'off')
  if (shown.length === 0) return <span className="alert__delivery">On the desk only</span>
  return (
    <span className="alert__delivery">
      {shown.map((c) => (
        <span key={c} className={`alert__channel alert__channel--${delivery[c]}`}>
          {c === 'email' ? 'E-mail' : 'Telegram'}: {DELIVERY_LABEL[delivery[c]]}
        </span>
      ))}
    </span>
  )
}

/** The bell in the header: the unread count, and the latest alerts on a click */
export function AlertBell() {
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const panelId = useId()
  // The count comes with any answer, so one alert is enough to ask for
  const count = useAlerts({ limit: '1' })
  const latest = useAlerts({ limit: '6' }, open)
  const mark = useMarkAlertsRead()
  const ahead = !!usePreviewDay()
  const openAlert = useOpenAlert()
  const { pathname } = useLocation()

  // Another screen, by a link or by the tour: the panel closes
  useEffect(() => setOpen(false), [pathname])

  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return
      setOpen(false)
      // Back to the button that opened it (the first button of the box)
      box.current?.querySelector<HTMLButtonElement>('button')?.focus()
    }
    // The card of the tour is no click elsewhere: the tour shows the bell open
    const onDown = (e: PointerEvent) =>
      !box.current?.contains(e.target as Node) && !(e.target as Element).closest?.('.tour__card') && setOpen(false)
    document.addEventListener('keydown', onKey)
    document.addEventListener('pointerdown', onDown)
    return () => {
      document.removeEventListener('keydown', onKey)
      document.removeEventListener('pointerdown', onDown)
    }
  }, [open])

  if (!count.data) return null
  const unread = count.data.data.unread

  return (
    <div className="bell" ref={box}>
      <button
        type="button"
        className={`bell__button ${unread > 0 ? 'bell__button--on' : ''}`}
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={panelId}
        aria-label={unread > 0 ? `Alerts, ${unread} unread` : 'Alerts, none unread'}
        title="Morning brief and alerts"
        onClick={() => setOpen(!open)}
      >
        <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M6 9a6 6 0 0 1 12 0c0 5 2 6.5 2 6.5H4S6 14 6 9" />
          <path d="M10 19a2 2 0 0 0 4 0" />
        </svg>
        {unread > 0 && <span className="bell__count num">{unread > 99 ? '99+' : unread}</span>}
      </button>

      {open && (
        <div className="bell__panel" id={panelId} role="dialog" aria-label="Alerts">
          <MorningBrief onOpen={() => setOpen(false)} />
          <div className="bell__top">
            <span className="bell__title">Alerts</span>
            {count.data.sample && <SampleBadge />}
            {unread > 0 && (
              <button
                type="button"
                className="bell__all"
                onClick={() => mark.mutate({ all: true })}
                disabled={ahead || mark.isPending}
                title={ahead ? PREVIEW_LOCKED : undefined}
              >
                Mark all read
              </button>
            )}
          </div>
          {!latest.data ? <p className="bell__empty">Reading the alerts…</p>
            : latest.data.data.alerts.length === 0 ? <p className="bell__empty">No alerts yet. The desk raises one when a truck, a lot, the air or a promise needs Sam.</p>
            : (
              <div className="bell__list">
                {latest.data.data.alerts.map((a) => (
                  <AlertCard key={a.id} alert={a} onOpen={(x) => { setOpen(false); openAlert(x) }} />
                ))}
              </div>
            )}
          <Link to="/alerts" className="bell__more" onClick={() => setOpen(false)}>All alerts and settings →</Link>
        </div>
      )}
    </div>
  )
}
