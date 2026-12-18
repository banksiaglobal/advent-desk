import { expect, test } from '@playwright/test'

test.describe('Stores', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/stores')
  })

  test('shows the late deliveries and the conclusion', async ({ page }) => {
    await expect(page.locator('.str-total__value')).toHaveText('1,054')
    await expect(page.locator('.str-total')).toContainText('26.8% of 3,934 delivered')
    await expect(page.getByRole('heading', { name: 'It is not one store.' })).toBeVisible()
    await expect(page.locator('.str-name')).toHaveCount(2)
    await expect(page.locator('.str-total__orders')).toContainText(/^By order, not by delivery: [\d,]+ store orders late or still open past their date$/)
  })

  test('the conclusion links to suppliers', async ({ page }) => {
    await page.getByRole('link', { name: 'See the suppliers →' }).click()
    await expect(page).toHaveURL(/#\/suppliers$/)
  })
})
