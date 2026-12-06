import { expect, test } from '@playwright/test'

test.describe('Issues', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/issues')
  })

  test('shows the open issues of the example, newest first', async ({ page }) => {
    await expect(page.locator('.issue')).toHaveCount(2)
    await expect(page.locator('.issue__id')).toHaveText(['ISS-1041', 'ISS-1040'])
    await expect(page.getByRole('button', { name: 'Open 2' })).toHaveAttribute('aria-pressed', 'true')
    await expect(page.locator('.issue').first()).toContainText('SCO suggests: Pull the lot today')
  })

  test('the supplier issue links to the supplier card', async ({ page }) => {
    await page.getByRole('link', { name: 'Supplier SUP-0001' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
  })

  test('resolving an issue moves it to Closed', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'ISS-1040' })
    await card.getByRole('button', { name: 'Resolve' }).click()
    await card.getByLabel('What was done (optional)').fill('Two trucks moved to Monday.')
    await card.getByRole('button', { name: 'Close issue' }).click()

    await expect(page.locator('.issue')).toHaveCount(1)
    await expect(page.getByRole('button', { name: 'Open 1' })).toBeVisible()
    await page.getByRole('button', { name: 'Closed 1' }).click()
    await expect(page).toHaveURL(/status=closed/)
    await expect(page.locator('.issue')).toHaveCount(1)
    await expect(page.locator('.issue')).toContainText('ISS-1040')
    await expect(page.locator('.issue')).toContainText('Closed')
    await expect(page.locator('.issue').getByRole('button', { name: 'Resolve' })).toHaveCount(0)
  })

  test('cancel keeps the issue open', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'ISS-1041' })
    await card.getByRole('button', { name: 'Resolve' }).click()
    await card.getByRole('button', { name: 'Cancel' }).click()
    await expect(card.getByRole('button', { name: 'Resolve' })).toBeVisible()
    await expect(page.locator('.issue')).toHaveCount(2)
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
    await expect(page.getByRole('button', { name: 'Open 3' })).toBeVisible()
  })

  test('the Open issues coupon on Today leads here', async ({ page }) => {
    await page.goto('/#/')
    await page.locator('a.coupon', { hasText: 'Open issues' }).click()
    await expect(page).toHaveURL(/#\/issues$/)
  })
})
