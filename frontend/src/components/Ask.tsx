// Ask the desk (POST /ask), as a chat behind a button at the bottom left of every screen:
// a question in plain words, a short answer with its figures and links to the screens
// that show them. The talk stays while you move between screens. A language model answers when the server
// has a key, the rules of the desk otherwise; either way the figures are the desk's own.
// The answer is plain text: never HTML or Markdown.

import { useEffect, useId, useRef, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../api/client'
import { useAsk, useAskExamples } from '../api/hooks'
import type { AskAnswer, AskRefused } from '../api/types'
import { fmtMoment } from '../lib/format'
import { usePreviewDay } from '../lib/preview'
import { screenPath } from '../lib/routes'
import { SampleBadge } from './ui'
import './Ask.css'

const MAX_DEFAULT = 500

/** "40 s", "12 min", "3 h 55 min" */
function fmtWait(seconds: number) {
  if (seconds < 60) return `${seconds} s`
  const minutes = Math.ceil(seconds / 60)
  if (minutes < 60) return `${minutes} min`
  return `${Math.floor(minutes / 60)} h${minutes % 60 ? ` ${minutes % 60} min` : ''}`
}

/** Seconds left until a question can be asked again after a 429 */
function useCooldown() {
  const [until, setUntil] = useState(0)
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    if (until <= now) return
    const timer = setInterval(() => setNow(Date.now()), 1000)
    return () => clearInterval(timer)
  }, [until, now])
  return { left: Math.max(0, Math.ceil((until - now) / 1000)), start: (seconds: number) => { setNow(Date.now()); setUntil(Date.now() + seconds * 1000) } }
}

/** Seconds since the question went, for the wait of the model */
function useElapsed(running: boolean) {
  const [seconds, setSeconds] = useState(0)
  useEffect(() => {
    if (!running) return
    setSeconds(0)
    const timer = setInterval(() => setSeconds((s) => s + 1), 1000)
    return () => clearInterval(timer)
  }, [running])
  return seconds
}

const REASON: Record<NonNullable<AskAnswer['reason']>, string> = {
  no_key: 'The rules of the desk answered: no language model is set up on this server.',
  model_off: 'The rules of the desk answered: the model is switched off.',
  model_failed: 'The model did not answer this time, so the rules of the desk did.',
}

/** The block on Today: one question, its answer */
export function AskDesk() {
  const examples = useAskExamples()
  const ask = useAsk()
  const cooldown = useCooldown()
  const ahead = !!usePreviewDay()
  const [question, setQuestion] = useState('')
  const inputId = useId()
  const elapsed = useElapsed(ask.isPending)

  const info = examples.data?.data
  const max = info?.maxLength ?? MAX_DEFAULT
  const byModel = info?.mode === 'model'
  const blocked = ask.isPending || cooldown.left > 0 || ahead

  function send(q: string) {
    const text = q.trim()
    if (!text || blocked) return
    setQuestion(text)
    ask.mutate(text, {
      onError: (error) => {
        // Too many questions: wait as long as the server says
        if (error instanceof ApiError && error.status === 429) {
          const refused = error.body as AskRefused | null
          cooldown.start(refused?.retryAfter ?? 60)
        }
      },
    })
  }

  function submit(e: FormEvent) {
    e.preventDefault()
    send(question)
  }

  const answer = ask.data?.data
  const limit = answer?.limit ?? info?.limit

  return (
    <section className="panel ask" aria-label="Ask the desk">
      <div className="section-title">
        <h2>Ask the desk</h2>
        <span className="hint">
          {byModel ? 'A language model answers, with the figures of the desk' : 'The rules of the desk answer, with its own figures'}
          {examples.data?.sample && <> <SampleBadge /></>}
        </span>
      </div>

      <form className="ask__form" onSubmit={submit}>
        <label htmlFor={inputId} className="ask__label">Your question, in plain words</label>
        <div className="ask__row">
          <input
            id={inputId}
            className="ask__input"
            value={question}
            maxLength={max}
            onChange={(e) => setQuestion(e.target.value)}
            placeholder="What if North Pole Confections is two more days late?"
            autoComplete="off"
          />
          <button type="submit" className="btn btn-primary" disabled={blocked || !question.trim()}>
            {ask.isPending ? 'Asking…' : 'Ask'}
          </button>
        </div>
        <div className="ask__meta">
          <span>{question.length}/{max}</span>
          {byModel && limit && limit.daily > 0 && <span>{limit.remaining} of {limit.daily} questions left today</span>}
        </div>
      </form>

      {info && info.examples.length > 0 && (
        <div className="ask__examples" role="group" aria-label="Ready questions">
          {info.examples.map((x) => (
            <button key={x.question} type="button" className="ask__example" onClick={() => send(x.question)} disabled={blocked}>
              {x.question}
            </button>
          ))}
        </div>
      )}

      {ahead && <p className="ask__note">Questions are about today: come back to today to ask one.</p>}

      <div className="ask__out" aria-live="polite">
        {ask.isPending && (
          <p className="ask__wait">
            <span className="ask__dots" aria-hidden><i /><i /><i /></span>
            {byModel ? `The model is reading the desk… ${elapsed} s` : 'Reading the desk…'}
          </p>
        )}
        {ask.isError && (
          <p className="ask__error" role="alert">
            {(ask.error as Error).message}
            {cooldown.left > 0 && <> You can ask again in {fmtWait(cooldown.left)}.</>}
          </p>
        )}
        {answer && !ask.isPending && <Answer answer={answer} sample={!!ask.data?.sample} />}
      </div>
    </section>
  )
}

