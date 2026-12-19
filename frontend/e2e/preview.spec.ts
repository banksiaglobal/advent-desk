import { expect, test } from '@playwright/test'

// Looking ahead. Mock mode answers every day with the examples of the contract; the
// header and the note show the day chosen, and nothing can be changed on it.

test.describe('Looking ahead', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/')
  })

  test('the date in the header opens the choice of day, from today to Jan 10', async ({ page }) => {
    const button = page.locator('.day-picker__button')
    await expect(button).toHaveText(/Friday, December 11/)
    await button.click()
    const panel = page.getByRole('dialog', { name: 'Look ahead' })
    await expect(panel).toBeVisible()
    const input = panel.getByLabel('Look ahead to')
    await expect(input).toHaveAttribute('min', '2026-12-11')
    await expect(input).toHaveAttribute('max', '2027-01-10')
    await expect(panel.getByRole('button')).toHaveText(['Look', /Tomorrow\s*Dec 12/, /In a week\s*Dec 18/, /Christmas Eve\s*Dec 24/])
    await page.keyboard.press('Escape')
    await expect(panel).toHaveCount(0)
    // Esc gives the focus back to the date in the header
    await expect(button).toBeFocused()
    await expect(page.locator('.preview-note')).toHaveCount(0)
  })

  test('a later day: the header, the countdown and the Preview note follow, and back', async ({ page }) => {
    await page.locator('.day-picker__button').click()
    await page.getByRole('button', { name: /In a week/ }).click()

    await expect(page.locator('.day-picker__button')).toHaveText(/Friday, December 18/)
    await expect(page.locator('.header__days')).toHaveText('6')
    const note = page.locator('.preview-note')
    await expect(note).toContainText('Preview')
    await expect(note).toContainText('Friday, December 18, in 7 days')

    // The day stays while Sam moves between screens
    await page.goto('/#/stores')
    await expect(page.locator('.preview-note')).toBeVisible()

    await note.getByRole('button', { name: 'Back to today, Dec 11' }).click()
    await expect(page.locator('.preview-note')).toHaveCount(0)
    await expect(page.locator('.day-picker__button')).toHaveText(/Friday, December 11/)
  })

  test('a day typed in the field waits for Look, or Enter, and is looked at then', async ({ page }) => {
    await page.locator('.day-picker__button').click()
    const input = page.getByLabel('Look ahead to')
    await input.fill('2026-12-24')
    // Not yet: arrows and typing only move the draft
    await expect(page.locator('.preview-note')).toHaveCount(0)
    await page.getByRole('button', { name: 'Look', exact: true }).click()
    await expect(page.locator('.preview-note')).toContainText('Thursday, December 24, in 13 days')

    await page.locator('.day-picker__button').click()
    await page.getByLabel('Look ahead to').fill('2026-12-20')
    await page.getByLabel('Look ahead to').press('Enter')
    await expect(page.locator('.preview-note')).toContainText('Sunday, December 20, in 9 days')
  })

  test('nothing that writes can be pressed on a day that has not come', async ({ page }) => {
    await page.locator('.day-picker__button').click()
    await page.getByRole('button', { name: /Tomorrow/ }).click()
    const locked = 'Nothing can be changed on a day that has not come. Go back to today to do this.'

    await page.goto('/#/issues')
    for (const name of ['Log an issue']) {
      await expect(page.getByRole('button', { name })).toBeDisabled()
      await expect(page.getByRole('button', { name })).toHaveAttribute('title', locked)
    }
    await expect(page.getByRole('button', { name: 'Resolve' }).first()).toBeDisabled()

    await page.goto('/#/suppliers/SUP-0001')
    await expect(page.getByRole('button', { name: 'Log a late-delivery issue' })).toBeDisabled()

    await page.goto('/#/humidity')
    await page.getByLabel('Alert when a day is above').fill('85')
    await expect(page.getByRole('button', { name: 'Save' })).toBeDisabled()

    await page.goto('/#/writeoff')
    await expect(page.locator('.writeoff__button')).toHaveAttribute('title', locked)
  })

  test('a reload is about today again', async ({ page }) => {
    await page.locator('.day-picker__button').click()
    await page.getByRole('button', { name: /Tomorrow/ }).click()
    await expect(page.locator('.preview-note')).toBeVisible()
    await page.reload()
    await expect(page.locator('.day-picker__button')).toHaveText(/Friday, December 11/)
    await expect(page.locator('.preview-note')).toHaveCount(0)
  })
})
