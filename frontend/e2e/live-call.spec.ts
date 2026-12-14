import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// A promise the server refuses. The test plays the server: the call sheet is the
// example "call" of the contract, and POST /promises answers 400 with its words,
// which the form shows as they are.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const json = (path: string, method: string, code: string) => contract.paths[path][method].responses[code].content['application/json']
const SHEET = json('/suppliers/{id}/call-sheet', 'get', '200').examples.call.value
const PAST = json('/suppliers/{id}/promises', 'post', '400').examples.past.value

test('a refused promise says why, in the words of the server, and keeps the form', async ({ page }) => {
  const sent: unknown[] = []
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const request = route.request()
    const path = new URL(request.url()).pathname
    if (path.endsWith('/call-sheet')) return route.fulfill({ json: SHEET })
    if (path.endsWith('/promises') && request.method() === 'POST') {
      sent.push(request.postDataJSON())
      return route.fulfill({ status: 400, json: PAST })
    }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/suppliers/SUP-0001/call')
  const truck = page.locator('.call-truck').nth(1)
  await truck.getByRole('button', { name: 'Write down a promise' }).click()
  const form = truck.getByRole('form', { name: 'A promise about this truck' })
  await form.getByLabel('Here on').fill('2026-12-13')
  await form.getByRole('button', { name: 'Save the promise' }).click()

  await expect(form.getByRole('alert')).toHaveText(PAST.error.message)
  await expect(form).toBeVisible()
  expect(sent).toEqual([{ shipmentId: SHEET.trucks[1].id, promisedDate: '2026-12-13', note: null }])
})
