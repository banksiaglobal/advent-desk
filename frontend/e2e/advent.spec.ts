import { expect, test } from '@playwright/test'

test.describe('Advent calendar', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/advent')
  })

  test('has 24 windows, December 11 is today and selected', async ({ page }) => {
    await expect(page.locator('button.adv-window')).toHaveCount(24)
    const today = page.getByRole('button', { name: 'December 11, today' })
    await expect(today).toBeVisible()
    await expect(today).toHaveAttribute('aria-pressed', 'true')
    await expect(page.locator('button.adv-window[aria-label*="today"]')).toHaveCount(1)
    await expect(page.locator('.adv-card__date')).toHaveText('Friday, December 11')
    await expect(page.locator('.adv-card__eyebrow')).toHaveText('Today')
  })

  test('the house has its garlands on the three roofs and down both corners', async ({ page }) => {
    await expect(page.locator('.adv-scene .bulbs')).toHaveCount(5)
    expect(await page.locator('.adv-scene .bulbs ellipse').count()).toBeGreaterThan(40)
  })

  test('opening window 16 shows the card opened early', async ({ page }) => {
    await page.getByRole('button', { name: /^December 16\b/ }).click()
    await expect(page.locator('.adv-card__date')).toHaveText('Wednesday, December 16')
    await expect(page.locator('.adv-card__eyebrow')).toHaveText('Opened early')
    await expect(page.locator('.adv-card')).toContainText('7 likely late by the model')
  })

  test('window 2 shows how it went: 84/153', async ({ page }) => {
    const w2 = page.getByRole('button', { name: /^December 2\b/ })
    await expect(w2.locator('.adv-window__glance')).toContainText('84/153')
    await w2.click()
    await expect(page.locator('.adv-card__date')).toHaveText('Wednesday, December 2')
    await expect(page.locator('.adv-card__eyebrow')).toHaveText('How it went')
    await expect(page.locator('.adv-card')).toContainText('84 on time, 68 late, 1 missing')
  })
})
