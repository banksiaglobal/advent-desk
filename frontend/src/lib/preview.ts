// Looking ahead: the day Sam asked to see instead of today, or null for today.
// Every GET then carries ?today=<day>, and the API answers for that day with the
// data as it is now (nothing arrives, ships or is written off in between). Nothing
// can be changed on such a day: the buttons that write are off.
// It lives in memory only: a reload is about today again, so a day that has passed
// overnight can never stick.

import { useSyncExternalStore } from 'react'

let day: string | null = null
const listeners = new Set<() => void>()

export const getPreviewDay = () => day

export function setPreviewDay(next: string | null) {
  if (next === day) return
  day = next
  listeners.forEach((l) => l())
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => listeners.delete(listener)
}

/** The day Sam looks ahead to, or null for today */
export const usePreviewDay = () => useSyncExternalStore(subscribe, getPreviewDay)

/** For a button that writes: why it is off while Sam looks ahead */
export const PREVIEW_LOCKED = 'Nothing can be changed on a day that has not come. Go back to today to do this.'

/** Whole days from one calendar day (YYYY-MM-DD) to another */
export function daysBetween(from: string, to: string) {
  const ms = Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)
  return Math.round(ms / 86_400_000)
}
