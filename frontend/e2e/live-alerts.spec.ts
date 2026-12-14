import { expect, test } from '@playwright/test'

// The truck an alert is about, on the supplier card. The test plays the server: the
// card is the example of the contract (North Pole Confections) and the trucks on the
// road are two of its own, so ?shipment= has a row to open.

const truck = (id: string, promised: string) => ({
  id,
  supplierId: 'SUP-0001',
  supplierName: 'North Pole Confections',
  carrier: 'UPS',
  shippedAt: '2026-12-09',
  eta: promised,
  committedDeliveryDate: promised,
  pastDue: false,
  lateChancePct: 40,
  likelyLate: false,
  scoredAt: '2026-12-09T10:00:04Z',
  lines: [{ item: 'PART008', itemName: 'Dark Chocolate Santas', quantity: 290 }],
})

test('a supplier card with ?shipment= opens that truck with its price if late', async ({ page }) => {
  await page.route('**/api/advent-desk/v1/**', (route) =>
    new URL(route.request().url()).pathname.endsWith('/shipments/inbound')
      ? route.fulfill({ json: { today: '2026-12-11', model: null, shipments: [truck('truck-a', '2026-12-15'), truck('truck-b', '2026-12-16')] } })
      : route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } }),
  )
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/suppliers/SUP-0001?shipment=truck-b')
  await expect(page.locator('[data-shipment="truck-b"] .inbound__if')).toHaveAttribute('aria-expanded', 'true')
  await expect(page.locator('[data-shipment="truck-a"] .inbound__if')).toHaveAttribute('aria-expanded', 'false')
  await expect(page.locator('.delay__slack')).toBeVisible()
})
