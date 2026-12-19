// Calls to the Advent Desk REST API, /api/advent-desk/v1 (contract: api/openapi.yaml).
//
// Modes, set by VITE_API_MODE at build time:
// - live (default): the real API, on the same origin as the web interface. IRIS
//   answers 401 without a challenge, so the browser never asks for a password by
//   itself: the app signs Sam in with its own form (SignIn) and sends the account as
//   HTTP Basic on every call. The dev server's proxy adds it on its own.
// - mock: every answer is the example from the contract, nothing is sent.
// In live mode a GET that answers 501 is shown with its example from the contract and
// marked `sample`. Every route of the server is built; the live e2e tests use it to
// answer what they do not stub themselves. A POST or PUT that answers 501 is an error.
//
// Looking ahead (lib/preview.ts): while Sam looks at a later day, every GET carries
// ?today=<day>, and nothing is sent that would change data: a POST or PUT answers
// the 400 the API would give, without asking it.
//
// Playing the storm week (components/Forecast.tsx): a GET with ?scenario=storm is
// answered as if the damp week of the own dataset were the forecast. Like a look
// ahead it belongs to the one request and changes nothing on the server.

import { contractExample } from './contract'
import type { Meta, Welcome } from './types'
import { PREVIEW_LOCKED, daysBetween, getPreviewDay } from '../lib/preview'

export const API_BASE = '/api/advent-desk/v1'
/** The one address that asks for no account: what the sign-in screen may know */
export const PUBLIC_BASE = '/api/advent-desk/public/v1'
export const API_MODE: 'live' | 'mock' = import.meta.env.VITE_API_MODE === 'mock' ? 'mock' : 'live'

export type HttpMethod = 'GET' | 'POST' | 'PUT' | 'DELETE'

/** An answer and whether it is a sample from the contract rather than real data */
export interface Loaded<T> {
  data: T
  sample: boolean
}

export class ApiError extends Error {
  readonly status: number
  readonly code: string
  /** The whole JSON answer, for the fields a refusal carries besides `error` (retryAfter of a 429) */
  readonly body: unknown

  constructor(status: number, code: string, message: string, body: unknown = null) {
    super(message)
    this.status = status
    this.code = code
    this.body = body
  }
}

export type Query = Record<string, string | undefined>

// The account, for this browser tab only: closing the tab signs Sam out
const AUTH_KEY = 'advent-desk:auth'

function basic(user: string, password: string) {
  const bytes = new TextEncoder().encode(`${user}:${password}`)
  return btoa(String.fromCharCode(...bytes))
}

/** The Authorization of every call; the events socket signs in with it too */
export function authHeaders(): Record<string, string> {
  const token = sessionStorage.getItem(AUTH_KEY)
  return token ? { Authorization: `Basic ${token}` } : {}
}

/** The name this tab signed in with on the sign-in screen, or null (mock mode, or the dev proxy signs in) */
export function signedInUser(): string | null {
  const token = sessionStorage.getItem(AUTH_KEY)
  if (!token) return null
  try {
    const text = new TextDecoder().decode(Uint8Array.from(atob(token), (c) => c.charCodeAt(0)))
    return text.slice(0, text.indexOf(':')) || null
  } catch {
    return null
  }
}

/**
 * Forgets the account of this tab and loads the page again: every request is then a
 * 401 and the sign-in screen comes. The reload also closes the socket of the events,
 * and the session IRIS opened for it lapses on its own.
 */
export function signOut() {
  sessionStorage.removeItem(AUTH_KEY)
  // The API docs keep their own copy of the account in this tab (api-docs:auth:<base>)
  for (const key of Object.keys(sessionStorage)) {
    if (key.startsWith('api-docs:auth:')) sessionStorage.removeItem(key)
  }
  location.hash = '#/'
  location.reload()
}

/** Checks the account against the API and keeps it for this tab when it works */
export async function signIn(user: string, password: string): Promise<'ok' | 'wrong' | 'error'> {
  const token = basic(user, password)
  try {
    const response = await fetch(API_BASE + '/meta', {
      headers: { Accept: 'application/json', Authorization: `Basic ${token}` },
      credentials: 'same-origin',
    })
    if (response.status === 401 || response.status === 403) return 'wrong'
    if (!response.ok) return 'error'
    sessionStorage.setItem(AUTH_KEY, token)
    return 'ok'
  } catch {
    return 'error'
  }
}

/**
 * The account the server offers on the sign-in screen (GET /welcome), or null when it
 * offers none or does not answer: the screen then asks for a name and a password.
 */
