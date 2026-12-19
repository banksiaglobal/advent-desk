import { useEffect, useId, useRef, useState } from 'react'
import type { Meta } from '../api/types'
import { fmtDay, fmtLongDay } from '../lib/format'
import { daysBetween, setPreviewDay } from '../lib/preview'
import './DayPicker.css'

// Looking ahead: the date in the header opens a choice of day, from the application
// date to previewUntil of /meta. Every screen then answers for that day (?today=),
// and the note under the header says so until Sam comes back to today.

/** A calendar day plus some days */
function addDays(day: string, days: number) {
  const [y, m, d] = day.split('-').map(Number)
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10)
}

function look(day: string, meta: Meta) {
  setPreviewDay(day === meta.applicationDate ? null : day)
}

/** The date in the header, and the choice of the day to look at */
export function DayPicker({ meta }: { meta: Meta }) {
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const panelId = useId()
  const inputId = useId()

  // Closes on Escape and on a click anywhere else
  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return
      setOpen(false)
      // Back to the button that opened it (the first button of the box)
      box.current?.querySelector<HTMLButtonElement>('button')?.focus()
    }
    const onDown = (e: PointerEvent) => !box.current?.contains(e.target as Node) && setOpen(false)
    document.addEventListener('keydown', onKey)
    document.addEventListener('pointerdown', onDown)
    return () => {
      document.removeEventListener('keydown', onKey)
      document.removeEventListener('pointerdown', onDown)
    }
  }, [open])

  const [draft, setDraft] = useState(meta.today)
  // Each opening starts from the day on the screen
  useEffect(() => {
    if (open) setDraft(meta.today)
  }, [open, meta.today])

  const choose = (day: string) => {
    look(day, meta)
    setOpen(false)
  }

  const within = (day: string) => day >= meta.applicationDate && day <= meta.previewUntil
  const quick = [
    { label: 'Tomorrow', day: addDays(meta.applicationDate, 1) },
    { label: 'In a week', day: addDays(meta.applicationDate, 7) },
    { label: 'Christmas Eve', day: meta.christmasEve },
  ].filter((q) => within(q.day) && q.day !== meta.today)
  const ahead = meta.clock === 'preview'

  return (
    <div className="day-picker" ref={box}>
      <button
        type="button"
        className={`day-picker__button ${ahead ? 'day-picker__button--ahead' : ''}`}
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={panelId}
        title="Look at a later day"
        onClick={() => setOpen(!open)}
      >
        {fmtLongDay(meta.today)}
        <span aria-hidden className="day-picker__caret">▾</span>
      </button>

      {open && (
        <div className="day-picker__panel" id={panelId} role="dialog" aria-label="Look ahead">
          <label htmlFor={inputId} className="day-picker__title">Look ahead to</label>
          <p className="day-picker__text">
            The desk on a later day, up to {fmtDay(meta.previewUntil)}, with the data as it is now.
          </p>
          {/* A draft: arrows and typing move it, Enter or the button looks at it */}
          <div className="day-picker__pick">
            <input
              id={inputId}
              type="date"
              className="day-picker__input"
              min={meta.applicationDate}
              max={meta.previewUntil}
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && within(draft) && draft !== meta.today) choose(draft)
              }}
            />
            <button
              type="button"
              className="btn btn-small btn-primary"
              disabled={!within(draft) || draft === meta.today}
              onClick={() => choose(draft)}
            >
              Look
            </button>
          </div>
          {quick.length > 0 && (
            <div className="day-picker__quick">
              {quick.map((q) => (
                <button key={q.label} type="button" className="btn btn-small" onClick={() => choose(q.day)}>
                  {q.label} <span className="day-picker__quick-day">{fmtDay(q.day)}</span>
                </button>
              ))}
            </div>
          )}
          {ahead && (
            <button type="button" className="btn btn-small btn-primary day-picker__back" onClick={() => choose(meta.applicationDate)}>
              Back to today, {fmtDay(meta.applicationDate)}
            </button>
          )}
        </div>
      )}
    </div>
  )
}

/** Under the header while Sam looks ahead: which day, what that means, the way back */
export function PreviewNote({ meta }: { meta: Meta }) {
  if (meta.clock !== 'preview') return null
  const days = daysBetween(meta.applicationDate, meta.today)
  return (
    <div className="preview-note" role="status">
      <div className="preview-note__inner">
        <span className="preview-note__tag">Preview</span>
        <p className="preview-note__text">
          <strong>{fmtLongDay(meta.today)}</strong>, {days === 1 ? 'tomorrow' : `in ${days} days`}. The data is
          as it is today: nothing arrives, ships or is written off until then. Nothing can be changed on
          this day.
        </p>
        <button type="button" className="btn btn-small preview-note__back" onClick={() => look(meta.applicationDate, meta)}>
          Back to today, {fmtDay(meta.applicationDate)}
        </button>
      </div>
    </div>
  )
}
