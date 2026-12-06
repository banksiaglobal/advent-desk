import { expect, test } from '@playwright/test'

test.describe('Write-off', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/writeoff')
  })

  test('shows 5,091 units and 2 rows, all checked', async ({ page }) => {
    await expect(page.locator('.writeoff__units')).toHaveText('5,091')
    const rows = page.locator('label.writeoff__row')
    await expect(rows).toHaveCount(2)
    for (const cb of await rows.locator('input[type=checkbox]').all()) await expect(cb).toBeChecked()
    await expect(page.getByLabel('Select every lot')).toBeChecked()
  })

  test('unchecking a row changes the button text', async ({ page }) => {
    const button = page.locator('.writeoff__button')
    await expect(button).toHaveText('Write off all lots')
    await page.locator('label.writeoff__row input[type=checkbox]').first().uncheck()
    await expect(button).toHaveText('Write off 1 lot')
    await page.locator('label.writeoff__row input[type=checkbox]').first().check()
    await expect(button).toHaveText('Write off all lots')
  })

  test('button is disabled because the data is a sample', async ({ page }) => {
    await expect(page.locator('.writeoff__button')).toBeDisabled()
    await expect(page.locator('.page-header .sample-badge')).toBeVisible()
  })

  test('Back to today returns to #/', async ({ page }) => {
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
})
