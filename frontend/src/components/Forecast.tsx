// The week ahead at the warehouse (GET /humidity): the alert, the goods that go soft
// first, the days one by one and the threshold Sam can move (PUT /humidity/threshold).

import { useId, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { useHumidity, useSetHumidityThreshold } from '../api/hooks'
import type { Humidity } from '../api/types'
import { fmtDay, fmtInt, fmtMoment, plural } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import { ErrorState, Loading, SampleBadge } from './ui'
import './Forecast.css'

type Day = Humidity['forecast'][number]

const MIN = 40
const MAX = 100

/** "Tue 15", "Tue 15 and Wed 16", "Tue 15, Wed 16 and Thu 17" */
function listDays(days: Day[]) {
  const labels = days.map((d) => d.label)
  return labels.length < 2 ? labels.join('') : `${labels.slice(0, -1).join(', ')} and ${labels[labels.length - 1]}`
}

export function Forecast() {
  const humidity = useHumidity()

  if (humidity.isPending) return <section className="panel fc-loading"><Loading what="Reading the forecast" /></section>
  if (humidity.isError) return <section className="panel"><ErrorState error={humidity.error} title="No forecast" /></section>

  const { data, sample } = humidity.data
  const damp = data.forecast.filter((d) => d.above)

  return (
    <section className="fc" aria-label="The week ahead">
      <div className={`fc-alert paper ${damp.length ? 'fc-alert--damp' : ''}`}>
        <span className="fc-alert__eyebrow">
          The week ahead
          {data.scenario === 'storm' && <span className="fc-storm" title="The days come from a scenario file of the own dataset, not from the weather service">storm drill</span>}
          {sample && <SampleBadge />}
        </span>

        {data.forecast.length === 0 ? (
          <p className="fc-alert__text">The forecast has not arrived yet.</p>
        ) : damp.length ? (
          <>
            <p className="fc-alert__text">{plural(damp.length, 'damp day')} ahead</p>
            <p className="fc-alert__sub">
              Above {data.threshold}% on {listDays(damp)}.
              {data.peak?.humidityPct != null && <> Dampest: {data.peak.label ?? fmtDay(data.peak.date)}, {data.peak.humidityPct}%.</>}
            </p>
          </>
        ) : (
          <>
            <p className="fc-alert__text">No damp day ahead</p>
            <p className="fc-alert__sub">
              Every day of the next {data.forecast.length} stays at or below {data.threshold}%.
            </p>
          </>
        )}

        {damp.length > 0 && data.softGoods.length > 0 && (
          <div className="fc-soft">
            <h3>Goes soft first</h3>
            <ul>
              {data.softGoods.map((g) => (
                <li key={g.item}>
                  <Link to={`/lots?item=${encodeURIComponent(g.item)}`}>{g.itemName}</Link>
                  <span className="num">{fmtInt(g.quantity)}</span>
                </li>
              ))}
            </ul>
          </div>
        )}

        <ThresholdForm key={data.threshold} threshold={data.threshold} kpiName={data.kpi?.name} />
      </div>

      <div className="panel fc-week">
        <div className="section-title">
          <h2>{data.forecast.length ? `The next ${data.forecast.length} days` : 'The days ahead'}</h2>
          <span className="hint">Bar: average of the day. Thin line: driest to dampest hour. Mark: {data.threshold}%.</span>
        </div>
        {data.forecast.length === 0 ? (
          <p className="muted">The server reads the weather service every hour. The days show up here once it has.</p>
        ) : (
          <ol className="fc-days">
            {data.forecast.map((d) => <ForecastDay key={d.date} day={d} threshold={data.threshold} />)}
          </ol>
        )}
        <p className="fc-source muted">
          {data.scenario === 'storm'
            ? 'Storm drill: the days come from a scenario file of the own dataset, so the alert shows in a dry week too.'
            : `${(data.attribution ?? 'Forecast from the weather service').replace(/\.?$/, '.')}`}
          {data.fetchedAt && <> Read {fmtMoment(data.fetchedAt)}.</>}
        </p>
      </div>
    </section>
  )
}

function ForecastDay({ day: d, threshold }: { day: Day; threshold: number }) {
  const pct = (n: number) => `${Math.max(0, Math.min(100, n))}%`
  const range = d.lowPct != null && d.peakPct != null
  const hint = [
    `${d.label}: ${d.humidityPct}% on average`,
    range && `${d.lowPct}% to ${d.peakPct}% through the day`,
    d.temperatureC != null && `${d.temperatureC} °C`,
    d.precipitationMm ? `${d.precipitationMm} mm of rain or snow` : null,
  ].filter(Boolean).join(', ')

  return (
    <li className={`fc-day ${d.above ? 'fc-day--above' : ''}`} title={hint}>
      <span className="fc-day__label">{d.label}</span>
      <span className="fc-day__gauge" aria-hidden>
        {range && <i className="fc-day__range" style={{ bottom: pct(d.lowPct!), height: pct(d.peakPct! - d.lowPct!) }} />}
        <i className="fc-day__fill" style={{ height: pct(d.humidityPct) }} />
        <i className="fc-day__mark" style={{ bottom: pct(threshold) }} />
      </span>
      <span className="fc-day__pct num">{d.humidityPct}%</span>
      <span className="fc-day__weather">
        {d.temperatureC != null && <span>{Math.round(d.temperatureC)} °C</span>}
        {d.precipitationMm ? <span>{d.precipitationMm} mm</span> : null}
      </span>
    </li>
  )
}

/** Moves the alert: the warning threshold of the SCO KPI behind it */
function ThresholdForm({ threshold, kpiName }: { threshold: number; kpiName?: string }) {
  const save = useSetHumidityThreshold()
  const ahead = !!usePreviewDay()
  const [value, setValue] = useState(String(threshold))
  const id = useId()
  const n = Number(value)
  const valid = Number.isInteger(n) && n >= MIN && n <= MAX
  const changed = valid && n !== threshold

  function submit(e: FormEvent) {
    e.preventDefault()
    if (changed) save.mutate(n)
  }

  return (
    <form className="fc-threshold" onSubmit={submit}>
      <label htmlFor={id}>Alert when a day is above</label>
      <span className="fc-threshold__field">
        <input
          id={id}
          type="number"
          inputMode="numeric"
          min={MIN}
          max={MAX}
          step={1}
          value={value}
          onChange={(e) => { setValue(e.target.value); save.reset() }}
        />
        <span>%</span>
        <button
          type="submit"
          className="btn btn-small btn-primary"
          disabled={!changed || save.isPending || ahead}
          title={ahead ? PREVIEW_LOCKED : undefined}
        >
          {save.isPending ? 'Saving…' : 'Save'}
        </button>
      </span>
      {!valid && <span className="fc-threshold__note fc-threshold__note--bad">A whole number from {MIN} to {MAX}.</span>}
      {valid && (
        <span className="fc-threshold__note">
          Stored in SCO as the warning threshold of the KPI <span className="mono">{kpiName ?? 'WarehouseHumidityHigh'}</span>.
        </span>
      )}
      {save.isError && <ErrorState error={save.error} title="The threshold was not saved" />}
    </form>
  )
}
