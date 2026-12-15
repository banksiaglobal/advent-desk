import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// SCO's own count of a late truck: asked, queued, and read again until it is there.
// The test plays the server with the examples of the contract.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const delays = contract.paths['/shipments/{id}/delay'].get.responses['200'].content['application/json'].examples
const BY_DESK = delays.threeDays.value
const BY_SCO = delays.fromSco.value
const QUEUED = contract.paths['/shipments/{id}/scenario'].post.responses['202'].content['application/json'].example

test('Ask SCO queues the count, the truck is read again until SCO has counted', async ({ page }) => {
  let state: 'none' | 'queued' | 'complete' = 'none'
  let reads = 0
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const req = route.request()
    const path = new URL(req.url()).pathname.replace(/.*\/v1/, '')
    if (/\/delay$/.test(path)) {
      reads += 1
      // SCO has counted by the second read after the question
      if (state === 'queued' && reads > 2) state = 'complete'
      if (state === 'none') return route.fulfill({ json: { ...BY_DESK, scenario: null } })
      if (state === 'queued') return route.fulfill({ json: { ...BY_DESK, scenario: QUEUED } })
      return route.fulfill({ json: BY_SCO })
    }
    if (/\/scenario$/.test(path)) {
      state = 'queued'
      reads = 0
      return route.fulfill({ status: 202, json: QUEUED })
    }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/suppliers')
  await page.getByRole('button', { name: /If late/ }).first().click()
  await expect(page.locator('.delay__badge')).toHaveText('Counted by the desk')
  await page.getByRole('button', { name: 'Ask SCO to count it' }).click()
  await expect(page.locator('.delay__sco-wait')).toContainText('SCO is counting it')
  await expect(page.locator('.delay__badge')).toHaveText('Counted by SCO', { timeout: 15_000 })
  await expect(page.locator('.delay__options li')).toHaveCount(BY_SCO.scenario.options.length)
  await expect(page.locator('.delay__sco-next a')).toHaveAttribute('href', '#/tasks')
})
