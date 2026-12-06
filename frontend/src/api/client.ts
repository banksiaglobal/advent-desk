// Calls to the Advent Desk REST API, /api/advent-desk/v1 (contract: api/openapi.yaml).
//
// Modes, set by VITE_API_MODE at build time:
// - live (default): the real API, on the same origin as the web interface. IRIS
//   answers 401 without a challenge, so the browser never asks for a password by
//   itself: the app signs Sam in with its own form (SignIn) and sends the account as
//   HTTP Basic on every call. The dev server's proxy adds it on its own.
// - mock: every answer is the example from the contract, nothing is sent.
// In live mode a GET that answers 501 (in the contract, not built yet) is shown with
// its example from the contract and marked `sample`. A POST or PUT that answers 501
// is an error.

import { contractExample } from './contract'

export const API_BASE = '/api/advent-desk/v1'
export const API_MODE: 'live' | 'mock' = import.meta.env.VITE_API_MODE === 'mock' ? 'mock' : 'live'

export type HttpMethod = 'GET' | 'POST' | 'PUT'

/** An answer and whether it is a sample from the contract rather than real data */
export interface Loaded<T> {
  data: T
  sample: boolean
}

export class ApiError extends Error {
  readonly status: number
  readonly code: string

  constructor(status: number, code: string, message: string) {
    super(message)
    this.status = status
    this.code = code
  }
}

export type Query = Record<string, string | undefined>

// The account, for this browser tab only: closing the tab signs Sam out
const AUTH_KEY = 'advent-desk:auth'

function basic(user: string, password: string) {
  const bytes = new TextEncoder().encode(`${user}:${password}`)
  return btoa(String.fromCharCode(...bytes))
}

function authHeader(): Record<string, string> {
  const token = sessionStorage.getItem(AUTH_KEY)
  return token ? { Authorization: `Basic ${token}` } : {}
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

export function signOut() {
  sessionStorage.removeItem(AUTH_KEY)
}

export function apiPath(path: string, query?: Query) {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(query ?? {})) {
    if (value !== undefined && value !== '') params.set(key, value)
  }
  const qs = params.toString()
  return qs ? `${path}?${qs}` : path
}

async function fromContract<T>(method: HttpMethod, path: string): Promise<Loaded<T>> {
  const example = await contractExample(method, path)
  if (!example) throw new ApiError(404, 'not_found', `No example in the contract for ${method} ${path}`)
  return { data: example.body as T, sample: true }
}

export async function request<T>(
  method: HttpMethod,
  path: string,
  options: { query?: Query; body?: unknown } = {},
): Promise<Loaded<T>> {
  if (API_MODE === 'mock') return fromContract<T>(method, path)

  const response = await fetch(API_BASE + apiPath(path, options.query), {
    method,
    headers: {
      Accept: 'application/json',
      ...authHeader(),
      ...(options.body !== undefined ? { 'Content-Type': 'application/json' } : {}),
    },
    body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
    credentials: 'same-origin',
  })

  // Reading something that is not built yet shows its example. Writing must not:
  // a sample answer would tell Sam that something was saved when it was not.
  if (response.status === 501 && method === 'GET') return fromContract<T>(method, path)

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
    )
  }
  if (!isJson) {
    throw new ApiError(response.status, 'internal', `${method} ${path} answered ${response.status} without JSON. Is the API behind a login page?`)
  }
  return { data: json as T, sample: false }
}

/** curl line for the copy button next to an API answer */
export function curlFor(path: string, query?: Query, method: HttpMethod = 'GET') {
  const url = `${window.location.origin}${API_BASE}${apiPath(path, query)}`
  return method === 'GET' ? `curl -u sam "${url}"` : `curl -u sam -X ${method} "${url}"`
}
