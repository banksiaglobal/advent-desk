import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// The map of a moment ahead. The test plays the server with the examples of the
// contract: `afternoon` for now, `tomorrow` (a forecast) for any ?at= with a date.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const examples = contract.paths['/shipments/map'].get.responses['200'].content['application/json'].examples
const NOW = examples.afternoon.value
const AHEAD = examples.tomorrow.value
const GRID = contract.paths['/humidity/grid'].get.responses['200'].content['application/json'].examples.afternoon.value

test('the slider of the map asks for a moment ahead and shows it as a forecast', async ({ page }) => {
  const asked: string[] = []
  const grids: (string | null)[] = []
  await page.route('https://maps.googleapis.com/**', (route) => route.abort())
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const url = new URL(route.request().url())
    if (url.pathname.endsWith('/humidity/grid')) {
      grids.push(url.searchParams.get('at'))
      return route.fulfill({ json: GRID })
    }
    if (!url.pathname.endsWith('/shipments/map')) {
      return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
    }
    const at = url.searchParams.get('at')
    if (at) asked.push(at)
    return route.fulfill({ json: at ? AHEAD : NOW })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/map')
  const slider = page.getByRole('slider', { name: 'Moment of the map' })
  await expect(slider).toBeVisible()
  await expect(page.locator('.map-moment__when')).toHaveText('Now')
  // Humidity of the same moment as the trucks: now, then the moment of the slider
  expect(grids).toEqual([])
  await page.getByRole('group', { name: 'Layers' }).getByRole('button', { name: 'Humidity' }).click()
  await expect(page.locator('.truck-map__humidity')).toHaveCount(1)
  expect(grids).toEqual([null])

  // To the end of the horizon: one question when the slider rests
  await slider.focus()
  await page.keyboard.press('End')
  await expect(page.locator('.map-moment__tag')).toHaveText('Forecast')
  await expect(page.locator('.map-moment__summary')).toHaveText(AHEAD.moment.summary)
  expect(asked).toHaveLength(1)
  expect(asked[0]).toMatch(/^2026-12-24T\d{2}:00:00Z$/)
  await expect.poll(() => grids).toEqual([null, asked[0]])

  // The list says where each one is by then
  await expect(page.locator('.map-list__then.is-here')).toHaveCount(1)
  await expect(page.locator('.map-list__then.is-late')).toHaveCount(1)
  // What the forecast is made of, beside it; the one at the dock is a count on the warehouse
  await expect(page.locator('.map-moment__note')).toHaveText(AHEAD.notes.moment)
  await expect(page.locator('.truck-map__warehouse text')).toContainText('1 truck at the dock')

  await page.getByRole('button', { name: 'Back to now' }).click()
  await expect(page.locator('.map-moment__when')).toHaveText('Now')
  await expect(page.locator('.map-moment__summary')).toHaveCount(0)
  await expect(page.locator('.map-list__then')).toHaveCount(0)
  await expect(page.locator('.map-moment__note')).toHaveCount(0)
  await expect(page.locator('.truck-map__warehouse text')).not.toContainText('at the dock')
})

test('a moment the server refuses leaves the map at now and says why', async ({ page }) => {
  const OLD = "'at' is a time of the day, UTC, as HH:MM or HH:MM:SS."
  await page.route('https://maps.googleapis.com/**', (route) => route.abort())
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const url = new URL(route.request().url())
    if (!url.pathname.endsWith('/shipments/map')) {
      return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
    }
    return url.searchParams.get('at')
      ? route.fulfill({ status: 400, json: { error: { code: 'bad_request', message: OLD } } })
      : route.fulfill({ json: NOW })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/map')
  const slider = page.getByRole('slider', { name: 'Moment of the map' })
  await slider.focus()
  await page.keyboard.press('End')
  await expect(page.locator('.map-moment__refused')).toContainText(OLD)
  await expect(page.locator('.map-moment__when')).toHaveText('Now')
  await expect(page.locator('.map-list__item').first()).toBeVisible()
})
