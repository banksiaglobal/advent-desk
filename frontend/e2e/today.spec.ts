import { expect, test } from '@playwright/test'

import type { Page } from '@playwright/test'

const coupon = (page: Page, code: string) =>
  page.locator('a.coupon', { has: page.locator('.coupon__code', { hasText: code }) })

test.describe('Today', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/')
  })

  test('header shows the date, countdown and mock marker, and the menu in the corner', async ({ page }) => {
    const header = page.locator('header.header')
    await expect(header.getByText('Friday, December 11')).toBeVisible()
    await expect(header.locator('.header__days')).toHaveText('13')
    await expect(header.getByText('days to')).toBeVisible()
    await expect(header.getByText('mock data')).toBeVisible()
    // The menu is the last thing of the header, right of the days
    const days = (await header.locator('.header__countdown').boundingBox())!
    const menu = (await header.getByRole('button', { name: 'Menu' }).boundingBox())!
    expect(menu.x).toBeGreaterThan(days.x + days.width)
  })

  test('renders the 7 coupons with their numbers', async ({ page }) => {
    const coupons = page.locator('a.coupon')
    await expect(coupons).toHaveCount(7)
    await expect(coupons.locator('.coupon__code')).toHaveText(['BSK', 'SUP', 'LOT', 'EXP', 'HUM', 'STR', 'ISS'])
    await expect(coupon(page, 'SUP').locator('.coupon__value')).toHaveText('59.6%')
    await expect(coupon(page, 'LOT').locator('.coupon__value')).toHaveText('51 / 120')
    await expect(coupon(page, 'BSK').locator('.coupon__value')).toHaveText('6 / 8')
    await expect(coupon(page, 'STR').locator('.coupon__value')).toHaveText('1,054')
  })

  test('the morning brief opens with the bell, above the alerts', async ({ page }) => {
    await expect(page.locator('section.brief')).toHaveCount(0)
    await page.getByRole('button', { name: /^Alerts, / }).click()
    const brief = page.getByRole('dialog', { name: 'Alerts' }).locator('section.brief')
    await expect(brief.locator('.brief__text')).toContainText('8 expired lots with 5,091 units are still on the shelves')
    await expect(brief.locator('.brief__text')).toContainText('then call North Pole Confections.')
    await expect(brief.locator('.brief__by')).toHaveText(/^Written by AI from the numbers of Today\. Every number in it was checked against them\./)
    await expect(brief.locator('.sample-badge')).toHaveText('sample')
  })

  test('sample badge is visible', async ({ page }) => {
    await expect(page.locator('.sample-badge').first()).toBeVisible()
    await expect(page.locator('.today__lead .sample-badge')).toHaveText('sample')
    await expect(page.locator('a.coupon .sample-badge')).toHaveCount(7)
  })

  for (const [code, hash] of [
    ['SUP', '#/suppliers'],
    ['EXP', '#/writeoff'],
    ['LOT', '#/lots'],
    ['STR', '#/stores'],
    ['HUM', '#/humidity'],
    ['ISS', '#/issues'],
    ['BSK', '#/baskets'],
  ] as const) {
    test(`coupon ${code} leads to ${hash}`, async ({ page }) => {
      await page.locator('a.coupon', { has: page.locator('.coupon__code', { hasText: code }) }).click()
      await expect(page).toHaveURL(new RegExp(`${hash}$`))
    })
  }

  test('huddle has 5 to-dos linking to screens with params', async ({ page }) => {
    const items = page.locator('a.huddle__item')
    await expect(items).toHaveCount(5)
    await expect(items.nth(0)).toHaveAttribute('href', '#/lots?item=PART003')
    await expect(items.nth(1)).toHaveAttribute('href', '#/baskets/PROD008')
    await expect(items.nth(2)).toHaveAttribute('href', '#/writeoff')
    await expect(items.nth(3)).toHaveAttribute('href', '#/suppliers/SUP-0001')
    await expect(items.nth(4)).toHaveAttribute('href', '#/humidity')
  })

  test('to-do 1 opens Lots for PART003', async ({ page }) => {
    await page.locator('a.huddle__item').nth(0).click()
    await expect(page).toHaveURL(/#\/lots\?item=PART003$/)
    await expect(page.getByRole('heading', { name: 'Pick next lot' })).toBeVisible()
  })

  test('to-do 4 opens the supplier card', async ({ page }) => {
    await page.locator('a.huddle__item').nth(3).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
    await expect(page.getByRole('heading', { name: 'North Pole Confections', exact: true })).toBeVisible()
  })

  test('Today has no Ask block, no Monday-morning test and no alerts list: the bell and the button at the bottom have them', async ({ page }) => {
    await expect(page.getByRole('region', { name: 'Ask the desk' })).toHaveCount(0)
    await expect(page.getByText('Monday-morning test')).toHaveCount(0)
    await expect(page.getByRole('region', { name: 'Unread alerts' })).toHaveCount(0)
    await expect(page.getByRole('button', { name: /^Alerts, \d+ unread/ })).toBeVisible()
    await expect(page.getByRole('button', { name: 'Ask the desk' })).toBeVisible()
  })

  test('the floor screens are not on Today nor in the menu: they are handed over from Pick next lot', async ({ page }) => {
    await expect(page.getByRole('link', { name: /On the floor/ })).toHaveCount(0)
    await page.getByRole('button', { name: 'Menu' }).click()
    const menu = page.getByRole('navigation', { name: 'All pages' })
    await expect(menu.getByRole('link', { name: 'Pick next lot' })).toBeVisible()
    await expect(menu.getByRole('link', { name: /On the floor/ })).toHaveCount(0)
  })

  test('Download PDF says that mock mode has no report', async ({ page }) => {
    await page.getByRole('button', { name: /Download PDF/ }).click()
    await expect(page.getByRole('alert')).toHaveText('The report is made by the server, and mock mode has none.')
  })

  test('revenue by basket lists 8 baskets', async ({ page }) => {
    await expect(page.locator('.revenue__list li')).toHaveCount(8)
    await expect(page.locator('.revenue__list li').first()).toContainText('$79,641')
  })
})
