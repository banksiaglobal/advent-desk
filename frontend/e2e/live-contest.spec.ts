import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// A task that does not answer right now: the checklist says so instead of hiding it.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const DEC14 = contract.paths['/contest'].get.responses['200'].content['application/json'].examples.dec14.value

test('a task SCO does not answer for: marked, and counted out of the score', async ({ page }) => {
  const down = structuredClone(DEC14)
  down.tasks[2].ok = false
  down.tasks[2].evidence = 'SCO has no answer for the KPI WarehouseHumidityHigh right now.'
  down.done = 3
  await page.route('**/api/advent-desk/v1/**', (route) => {
    if (new URL(route.request().url()).pathname.endsWith('/contest')) return route.fulfill({ json: down })
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )
  await page.goto('/#/contest')
  await expect(page.getByRole('region', { name: 'Score' })).toContainText('3/4')
  await expect(page.getByRole('region', { name: 'Score' })).toContainText('1 of 4 tasks do not answer right now')
  const damp = page.getByRole('listitem', { name: 'Humidity Alerts' })
  await expect(damp).toContainText('Not right now')
  await damp.getByText('What stands behind it').click()
  await expect(damp).toContainText('SCO has no answer for the KPI WarehouseHumidityHigh right now.')
  await expect(page.getByRole('listitem', { name: 'Supplier Performance KPI' })).toContainText('Answers now')
})