export async function welcomeAccount(): Promise<Welcome['demo']> {
  try {
    const response = await fetch(PUBLIC_BASE + '/welcome', { headers: { Accept: 'application/json' }, cache: 'no-store' })
    if (!response.ok) return null
    const body = (await response.json()) as Welcome
    return body.demo?.user && body.demo.password ? body.demo : null
  } catch {
    return null
  }
}

function apiPath(path: string, query?: Query) {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(query ?? {})) {
    if (value !== undefined && value !== '') params.set(key, value)
  }
  const qs = params.toString()
  return qs ? `${path}?${qs}` : path
}

async function fromContract<T>(method: HttpMethod, path: string, query?: Query): Promise<Loaded<T>> {
  // A played scenario (?scenario=storm) has its own example where the contract names one
  const example = await contractExample(method, path, query?.scenario)
  if (!example) throw new ApiError(404, 'not_found', `No example in the contract for ${method} ${path}`)
  // The example of /meta is about its own day. A later day asked for is put in, so
  // the header and the note of looking ahead work without a backend.
  if (path === '/meta' && query?.today) {
    const meta = example.body as Meta
    const data: Meta = {
      ...meta,
      today: query.today,
      clock: 'preview',
      daysToChristmasEve: Math.max(0, daysBetween(query.today, meta.christmasEve)),
    }
    return { data: data as T, sample: true }
  }
  return { data: example.body as T, sample: true }
}

/** The query of a GET, with the day Sam looks ahead to unless the answer is about no day */
function withDay(query: Query | undefined, anyDay = false): Query | undefined {
  const day = getPreviewDay()
  return day && !anyDay ? { ...query, today: day } : query
}

export async function request<T>(
  method: HttpMethod,
  path: string,
  // anyDay: the answer is the same whatever day Sam looks at (/events)
  options: { query?: Query; body?: unknown; anyDay?: boolean } = {},
): Promise<Loaded<T>> {
  if (method !== 'GET' && getPreviewDay()) throw new ApiError(400, 'preview', PREVIEW_LOCKED)
  const query = method === 'GET' ? withDay(options.query, options.anyDay) : options.query
  if (API_MODE === 'mock') return fromContract<T>(method, path, query)

  const response = await fetch(API_BASE + apiPath(path, query), {
    method,
    headers: {
      Accept: 'application/json',
      ...authHeaders(),
      ...(options.body !== undefined ? { 'Content-Type': 'application/json' } : {}),
    },
    body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
    credentials: 'same-origin',
  })

  // Reading something that is not built yet shows its example. Writing must not:
  // a sample answer would tell Sam that something was saved when it was not.
  if (response.status === 501 && method === 'GET') return fromContract<T>(method, path, query)

  const text = await response.text()
  let json: unknown = null
  let isJson = false
  try {
    json = JSON.parse(text)
    isJson = true
  } catch {
    // not JSON: an error or login page of the web gateway, handled below
  }

  if (!response.ok) {
    const error = (json as { error?: { code?: string; message?: string } } | null)?.error
    throw new ApiError(
      response.status,
      error?.code ?? 'internal',
      error?.message ?? `${method} ${path} answered ${response.status} ${response.statusText}`,
      json,
    )
  }
  if (!isJson) {
    throw new ApiError(response.status, 'internal', `${method} ${path} answered ${response.status} without JSON. Is the API behind a login page?`)
  }
  return { data: json as T, sample: false }
}

/**
 * GET /report.pdf, saved as a file. A plain link would not be signed in, so the
 * file is fetched with the account and handed to the browser as a download, under
 * the name the server gives it. While Sam looks ahead it is the report of that day.
 */
export async function downloadReport(): Promise<void> {
  if (API_MODE === 'mock') {
    throw new ApiError(501, 'mock', 'The report is made by the server, and mock mode has none.')
  }
  const query = withDay(undefined)
  const response = await fetch(API_BASE + apiPath('/report.pdf', query), {
    headers: { Accept: 'application/pdf', ...authHeaders() },
    credentials: 'same-origin',
  })
  if (!response.ok || !(response.headers.get('Content-Type') ?? '').includes('pdf')) {
    let message = `The report answered ${response.status} ${response.statusText}`
    try {
      message = (await response.json())?.error?.message ?? message
    } catch {
      // not JSON
    }
    throw new ApiError(response.status, 'report', message)
  }
  const name =
    /filename="?([^";]+)"?/.exec(response.headers.get('Content-Disposition') ?? '')?.[1] ??
    `advent-desk-${query?.today ?? 'report'}.pdf`
  const url = URL.createObjectURL(await response.blob())
  const link = document.createElement('a')
  link.href = url
  link.download = name
  document.body.append(link)
  link.click()
  link.remove()
  // The browser has taken the file by then
  setTimeout(() => URL.revokeObjectURL(url), 10_000)
}
