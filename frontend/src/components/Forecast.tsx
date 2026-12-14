// The week ahead at the warehouse (GET /humidity): the alert, the goods that go soft
// first, the days one by one and the threshold Sam can move (PUT /humidity/threshold).
// And the storm week, played: the damp week of the own dataset in place of the
// forecast (GET /humidity?scenario=storm), with what the desk would do about it.
// The play is a preview of this screen: the server stores nothing and SCO raises
// no issue, and it ends when Sam leaves the screen.

import { useId, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { useHumidity, useSetHumidityThreshold, useStormHumidity, useStormToday } from '../api/hooks'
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

/** For the Save of the threshold while the storm week is played */
const PLAY_LOCKED = 'The storm week is only played. Go back to the forecast to move the threshold.'

export function Forecast() {
  const forecast = useHumidity()
  const [playing, setPlaying] = useState(false)
  const storm = useStormHumidity(playing)

  if (forecast.isPending) return <section className="panel fc-loading"><Loading what="Reading the forecast" /></section>
  if (forecast.isError) return <section className="panel"><ErrorState error={forecast.error} title="No forecast" /></section>

  // The forecast stays on the screen until the storm week has arrived
  const played = playing && !!storm.data
  const { data, sample } = played ? storm.data : forecast.data
  const damp = data.forecast.filter((d) => d.above)
  // A desk that is switched to the storm scenario shows it already
  const canPlay = forecast.data.data.scenario !== 'storm'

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

        <ThresholdForm key={data.threshold} threshold={data.threshold} kpiName={data.kpi?.name} locked={played ? PLAY_LOCKED : undefined} />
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

      {canPlay && (
        <div className={`fc-play ${played ? 'fc-play--on' : ''}`}>
          <button
            type="button"
            className={`btn btn-small ${played ? '' : 'btn-primary'}`}
            aria-pressed={playing}
            onClick={() => setPlaying(!playing)}
            disabled={playing && storm.isPending}
          >
            {played ? '← Back to the forecast' : playing && storm.isPending ? 'Reading the storm week…' : <><span aria-hidden>▶</span> Play the storm week</>}
          </button>
          <p className="fc-play__text" role="status">
            {played
              ? 'A drill: the damp week of the own dataset stands in for the forecast, on this screen only. Nothing is stored, and SCO raises no issue.'
              : 'What does the desk do when a damp week comes? Play the storm week of the own dataset. It is a preview and changes nothing.'}
          </p>
          {playing && storm.isError && <ErrorState error={storm.error} title="No storm week" />}
        </div>
      )}
      {played && <StormDesk storm={data} />}
    </section>
  )
}

/**
 * What the desk would do in the storm week: the coupon and the to-do of Today, as
 * GET /today answers for the played scenario, and the issues SCO would raise.
 */
function StormDesk({ storm }: { storm: Humidity }) {
  const today = useStormToday(true)
  const coupon = today.data?.data.coupons.find((c) => c.code === 'HUM')
  const todo = today.data?.data.todos.find((t) => t.target === 'humidity')
  const damp = storm.forecast.filter((d) => d.above).length

  return (
    <section className="panel fc-would" aria-label="What the desk would do">
      <div className="section-title">
        <h2>What the desk would do</h2>
        <span className="hint">If this week were the forecast{today.data?.sample && <> <SampleBadge /></>}</span>
      </div>
      {today.isPending ? <Loading what="Asking the desk" /> : today.isError ? <ErrorState error={today.error} /> : (
        <ul className="fc-would__list">
          {coupon && (
            <li>
              <span className="fc-would__where">Coupon on Today</span>
              <span><strong>{coupon.label}: {coupon.display}</strong> <span className="fc-would__note">{coupon.note}</span></span>
            </li>
          )}
          <li>
            <span className="fc-would__where">To-do list</span>
            {todo
              ? <span><strong>{todo.title}</strong> <span className="fc-would__note">{todo.why}</span></span>
              : <span>No to-do: no day of this week is above {storm.threshold}%.</span>}
          </li>
          <li>
            <span className="fc-would__where">Issues in SCO</span>
            <span>
              {damp > 0
                ? <><strong>{damp === 1 ? 'One issue for the damp day' : `${damp} issues, one for each damp day`}</strong> <span className="fc-would__note">raised by SCO from the KPI <span className="mono">HumidityDampDays</span>, each with what to do about it.</span></>
                : 'None: SCO raises an issue for a damp day only.'}
            </span>
          </li>
        </ul>
      )}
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
function ThresholdForm({ threshold, kpiName, locked }: { threshold: number; kpiName?: string; locked?: string }) {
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
          disabled={!changed || save.isPending || ahead || !!locked}
          title={ahead ? PREVIEW_LOCKED : locked}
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
