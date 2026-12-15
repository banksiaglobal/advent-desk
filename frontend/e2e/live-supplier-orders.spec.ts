import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// Orders on time beside the deliveries, only when the server counts them. The test
// plays the server with the example `withOrders` of the contract.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const WITH = contract.paths['/suppliers'].get.responses['200'].content['application/json'].examples.withOrders.value

test('Suppliers shows the orders on time when the server counts them', async ({ page }) => {
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const url = new URL(route.request().url())
    if (url.pathname.endsWith('/suppliers')) return route.fulfill({ json: WITH })
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/suppliers')
  const stat = page.locator('.stat', { hasText: 'Orders on time' })
  await expect(stat).toContainText(`${WITH.totals.ordersOnTimePct}%`)
  await expect(page.locator('.sup-table .grid-table__row--head')).toContainText('Orders')
  const first = WITH.suppliers[0]
  await expect(page.locator('.sup-table__row').first()).toContainText(`${first.ordersOnTime} of ${first.orders}`)
})
