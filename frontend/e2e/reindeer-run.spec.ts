import { expect, test } from '@playwright/test'

test.describe('Reindeer Run on Today', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/')
    await page.evaluate(() => localStorage.removeItem('advent-desk:reindeer-run'))
    await page.reload()
  })

  test('sits above the coupons, waits for a start and shows empty scores', async ({ page }) => {
    const game = page.getByRole('application', { name: /Help Dasher deliver the gifts/ })
    await expect(game).toBeVisible()
    await expect(game).toHaveAttribute('data-state', 'idle')
    await expect(game.getByText('Click or press Space to call Dasher.', { exact: false })).toBeVisible()
    await expect(page.getByTestId('rr-best')).toHaveText('0')
    await expect(page.getByTestId('rr-last')).toHaveText('—')
    // Dasher waits in front of Santa
    await expect(page.locator('.santa__deer')).toBeVisible()

    const gameBox = await game.boundingBox()
    const couponBox = await page.locator('a.coupon').first().boundingBox()
    expect(gameBox!.y + gameBox!.height).toBeLessThan(couponBox!.y)
  })

  test('a garland hangs along the top of the game, as wide as the game', async ({ page }) => {
    const bulbs = page.locator('.rr .hanging-garland .bulbs ellipse')
    await expect(bulbs.first()).toBeVisible()
    const wide = await bulbs.count()
    expect(wide).toBeGreaterThan(15)
    await page.setViewportSize({ width: 600, height: 800 })
    await expect.poll(() => bulbs.count()).toBeLessThan(wide)
  })

  test('space starts a run without scrolling the page', async ({ page }) => {
    const game = page.getByRole('application', { name: /Help Dasher deliver the gifts/ })
    // Focus may bring the game into view (the unread alerts stand above it): the
    // page must not move after that
    await game.focus()
    const before = await page.evaluate(() => window.scrollY)
    await page.keyboard.press('Space')
    await expect(game).toHaveAttribute('data-state', 'running')
    expect(await page.evaluate(() => window.scrollY)).toBe(before)
  })

  test('Dasher leaves Santa for the field, Santa stays, and Dasher comes back on another page', async ({ page }) => {
    const game = page.getByRole('application', { name: /Help Dasher deliver the gifts/ })
    const deer = page.locator('.santa__deer')
    await game.click()
    await expect(game).toHaveAttribute('data-state', 'arriving')
    await expect(deer).toBeHidden()
    await expect(page.locator('.santa__art')).toBeVisible()
    await expect(game).toHaveAttribute('data-state', 'running')
    await expect(deer).toBeHidden()

    await page.getByRole('link', { name: /Open window 11/ }).click()
    await expect(deer).toBeVisible()
  })

  test('a reindeer that never jumps crashes, and the score is kept', async ({ page }) => {
    const game = page.getByRole('application', { name: /Help Dasher deliver the gifts/ })
    await game.click()
    await expect(game).toHaveAttribute('data-state', 'running')
    await expect(game).toHaveAttribute('data-state', 'over', { timeout: 15_000 })
    await expect(game.getByText(/Dasher ran into (a|an|two) /)).toBeVisible()

    const last = page.getByTestId('rr-last')
    await expect(last).toHaveText(/^\d+$/)
    const value = await last.textContent()
    await expect(page.getByTestId('rr-best')).toHaveText(value!)

    await page.reload()
    await expect(page.getByTestId('rr-last')).toHaveText(value!)
    await expect(page.getByTestId('rr-best')).toHaveText(value!)
  })
})
