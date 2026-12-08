import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { useWriteoff, useWriteoffAction } from '../api/hooks'
import type { WriteoffResult } from '../api/types'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtDay, fmtInt, plural } from '../lib/format'
import { PREVIEW_LOCKED, usePreviewDay } from '../lib/preview'
import './Writeoff.css'

export function WriteoffPage() {
  const writeoff = useWriteoff()
  const action = useWriteoffAction()
  const ahead = !!usePreviewDay()
  const lots = writeoff.data?.data.lots
  // Every lot is selected when the list first arrives (also from the cache, so the
  // first frame never says "0 lots")
  const [selected, setSelected] = useState<Set<string>>(() => new Set(lots?.map((l) => l.lotId)))
  const initialised = useRef(!!lots)
  const [confirming, setConfirming] = useState(false)
  const [done, setDone] = useState<WriteoffResult | null>(null)

  // When the list changes later (a refetch, a lot expired overnight, somebody else
  // wrote one off) Sam's choice stays: lots that left the list drop out, new lots
  // come in unticked, and an open confirmation closes because its numbers are stale.
  useEffect(() => {
    if (!lots) return
    if (!initialised.current) {
      initialised.current = true
      setSelected(new Set(lots.map((l) => l.lotId)))
      return
    }
    setSelected((prev) => new Set(lots.filter((l) => prev.has(l.lotId)).map((l) => l.lotId)))
    setConfirming(false)
  }, [lots])

  if (writeoff.isPending) return <div className="page"><Loading /></div>
  if (writeoff.isError) return <div className="page"><ErrorState error={writeoff.error} /></div>

  const { data, sample } = writeoff.data
  const chosen = data.lots.filter((l) => selected.has(l.lotId))
  const chosenUnits = chosen.reduce((a, l) => a + l.quantity, 0)
  const all = chosen.length === data.lots.length

  const toggle = (id: string) => {
    const next = new Set(selected)
    if (next.has(id)) next.delete(id)
    else next.add(id)
    setSelected(next)
  }

  // Always name the lots: without a list the server writes off whatever is expired
  // at that moment, including lots Sam has not seen on this screen
  const submit = () => {
    action.mutate(chosen.map((l) => l.lotId), {
      onSuccess: (result) => {
        setDone(result.data)
        setConfirming(false)
      },
    })
  }

  return (
    <div className="page">
      <PageHeader code="EXP" title="Write-off list" sample={sample}>
        Expired lots stay on the shelves until somebody pulls them. Nothing here goes away by itself.
      </PageHeader>

      {done && (
        <div className="writeoff__done" role="status">
          <strong>Written off {plural(done.lotCount, 'lot')}, {fmtInt(done.totalQuantity)} units.</strong>{' '}
          {done.remaining.lotCount === 0
            ? 'The shelves are clean.'
            : `${plural(done.remaining.lotCount, 'lot')} (${fmtInt(done.remaining.totalQuantity)} units) still to go.`}
        </div>
      )}

      <div className="writeoff__layout">
        <section className="panel">
          {data.lots.length === 0 ? (
            <div className="writeoff__empty">
              <h2>Nothing expired on the shelves.</h2>
              <p className="muted">
                Check again tomorrow, or see which lots are <Link to="/lots">too close to ship</Link>.
              </p>
            </div>
          ) : (
            <LotsTable lots={data.lots} selected={selected} toggle={toggle} setAll={(on) => setSelected(new Set(on ? data.lots.map((l) => l.lotId) : []))} />
          )}
        </section>

        <aside className="writeoff__side">
          <section className="writeoff__total paper">
            <span className="writeoff__eyebrow">To write off</span>
            <span className="writeoff__units num">{fmtInt(data.totalQuantity)}</span>
            <span>units in {plural(data.lotCount, 'lot')}</span>
            {data.lots.length > 0 && !confirming && (
              <button
                type="button"
                className="btn btn-primary writeoff__button"
                disabled={chosen.length === 0 || sample || ahead}
                onClick={() => setConfirming(true)}
                title={ahead ? PREVIEW_LOCKED : sample ? 'Sample data, nothing to write off' : undefined}
              >
                Write off {all ? 'all' : chosen.length} {chosen.length === 1 ? 'lot' : 'lots'}
              </button>
            )}
            {confirming && (
              <div className="writeoff__confirm">
                <p>
                  {fmtInt(chosenUnits)} units from {plural(chosen.length, 'lot')} go to zero in Supply Chain Orchestrator.
                  This cannot be undone here.
                </p>
                <div className="writeoff__confirm-buttons">
                  <button type="button" className="btn btn-primary" onClick={submit} disabled={action.isPending}>
                    {action.isPending ? 'Writing off…' : 'Yes, write off'}
                  </button>
                  <button type="button" className="btn writeoff__cancel" onClick={() => setConfirming(false)} disabled={action.isPending}>
                    Cancel
                  </button>
                </div>
              </div>
            )}
            {action.isError && <ErrorState error={action.error} title="Nothing was written off" />}
          </section>

          <section className="panel writeoff__history">
            <h3>Written off so far</h3>
            <p>
              <span className="num">{fmtInt(data.writtenOff.totalQuantity)}</span> units in{' '}
              {plural(data.writtenOff.lotCount, 'lot')}
            </p>
          </section>
        </aside>
      </div>
    </div>
  )
}

function LotsTable({ lots, selected, toggle, setAll }: {
  lots: WriteoffResult['lots']
  selected: Set<string>
  toggle: (id: string) => void
  setAll: (on: boolean) => void
}) {
  const cols = { ['--cols' as string]: '28px 1.1fr 2fr 0.9fr 0.9fr 0.8fr' }
  return (
    <div className="grid-table">
      <div className="grid-table__row grid-table__row--head" style={cols}>
        <input
          type="checkbox"
          aria-label="Select every lot"
          checked={lots.length > 0 && lots.every((l) => selected.has(l.lotId))}
          ref={(el) => {
            if (el) el.indeterminate = lots.some((l) => selected.has(l.lotId)) && !lots.every((l) => selected.has(l.lotId))
          }}
          onChange={(e) => setAll(e.target.checked)}
        />
        <span>Lot</span><span>Item</span><span className="right">Quantity</span><span>Expired</span><span className="right">Days ago</span>
      </div>
      {lots.map((l) => (
        <label key={l.lotId} className="grid-table__row writeoff__row" style={cols}>
          <input type="checkbox" checked={selected.has(l.lotId)} onChange={() => toggle(l.lotId)} />
          <span className="mono">{l.lotCode}</span>
          <span>{l.itemName}</span>
          <span className="right num">{fmtInt(l.quantity)}</span>
          <span>{fmtDay(l.expirationDate)}</span>
          <span className="right num writeoff__ago">{l.daysAgo}</span>
        </label>
      ))}
    </div>
  )
}
