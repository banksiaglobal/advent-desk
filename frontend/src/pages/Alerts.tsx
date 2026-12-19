// All the alerts of the desk, and what raises them and where they go: the two
// thresholds (PUT /alerts/settings), the e-mail and Telegram channels with a test
// message (POST /alerts/test), and the notifications of this browser.

import { useState, type FormEvent } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useAlerts, useAlertSettings, useMarkAlertsRead, useSetAlertSettings, useTestAlertChannel } from '../api/hooks'
import type { AlertChannel, AlertSettings } from '../api/types'
import { AlertCard, useOpenAlert } from '../components/Alerts'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtMoment } from '../lib/format'
import { canNotify, notifyPermission, askToNotify } from '../lib/notify'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import '../components/Alerts.css'

export function AlertsPage() {
  const [params, setParams] = useSearchParams()
  const onlyUnread = params.get('show') !== 'all'
  const alerts = useAlerts(onlyUnread ? { unread: 'true' } : {})
  const mark = useMarkAlertsRead()
  const ahead = !!usePreviewDay()
  const openAlert = useOpenAlert()

  return (
    <div className="page alerts-page">
      <PageHeader title="Alerts" sample={alerts.data?.sample}>
        The desk raises an alert when a truck is likely late, a lot can no longer ship,
        the air gets damp or a supplier breaks a promise. One cause, one alert.
      </PageHeader>

      <div className="alerts-page__layout">
        <section className="panel">
          <div className="section-title alerts-page__bar">
            <h2>{onlyUnread ? 'Unread' : 'All alerts'}</h2>
            {alerts.data && <span className="hint">{alerts.data.data.unread} unread of {alerts.data.data.total}</span>}
            <div className="alerts-page__tools">
              <div className="iss-filter" role="group" aria-label="Show">
                <button type="button" className={`iss-filter__btn ${onlyUnread ? 'iss-filter__btn--on' : ''}`} aria-pressed={onlyUnread} onClick={() => setParams({})}>Unread</button>
                <button type="button" className={`iss-filter__btn ${!onlyUnread ? 'iss-filter__btn--on' : ''}`} aria-pressed={!onlyUnread} onClick={() => setParams({ show: 'all' })}>All</button>
              </div>
              <button
                type="button"
                className="btn"
                onClick={() => mark.mutate({ all: true })}
                disabled={ahead || mark.isPending || !alerts.data?.data.unread}
                title={ahead ? PREVIEW_LOCKED : undefined}
              >
                Mark all read
              </button>
            </div>
          </div>
          {alerts.isPending ? <Loading what="Reading the alerts" />
            : alerts.isError ? <ErrorState error={alerts.error} />
            : alerts.data.data.alerts.length === 0 ? <p className="muted">{onlyUnread ? 'Nothing unread. ' : ''}No alerts to show.</p>
            : <div className="alerts-page__list">{alerts.data.data.alerts.map((a) => <AlertCard key={a.id} alert={a} onOpen={openAlert} full />)}</div>}
        </section>

        <Settings />
      </div>
    </div>
  )
}

function Settings() {
  const settings = useAlertSettings()
  if (settings.isPending) return <section className="panel"><Loading what="Reading the settings" /></section>
  if (settings.isError) return <section className="panel"><ErrorState error={settings.error} /></section>
  const s = settings.data.data
  return (
    <aside className="alerts-page__side">
      <Thresholds thresholds={s.thresholds} />
      <section className="panel">
        <div className="section-title"><h2>Where they go</h2></div>
        <div className="channels">
          <Channel name="email" label="E-mail" channel={s.channels.email} />
          <Channel name="telegram" label="Telegram" channel={s.channels.telegram} />
          <BrowserChannel />
        </div>
      </section>
    </aside>
  )
}

function Thresholds({ thresholds: t }: { thresholds: AlertSettings['thresholds'] }) {
  const save = useSetAlertSettings()
  const ahead = !!usePreviewDay()
  // What Sam typed; null follows the server, so a value saved elsewhere shows up here
  const [lateDraft, setLate] = useState<string | null>(null)
  const [dampDraft, setDamp] = useState<string | null>(null)
  const late = lateDraft ?? String(t.lateChancePct)
  const damp = dampDraft ?? String(t.humidityPct)
  const lateChanged = Number(late) !== t.lateChancePct
  const dampChanged = Number(damp) !== t.humidityPct

  function submit(e: FormEvent) {
    e.preventDefault()
    // Only what changed: the other threshold stays as the server has it
    const thresholds: Partial<AlertSettings['thresholds']> = {}
    if (lateChanged) thresholds.lateChancePct = Number(late)
    if (dampChanged) thresholds.humidityPct = Number(damp)
    save.mutate({ thresholds }, {
      onSuccess: () => {
        setLate(null)
        setDamp(null)
      },
    })
  }

  return (
    <section className="panel">
      <div className="section-title"><h2>When they are raised</h2></div>
      <form className="thresholds" onSubmit={submit}>
        <label>
          <span>A truck on the road is likely late from</span>
          <span className="thresholds__input"><input type="number" min={1} max={100} required value={late} onChange={(e) => setLate(e.target.value)} />% chance</span>
          <small className="thresholds__also">The same line marks a truck likely late on every screen of the desk, not only in the alerts.</small>
        </label>
        <label>
          <span>The air at the dock is damp above</span>
          <span className="thresholds__input"><input type="number" min={40} max={100} required value={damp} onChange={(e) => setDamp(e.target.value)} />% humidity</span>
        </label>
        <p className="thresholds__fixed">
          A lot alerts when it is fewer than <strong>{t.shipWindowDays} days</strong> from its date: the rule of the Lots screen.
        </p>
        <div className="thresholds__go">
          <button type="submit" className="btn btn-primary" disabled={!(lateChanged || dampChanged) || save.isPending || ahead} title={ahead ? PREVIEW_LOCKED : undefined}>
            {save.isPending ? 'Saving…' : 'Save'}
          </button>
          {save.isSuccess && (
            <span className="thresholds__done" role="status">
              Saved.{save.data.data.raised != null && <> The rules looked again: {save.data.data.raised === 0 ? 'no new alert' : `${save.data.data.raised} new ${save.data.data.raised === 1 ? 'alert' : 'alerts'}`}
                {(save.data.data.noLongerTrue ?? 0) > 0 && <>, {save.data.data.noLongerTrue} no longer true</>}.</>}
            </span>
          )}
          {save.isError && <span className="thresholds__error" role="alert">{(save.error as Error).message}</span>}
        </div>
      </form>
    </section>
  )
}

