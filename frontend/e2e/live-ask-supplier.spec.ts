import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// Asking the supplier of a truck on a server with no way to reach one: the desk says
// so, and the question can still be made with its link held. Every other GET of the
// screen falls back to its example (501).

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const LIST = contract.paths['/supplier-requests'].get.responses['200'].content['application/json'].example
const ask = contract.paths['/shipments/{id}/request'].post.responses
const STARTED = ask['201'].content['application/json'].example
const NO_WAY = ask['409'].content['application/json'].example

test('a truck asks its supplier, and without a way to reach one the link is held', async ({ page }) => {
  const bodies: unknown[] = []
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const req = route.request()
    const path = new URL(req.url()).pathname.replace(/.*\/v1/, '')
    if (path === '/supplier-requests') return route.fulfill({ json: { ...LIST, requests: [] } })
    if (/^\/shipments\/[^/]+\/request$/.test(path)) {
      const body = req.postDataJSON()
      bodies.push(body)
      return body.hold ? route.fulfill({ status: 201, json: STARTED }) : route.fulfill({ status: 409, json: NO_WAY })
    }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/suppliers')
  await page.getByRole('button', { name: /If late/ }).first().click()
  await page.getByRole('button', { name: 'Ask the supplier when it comes' }).click()
  await expect(page.locator('.delay__note')).toContainText('No way to reach a supplier')
  await page.getByRole('button', { name: 'Make the question, I hold the link' }).click()
  await expect(page.getByRole('link', { name: "Open the supplier's page ↗" })).toHaveAttribute('href', /^#\/reply\/[0-9a-f]{40}$/)
  expect(bodies).toEqual([{ hold: false }, { hold: true }])
})
