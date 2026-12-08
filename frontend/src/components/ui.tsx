// Small building blocks shared by every screen.

import type { ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../api/client'
import type { LotStatus, Status } from '../api/types'
import './ui.css'

/**
 * Title row of a screen with the way back to Today. Without a title only the way
 * back is shown: the screen puts its heading somewhere else.
 */
export function PageHeader({ code, title, children, sample }: {
  code?: string
  title?: string
  children?: ReactNode
  sample?: boolean
}) {
  return (
    <div className="page-header">
      <Link to="/" className="btn btn-small page-header__back">← Back to today</Link>
      {title && (
        <div className="page-header__title">
          {code && <span className="page-header__code mono">{code}</span>}
          <h1>{title}</h1>
          {sample && <SampleBadge />}
        </div>
      )}
      {children && <div className="page-header__lead">{children}</div>}
    </div>
  )
}

/** The numbers are examples from the API contract, not real data */
/** One big number of a .stat-strip, its top edge in the colour of its status */
export function Stat({ label, value, sub, status, children }: {
  label: string
  value: string
  sub: string
  status: Status
  children?: ReactNode
}) {
  return (
    <div className={`stat stat--${status}`}>
      <span className="stat__label">{label}</span>
      <span className="stat__value num">{value}</span>
      {children}
      <span className="stat__sub">{sub}</span>
    </div>
  )
}

export function SampleBadge() {
  return (
    <span className="sample-badge" title="Example from the API contract: this part of the backend is not built yet">
      sample
    </span>
  )
}

export function StatusDot({ status }: { status: Status }) {
  const label = { ok: 'OK', watching: 'Watch', warning: 'Problem' }[status]
  return <span className={`status-dot status-dot--${status}`} role="img" aria-label={label} title={label} />
}

const LOT_LABEL: Record<LotStatus, string> = {
  expired: 'Expired',
  'too-close': 'Too close to ship',
  'pack-next': 'Pack next',
  later: 'Later',
  empty: 'Empty',
}

export function LotTag({ status }: { status: LotStatus }) {
  return <span className={`lot-tag lot-tag--${status}`}>{LOT_LABEL[status]}</span>
}

/** Loading, error and empty states in one place */
export function Loading({ what = 'Loading' }: { what?: string }) {
  return (
    <div className="state state--loading" role="status">
      <span className="state__bulbs" aria-hidden><i /><i /><i /></span>
      {what}…
    </div>
  )
}

export function ErrorState({ error, title = 'Could not load this' }: { error: unknown; title?: string }) {
  const e = error instanceof ApiError ? error : null
  const signIn = e?.status === 401
  return (
    <div className="state state--error" role="alert">
      <strong>{signIn ? 'Sign-in needed' : title}</strong>
      <span>
        {signIn
          ? 'The Advent Desk account was not accepted. Reload the page to sign in again.'
          : error instanceof Error ? error.message : String(error)}
      </span>
    </div>
  )
}

