import { expect, test } from '@playwright/test'

// Was the model right? on Suppliers. The mock answers with the first example of the
// contract: the last week of a desk installed on December 14, replayed day by day.

test.describe('Was the model right?', () => {
  test('the called trucks against the rest, band by band, and what was compared', async ({ page }) => {
    await page.goto('/#/suppliers')
    const acc = page.getByRole('region', { name: 'Was the model right?' })
    await expect(acc.locator('.acc__summary')).toContainText('the model called 72 of 190 deliveries likely late, and 63 of them were late (87.5%)')

    const shares = acc.locator('.acc-share')
    await expect(shares).toHaveCount(3)
    await expect(shares.nth(0)).toContainText('Called likely late (50% or more)')
    await expect(shares.nth(0)).toContainText('87.5%')
    await expect(shares.nth(0)).toContainText('63 of 72 were late')
    await expect(shares.nth(1)).toContainText('45 of 118 were late all the same')
    await expect(shares.nth(2)).toContainText('56.8%')

    const rows = acc.locator('.acc-bands__table tbody tr')
    await expect(rows).toHaveCount(4)
    await expect(rows.nth(3)).toContainText('75–100%')
    await expect(rows.nth(3)).toContainText('92.6%')
    await expect(rows.nth(3)).toContainText('90.7%')

    await acc.getByText('What is compared').click()
    await expect(acc.locator('.acc__how')).toContainText('The model in use today is not the one compared')
    await expect(acc.locator('.acc__how')).toContainText('190 of 190 deliveries compared')
  })

  test('from a supplier: "Was it right last week?" leads to the comparison', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0001')
    await page.getByRole('link', { name: 'Was it right last week? →' }).click()
    await expect(page).toHaveURL(/#\/suppliers$/)
    await expect(page.getByRole('region', { name: 'Was the model right?' }).getByRole('heading')).toBeInViewport()
  })
})
