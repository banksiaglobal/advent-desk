import { expect, test } from '@playwright/test'

// Questions to suppliers and the supplier's page, with the examples of the contract.

test('the questions say what came of them, and a demo gives the link of the supplier', async ({ page }) => {
  await page.goto('/#/requests')
  await expect(page.getByRole('heading', { name: 'Questions to suppliers' })).toBeVisible()
  const cards = page.locator('.req-card')
  await expect(cards).toHaveCount(3)
  // Silent, and no basket waits for the truck: no call needed
  await expect(cards.nth(0).locator('.req-card__status')).toHaveText('No call needed')
  await expect(cards.nth(0).getByRole('link', { name: 'Call sheet →' })).toHaveCount(0)
  await expect(page.locator('.stat', { hasText: 'No call needed' })).toContainText('1')
  // Silent: the warehouse manager calls
  await expect(cards.nth(1)).toContainText('did not answer')
  await expect(cards.nth(1).getByRole('link', { name: 'Call sheet →' })).toBeVisible()
  // Answered with a day: the price by the desk and by SCO
  await expect(cards.nth(2)).toContainText('Another day')
  await expect(cards.nth(2)).toContainText('SCO scenario analysis (ISS-1013): No baskets lost')

  await expect(page.getByRole('region', { name: 'Who keeps their word' }).locator('li').first()).toContainText('Harvest Hollow Nut Co.')

  await page.getByRole('button', { name: 'Ask as a demo' }).click()
  const link = page.getByRole('link', { name: "Open the supplier's page ↗" })
  await expect(link).toHaveAttribute('href', '#/reply/789d8ec69d9bd70c1d25af77a7343fa3ab4fb121')
})

test('the supplier answers on a page of its own, with no sign-in and nothing of the desk', async ({ page }) => {
  await page.goto('/#/reply/789d8ec69d9bd70c1d25af77a7343fa3ab4fb121')
  await expect(page.getByRole('heading', { name: 'Is your truck due Dec 16 on time?' })).toBeVisible()
  await expect(page.locator('.header')).toHaveCount(0)
  await expect(page.locator('.reply__cargo')).toContainText('Dark Chocolate Santas')

  const send = page.getByRole('button', { name: 'Send the answer' })
  await expect(send).toBeDisabled()
  await page.getByLabel('It comes on another day').check()
  await expect(send).toBeDisabled()
  await page.getByLabel('The day it arrives').fill('2026-12-17')
  await send.click()
  await expect(page.locator('.reply__message')).toHaveText('Thank you. We expect the truck on Dec 17.')
})