/** One question of the talk and what came back */
type Turn = {
  id: number
  question: string
  answer?: AskAnswer
  sample?: boolean
  error?: string
}

export function AskChat() {
  const [open, setOpen] = useState(false)
  const panelId = useId()
  const opener = useRef<HTMLButtonElement>(null)

  function close() {
    setOpen(false)
    opener.current?.focus()
  }

  return (
    <>
      <button
        ref={opener}
        type="button"
        className={`chat-open${open ? ' chat-open--on' : ''}`}
        aria-expanded={open}
        aria-controls={panelId}
        onClick={() => (open ? close() : setOpen(true))}
      >
        <svg className="chat-open__icon" viewBox="0 0 24 24" aria-hidden>
          <path d="M4 5.5A2.5 2.5 0 0 1 6.5 3h11A2.5 2.5 0 0 1 20 5.5v8a2.5 2.5 0 0 1-2.5 2.5H10l-4.5 4v-4A2.5 2.5 0 0 1 3 13.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" strokeLinecap="round" />
          <circle cx="8.5" cy="9.5" r="1.2" fill="currentColor" /><circle cx="12" cy="9.5" r="1.2" fill="currentColor" /><circle cx="15.5" cy="9.5" r="1.2" fill="currentColor" />
        </svg>
        <span className="chat-open__label">Ask the desk</span>
      </button>
      {/* Kept while closed, so the talk is still there when it opens again */}
      <AskPanel id={panelId} open={open} onClose={close} />
    </>
  )
}

