// Was the model right? (GET /model/late-delivery/accuracy): what the late-delivery model
// said about the trucks of the last weeks against how they arrived. Never the model in
// use asked about deliveries it learned from: the server says what it compared on, and
// that sentence is shown as it is. Too few deliveries: no percentages, only why.

import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useLateAccuracy } from '../api/hooks'
import type { ModelAccuracy as Accuracy, ModelAccuracyBand, ModelAccuracyShare } from '../api/types'
import { fmtDay, fmtInt, fmtMoment, fmtPct } from '../lib/format'
import { ErrorState, Loading, SampleBadge } from './ui'
import '../pages/Issues.css'
import './ModelAccuracy.css'

const PERIODS = [
  { weeks: 1, label: 'Last week' },
  { weeks: 2, label: '2 weeks' },
  { weeks: 4, label: '4 weeks' },
]

export function ModelAccuracy() {
  const [weeks, setWeeks] = useState(1)
  const accuracy = useLateAccuracy(weeks)

  return (
    <section className="panel acc" aria-label="Was the model right?" id="model-accuracy">
      <div className="section-title">
        <h2>Was the model right?</h2>
        <div className="iss-filter" role="group" aria-label="Period">
          {PERIODS.map((p) => (
            <button
              key={p.weeks}
              type="button"
              className={`iss-filter__btn ${weeks === p.weeks ? 'iss-filter__btn--on' : ''}`}
              aria-pressed={weeks === p.weeks}
              onClick={() => setWeeks(p.weeks)}
            >
              {p.label}
            </button>
          ))}
        </div>
      </div>
      {accuracy.isPending ? <Loading what="Comparing" /> : accuracy.isError ? <ErrorState error={accuracy.error} /> : (
        <Comparison a={accuracy.data.data} sample={accuracy.data.sample} stale={accuracy.isPlaceholderData} />
      )}
    </section>
  )
}

function Comparison({ a, sample, stale }: { a: Accuracy; sample: boolean; stale: boolean }) {
  return (
    <div className={`acc__body${stale ? ' acc__body--stale' : ''}`} aria-busy={stale}>
      <p className="acc__summary">
        {a.summary}
        {sample && <> <SampleBadge /></>}
      </p>
      {/* The model is measured by its own line; the screens may use another one */}
      {a.deskLikelyLatePct != null && a.deskLikelyLatePct !== a.likelyLatePct && (
        <p className="acc__lines muted">
          Measured at the line of the model, {a.likelyLatePct}%. The screens and the alerts call a truck likely late from {a.deskLikelyLatePct}%, as set in <Link to="/alerts">Alerts</Link>.
        </p>
      )}

      {a.enough && a.called && a.notCalled && a.overall ? (
        <>
          <div className="acc__shares">
            <Share
              title={`Called likely late (${a.likelyLatePct}% or more)`}
              share={a.called}
              tone="called"
              said="were late"
            />
            <Share title="Not called" share={a.notCalled} tone="quiet" said="were late all the same" />
            <Share title="Every truck, without the model" share={a.overall} tone="all" said="were late" />
          </div>
          {a.bands.length > 0 && <Bands bands={a.bands} />}
        </>
      ) : (
        <p className="acc__none">{a.reason ?? 'No figures for this period.'}</p>
      )}

      <details className="acc__how">
        <summary>What is compared</summary>
        <p>{a.basis.text}</p>
        <p className="muted">
          {a.basis.from && a.basis.to ? <>Arrivals of {fmtDay(a.basis.from)} to {fmtDay(a.basis.to)}: </> : null}
          {fmtInt(a.basis.rows)} of {fmtInt(a.delivered)} deliveries compared
          {a.basis.leftOut > 0 && <>, {fmtInt(a.basis.leftOut)} left out</>}. Below {a.basis.minRows} no percentage is given.
          Late means after the committed date.
          {a.model && <> The model in use today is <span className="mono">{a.model.trainedModel ?? a.model.name}</span>, trained {fmtMoment(a.model.trainedAt)} on {fmtInt(a.model.trainedOn)} deliveries.</>}
        </p>
      </details>
    </div>
  )
}

function Share({ title, share, tone, said }: { title: string; share: ModelAccuracyShare; tone: 'called' | 'quiet' | 'all'; said: string }) {
  const pct = share.latePct ?? 0
  return (
    <div className={`acc-share acc-share--${tone}`}>
      <span className="acc-share__title">{title}</span>
      <span className="acc-share__pct">{fmtPct(share.latePct)}</span>
      <span className="acc-share__bar" aria-hidden><i style={{ width: `${pct}%` }} /></span>
      <span className="acc-share__sub">{fmtInt(share.late)} of {fmtInt(share.shipments)} {said}</span>
    </div>
  )
}

/** The chance the model gave against the share that was late, band by band */
function Bands({ bands }: { bands: ModelAccuracyBand[] }) {
  return (
    <figure className="acc-bands">
      <figcaption>
        <strong>The chance it gave against what happened</strong>
        <span className="acc-bands__legend">
          <span><i className="acc-bands__key acc-bands__key--said" aria-hidden />chance it gave, on average</span>
          <span><i className="acc-bands__key acc-bands__key--was" aria-hidden />share that was late</span>
        </span>
      </figcaption>
      <table className="acc-bands__table">
        <thead>
          <tr>
            <th scope="col">Chance</th>
            <th scope="col"><span className="acc__hidden">Said and happened</span></th>
            <th scope="col" className="num">Said</th>
            <th scope="col" className="num">Late</th>
            <th scope="col" className="num">Trucks</th>
          </tr>
        </thead>
        <tbody>
          {bands.map((b) => (
            <tr key={b.fromPct}>
              <th scope="row" className="mono">{b.fromPct}–{b.toPct}%</th>
              <td className="acc-bands__track-cell">
                <span className="acc-bands__track" aria-hidden>
                  {b.latePct != null && <i className="acc-bands__was" style={{ width: `${b.latePct}%` }} />}
                  {b.chancePct != null && <i className="acc-bands__said" style={{ left: `${b.chancePct}%` }} />}
                </span>
              </td>
              <td className="num">{fmtPct(b.chancePct)}</td>
              <td className="num">{fmtPct(b.latePct)}</td>
              <td className="num muted">{fmtInt(b.shipments)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <p className="acc-bands__hint muted">An honest model has the mark at the end of the bar: of the trucks it gave about 60%, about 60 in 100 were late.</p>
    </figure>
  )
}
