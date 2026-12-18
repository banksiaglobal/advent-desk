import { useHumidityHistory } from '../api/hooks'
import type { HumidityHistory } from '../api/types'
import { Forecast } from '../components/Forecast'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtInt, fmtPct, parseDay, plural, fmtDay } from '../lib/format'
import './Humidity.css'

type Day = HumidityHistory['days'][number]

/**
 * Humidity at the warehouse: the week ahead with the alert first (GET /humidity), then
 * the history of the own dataset (GET /humidity/history).
 */
export function HumidityPage() {
  const history = useHumidityHistory()

  if (history.isPending) return <div className="page"><Loading /></div>
  if (history.isError) return <div className="page"><ErrorState error={history.error} /></div>

  const { data, sample } = history.data
  return (
    <div className="page">
      <PageHeader code="HUM" title="Humidity" sample={sample}>
        Cookies and candy canes go soft in damp air. The week ahead at {data.location.name}, and how damp
        the air has been.
      </PageHeader>

      <Forecast />

      <h2 className="hum-past">How damp it has been</h2>
      {data.days.length > 0 && (
        <p className="hum-past__period muted">
          The history of the own dataset: {data.rangeLabel}, {plural(data.days.length, 'day')} up to {fmtDay(data.to)}.
        </p>
      )}

      {data.days.length === 0 ? (
        <section className="panel">
          <p className="muted">No humidity readings are loaded for this warehouse.</p>
        </section>
      ) : (
        <>
          <section className="hum-top">
            <div className="hum-total paper">
              <span className="hum-total__eyebrow">Damp days</span>
              <span className="hum-total__value num">{fmtInt(data.daysAbove)}</span>
              <span>of {plural(data.days.length, 'day')} above {data.threshold}%</span>
              <span className="hum-total__range">{data.rangeLabel}, average {fmtPct(data.averagePct)}</span>
            </div>
            <Conclusion history={data} />
          </section>

          <section className="panel hum-section">
            <div className="section-title">
              <h2>Day by day</h2>
              <span className="hint">
                Bar: average of the day. Thin line: its driest to its dampest hour. Red: above {data.threshold}%.
              </span>
            </div>
            <div className="hum-chart-scroll"><HistoryChart history={data} /></div>
          </section>

          <section className="panel hum-section">
            <div className="section-title">
              <h2>Where to draw the line</h2>
              <span className="hint">Days that would have counted as damp at another threshold.</span>
            </div>
            <Thresholds history={data} />
          </section>
        </>
      )}

      <section className="hum-source">
        <p className="muted">
          {fmtInt(data.readings)} hourly readings from the own dataset of Advent Desk, kept in SCO as the object
          HumidityReading. {data.attribution}.
        </p>
      </section>
    </div>
  )
}

function Conclusion({ history }: { history: HumidityHistory }) {
  const { longestSpell: spell, dampest, threshold } = history
  // A spell that reaches the last day of the history may not be over
  const ongoing = spell != null && spell.to === history.to
  return (
    <div className="hum-conclusion panel">
      <h2>
        {spell == null
          ? `No day above ${threshold}%.`
          : ongoing
            ? 'The dampest stretch is the latest one.'
            : `The longest damp spell was ${spell.label}.`}
      </h2>
      <p>
        {spell != null && (
          <>
            {plural(spell.days, 'day')} in a row above {threshold}%, {spell.label}
            {ongoing ? ', right where the history ends. ' : '. '}
          </>
        )}
        {dampest != null && <>The dampest day was {dampest.label}: {dampest.humidityPct}% on average.</>}
      </p>
    </div>
  )
}

// The right margin holds the label of the threshold line, clear of the bars
const CHART = { width: 720, height: 240, left: 34, right: 34, top: 14, bottom: 26 }

function HistoryChart({ history }: { history: HumidityHistory }) {
  const { days, threshold } = history
  const plotW = CHART.width - CHART.left - CHART.right
  const plotH = CHART.height - CHART.top - CHART.bottom
  const step = plotW / days.length
  const bar = Math.max(1, step * 0.68)
  const y = (pct: number) => CHART.top + plotH - (Math.max(0, Math.min(100, pct)) / 100) * plotH
  const x = (i: number) => CHART.left + i * step + step / 2
  // A tick where a month begins, and under the first day
  const ticks = days
    .map((d, i) => ({ d, i }))
    .filter(({ d, i }) => i === 0 || parseDay(d.date).getUTCDate() === 1)

  return (
    <svg
      className="hum-chart"
      viewBox={`0 0 ${CHART.width} ${CHART.height}`}
      role="img"
      aria-label={`Average humidity of each day, ${history.rangeLabel}: ${history.daysAbove} of ${days.length} days above ${threshold}%`}
    >
      {[0, 50, 100].map((pct) => (
        <g key={pct} className="hum-chart__grid">
          <line x1={CHART.left} x2={CHART.width - CHART.right} y1={y(pct)} y2={y(pct)} />
          <text x={CHART.left - 6} y={y(pct) + 4} textAnchor="end">{pct}%</text>
        </g>
      ))}
      {days.map((d, i) => (
        <g key={d.date} className={d.above ? 'hum-chart__day hum-chart__day--above' : 'hum-chart__day'}>
          <title>{dayHint(d)}</title>
          <line className="hum-chart__range" x1={x(i)} x2={x(i)} y1={y(d.lowPct)} y2={y(d.peakPct)} />
          <rect x={x(i) - bar / 2} width={bar} y={y(d.humidityPct)} height={y(0) - y(d.humidityPct)} rx={1.5} />
        </g>
      ))}
      <g className="hum-chart__threshold">
        <line x1={CHART.left} x2={CHART.width - CHART.right} y1={y(threshold)} y2={y(threshold)} />
        <text x={CHART.width - CHART.right + 5} y={y(threshold) + 4}>{threshold}%</text>
      </g>
      {ticks.map(({ d, i }) => (
        <g key={d.date} className="hum-chart__tick">
          <line x1={x(i) - step / 2} x2={x(i) - step / 2} y1={y(0)} y2={y(0) + 5} />
          <text x={x(i) - step / 2 + 3} y={y(0) + 18}>{d.label}</text>
        </g>
      ))}
    </svg>
  )
}

function dayHint(d: Day) {
  const rain = d.precipitationMm > 0 ? `, ${d.precipitationMm} mm of rain or snow` : ''
  return `${d.label}: ${d.humidityPct}% on average, ${d.lowPct}% to ${d.peakPct}% through the day, ${d.temperatureC} °C${rain}`
}

function Thresholds({ history }: { history: HumidityHistory }) {
  const total = history.days.length
  const cols = { ['--cols' as string]: '0.6fr 2.4fr 0.8fr 0.8fr' }
  return (
    <div className="grid-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <span>Threshold</span>
        <span>Share of days</span>
        <span className="right">Damp days</span>
        <span className="right">Of all days</span>
      </div>
      {history.thresholds.map((t) => (
        <div
          key={t.threshold}
          className={t.threshold === history.threshold ? 'grid-table__row grid-table__row--hi hum-threshold' : 'grid-table__row hum-threshold'}
          style={cols}
        >
          <span className="num mono">
            {t.threshold}%{t.threshold === history.threshold && <small className="muted"> now</small>}
          </span>
          <span className="hum-threshold__track"><i style={{ width: `${(t.daysAbove / total) * 100}%` }} /></span>
          <span className="right num">{fmtInt(t.daysAbove)}</span>
          <span className="right num">{fmtPct((t.daysAbove / total) * 100)}</span>
        </div>
      ))}
    </div>
  )
}