function AskPanel({ id, open, onClose }: { id: string; open: boolean; onClose: () => void }) {
  const examples = useAskExamples(open)
  const ask = useAsk()
  const cooldown = useCooldown()
  const ahead = !!usePreviewDay()
  const [question, setQuestion] = useState('')
  const [turns, setTurns] = useState<Turn[]>([])
  const inputId = useId()
  const input = useRef<HTMLInputElement>(null)
  const log = useRef<HTMLDivElement>(null)
  const more = useRef<HTMLDetailsElement>(null)
  const elapsed = useElapsed(ask.isPending)

  const info = examples.data?.data
  const max = info?.maxLength ?? MAX_DEFAULT
  const byModel = info?.mode === 'model'
  const blocked = ask.isPending || cooldown.left > 0 || ahead
  const last = turns.at(-1)
  const limit = last?.answer?.limit ?? info?.limit

  useEffect(() => {
    if (open) input.current?.focus()
  }, [open])

  // The newest turn in sight from its question down, so a long answer is read from its start
  useEffect(() => {
    const box = log.current
    const newest = box?.lastElementChild as HTMLElement | null
    if (box && newest) box.scrollTop = newest.offsetTop - box.offsetTop - 8
  }, [turns, ask.isPending, open])

  function send(q: string) {
    const text = q.trim()
    if (!text || blocked) return
    const turn = Date.now()
    setTurns((t) => [...t, { id: turn, question: text }])
    setQuestion('')
    if (more.current) more.current.open = false
    const settle = (patch: Partial<Turn>) => setTurns((t) => t.map((x) => (x.id === turn ? { ...x, ...patch } : x)))
    ask.mutate(text, {
      onSuccess: ({ data, sample }) => settle({ answer: data, sample }),
      onError: (error) => {
        settle({ error: (error as Error).message })
        // Too many questions: wait as long as the server says
        if (error instanceof ApiError && error.status === 429) {
          const refused = error.body as AskRefused | null
          cooldown.start(refused?.retryAfter ?? 60)
        }
      },
    })
  }

  function submit(e: FormEvent) {
    e.preventDefault()
    send(question)
  }

  const ready = info && info.examples.length > 0 && (
    <div className="chat__examples" role="group" aria-label="Ready questions">
      {info.examples.map((x) => (
        <button key={x.question} type="button" className="ask__example" onClick={() => send(x.question)} disabled={blocked}>
          {x.question}
        </button>
      ))}
    </div>
  )

  return (
    <section
      id={id}
      className="chat"
      role="dialog"
      aria-label="Ask the desk"
      hidden={!open}
      onKeyDown={(e) => {
        if (e.key === 'Escape') onClose()
      }}
    >
      <header className="chat__head">
        <div>
          <h2 className="chat__title">Ask the desk</h2>
          <p className="chat__mode">
            {byModel ? 'A language model answers, with the figures of the desk' : 'The rules of the desk answer, with its own figures'}
            {examples.data?.sample && <> <SampleBadge /></>}
          </p>
        </div>
        <button type="button" className="chat__close" onClick={onClose} aria-label="Close the chat">×</button>
      </header>

      <div
        className="chat__log"
        ref={log}
        aria-live="polite"
        onClick={(e) => {
          // On a phone the talk covers the screen: a link of an answer closes it to show where it leads
          if ((e.target as HTMLElement).closest('a') && window.matchMedia('(max-width: 720px)').matches) onClose()
        }}
      >
        {turns.length === 0 && (
          <>
            <p className="chat__hello">Ask in plain words about today: who to call, what a late truck costs, which basket is short. Or take a ready question:</p>
            {ready}
          </>
        )}
        {turns.map((t) => (
          <div key={t.id} className="chat__turn">
            <p className="chat__q">{t.question}</p>
            {t.answer && <Answer answer={t.answer} sample={!!t.sample} />}
            {t.error && (
              <p className="chat__error" role="alert">
                {t.error}
                {t === last && cooldown.left > 0 && <> You can ask again in {fmtWait(cooldown.left)}.</>}
              </p>
            )}
            {!t.answer && !t.error && (
              <p className="chat__wait">
                <span className="ask__dots" aria-hidden><i /><i /><i /></span>
                {byModel ? `The model is reading the desk… ${elapsed} s` : 'Reading the desk…'}
              </p>
            )}
          </div>
        ))}
      </div>

      {/* Once the talk has started, the ready questions fold away above the field */}
      {turns.length > 0 && ready && (
        <details className="chat__more" ref={more}>
          <summary>Ready questions</summary>
          {ready}
        </details>
      )}

      {ahead && <p className="chat__note">Questions are about today: come back to today to ask one.</p>}

      <form className="chat__form" onSubmit={submit}>
        <label htmlFor={inputId} className="chat__label">Your question, in plain words</label>
        <div className="chat__row">
          <input
            ref={input}
            id={inputId}
            className="ask__input"
            value={question}
            maxLength={max}
            onChange={(e) => setQuestion(e.target.value)}
            placeholder="Your question, in plain words"
            autoComplete="off"
          />
          <button type="submit" className="btn btn-primary" disabled={blocked || !question.trim()}>
            {ask.isPending ? 'Asking…' : 'Ask'}
          </button>
        </div>
        <div className="ask__meta">
          <span>{question.length}/{max}</span>
          {byModel && limit && limit.daily > 0 && <span>{limit.remaining} of {limit.daily} questions left today</span>}
        </div>
      </form>
    </section>
  )
}

function Answer({ answer: a, sample }: { answer: AskAnswer; sample: boolean }) {
  return (
    <article className="ask-answer">
      <p className="ask-answer__q">“{a.question}”</p>
      {/* As it is: plain text, never HTML or Markdown */}
      <p className="ask-answer__text">{a.answer}</p>
      {a.links.length > 0 && (
        <div className="ask-answer__links">
          {a.links.map((l, i) => (
            <Link key={i} to={screenPath(l.target, l.params)} className="ask-answer__link">{l.label} →</Link>
          ))}
        </div>
      )}
      <p className="ask-answer__by">
        {a.mode === 'model' ? <>Answered by the model {a.model && <span className="mono">{a.model}</span>}.</> : a.reason ? REASON[a.reason] : 'The rules of the desk answered.'}
        {a.sources.length > 0 && <> From {[...new Set(a.sources.map((s) => s.operation))].map((op, i) => <span key={op}>{i > 0 && ', '}<span className="mono">{op}</span></span>)}.</>}
        {sample && <> <SampleBadge /></>}
      </p>
      {a.topic === 'other' && (
        <p className="ask-answer__hint">The rules did not know this question. One of the ready questions works for sure.</p>
      )}
      {a.mode === 'model' && a.limit.daily > 0 && a.limit.remaining === 0 && (
        <p className="ask-answer__hint">That was the last question to the model today; it starts again {fmtMoment(a.limit.resetsAt)}.</p>
      )}
    </article>
  )
}
