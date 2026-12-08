// The events of the desk: an issue opened or closed, lots written off, deliveries
// that came late. They arrive over a WebSocket when there is room for one, and are
// asked for every 15 seconds when there is not (contract: GET /events).
//
// 1. GET /advent-desk/AdventDesk.Events.Session.cls with the Authorization of the
//    API. 200 with JSON {user, socket, lastId} means signed in: IRIS has set a
//    session cookie, good for 15 seconds.
// 2. Right after that, open the socket ?after=<lastId>. Every message is one Event.
// 3. When the sign-in answers anything else (503 busy, the login page of IRIS),
//    takes too long, or the socket closes, ask GET /events?after=<id> every 15
//    seconds, and try the socket again after a minute; the asking goes on until a
//    socket is open. The server closes a socket after five minutes: one that was
//    open over a minute is opened again at once, any other waits its minute.
//
// In mock mode nothing is sent and no event comes.

import { useSyncExternalStore } from 'react'
import { API_MODE, authHeaders, request } from './client'
import type { DeskEvent, EventList } from './types'

const SESSION = '/advent-desk/AdventDesk.Events.Session.cls'
const SOCKET = '/advent-desk/AdventDesk.Events.Socket.cls'
const POLL_MS = 15_000
const SOCKET_AGAIN_MS = 60_000
// A socket open at least this long closed because its time was up: it is opened
// again at once. One that closed sooner had no room, or trouble: ask instead.
const REOPEN_AFTER_MS = 60_000
// The sign-in and the opening of the socket get this long
const CONNECT_MS = 10_000
// Events asked for at a time (the most GET /events gives is 200)
const PAGE = 50

/** How the events reach this screen: socket, asked for every 15 s, or not at all */
type EventsLink = 'socket' | 'polling' | 'off'

let link: EventsLink = 'off'
const listeners = new Set<() => void>()

function setLink(next: EventsLink) {
  if (next === link) return
  link = next
  listeners.forEach((l) => l())
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => listeners.delete(listener)
}

export const useEventsLink = () => useSyncExternalStore(subscribe, () => link)

/** Signs in for the socket: the id of the newest event, or null when there is no room or no sign-in */
async function sessionSignIn(): Promise<number | null> {
  try {
    const response = await fetch(SESSION, {
      headers: { Accept: 'application/json', ...authHeaders() },
      credentials: 'same-origin',
      cache: 'no-store',
      signal: AbortSignal.timeout(CONNECT_MS),
    })
    if (response.status !== 200) return null
    const body = (await response.json()) as { lastId?: unknown }
    return typeof body.lastId === 'number' ? body.lastId : null
  } catch {
    // network, time out, or the HTML login page of IRIS, which is not JSON
    return null
  }
}

function socketUrl(after: number) {
  const scheme = location.protocol === 'https:' ? 'wss' : 'ws'
  return `${scheme}://${location.host}${SOCKET}?after=${after}`
}

/**
 * Starts listening. `onEvents` gets the new events, oldest first, never one twice.
 * Returns the function that stops it all.
 */
export function listenToEvents(onEvents: (events: DeskEvent[]) => void): () => void {
  if (API_MODE === 'mock') return () => {}

  let stopped = false
  // The id of the newest event this screen has seen; null until the server tells
  let lastId: number | null = null
  let socket: WebSocket | null = null
  let polling = false
  let pollTimer: ReturnType<typeof setTimeout> | undefined
  let socketTimer: ReturnType<typeof setTimeout> | undefined
  // Every round of asking has its number: an answer of an earlier round, still on
  // its way when the round ended, schedules nothing
  let round = 0

  function take(events: DeskEvent[]) {
    const fresh = events.filter((e) => lastId === null || e.id > lastId).sort((a, b) => a.id - b.id)
    if (fresh.length === 0) return
    lastId = fresh[fresh.length - 1].id
    onEvents(fresh)
  }

  // The server's newest id. When it is smaller than ours the log was emptied: start over from it
  function catchUp(serverLastId: number) {
    if (lastId === null || serverLastId < lastId) lastId = serverLastId
  }

  async function openSocket() {
    const serverLastId = await sessionSignIn()
    if (stopped) return
    if (serverLastId === null) {
      poll()
      return
    }
    catchUp(serverLastId)

    const ws = new WebSocket(socketUrl(lastId!))
    socket = ws
    let openedAt = 0
    // A socket that never opens is given up
    const giveUp = setTimeout(() => ws.close(), CONNECT_MS)
    ws.onopen = () => {
      clearTimeout(giveUp)
      openedAt = Date.now()
      stopPolling()
      setLink('socket')
    }
    ws.onmessage = (message) => {
      try {
        take([JSON.parse(String(message.data)) as DeskEvent])
      } catch {
        // not an event: nothing to show
      }
    }
    ws.onclose = () => {
      clearTimeout(giveUp)
      if (socket !== ws || stopped) return
      socket = null
      if (openedAt && Date.now() - openedAt > REOPEN_AFTER_MS) openSocket()
      else poll()
    }
  }

  function stopPolling() {
    polling = false
    round++
    clearTimeout(pollTimer)
    clearTimeout(socketTimer)
  }

  // Asks GET /events now and every 15 s until a socket is open, and tries the
  // socket again every minute meanwhile
  function poll() {
    setLink('polling')
    clearTimeout(socketTimer)
    socketTimer = setTimeout(openSocket, SOCKET_AGAIN_MS)
    if (polling) return
    polling = true
    const mine = ++round

    const ask = async () => {
      try {
        const query = { after: lastId === null ? undefined : String(lastId), limit: String(PAGE) }
        const { data, sample } = await request<EventList>('GET', '/events', { query, anyDay: true })
        if (stopped || mine !== round) return
        // An example of the contract is no news
        if (!sample) {
          catchUp(data.lastId)
          take(data.events)
          // A full answer has more behind it: ask again at once
          if (data.events.length >= PAGE) {
            pollTimer = setTimeout(ask, 0)
            return
          }
        }
      } catch {
        // asked again in 15 seconds
      }
      if (!stopped && mine === round) pollTimer = setTimeout(ask, POLL_MS)
    }
    ask()
  }

  openSocket()

  return () => {
    stopped = true
    stopPolling()
    socket?.close()
    socket = null
    setLink('off')
  }
}
