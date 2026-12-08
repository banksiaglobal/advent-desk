import { expect, test } from '@playwright/test'

test.describe('Issues', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/issues')
  })

  test('shows the open issues of the example, newest first', async ({ page }) => {
    await expect(page.locator('.issue')).toHaveCount(3)
    await expect(page.locator('.issue__title')).toHaveText([
      'Dock door 3 sticks – call maintenance',
      'North Pole Confections: 1 of 20 deliveries on time, Dec 7–11',
      'Chocolate Covered Pretzels (8 oz): lot expired Nov 21, 230 units still on the shelf',
    ])
    await expect(page.getByRole('button', { name: 'Open 3' })).toHaveAttribute('aria-pressed', 'true')
    await expect(page.locator('.issue').nth(1)).toContainText('SCO suggests: Call North Pole Confections')
  })

  test('an issue logged from the desk shows its number, one SCO raised shows no GUID', async ({ page }) => {
    await expect(page.locator('.issue').nth(0).locator('.issue__id')).toHaveText('ISS-1001')
    await expect(page.locator('.issue').nth(1).locator('.issue__id')).toHaveCount(0)
    await expect(page.locator('.iss-list')).not.toContainText('DECEBAF7')
  })

  test('similar past cases open under an issue on request', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'North Pole Confections' })
    const toggle = card.getByRole('button', { name: /Seen this before\?/ })
    await expect(toggle).toHaveAttribute('aria-expanded', 'false')
    await expect(card.locator('.similar__case')).toHaveCount(0)
    await toggle.click()
    await expect(toggle).toHaveAttribute('aria-expanded', 'true')
    const cases = card.locator('.similar__case')
    await expect(cases).toHaveCount(3)
    await expect(cases.first()).toContainText('81% alike')
    await expect(cases.first()).toContainText('Dec 2025')
    await expect(cases.first()).toContainText('North Pole Confections late all week')
    await expect(cases.first()).toContainText('What worked: Called their dispatcher on Monday')
    await toggle.click()
    await expect(card.locator('.similar__case')).toHaveCount(0)
  })

  test('the supplier issue links to the supplier card', async ({ page }) => {
    await page.getByRole('link', { name: 'Supplier SUP-0001' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
  })

  test('resolving an issue moves it to Closed', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'North Pole Confections' })
    await card.getByRole('button', { name: 'Resolve' }).click()
    await card.getByLabel('What was done (optional)').fill('Two trucks moved to Monday.')
    await card.getByRole('button', { name: 'Close issue' }).click()

    await expect(page.locator('.issue')).toHaveCount(2)
    await expect(page.getByRole('button', { name: 'Open 2' })).toBeVisible()
    await page.getByRole('button', { name: 'Closed 1' }).click()
    await expect(page).toHaveURL(/status=closed/)
    await expect(page.locator('.issue')).toHaveCount(1)
    await expect(page.locator('.issue')).toContainText('North Pole Confections')
    await expect(page.locator('.issue')).toContainText('Closed')
    await expect(page.locator('.issue').getByRole('button', { name: 'Resolve' })).toHaveCount(0)
  })

  test('cancel keeps the issue open', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'Chocolate Covered Pretzels' })
    await card.getByRole('button', { name: 'Resolve' }).click()
    await card.getByRole('button', { name: 'Cancel' }).click()
    await expect(card.getByRole('button', { name: 'Resolve' })).toBeVisible()
    await expect(page.locator('.issue')).toHaveCount(3)
  })

  test('logs an issue by hand', async ({ page }) => {
    await page.getByRole('button', { name: 'Log an issue' }).click()
    const submit = page.getByRole('button', { name: 'Log to SCO' })
    await expect(submit).toBeDisabled()
    await page.getByLabel('What went wrong').fill('Dock door 3 does not close')
    await page.getByRole('radio', { name: 'Low' }).check()
    await submit.click()

    // The form closes and the new issue is on top of the open list
    await expect(page.getByLabel('What went wrong')).toHaveCount(0)
    const first = page.locator('.issue').first()
    await expect(first).toContainText('Dock door 3 does not close')
    await expect(first).toContainText('Logged by Sam')
    await expect(first.locator('.sev-tag')).toHaveText('low')
    await expect(page.getByRole('button', { name: 'Open 4' })).toBeVisible()
  })

  test('the Open issues coupon on Today leads here', async ({ page }) => {
    await page.goto('/#/')
    await page.locator('a.coupon', { hasText: 'Open issues' }).click()
    await expect(page).toHaveURL(/#\/issues$/)
  })
})
