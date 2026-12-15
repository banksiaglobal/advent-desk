import { Link, NavLink } from 'react-router-dom'
import { useMeta } from '../api/hooks'
import { API_MODE } from '../api/client'
import { AlertBell } from './Alerts'
import { DayPicker } from './DayPicker'
import { EventsLinkBadge } from './LiveEvents'
import { Snow } from './Snow'
import './Header.css'

export function Header() {
  const meta = useMeta()
  const m = meta.data?.data

  return (
    <header className="header">
      <Snow />
      <div className="header__inner">
        <Link to="/" className="header__brand">
          <span className="header__logo" aria-hidden>
            <svg viewBox="0 0 32 32" width="30" height="30">
              <rect x="5" y="9" width="22" height="18" rx="3" fill="var(--coral)" />
              <rect x="15" y="9" width="2" height="18" fill="var(--peach)" />
              <rect x="5" y="16" width="22" height="2" fill="var(--peach)" />
              <path d="M16 9c-3-5-8-4-7-1s5 1 7 1c2 0 6 2 7-1s-4-4-7 1z" fill="var(--peach)" />
            </svg>
          </span>
          <span>
            <span className="header__name">Advent Desk</span>
            <span className="header__sub">CrunchCo Distribution · Harrisburg, PA</span>
          </span>
        </Link>

        <div className="header__right">
          {API_MODE === 'mock' && <span className="header__mode">mock data</span>}
          {m && (
            <div className="header__date">
              <DayPicker meta={m} />
              {m.clock === 'frozen' && <span className="header__frozen" title="The application date is fixed in the settings">frozen</span>}
              <EventsLinkBadge />
            </div>
          )}
          {/* For the judges: the four tasks of the contest, each checked now */}
          {m && (
            <NavLink to="/contest" className="header__contest" title="Contest checklist: the four tasks, checked now">
              <svg viewBox="0 0 24 24" aria-hidden>
                <rect x="4" y="3" width="16" height="18" rx="3" fill="none" stroke="currentColor" strokeWidth="2" />
                <path d="M8 9l2 2 4-4M8 15.5h8" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
              <span className="header__contest-label">Contest</span>
            </NavLink>
          )}
          {/* What the API says it answers, built from its own routes: beside this page on the server */}
          {m && (
            <a href="docs/index.html" className="header__contest header__docs" title="API documentation: every route, with Try it out">
              <svg viewBox="0 0 24 24" aria-hidden>
                <path d="M8 6l-5 6 5 6M16 6l5 6-5 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
              <span className="header__contest-label">API docs</span>
            </a>
          )}
          {/* Only once signed in, as the events: the bell is read again on every event */}
          {m && <AlertBell />}
          {m && (
            <div className="header__countdown">
              <span className="header__days num">{m.daysToChristmasEve}</span>
              <span className="header__days-label">
                {m.daysToChristmasEve === 1 ? 'day' : 'days'} to
                <br />
                Christmas Eve
              </span>
            </div>
          )}
        </div>
      </div>
    </header>
  )
}
