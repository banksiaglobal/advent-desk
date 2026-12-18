import { Link } from 'react-router-dom'
import { useMeta } from '../api/hooks'
import { API_MODE } from '../api/client'
import { AlertBell } from './Alerts'
import { DayPicker } from './DayPicker'
import { Logo } from './Logo'
import { PagesMenu } from './PagesMenu'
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
            <Logo size={44} />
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
            </div>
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
          {/* In the corner: every screen of the desk and the state of the events */}
          {m && <PagesMenu />}
        </div>
      </div>
    </header>
  )
}
