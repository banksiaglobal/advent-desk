// The door of the suppliers, /api/advent-desk/supplier/v1 (contract: /reply/{token}).
// No account: the token in the link is the key, so nothing of the desk's sign-in is
// sent. In mock mode the answers are the examples of the contract.

import { ApiError, API_MODE } from './client'
import { contractExample } from './contract'
import type { SupplierReply, SupplierReplyCard } from './types'

const DOOR = '/api/advent-desk/supplier/v1'

/** The token of a reply link: the address of the door or of a page with ?t= */
export function replyToken(url: string | null | undefined): string | null {
  return url?.match(/(?:\/reply\/|[?&]t=)([0-9a-f]{40})\b/)?.[1] ?? null
}

/** Where the reply page of a question is in this web interface */
export const replyPage = (token: string) => `#/reply/${token}`

export async function door(token: string, answer?: SupplierReply): Promise<SupplierReplyCard> {
  const method = answer ? 'POST' : 'GET'
  if (API_MODE === 'mock') {
    const example = await contractExample(method, `/reply/${token}`)
    if (!example) throw new ApiError(404, 'not_found', 'This link is not valid, or it has expired.')
    return example.body as SupplierReplyCard
  }
  const response = await fetch(`${DOOR}/reply/${encodeURIComponent(token)}`, {
    method,
    headers: { Accept: 'application/json', ...(answer ? { 'Content-Type': 'application/json' } : {}) },
    body: answer ? JSON.stringify(answer) : undefined,
    credentials: 'omit',
  })
  let json: unknown = null
  try {
    json = await response.json()
  } catch {
    // no JSON: said below
  }
  if (!response.ok || json == null) {
    const error = (json as { error?: { code?: string; message?: string } } | null)?.error
    throw new ApiError(response.status, error?.code ?? 'internal', error?.message ?? 'The page could not be reached. Try again in a moment.')
  }
  return json as SupplierReplyCard
}
