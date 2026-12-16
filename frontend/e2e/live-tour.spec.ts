import { expect, test } from '@playwright/test'

// The tour on the dev server in live mode, where requests do leave the browser.
// The test plays the server: every call answers 501, so the screens show the
// examples of the contract, except the trucks on the road. Here North Pole
// Confections has two of them, so the tour has its stop about the truck to ask
// about; the map of the example has neither, so that stop stays on the supplier.
// And it watches what the tour sends: it may ask, and nothing else.

const truck = (id: string, promised: string, chance: number) => ({
  id,
  supplierId: 'SUP-0001',
  supplierName: 'North Pole Confections',
  carrier: 'FedEx',
  shippedAt: '2026-12-09',
  eta: '2026-12-15',
  committedDeliveryDate: promised,
  pastDue: false,
  lateChancePct: chance,
  likelyLate: chance >= 50,
  scoredAt: '2026-12-09T10:00:04Z',
  lines: [{ item: 'PART010', itemName: 'Gingerbread House Kit', quantity: 320 }],
})

const INBOUND = {
  today: '2026-12-11',
  model: { name: 'LateDelivery', integratedML: true, trainedModel: 'LateDelivery_t1', trainedOn: 1667 },
  shipments: [truck('truck-34', '2026-12-16', 34), truck('truck-87', '2026-12-14', 87)],
}

test('the tour only reads: every request is a GET, the storm week included', async ({ page }) => {
  const calls: string[] = []
  page.on('request', (request) => {
    const url = new URL(request.url())
    if (url.pathname.startsWith('/api/') || url.pathname.includes('AdventDesk.')) {
      calls.push(`${request.method()} ${url.pathname.replace('/api/advent-desk/v1', '')}${url.search}`)
    }
  })
  await page.route('**/api/advent-desk/v1/**', (route) =>
    new URL(route.request().url()).pathname.endsWith('/shipments/inbound')
      ? route.fulfill({ json: INBOUND })
      : route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } }),
  )
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/tour')
  await page.getByRole('button', { name: 'Pause' }).click()
  const title = page.locator('.tour__title')
  const next = page.getByRole('button', { name: 'Next →' })
  await expect(title).toHaveText('What happened overnight')
  await next.click()
  await expect(title).toHaveText('What the desk did by itself')
  await next.click()
  await expect(title).toHaveText('Whom to call')

  // The truck of that supplier the model trusts least
  await next.click()
  await expect(title).toHaveText('About which truck')
  await expect(page.locator('.tour__text')).toHaveText(
    'Of its 2 trucks on the road, the one promised for Dec 14 is 87% likely to arrive late. Sam asks about that one by name.',
  )
  await expect(page.locator('.tour__behind')).toContainText('IntegratedML model LateDelivery')
  await expect
    .poll(async () => {
      const ring = await page.locator('.tour__ring').boundingBox()
      const row = await page.locator('[data-shipment="truck-87"]').boundingBox()
      return !!ring && !!row && Math.abs(ring.y - (row.y - 8)) < 2 && Math.abs(ring.height - (row.height + 16)) < 2
    })
    .toBe(true)

  // On through every stop to the closing card
  const seen = ['About which truck']
  while ((await page.locator('.tour__card--closing').count()) === 0) {
    await next.click()
    await expect(title).not.toHaveText(seen[seen.length - 1])
    seen.push((await title.textContent())!)
    if (seen[seen.length - 1] === 'Seen this before?') await expect(page.locator('.similar__case').first()).toBeVisible()
    if (seen[seen.length - 1] === 'And when a damp week comes') await expect(page.locator('.fc-would__list')).toBeVisible()
  }
  expect(seen).toEqual([
    'About which truck',
    'Which lot to pack first',
    'Which days are too damp for the dock',
    'And when a damp week comes',
    'Which baskets cannot be built in time',
    'What to pay for tonight',
    'What is still open',
    'Seen this before?',
    'Six decisions, before the coffee is cold',
  ])

  // The storm week was asked for as a preview of the one request, and nothing was sent to change anything
  expect(calls).toContain('GET /humidity?scenario=storm')
  expect(calls).toContain('GET /today?scenario=storm')
  expect(calls.filter((c) => !c.startsWith('GET '))).toEqual([])
  expect(calls.length).toBeGreaterThan(10)
})
