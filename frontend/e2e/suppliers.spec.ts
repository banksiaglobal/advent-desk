import { expect, test } from '@playwright/test'

test.describe('Suppliers', () => {
  test('lists the two suppliers of the example', async ({ page }) => {
    await page.goto('/#/suppliers')
    const rows = page.locator('.sup-table__row')
    await expect(rows).toHaveCount(2)
    await expect(rows.nth(0)).toContainText('North Pole Confections')
    await expect(rows.nth(1)).toContainText('Golden Oven Bakery')
    await expect(page.getByText('59.6%').first()).toBeVisible()
  })

  test('opens a supplier, shows verdict and chart, goes back', async ({ page }) => {
    await page.goto('/#/suppliers')
    await page.getByRole('link', { name: 'North Pole Confections', exact: true }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
    await expect(page.locator('.sup-verdict__text')).toHaveText('Naughty list this week.')
    await expect(page.locator('.lollipops__item')).toHaveCount(4)
    await expect(page.locator('.lollipops__label')).toHaveText(['Nov 16', 'Nov 23', 'Nov 30', 'Dec 7'])

    await page.getByRole('link', { name: '← All suppliers' }).click()
    await expect(page).toHaveURL(/#\/suppliers$/)
    await expect(page.locator('.sup-table__row')).toHaveCount(2)
  })

  test('clicking the row (not the link) also opens the supplier', async ({ page }) => {
    await page.goto('/#/suppliers')
    await page.locator('.sup-table__row').nth(1).locator('.sup-table__week').click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0002$/)
  })

  test('logs a late-delivery issue with a suggested title', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0001')
    // The example list has an open issue about this supplier
    await expect(page.locator('.sup-verdict__open')).toContainText('Already open: an issue, North Pole Confections')
    await page.getByRole('button', { name: 'Log a late-delivery issue' }).click()
    await expect(page.getByLabel('What went wrong')).toHaveValue('North Pole Confections: 1 of 20 deliveries on time, Dec 7–11')
    // A supplier on the warning list is a high-severity issue by default
    await expect(page.getByRole('radio', { name: 'High' })).toBeChecked()
    await page.getByRole('button', { name: 'Log to SCO' }).click()
    await expect(page.getByRole('status')).toContainText('Logged as ISS-1002')
    await page.getByRole('link', { name: 'Open issues →' }).click()
    await expect(page).toHaveURL(/#\/issues$/)
    await expect(page.locator('.issue').first()).toContainText('North Pole Confections: 1 of 20 deliveries on time')
  })

  test('cancel closes the issue form without logging', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0002')
    await page.getByRole('button', { name: 'Log a late-delivery issue' }).click()
    await page.getByRole('button', { name: 'Cancel' }).click()
    await expect(page.getByLabel('What went wrong')).toHaveCount(0)
    await expect(page.getByRole('button', { name: 'Log a late-delivery issue' })).toBeVisible()
  })

  test('Back to today returns to #/', async ({ page }) => {
    await page.goto('/#/suppliers')
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })

  test('Back to today works from a supplier card', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0001')
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
})
