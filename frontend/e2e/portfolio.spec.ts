import { expect, test } from '@playwright/test'

// What to pay for tonight, on the examples of the contract: from Baskets to the set to
// take, the curve of budgets and how it is counted
test('the portfolio opens from Baskets with the set to take and the curve', async ({ page }) => {
  await page.goto('/#/baskets')
  await page.getByRole('link', { name: /What to pay for tonight/ }).click()
  await expect(page).toHaveURL(/#\/portfolio$/)
  await expect(page.getByRole('heading', { name: 'What to pay for tonight' })).toBeVisible()

  await expect(page.locator('.portfolio__summary')).toContainText('Rush-order 258 units of Dark Chocolate Santas')
  await expect(page.locator('.portfolio-action')).toHaveCount(1)
  await expect(page.locator('.portfolio__left li')).toHaveCount(1)
  await expect(page.getByRole('img', { name: /Budget against revenue saved/ })).toBeVisible()

  // A step of the curve is a budget to try
  await page.getByRole('group', { name: 'Budgets to try' }).getByRole('button', { name: '$748' }).click()
  await expect(page).toHaveURL(/budget=748/)
  await expect(page.getByLabel('Budget tonight in dollars')).toHaveValue('748')

  // The assumptions are never folded away
  await expect(page.getByRole('region', { name: 'Assumptions' }).locator('dt')).toHaveCount(7)
  await expect(page.locator('.portfolio__baseline').first()).toContainText('Every action brings the same part')
})
