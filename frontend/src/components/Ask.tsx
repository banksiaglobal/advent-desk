// Ask the desk (POST /ask): a question in plain words, a short answer with its figures
// and links to the screens that show them. A language model answers when the server
// has a key, the rules of the desk otherwise; either way the figures are the desk's own.
// The answer is plain text: never HTML or Markdown.

import { useEffect, useId, useState, type FormEvent } from 'react'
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
        <p className="ask-answer__hint">The rules did not know this question. One of the ready questions above works for sure.</p>
      )}
      {a.mode === 'model' && a.limit.daily > 0 && a.limit.remaining === 0 && (
        <p className="ask-answer__hint">That was the last question to the model today; it starts again {fmtMoment(a.limit.resetsAt)}.</p>
      )}
    </article>
  )
}
