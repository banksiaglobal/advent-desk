import { expect, test } from '@playwright/test'

// The contest checklist. The mock answers with the first example of the contract:
// December 14, every task answers.

test.describe('Contest checklist', () => {
  test('the header leads to the four tasks, each with its figure and where to look', async ({ page }) => {
    await page.goto('/#/')
    await page.getByRole('button', { name: 'Menu' }).click()
    await page.getByRole('link', { name: 'Contest checklist' }).click()
    await expect(page).toHaveURL(/#\/contest$/)
    await expect(page.getByRole('navigation', { name: 'All pages' })).toBeHidden()
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Contest checklist')
    await page.getByRole('button', { name: 'Menu' }).click()
    await expect(page.getByRole('link', { name: 'Contest checklist' })).toHaveAttribute('aria-current', 'page')
    await page.keyboard.press('Escape')

    await expect(page.getByRole('region', { name: 'Score' })).toContainText('4/4')
    await expect(page.getByRole('region', { name: 'Score' })).toContainText('Every task answers right now')
    await expect(page.getByRole('link', { name: 'InterSystems Programming Contest: Holiday Rush Supply Chain' }))
      .toHaveAttribute('href', 'https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain')

    const tasks = page.locator('.contest-task')
    await expect(tasks).toHaveCount(4)
    const lot = page.getByRole('listitem', { name: 'Next-Expiring Lot API' })
    await expect(lot).toContainText('Answers now')
    await expect(lot).toContainText('Butter Sugar Cookies: pack LOT-003-006, good until Jan 10; 5 older lots skipped')
    await lot.getByText('What stands behind it').click()
    await expect(lot).toContainText('GET /lots/next?item= reads the lots of the item')
    await expect(lot.getByRole('link', { name: 'In the README ↗' }))
      .toHaveAttribute('href', 'https://github.com/banksiaglobal/advent-desk/blob/main/README.md#api')

    await lot.getByRole('link', { name: 'Open Pick next lot →' }).click()
    await expect(page).toHaveURL(/#\/lots\?item=PART003$/)
  })
})
