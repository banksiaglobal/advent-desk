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

/** Starts the tour, from the first decision or from the one given */
export function startTour(from = 1) {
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