const STATE_LABEL: Record<AlertChannel['state'], string> = { on: 'On', off: 'Off', 'not configured': 'Not configured' }

/** The public name of a Telegram channel (@name) leads to the channel; a masked chat does not */
function Recipient({ name, to }: { name: 'email' | 'telegram'; to: string }) {
  const channel = name === 'telegram' && /^@[A-Za-z0-9_]{4,}$/.test(to)
  return channel
    ? <a className="mono" href={`https://t.me/${to.slice(1)}`} target="_blank" rel="noreferrer">{to} ↗</a>
    : <span className="mono">{to}</span>
}

function Channel({ name, label, channel: c }: { name: 'email' | 'telegram'; label: string; channel: AlertChannel }) {
  const save = useSetAlertSettings()
  const test = useTestAlertChannel()
  const ahead = !!usePreviewDay()

  return (
    <div className={`channel channel--${c.state.replace(' ', '-')}`}>
      <div className="channel__head">
        <span className="channel__name">{label}</span>
        <span className="channel__state">{STATE_LABEL[c.state]}</span>
      </div>
      {c.to && <p className="channel__to">To <Recipient name={name} to={c.to} /></p>}
      {c.lastSentAt && <p className="channel__meta">Last sent {fmtMoment(c.lastSentAt)}</p>}
      {c.lastError && <p className="channel__error">Last error{c.lastErrorAt && <>, {fmtMoment(c.lastErrorAt)}</>}: {c.lastError}</p>}
      {!c.configured && c.hint && <p className="channel__hint">{c.hint}</p>}
      {c.configured && (
        <div className="channel__go">
          {/* A public server keeps its channels: shown, not offered (409 if asked) */}
          {c.locked ? (
            <span className="channel__locked">Kept on by the server</span>
          ) : (
            <button
              type="button"
              className="btn btn-small"
              onClick={() => save.mutate({ channels: { [name]: { enabled: !c.enabled } } })}
              disabled={ahead || save.isPending}
              title={ahead ? PREVIEW_LOCKED : undefined}
            >
              {c.enabled ? 'Switch off' : 'Switch on'}
            </button>
          )}
          <button
            type="button"
            className="btn btn-small"
            onClick={() => test.mutate(name)}
            disabled={ahead || test.isPending}
            title={ahead ? PREVIEW_LOCKED : !c.enabled ? 'The test goes out also while the channel is off' : undefined}
          >
            {test.isPending ? 'Sending…' : 'Send a test'}
          </button>
        </div>
      )}
      {test.isSuccess && (
        <p className={test.data.data.sent ? 'channel__ok' : 'channel__error'} role="status">
          {test.data.data.sent ? 'The test message went out.' : `Not sent: ${test.data.data.error}`}
        </p>
      )}
      {(save.isError || test.isError) && <p className="channel__error" role="alert">{((save.error ?? test.error) as Error).message}</p>}
    </div>
  )
}

/** Notifications of this browser, for an alert that comes while the tab is in the background */
function BrowserChannel() {
  const [permission, setPermission] = useState(notifyPermission())
  const state = !canNotify() ? 'Not available' : permission === 'granted' ? 'On' : permission === 'denied' ? 'Blocked' : 'Off'
  return (
    <div className={`channel channel--${permission === 'granted' ? 'on' : 'off'}`}>
      <div className="channel__head">
        <span className="channel__name">This browser</span>
        <span className="channel__state">{state}</span>
      </div>
      <p className="channel__meta">
        {permission === 'denied'
          ? 'Notifications are blocked for this site. Allow them in the settings of the browser.'
          : 'A notification for an alert that comes while this tab is in the background.'}
      </p>
      {canNotify() && permission === 'default' && (
        <div className="channel__go">
          <button type="button" className="btn btn-small" onClick={() => askToNotify().then(setPermission)}>Allow notifications</button>
        </div>
      )}
    </div>
  )
}
