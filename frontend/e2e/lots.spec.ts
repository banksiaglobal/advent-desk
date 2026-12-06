import { expect, test } from '@playwright/test'

test.describe('Pick next lot', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/lots?item=PART003')
  })

  test('shows the next lot', async ({ page }) => {
    const card = page.locator('.next-lot')
    await expect(card.locator('.next-lot__code')).toHaveText('LOT-003-006')
    await expect(card).toContainText('2,960')
    await expect(card).toContainText('Jan 11, 2027')
    await expect(card.locator('.next-lot__facts div').nth(2).locator('.num')).toHaveText('31')
    await expect(card).toContainText('days left')
    await expect(card).toContainText('Skipped 5 too close to ship')
  })

  test('table has 3 lots with their tags', async ({ page }) => {
    const rows = page.locator('.grid-table__row:not(.grid-table__row--head)')
    await expect(rows).toHaveCount(3)
    await expect(rows.nth(0)).toContainText('LOT-003-001')
    await expect(rows.nth(0).locator('.lot-tag')).toHaveText('Too close to ship')
    await expect(rows.nth(1).locator('.lot-tag')).toHaveText('Pack next')
    await expect(rows.nth(2).locator('.lot-tag')).toHaveText('Later')
  })

  test('curl line asks for /lots/next?item=PART003', async ({ page }) => {
    await expect(page.locator('.curl code')).toContainText('/lots/next?item=PART003')
  })

  test('stock panel shows usable quantity and baskets', async ({ page }) => {
    await expect(page.locator('.lots__stock-value')).toHaveText('9,400')
    await expect(page.locator('.lots__baskets li')).toHaveCount(3)
  })

  test('Back to today returns to #/', async ({ page }) => {
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
})
