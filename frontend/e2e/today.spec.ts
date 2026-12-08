import { expect, test } from '@playwright/test'

import type { Page } from '@playwright/test'

const coupon = (page: Page, code: string) =>
  page.locator('a.coupon', { has: page.locator('.coupon__code', { hasText: code }) })

test.describe('Today', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/')
  })

  test('header shows the date, countdown and mock marker', async ({ page }) => {
    const header = page.locator('header.header')
    await expect(header.getByText('Friday, December 11')).toBeVisible()
    await expect(header.locator('.header__days')).toHaveText('13')
    await expect(header.getByText('days to')).toBeVisible()
    await expect(header.getByText('mock data')).toBeVisible()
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

  test('morning brief stands above the coupons', async ({ page }) => {
    const brief = page.locator('section.brief')
    await expect(brief.locator('.brief__text')).toContainText('8 expired lots with 5,091 units are still on the shelves')
    await expect(brief.locator('.brief__text')).toContainText('then call North Pole Confections.')
    await expect(brief.locator('.brief__by')).toHaveText(/^Written by AI from the numbers below\. Every number in it was checked against them\./)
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

  test('Ask Sam again changes the quote', async ({ page }) => {
    const quote = page.locator('.monday__quote')
    const first = await quote.textContent()
    await page.getByRole('button', { name: 'Ask Sam again' }).click()
    await expect(quote).not.toHaveText(first!)
  })

  test('On the floor, next to the PDF, opens the pick screen', async ({ page }) => {
    await page.getByRole('link', { name: 'On the floor →' }).click()
    await expect(page).toHaveURL(/#\/pick$/)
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
