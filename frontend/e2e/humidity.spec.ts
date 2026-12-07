import { expect, test } from '@playwright/test'

test.describe('Humidity', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/humidity')
  })

  test('shows the damp days of the own dataset and the conclusion', async ({ page }) => {
    await expect(page.getByRole('heading', { name: 'Humidity', exact: true })).toBeVisible()
    await expect(page.locator('.hum-total__value')).toHaveText('17')
    await expect(page.locator('.hum-total')).toContainText('of 66 days above 80%')
    await expect(page.locator('.hum-total')).toContainText('Oct 1–Dec 5, average 72.7%')
    await expect(page.getByRole('heading', { name: 'The dampest stretch is the latest one.' })).toBeVisible()
    await expect(page.locator('.hum-conclusion')).toContainText('4 days in a row above 80%, Dec 2–5')
    await expect(page.locator('.hum-conclusion')).toContainText('The dampest day was Dec 5: 93% on average.')
  })

  test('the chart has a bar for every day, red above the threshold', async ({ page }) => {
    await expect(page.locator('.hum-chart__day')).toHaveCount(66)
    await expect(page.locator('.hum-chart__day--above')).toHaveCount(17)
    await expect(page.locator('.hum-chart__threshold text')).toHaveText('80%')
    await expect(page.locator('.hum-chart__tick text')).toHaveText(['Oct 1', 'Nov 1', 'Dec 1'])
    await expect(page.locator('.hum-chart')).toHaveAttribute('aria-label', /17 of 66 days above 80%/)
  })

  test('counts the damp days at other thresholds and marks the one in use', async ({ page }) => {
    await expect(page.locator('.hum-threshold')).toHaveCount(5)
    await expect(page.locator('.hum-threshold').first()).toContainText('70%')
    await expect(page.locator('.hum-threshold').first()).toContainText('36')
    await expect(page.locator('.grid-table__row--hi')).toContainText('80% now')
    await expect(page.locator('.grid-table__row--hi')).toContainText('25.8%')
  })

  test('says where the readings come from', async ({ page }) => {
    await expect(page.locator('.hum-source')).toContainText('1,584 hourly readings from the own dataset')
    await expect(page.locator('.hum-source')).toContainText('Open-Meteo.com')
    await expect(page.locator('.hum-source code')).toContainText('/humidity/history')
  })

  test('Back to today returns to #/', async ({ page }) => {
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
})
