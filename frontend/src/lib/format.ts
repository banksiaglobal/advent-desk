// Number and date formatting. Dates from the API are YYYY-MM-DD and mean a calendar
// day, so they are read as UTC midnight and formatted in UTC: never shifted by the
// browser's time zone.

const int = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 })
const pct1 = new Intl.NumberFormat('en-US', { minimumFractionDigits: 1, maximumFractionDigits: 1 })
const usd = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 })

export const fmtInt = (n: number | null | undefined) => (n == null ? '–' : int.format(n))
export const fmtPct = (n: number | null | undefined) => (n == null ? '–' : `${pct1.format(n)}%`)
export const fmtMoney = (n: number, currency = 'USD') =>
  currency === 'USD' ? usd.format(n) : `${int.format(n)} ${currency}`

export function parseDay(day: string) {
  const [y, m, d] = day.split('-').map(Number)
  return new Date(Date.UTC(y, m - 1, d))
}

/** "Dec 11" */
export const fmtDay = (day: string | null | undefined) =>
  day ? parseDay(day).toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' }) : '–'

/** "Dec 11, 2026" */
export const fmtDayYear = (day: string | null | undefined) =>
  day
    ? parseDay(day).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' })
    : '–'

/** "Friday, December 11" */
export const fmtLongDay = (day: string) =>
  parseDay(day).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric', timeZone: 'UTC' })

export const plural = (n: number, one: string, many = `${one}s`) => `${fmtInt(n)} ${n === 1 ? one : many}`

/** "09:15": the clock time of a moment, in the browser's time zone */
export const fmtClock = (iso: string) =>
  new Date(iso).toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })

/** "Dec 11, 08:12": a moment from the API (ISO date-time), in the browser's time zone */
export const fmtMoment = (iso: string | null | undefined) =>
  iso
    ? new Date(iso).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
    : '–'
