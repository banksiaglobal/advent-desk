import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// Was the model right? with answers the test gives: chances the desk kept on the way,
// and too few deliveries to say anything.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const examples = contract.paths['/model/late-delivery/accuracy'].get.responses['200'].content['application/json'].examples
const LIVE = examples.live.value
const NOT_ENOUGH = examples.notEnough.value

async function desk(page: import('@playwright/test').Page, answer: unknown, asked: string[] = []) {
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const url = new URL(route.request().url())
    if (url.pathname.endsWith('/model/late-delivery/accuracy')) {
      asked.push(url.search)
      return route.fulfill({ json: answer })
    }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )
}

test('chances kept on the way: the figures and the deliveries left out', async ({ page }) => {
  await desk(page, LIVE)
  await page.goto('/#/suppliers')
  const acc = page.getByRole('region', { name: 'Was the model right?' })
  await expect(acc.locator('.acc__summary')).toContainText(LIVE.summary)
  await expect(acc.locator('.acc-share').first()).toContainText('12 of 17 were late')
  await acc.getByText('What is compared').click()
  await expect(acc.locator('.acc__how')).toContainText('104 of 190 deliveries compared, 86 left out')
  await expect(acc.locator('.acc__how')).toContainText('LateDelivery_t4')
})

test('too few deliveries: why, and no percentage at all', async ({ page }) => {
  await desk(page, NOT_ENOUGH)
  await page.goto('/#/suppliers')
  const acc = page.getByRole('region', { name: 'Was the model right?' })
  await expect(acc.locator('.acc__summary')).toHaveText(NOT_ENOUGH.summary)
  await expect(acc.locator('.acc__none')).toHaveText(NOT_ENOUGH.reason)
  await expect(acc.locator('.acc-share')).toHaveCount(0)
  await expect(acc.locator('.acc-bands')).toHaveCount(0)
})

test('another period asks for its weeks, never for a preview day', async ({ page }) => {
  const asked: string[] = []
  await desk(page, LIVE, asked)
  await page.goto('/#/suppliers')
  const acc = page.getByRole('region', { name: 'Was the model right?' })
  await expect(acc.locator('.acc__summary')).toBeVisible()
  await acc.getByRole('button', { name: '4 weeks' }).click()
  await expect(acc.getByRole('button', { name: '4 weeks' })).toHaveAttribute('aria-pressed', 'true')
  await expect.poll(() => asked).toEqual(['?weeks=1', '?weeks=4'])
})
