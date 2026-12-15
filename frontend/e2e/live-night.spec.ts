import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// Signing, running and the policy of the night shift. The test plays the server with
// the examples of the contract and keeps what was asked.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const MORNING = contract.paths['/night'].get.responses['200'].content['application/json'].examples.morning.value
const POLICY = contract.paths['/night/policy'].get.responses['200'].content['application/json'].example

test('approve, run and a level of the policy go to the server', async ({ page }) => {
  const asked: string[] = []
  let body: unknown = null
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const req = route.request()
    const path = new URL(req.url()).pathname.replace(/.*\/v1/, '')
    if (req.method() !== 'GET') asked.push(`${req.method()} ${path}`)
    if (path === '/night' && req.method() === 'GET') return route.fulfill({ json: MORNING })
    if (path === '/night/run') return route.fulfill({ json: { ...MORNING, run: { made: 0, done: 0, awaiting: 0, failed: 0, closed: 0 } } })
    if (path.startsWith('/night/actions/')) return route.fulfill({ json: MORNING.actions[2] })
    if (path === '/night/policy') {
      if (req.method() === 'PUT') body = req.postDataJSON()
      return route.fulfill({ json: POLICY })
    }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/night')
  const waiting = page.getByRole('region', { name: 'Waits for a signature' })
  await waiting.getByRole('button', { name: 'Approve' }).first().click()
  await expect.poll(() => asked).toContain('POST /night/actions/3/approve')

  await page.getByRole('button', { name: 'Run now' }).click()
  await expect(page.locator('.night__added')).toContainText('found nothing new')
  expect(asked).toContain('POST /night/run')

  const ask = page.getByRole('radiogroup', { name: 'Question to a supplier' })
  await ask.getByRole('radio', { name: 'Off' }).click()
  await expect.poll(() => body).toEqual({ levels: { 'truck.ask': 'off' } })
})
