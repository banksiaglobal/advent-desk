// The tour "Monday, 7:45": whether it runs, and the decision it starts from. Like
// the day Sam looks ahead to, it lives in memory only: a reload is the plain desk
// again, on the screen the tour had reached.

import { useSyncExternalStore } from 'react'

interface TourState {
  active: boolean
  /** The decision to start from, 1 to 5 */
  from: number
  /** Counts the starts, so that starting again begins a new run */
  run: number
}

let state: TourState = { active: false, from: 1, run: 0 }
const listeners = new Set<() => void>()

function set(next: TourState) {
  state = next
  listeners.forEach((l) => l())
}

// Whether this browser has watched the tour: until it has, Today points at the way in
const SEEN = 'advent-desk:tour-seen'
export function tourSeen() {
  try {
    return localStorage.getItem(SEEN) === '1'
  } catch {
    return true
  }
}

// The very first visit of this browser: the screen dims around the way into the tour
const WELCOMED = 'advent-desk:welcomed'
export function welcomed() {
  try {
    return localStorage.getItem(WELCOMED) === '1' || tourSeen()
  } catch {
    return true
  }
}
export function welcome() {
  try {
    localStorage.setItem(WELCOMED, '1')
  } catch {
    // Private mode without storage: nothing to remember
  }
}

/** Starts the tour, from the first decision or from the one given */
export function startTour(from = 1) {
  try {
    localStorage.setItem(SEEN, '1')
  } catch {
    // Private mode without storage: the way in stays lit
  }
  set({ active: true, from: Number.isInteger(from) && from >= 1 ? from : 1, run: state.run + 1 })
}

export function endTour() {
  if (state.active) set({ ...state, active: false })
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => listeners.delete(listener)
}

export const useTour = () => useSyncExternalStore(subscribe, () => state)
