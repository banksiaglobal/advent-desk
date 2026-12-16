import { useEffect, useId, useRef, useState, type KeyboardEvent as ReactKeyboardEvent } from 'react'
import { Link, useLocation, useNavigate, useParams } from 'react-router-dom'
import { downloadReport } from '../api/client'
import {
  useBaskets, useHumidity, useInbound, useIssues, useItems, useNextLot, useNight, usePortfolio, useShipmentMap,
  useStormHumidity, useSummary, useSuppliers, useToday,
} from '../api/hooks'
import { endTour, startTour, useTour } from '../lib/tour'
import { TodayPage } from '../pages/Today'
import { STEPS, buildStops, urgentItem, urgentSupplier, type Stop } from './tourStops'
import './Tour.css'

// The tour "Monday, 7:45": about ninety seconds through the six decisions Sam makes
// before the huddle. Each stop opens the real screen with the record that is most
// urgent right now (tourStops.ts), puts a ring around the element that matters and
// says in one or two sentences what Sam decides there. It plays by itself, and can
// be paused, stepped and left: ← → Space Esc.
//
// The tour only reads. Where a stop needs a button of the screen pressed (the bell,
// "Seen this before?", "Play the storm week"), it presses that button as Sam would,
// and they only read as well.

/** Room between the ring and the element, and between the element and the edges */
const PAD = 8
const EDGE = 16
/** A stop begins without its ring when the screen has not shown the element by then */
const WAIT_MS = 6000

const reducedMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches

/** #/tour and #/tour/3: starts the tour, from the first decision or the one named */
export function TourStart() {
  const { step } = useParams()
  useEffect(() => {
    startTour(Number(step ?? 1))
  }, [step])
  // The desk as it opens, until the tour has chosen its records and moves on
  return <TodayPage />
}

export function Tour() {
  const tour = useTour()
  if (!tour.active) return null
  return <Player key={tour.run} from={tour.from} />
}

/** Everything the stops are written from, read with the hooks of the screens */
function usePlan(): Stop[] | null {
  const today = useToday()
  const suppliers = useSuppliers()
  const items = useItems()
  const humidity = useHumidity()
  const baskets = useBaskets()
  const issues = useIssues()
  const night = useNight()
  const map = useShipmentMap()
  const portfolio = usePortfolio(null)
  const first = [today, suppliers, items, humidity, baskets, issues, night, map, portfolio]
  const known = first.every((q) => !q.isPending)
  // The brief may take a language model a few seconds: the tour does not wait for it
  const summary = useSummary()

  const supplier = urgentSupplier(today.data?.data, suppliers.data?.data)?.id
  const item = urgentItem(today.data?.data, items.data?.data)
  const inbound = useInbound(supplier)
  const nextLot = useNextLot(known ? item : undefined)
  // The storm week is asked for unless the desk shows it already
  const canPlay = !!humidity.data && humidity.data.data.scenario !== 'storm'
  const storm = useStormHumidity(canPlay)
  const settled = known && [inbound, nextLot, storm].every((q) => !q.isLoading)

  // The plan is made once: a number that changes while the tour plays (an event of
  // the desk reads every screen again) moves no stop
  const [stops, setStops] = useState<Stop[] | null>(null)
  useEffect(() => {
    if (!settled || stops) return
    setStops(buildStops({
      summary: summary.data?.data,
      night: night.data?.data,
      map: map.data?.data,
      portfolio: portfolio.data?.data,
      today: today.data?.data,
      suppliers: suppliers.data?.data,
      inbound: inbound.data?.data,
      items: items.data?.data,
      nextLot: nextLot.data?.data,
      humidity: humidity.data?.data,
      storm: storm.data?.data,
      baskets: baskets.data?.data,
      issues: issues.data?.data,
    }))
  }, [settled, stops, summary.data, night.data, map.data, portfolio.data, today.data, suppliers.data, inbound.data, items.data, nextLot.data, humidity.data, storm.data, baskets.data, issues.data])
  return stops
}

