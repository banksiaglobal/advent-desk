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

for (const [hash, title] of [
  ['humidity', 'Humidity'],
  ['issues', 'Issues'],
  ['baskets', 'Baskets at risk'],
  ['baskets/PROD003', 'Basket'],
] as const) {
  test(`placeholder #/${hash} has a way back`, async ({ page }) => {
    await page.goto(`/#/${hash}`)
    await expect(page.getByRole('heading', { name: title, exact: true })).toBeVisible()
    await page.getByRole('link', { name: '← Back to today' }).click()
    await expect(page).toHaveURL(/#\/$/)
  })
}
