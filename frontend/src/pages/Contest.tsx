// The contest checklist (GET /contest): the four tasks of the statement, and for each
// one whether it answers right now, its figure of the day, what stands behind it, the
// screen to open and the section of the README. A judge starts here.

import { Link } from 'react-router-dom'
import { useContest } from '../api/hooks'
import type { ContestTask } from '../api/types'
import { ErrorState, Loading, PageHeader } from '../components/ui'
import { fmtLongDay } from '../lib/format'
import { screenPath } from '../lib/routes'
import './Contest.css'

const README = 'https://github.com/banksiaglobal/advent-desk/blob/main/README.md'

const SCREEN: Record<string, string> = {
  today: 'Today',
  lots: 'Pick next lot',
  suppliers: 'Suppliers',
  humidity: 'Humidity',
}

export function ContestPage() {
  const contest = useContest()

  if (contest.isPending) return <div className="page"><Loading what="Checking the tasks" /></div>
  if (contest.isError) return <div className="page"><PageHeader code="JDG" title="Contest checklist" /><ErrorState error={contest.error} /></div>

  const { data: c, sample } = contest.data
  const all = c.done === c.total

  return (
    <div className="page">
      <PageHeader code="JDG" title="Contest checklist" sample={sample}>
        The four tasks of the <a href={c.contest.url} target="_blank" rel="noreferrer">{c.contest.name}</a>, each checked
        when this page opened, not written down once. Every figure is the one the screen it leads to shows.
      </PageHeader>

      <section className={`contest-score contest-score--${all ? 'ok' : 'short'}`} aria-label="Score">
        <span className="contest-score__num num">{c.done}<span className="contest-score__of">/{c.total}</span></span>
        <span className="contest-score__text">
          <strong>{all ? 'Every task answers right now' : `${c.total - c.done} of ${c.total} tasks do not answer right now`}</strong>
          <span className="muted">Checked on {fmtLongDay(c.today)}</span>
        </span>
        <span className="contest-score__lights" aria-hidden>
          {c.tasks.map((t) => <i key={t.id} className={t.ok ? 'is-ok' : 'is-off'} />)}
        </span>
      </section>

      <ol className="contest-tasks">
        {c.tasks.map((t) => <Task key={t.id} task={t} />)}
      </ol>
    </div>
  )
}

function Task({ task: t }: { task: ContestTask }) {
  const screen = SCREEN[t.target] ?? t.target
  return (
    <li className={`panel contest-task contest-task--${t.ok ? 'ok' : 'off'}`} aria-labelledby={`task-${t.id}`}>
      <div className="contest-task__head">
        <span className="contest-task__number num" aria-hidden>{t.number}</span>
        <h2 id={`task-${t.id}`}>{t.title}</h2>
        <span className={`contest-task__check contest-task__check--${t.ok ? 'ok' : 'off'}`}>
          {t.ok ? '✓ Answers now' : '✕ Not right now'}
        </span>
      </div>
      <p className="contest-task__asks">{t.asks}</p>
      <p className="contest-task__value">{t.value}</p>
      <details className="contest-task__how">
        <summary>What stands behind it</summary>
        <p>{t.evidence}</p>
      </details>
      <div className="contest-task__go">
        <Link to={screenPath(t.target, t.params)} className="btn btn-small btn-primary">Open {screen} →</Link>
        <a href={`${README}${t.readme}`} target="_blank" rel="noreferrer" className="btn btn-small">In the README ↗</a>
      </div>
    </li>
  )
}