/** Two addresses of the app are the same screen, however their signs are written */
function sameAddress(a: string | null, b: string) {
  try {
    return a != null && decodeURIComponent(a) === decodeURIComponent(b)
  } catch {
    return a === b
  }
}

/** Presses a button of the screen unless it is in the state asked for already */
function press({ button, pressed }: NonNullable<Stop['press']>) {
  const el = document.querySelector<HTMLButtonElement>(button)
  if (!el || el.disabled) return
  const now = el.getAttribute('aria-pressed') ?? el.getAttribute('aria-expanded')
  if (now !== String(pressed)) el.click()
}

function Player({ from }: { from: number }) {
  const stops = usePlan()
  const navigate = useNavigate()
  const location = useLocation()
  // The stop on the screen; stops.length is the closing card
  const [index, setIndex] = useState<number | null>(null)
  const [playing, setPlaying] = useState(true)
  const [hidden, setHidden] = useState(document.hidden)
  // The elements of the stop, once the screen shows them; 'none' when they never came
  const [found, setFound] = useState<HTMLElement[] | 'none' | null>(null)
  const card = useRef<HTMLElement>(null)
  const ring = useRef<HTMLDivElement>(null)
  const titleId = useId()
  // Where the tour was started from, to give the keyboard back afterwards
  const opener = useRef(document.activeElement)

  const stop = stops && index != null && index < stops.length ? stops[index] : null
  const closing = !!stops && index === stops.length

  // The first stop of the decision asked for
  useEffect(() => {
    if (!stops || index != null) return
    const at = stops.findIndex((s) => s.step >= Math.min(from, STEPS))
    setIndex(at < 0 ? 0 : at)
  }, [stops, index, from])

  // Each stop opens its screen. The address the tour expects is remembered: when
  // it becomes another one, Sam went somewhere by himself and the tour is over.
  const route = closing ? '/' : stop?.route
  const expected = useRef<string | null>(null)
  useEffect(() => {
    if (!route) return
    expected.current = route
    navigate(route, { replace: true })
  }, [route, navigate])
  const here = location.pathname + location.search
  useEffect(() => {
    if (expected.current != null && !sameAddress(expected.current, here) && !here.startsWith('/tour')) endTour()
  }, [here])

  // Waits for the screen to show the element of the stop, pressing the button of
  // the stop on the way, then brings the element to where the card leaves it free
  useEffect(() => {
    setFound(null)
    if (!stop) return
    const started = performance.now()
    const look = () => {
      // Only on the screen of the stop: the one before it may still be there
      const onScreen = sameAddress(expected.current, window.location.hash.slice(1))
      if (onScreen && stop.press) press(stop.press)
      const els = onScreen ? [...document.querySelectorAll<HTMLElement>(stop.target)] : []
      if (els.length > 0 && (!stop.ready || document.querySelector(stop.ready))) {
        clearInterval(timer)
        bring(around(els), card.current)
        setFound(els)
      } else if (performance.now() - started > WAIT_MS) {
        clearInterval(timer)
        setFound('none')
      }
    }
    const timer = setInterval(look, 100)
    look()
    return () => clearInterval(timer)
  }, [stop])

  // The ring follows its elements while the page scrolls and the screen settles
  useEffect(() => {
    const els = Array.isArray(found) ? found : null
    const box = ring.current
    if (!box) return
    if (!els) {
      box.style.opacity = '0'
      return
    }
    let frame = 0
    const follow = () => {
      const r = around(els)
      box.style.opacity = els.every((el) => el.isConnected) ? '1' : '0'
      box.style.transform = `translate(${r.left - PAD}px, ${r.top - PAD}px)`
      box.style.width = `${r.width + 2 * PAD}px`
      box.style.height = `${r.height + 2 * PAD}px`
      frame = requestAnimationFrame(follow)
    }
    follow()
    return () => cancelAnimationFrame(frame)
  }, [found])

  // Playing by itself: a stop stays for its time, counted only while it is on the
  // screen, the tour plays and the tab is looked at
  const left = useRef(0)
  useEffect(() => {
    left.current = stop?.ms ?? 0
  }, [stop])
  const running = !!stop && found != null && playing && !hidden
  useEffect(() => {
    if (!running) return
    const since = performance.now()
    const timer = setTimeout(() => setIndex((i) => (i == null ? i : i + 1)), left.current)
    return () => {
      clearTimeout(timer)
      left.current -= performance.now() - since
    }
  }, [running, stop])
  useEffect(() => {
    const seen = () => setHidden(document.hidden)
    document.addEventListener('visibilitychange', seen)
    return () => document.removeEventListener('visibilitychange', seen)
  }, [])

  const last = stops ? stops.length : 0
  const go = (to: number) => setIndex(Math.max(0, Math.min(last, to)))
  const leave = () => {
    endTour()
    const from = opener.current
    if (from instanceof HTMLElement && from.isConnected) from.focus()
  }

  // ← → Space Esc, wherever the keyboard is
  const keys = useRef({ go, leave, index, playing })
  keys.current = { go, leave, index, playing }
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const k = keys.current
      if (e.altKey || e.ctrlKey || e.metaKey) return
      if (e.key === 'Escape') k.leave()
      else if (k.index == null) return
      else if (e.key === 'ArrowRight') k.go(k.index + 1)
      else if (e.key === 'ArrowLeft') k.go(k.index - 1)
      // On a button the space bar presses that button
      else if (e.key === ' ' && !(e.target instanceof HTMLElement && e.target.closest('button, a, input, select, textarea'))) setPlaying(!k.playing)
      else return
      e.preventDefault()
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [])

  // The keyboard starts in the card and stays in it: the screen behind is only shown
  useEffect(() => {
    card.current?.focus()
  }, [])
  const trap = (e: ReactKeyboardEvent) => {
    if (e.key !== 'Tab' || !card.current) return
    const tabs = [...card.current.querySelectorAll<HTMLElement>('button:not(:disabled), a[href]')]
    if (tabs.length === 0) return
    const [first, end] = [tabs[0], tabs[tabs.length - 1]]
    const at = document.activeElement
    if (e.shiftKey && (at === first || at === card.current)) {
      e.preventDefault()
      end.focus()
    } else if (!e.shiftKey && at === end) {
      e.preventDefault()
      first.focus()
    }
  }

  return (
    <div className="tour" role="dialog" aria-modal="true" aria-labelledby={titleId}>
      {/* Over the screen: it is shown, not used, until the tour is left */}
      <div className={`tour__shade ${Array.isArray(found) ? '' : 'tour__shade--dim'}`} />
      <div className={`tour__ring ${closing || !stop ? 'tour__ring--off' : ''}`} ref={ring} aria-hidden />

      <section className={`tour__card ${closing ? 'tour__card--closing' : ''}`} ref={card} tabIndex={-1} onKeyDown={trap}>
        <header className="tour__head">
          <span className="tour__eyebrow">
            Monday, 7:45
            {stop && <span className="tour__count"> · decision {stop.step} of {STEPS}</span>}
          </span>
          <button type="button" className="tour__leave" onClick={leave} aria-label="Leave the tour" title="Leave the tour (Esc)">×</button>
        </header>

        {stops && (
          <ol className="tour__steps" aria-hidden>
            {stops.map((s, i) => (
              <li
                key={i}
                className={[
                  'tour__seg',
                  i > 0 && stops[i - 1].step !== s.step ? 'tour__seg--first' : '',
                  index != null && i < index ? 'tour__seg--done' : '',
                  i === index ? 'tour__seg--now' : '',
                ].join(' ')}
              >
                {i === index && (
                  <i
                    // A new stop starts its bar again
                    key={index}
                    style={{ animationDuration: `${s.ms}ms`, animationPlayState: running ? 'running' : 'paused' }}
                  />
                )}
              </li>
            ))}
          </ol>
        )}

        <div className="tour__say" aria-live="polite">
          {!stops || index == null ? (
            <>
              <h2 id={titleId} className="tour__title">Sam’s Monday morning</h2>
              <p className="tour__text">Opening the desk and picking what is most urgent right now…</p>
            </>
          ) : stop ? (
            <>
              <h2 id={titleId} className="tour__title">{stop.title}</h2>
              <p className="tour__text">{stop.text}</p>
              <p className="tour__behind"><span>Behind it</span> {stop.behind}</p>
            </>
          ) : (
            <Closing titleId={titleId} onLeave={leave} />
          )}
        </div>

        {stops && index != null && (
          <footer className="tour__controls">
            <button type="button" className="btn btn-small" onClick={() => go(index - 1)} disabled={index === 0}>← Back</button>
            {closing ? (
              <button type="button" className="btn btn-small" onClick={() => { setPlaying(true); go(0) }}>↺ Play again</button>
            ) : (
              <button type="button" className="btn btn-small tour__pause" onClick={() => setPlaying(!playing)} aria-pressed={!playing}>
                {playing ? <><span aria-hidden>❚❚</span> Pause</> : <><span aria-hidden>▶</span> Play</>}
              </button>
            )}
            {closing ? (
              <Link to="/" className="btn btn-small btn-primary" onClick={leave}>To the desk →</Link>
            ) : (
              <button type="button" className="btn btn-small btn-primary" onClick={() => go(index + 1)}>Next →</button>
            )}
            <span className="tour__keys" aria-hidden>← → · Space · Esc</span>
          </footer>
        )}
      </section>
    </div>
  )
}

