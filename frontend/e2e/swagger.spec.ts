import { expect, test } from '@playwright/test'

test('the Swagger page shows the API contract', async ({ page }) => {
  await page.goto('/swagger.html')
  await expect(page).toHaveTitle('Advent Desk API')
  await expect(page.getByRole('heading', { name: /Advent Desk API/ })).toBeVisible()
  // An implemented endpoint and one that is in the contract but not built yet
  await expect(page.locator('.opblock-summary-path', { hasText: '/lots/next' })).toBeVisible()
  await expect(page.locator('.opblock-summary-path', { hasText: /^\/baskets\/\{id\}$/ })).toBeVisible()
})

test('"Try it out" calls the server the page came from, with the application account', async ({ page }) => {
  await page.goto('/swagger.html')
  await expect(page.locator('.servers select')).toHaveValue('/api/advent-desk/v1')
  await page.getByRole('button', { name: 'Authorize' }).click()
  await expect(page.getByRole('heading', { name: /basicAuth/ })).toBeVisible()
})
