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

  test('the week ahead names the damp days and what goes soft first', async ({ page }) => {
    const alert = page.locator('.fc-alert')
    await expect(alert.locator('.fc-alert__text')).toHaveText('3 damp days ahead')
    await expect(alert).toContainText('Above 80% on Tue 15, Wed 16 and Thu 17. Dampest: Wed 16, 91%.')
    await expect(alert.locator('.fc-soft li')).toHaveCount(4)
    await expect(alert.locator('.fc-soft li').first()).toContainText('Butter Sugar Cookies (12 ct)')
    await expect(alert.locator('.fc-soft li').first()).toContainText('9,400')
  })

  test('a day of the forecast is red above the threshold', async ({ page }) => {
    await expect(page.locator('.fc-day')).toHaveCount(7)
    await expect(page.locator('.fc-day--above .fc-day__label')).toHaveText(['Tue 15', 'Wed 16', 'Thu 17'])
    await expect(page.locator('.fc-day').nth(5)).toContainText('14.8 mm')
    await expect(page.locator('.fc-source')).toContainText('Open-Meteo.com')
  })

  test('a goods line opens Lots for that item', async ({ page }) => {
    await page.getByRole('link', { name: 'Gingerbread Cookies (10 ct)' }).click()
    await expect(page).toHaveURL(/#\/lots\?item=PART004$/)
  })

  test('moving the threshold judges the days again', async ({ page }) => {
    const field = page.getByLabel('Alert when a day is above')
    const save = page.getByRole('button', { name: 'Save' })
    await expect(field).toHaveValue('80')
    await expect(save).toBeDisabled()

    await field.fill('30')
    await expect(page.locator('.fc-threshold__note--bad')).toHaveText('A whole number from 40 to 100.')
    await expect(save).toBeDisabled()

    await field.fill('85')
    await save.click()
    await expect(page.locator('.fc-alert__text')).toHaveText('2 damp days ahead')
    await expect(page.locator('.fc-day--above .fc-day__label')).toHaveText(['Tue 15', 'Wed 16'])
    await expect(field).toHaveValue('85')
    await expect(save).toBeDisabled()
  })

  test('says where the readings come from', async ({ page }) => {
    await expect(page.locator('.hum-source')).toContainText('1,584 hourly readings from the own dataset')
    await expect(page.locator('.hum-source')).toContainText('Open-Meteo.com')
  })

  test('Back to today returns to #/', async ({ page }) => {
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
})
