// The page a supplier answers on (GET and POST /reply/{token} of the supplier door).
// No account and nothing of the desk around it: the link is the key, and the page
// shows the truck, its cargo and the question, nothing of the plan of the warehouse.

import { useState } from 'react'
import { useParams } from 'react-router-dom'
import { useMutation, useQuery } from '@tanstack/react-query'
import { ApiError } from '../api/client'
import { door } from '../api/door'
import type { SupplierAnswer, SupplierReplyCard } from '../api/types'
import { fmtDay, fmtInt, fmtMoment } from '../lib/format'
import './Reply.css'

const ANSWER_LABEL: Record<SupplierAnswer, string> = {
  'on-time': 'Yes, it comes on time',
  'new-date': 'It comes on another day',
  'not-coming': 'It is not coming',
  'dont-know': 'I do not know yet',
}

export function ReplyPage() {
  const { token = '' } = useParams()
  const card = useQuery({
    queryKey: ['door', token],
    queryFn: () => door(token),
    retry: false,
    staleTime: Infinity,
  })

  return (
    <div className="reply">
      <main className="reply__sheet">
        {card.isPending ? (
          <p className="reply__wait">Opening the question…</p>
        ) : card.isError ? (
          <Refused error={card.error} />
        ) : (
          <Question card={card.data} token={token} />
        )}
      </main>
    </div>
  )
}

function Refused({ error }: { error: Error }) {
  const gone = error instanceof ApiError && error.status === 404
  return (
    <div className="reply__refused" role="alert">
      <h1>{gone ? 'This link does not open a question' : 'The page could not be opened'}</h1>
      <p>{error.message}</p>
      {gone && <p className="reply__muted">A link is good for 48 hours and opens one question. Ask the warehouse for a new one.</p>}
    </div>
  )
}

function Question({ card: initial, token }: { card: SupplierReplyCard; token: string }) {
  const [card, setCard] = useState(initial)
  const [answer, setAnswer] = useState<SupplierAnswer | null>(null)
  const [date, setDate] = useState('')
  const [note, setNote] = useState('')
  const send = useMutation({
    mutationFn: () => door(token, { answer: answer!, date: answer === 'new-date' ? date : null, note: note.trim() || null }),
    onSuccess: setCard,
  })
  const ready = answer != null && (answer !== 'new-date' || date !== '') && !send.isPending

  return (
    <>
      <p className="reply__from">{card.warehouse.name} · {card.warehouse.city}</p>
      <h1 className="reply__question">{card.question}</h1>
      <p className="reply__about">
        To {card.supplierName}: {card.truck}
        {card.committedDeliveryDate && <>, committed for {fmtDay(card.committedDeliveryDate)}</>}
        {card.pastDue && card.daysOverdue > 0 && <span className="reply__late"> · {card.daysOverdue} {card.daysOverdue === 1 ? 'day' : 'days'} past that date</span>}
      </p>

      <section className="reply__cargo" aria-label="What the truck carries">
        <h2>On the truck</h2>
        <ul>
          {card.cargo.map((c) => <li key={c.item}><span>{c.itemName}</span><span className="num">{fmtInt(c.quantity)}</span></li>)}
        </ul>
      </section>

      {card.canAnswer ? (
        <form className="reply__form" onSubmit={(e) => { e.preventDefault(); if (ready) send.mutate() }}>
          <fieldset>
            <legend>Your answer</legend>
            {card.answers.map((a) => (
              <label key={a} className={`reply__choice${answer === a ? ' is-on' : ''}`}>
                <input type="radio" name="answer" value={a} checked={answer === a} onChange={() => setAnswer(a)} />
                {ANSWER_LABEL[a]}
              </label>
            ))}
          </fieldset>
          {answer === 'new-date' && (
            <label className="reply__field">
              The day it arrives
              <input type="date" required min={card.earliestDate} max={card.latestDate} value={date} onChange={(e) => setDate(e.target.value)} />
            </label>
          )}
          <label className="reply__field">
            A note for the warehouse <span className="reply__muted">(optional)</span>
            <textarea rows={3} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="The driver was held at the state line…" />
          </label>
          {send.isError && <p className="reply__error" role="alert">{send.error.message}</p>}
          <button type="submit" className="btn btn-primary reply__send" disabled={!ready}>
            {send.isPending ? 'Sending…' : 'Send the answer'}
          </button>
          {card.linkExpiresAt && <p className="reply__muted">This link works until {fmtMoment(card.linkExpiresAt)}.</p>}
        </form>
      ) : (
        <section className="reply__done" role="status">
          <p className="reply__message">{card.message}</p>
          {card.answered && (
            <p className="reply__muted">
              Answered {fmtMoment(card.answered.at)}: {ANSWER_LABEL[card.answered.answer].toLowerCase()}
              {card.answered.date && `, ${fmtDay(card.answered.date)}`}
              {card.answered.note && ` · “${card.answered.note}”`}
            </p>
          )}
        </section>
      )}
    </>
  )
}
