// The menu in the corner of the header: every screen of the desk a click away, and
// how the events reach this screen (live over a socket, or asked for every 15 seconds).

import { useEffect, useId, useRef, useState } from 'react'
import { NavLink, useLocation } from 'react-router-dom'
import { API_BASE, signOut, signedInUser } from '../api/client'
import { useEventsLink } from '../api/events'
import { EventsLinkBadge } from './LiveEvents'
import './PagesMenu.css'

type Entry = { to: string; label: string; code?: string; external?: boolean }

const GROUPS: { title: string; pages: Entry[] }[] = [
  {
    title: 'The morning',
    pages: [
      { to: '/', label: 'Today' },
      { to: '/tour', label: 'See how it works · 90 s' },
      { to: '/night', label: 'Night shift', code: 'NGT' },
      { to: '/alerts', label: 'Alerts' },
      { to: '/issues', label: 'Issues', code: 'ISS' },
      { to: '/tasks', label: 'Calls to make', code: 'TSK' },
    ],
  },
  {
    title: 'The warehouse',
    pages: [
      { to: '/pick', label: 'On the floor' },
      { to: '/lots', label: 'Pick next lot', code: 'LOT' },
      { to: '/writeoff', label: 'Write-off list', code: 'EXP' },
      { to: '/humidity', label: 'Humidity', code: 'HUM' },
      { to: '/baskets', label: 'Baskets at risk', code: 'BSK' },
    ],
  },
  {
    title: 'Suppliers and stores',
    pages: [
      { to: '/suppliers', label: 'Suppliers', code: 'SUP' },
      { to: '/requests', label: 'Questions to suppliers', code: 'ASK' },
      { to: '/map', label: 'Trucks on the road', code: 'MAP' },
      { to: '/stores', label: 'Store deliveries', code: 'STR' },
    ],
  },
  {
    title: 'Ahead',
    pages: [
      { to: '/portfolio', label: 'What to pay for tonight', code: 'BUY' },
      { to: '/advent', label: 'Advent calendar' },
    ],
  },
  {
    title: 'About the desk',
    pages: [
      { to: '/contest', label: 'Contest checklist', code: 'JDG' },
      { to: 'docs/index.html', label: 'API docs', external: true },
    ],
  },
]

export function PagesMenu() {
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const panelId = useId()
  const { pathname } = useLocation()
  const events = useEventsLink()
  // Only an account given on the sign-in screen can be signed out of
  const user = signedInUser()

  // A page chosen, or another way to a screen: the menu closes
  useEffect(() => setOpen(false), [pathname])

  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return
      setOpen(false)
      // Back to the button that opened it (the first button of the box)
      box.current?.querySelector<HTMLButtonElement>('button')?.focus()
    }
    const onDown = (e: PointerEvent) => !box.current?.contains(e.target as Node) && setOpen(false)
    document.addEventListener('keydown', onKey)
    document.addEventListener('pointerdown', onDown)
    return () => {
      document.removeEventListener('keydown', onKey)
      document.removeEventListener('pointerdown', onDown)
    }
  }, [open])

  return (
    <div className="pages" ref={box}>
      <button
        type="button"
        className="pages__button"
        aria-expanded={open}
        aria-controls={panelId}
        onClick={() => setOpen(!open)}
      >
        <svg viewBox="0 0 24 24" aria-hidden>
          <path d="M4 7h16M4 12h16M4 17h16" />
        </svg>
        <span className="pages__label">Menu</span>
      </button>

      {open && (
        <nav className="pages__panel" id={panelId} aria-label="All pages">
          <div className="pages__groups">
            {GROUPS.map((g) => (
              <section key={g.title} className="pages__group">
                <h2 className="pages__title">{g.title}</h2>
                <ul>
                  {g.pages.map((p) => (
                    <li key={p.to}>
                      {p.external ? (
                        <a href={p.to} className="pages__link" onClick={() => setOpen(false)}>{p.label}</a>
                      ) : (
                        <NavLink to={p.to} end={p.to === '/'} className="pages__link" onClick={() => setOpen(false)}>
                          {p.label}
                          {p.code && <span className="pages__code mono">{p.code}</span>}
                        </NavLink>
                      )}
                    </li>
                  ))}
                </ul>
              </section>
            ))}
          </div>
          <AiAssistant />
          {events !== 'off' && (
            <div className="pages__foot">
              <span>Events reach this screen</span>
              <EventsLinkBadge />
            </div>
          )}
          {user && (
            <div className="pages__foot">
              <span>Signed in as <strong>{user}</strong></span>
              <button type="button" className="btn btn-small" onClick={signOut}>Sign out</button>
            </div>
          )}
        </nav>
      )}
    </div>
  )
}

/**
 * Connect an AI assistant: the MCP address of this desk (POST /mcp) to copy, and the
 * line for Claude Code. The account is the one of the desk; its password is not shown,
 * the person puts their own in.
 */
function AiAssistant() {
  const url = `${location.origin}${API_BASE}/mcp`
  const [copied, setCopied] = useState<'url' | 'cmd' | null>(null)
  const cmd = `claude mcp add --transport http advent-desk ${url} \\\n  --header "Authorization: Basic $(printf 'user:password' | base64)"`
  const copy = async (what: 'url' | 'cmd', text: string) => {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(what)
      setTimeout(() => setCopied(null), 1500)
    } catch {
      // No clipboard (an old browser, or no permission): the text is there to select
    }
  }
  return (
    <section className="pages__ai" aria-label="Connect an AI assistant">
      <h2 className="pages__title">Connect an AI assistant</h2>
      <p className="pages__ai-note">
        Claude, an IDE or an agent of your own reads what Sam reads over MCP, with the same account as the desk.
      </p>
      <div className="pages__ai-row">
        <code className="pages__ai-url">{url}</code>
        <button type="button" className="btn btn-small" onClick={() => copy('url', url)}>{copied === 'url' ? 'Copied' : 'Copy'}</button>
      </div>
      <details className="pages__ai-more">
        <summary>For Claude Code</summary>
        <pre className="pages__ai-cmd">{cmd}</pre>
        <button type="button" className="btn btn-small" onClick={() => copy('cmd', cmd)}>{copied === 'cmd' ? 'Copied' : 'Copy the command'}</button>
      </details>
    </section>
  )
}
