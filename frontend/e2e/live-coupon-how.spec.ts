import { readFileSync } from 'node:fs'
import { expect, test, type Page } from '@playwright/test'
import { parse } from 'yaml'

// How a coupon of Today is counted: the "i" beside the coupon. /today answers with the
// example of the contract that carries it, December 11.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const TODAY = contract.paths['/today'].get.responses['200'].content['application/json'].examples.howComputed.value

test.beforeEach(async ({ page }) => {
  await page.route('**/api/advent-desk/v1/**', (route) => {
    if (new URL(route.request().url()).pathname.endsWith('/today')) return route.fulfill({ json: TODAY })
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )
})

const wrap = (page: Page, code: string) =>
  page.locator('.coupon-wrap', { has: page.locator('.coupon__code', { hasText: code }) })

test.describe('How it is counted', () => {
  test('a share: what was counted out of what, the source and the days', async ({ page }) => {
    await page.goto('/#/')
    const sup = wrap(page, 'SUP')
    const info = sup.getByRole('button', { name: 'How “Suppliers on time” is counted' })
    await info.click()
    await expect(info).toHaveAttribute('aria-expanded', 'true')
    const how = page.getByRole('region', { name: 'How “Suppliers on time” is counted' })
    await expect(how).toContainText('Supply shipments delivered in the last 7 days (Dec 5–11) that arrived on the committed day or earlier')
    await expect(how.locator('.coupon-how__part').first()).toHaveText('112 arrived on the committed day or earlier')
    await expect(how.locator('.coupon-how__part').nth(1)).toHaveText('324 supply shipments delivered in the last 7 days')
    await expect(how.locator('.coupon-how__pct')).toHaveText('= 34.6%')
    await expect(how).toContainText('From SCO Business KPI SupplierOnTimeLast7Days (cube AdventDeskDeliveries, level Window).')
    await expect(how).toContainText('For Dec 11, Dec 5 to Dec 11.')

    // Escape closes it and gives the focus back; the coupon still leads to its screen
    await page.keyboard.press('Escape')
    await expect(how).toBeHidden()
    await expect(info).toBeFocused()
    await sup.locator('a.coupon').click()
    await expect(page).toHaveURL(/#\/suppliers$/)
  })

  test('a sum adds up, the highest is marked, one card open at a time', async ({ page }) => {
    await page.goto('/#/')
    await wrap(page, 'EXP').locator('.coupon__info').click()
    const exp = wrap(page, 'EXP').locator('.coupon-how')
    await expect(exp.locator('tbody tr')).toHaveCount(7)
    await expect(exp.locator('tfoot')).toHaveText('In all8')
    await expect(exp).toContainText('For Dec 11, as it stands now.')

    // Another "i": the first card closes, as with a click anywhere else
    await wrap(page, 'HUM').locator('.coupon__info').click()
    await expect(exp).toBeHidden()
    const hum = wrap(page, 'HUM').locator('.coupon-how')
    await expect(hum.locator('tr.is-top')).toHaveText('Tue 1589%')
    await expect(hum).toContainText('The highest is the figure on the coupon.')
  })
})