/** The box around all the elements of a stop */
function around(els: HTMLElement[]) {
  const boxes = els.map((el) => el.getBoundingClientRect())
  const left = Math.min(...boxes.map((b) => b.left))
  const top = Math.min(...boxes.map((b) => b.top))
  return {
    left,
    top,
    width: Math.max(...boxes.map((b) => b.right)) - left,
    height: Math.max(...boxes.map((b) => b.bottom)) - top,
  }
}

/**
 * Scrolls the page so that the box stands in the middle of what the card leaves
 * free, or at the top of it when it is taller than that.
 */
function bring(r: { top: number; height: number }, card: HTMLElement | null) {
  const free = (card ? card.getBoundingClientRect().top : window.innerHeight) - EDGE
  const top = r.height + 2 * (PAD + EDGE) <= free ? (free - r.height) / 2 : PAD + EDGE
  window.scrollTo({ top: window.scrollY + r.top - top, behavior: reducedMotion() ? 'auto' : 'smooth' })
}

/** After the last decision: where the rest of the desk is */
function Closing({ titleId, onLeave }: { titleId: string; onLeave: () => void }) {
  const [report, setReport] = useState<'idle' | 'busy' | Error>('idle')

  async function download() {
    setReport('busy')
    try {
      await downloadReport()
      setReport('idle')
    } catch (e) {
      setReport(e instanceof Error ? e : new Error(String(e)))
    }
  }

  return (
    <>
      <h2 id={titleId} className="tour__title">Six decisions, before the coffee is cold</h2>
      <p className="tour__text">That was Sam’s Monday at 7:45. The rest of the desk:</p>
      <ul className="tour__more">
        <li>
          <button type="button" className="tour__link" onClick={download} disabled={report === 'busy'}>
            {report === 'busy' ? 'Making the PDF…' : 'The morning report as a PDF →'}
          </button>
          <span>the same morning on paper, made on the server</span>
          {report instanceof Error && <span className="tour__error" role="alert">{report.message}</span>}
        </li>
        <li>
          <Link to="/requests" className="tour__link" onClick={onLeave}>Questions to suppliers →</Link>
          <span>the desk asks by a link, and the answer comes back on its own</span>
        </li>
        <li>
          <Link to="/pick" className="tour__link" onClick={onLeave}>On the floor →</Link>
          <span>the lot to take, on a phone at the shelf, and its QR labels</span>
        </li>
        <li>
          <span className="tour__link-like">Ask the desk</span>
          <span>the button at the bottom left: any question in plain words</span>
        </li>
        <li>
          <span className="tour__link-like">Menu</span>
          <span>in the top right corner: every screen of the desk, the advent calendar too</span>
        </li>
      </ul>
    </>
  )
}
