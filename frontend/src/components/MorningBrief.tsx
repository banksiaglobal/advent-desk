import { Link } from 'react-router-dom'
import { useSummary } from '../api/hooks'
import { SampleBadge } from './ui'

/**
 * The morning brief of GET /summary: three sentences on the numbers of Today, at the
 * top of the bell. It is asked for apart from the rest, because a language model may
 * need a few seconds for it, and it is left out when it fails: the desk works without it.
 */
export function MorningBrief({ onOpen }: { onOpen?: () => void }) {
  const brief = useSummary()
  if (brief.isError) return null
  return (
    <section className="brief" aria-label="Morning brief">
      <h2 className="brief__label">Morning brief</h2>
      {brief.isPending ? (
        <p className="brief__text brief__text--pending">Reading the numbers…</p>
      ) : (
        <>
          <p className="brief__text">{brief.data.data.sentences.join(' ')}</p>
          <p className="brief__by">
            {brief.data.data.source === 'llm'
              ? 'Written by AI from the numbers of Today. Every number in it was checked against them.'
              : 'Put together from the numbers of Today.'}
            {brief.data.sample && <> <SampleBadge /></>}
          </p>
          {/* What the desk did while it was closed: its own line, not one of the sentences */}
          {brief.data.data.night && (
            <p className="brief__night">
              <Link to="/night" onClick={onOpen}>{brief.data.data.night} <span aria-hidden>→</span></Link>
            </p>
          )}
        </>
      )}
    </section>
  )
}
