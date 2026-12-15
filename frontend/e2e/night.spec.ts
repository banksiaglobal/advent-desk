import { expect, test } from '@playwright/test'

// The night shift with the example `morning` of the contract: one thing done by the desk,
// two waiting for a signature, the rest signed, rejected or taken back.

test('the night shift shows what waits for a signature first, then the journal and the policy', async ({ page }) => {
  await page.goto('/#/night')
  await expect(page.getByRole('heading', { name: 'Night shift' })).toBeVisible()
  await expect(page.locator('.night__headline')).toContainText('While the desk was closed')

  const waiting = page.getByRole('region', { name: 'Waits for a signature' })
  await expect(waiting.locator('.night-card')).toHaveCount(2)
  await expect(waiting.getByRole('button', { name: 'Approve' })).toHaveCount(2)
  await expect(waiting.getByRole('button', { name: 'Reject' })).toHaveCount(2)

  const journal = page.getByRole('region', { name: 'Journal' })
  await expect(journal.locator('.night-card')).toHaveCount(4)
  // The issue the desk logged itself can be taken back, and asks first
  await journal.getByRole('button', { name: 'Take back' }).click()
  await expect(journal.getByRole('button', { name: 'Yes, take back' })).toBeVisible()
  await journal.getByRole('button', { name: 'No' }).click()

  // A letter can be read before it is signed
  await waiting.getByText(/^The letter:/).click()
  await expect(waiting.locator('.night-card__letter pre')).toContainText('Dear Giftly Online')
})
