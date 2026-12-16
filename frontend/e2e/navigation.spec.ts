import { expect, test } from '@playwright/test'

test('unknown route shows Nothing here', async ({ page }) => {
  await page.goto('/#/nope')
  await expect(page.getByRole('heading', { name: 'Nothing here' })).toBeVisible()
  await page.getByRole('link', { name: '← Back to today' }).click()
  await expect(page).toHaveURL(/#\/$/)
})

test('the Santa link in the corner goes to the advent calendar', async ({ page }) => {
  await page.goto('/#/')
  const santa = page.getByRole('link', { name: 'Open window 11 of the advent calendar' })
  await expect(santa).toBeVisible()
  await santa.click()
  await expect(page).toHaveURL(/#\/advent$/)
})

test('Santa is available on other screens too', async ({ page }) => {
  await page.goto('/#/stores')
  await expect(page.locator('a.santa')).toHaveAttribute('href', '#/advent')
})

test('the brand link in the header returns to Today', async ({ page }) => {
  await page.goto('/#/stores')
  await page.locator('a.header__brand').click()
  await expect(page).toHaveURL(/#\/$/)
})

test('mock mode listens to no events: no badge in the menu, no notes', async ({ page }) => {
  await page.goto('/#/')
  await expect(page.locator('.header__countdown')).toBeVisible()
  await page.getByRole('button', { name: 'Menu' }).click()
  await expect(page.getByRole('navigation', { name: 'All pages' })).toBeVisible()
  await expect(page.locator('.header__live')).toHaveCount(0)
  await expect(page.locator('.live-event')).toHaveCount(0)
})

// Every screen but Today has the same way back
for (const hash of [
  'lots', 'writeoff', 'suppliers', 'suppliers/SUP-0001', 'stores', 'humidity',
  'issues', 'advent', 'baskets', 'baskets/PROD003',
]) {
  test(`#/${hash} has a way back to Today`, async ({ page }) => {
    await page.goto(`/#/${hash}`)
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
}
