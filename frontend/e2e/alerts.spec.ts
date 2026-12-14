import { expect, test } from '@playwright/test'

// Alerts, on the example "desk" of the contract: six alerts of all four kinds, five
// of them unread. The mock gives that example whatever the query asks.

test.describe('Alerts', () => {
  test('the bell counts the unread and opens the latest, the most severe first', async ({ page }) => {
    await page.goto('/#/stores')
    const bell = page.getByRole('button', { name: 'Alerts, 5 unread' })
    await expect(bell.locator('.bell__count')).toHaveText('5')
    await bell.click()

    const panel = page.getByRole('dialog', { name: 'Alerts' })
    const cards = panel.locator('.alert')
    await expect(cards).toHaveCount(6)
    await expect(cards.first()).toHaveClass(/alert--high/)
    await expect(cards.first().locator('.alert__kind')).toHaveText('Promise broken')
    await expect(cards.first().locator('.impact-figure')).toHaveText('80 baskets, $4,569')
    await expect(cards.last()).toHaveClass(/alert--read/)

    await page.keyboard.press('Escape')
    await expect(panel).toHaveCount(0)
  })

  test('an alert about a truck opens its supplier, with the truck in the address, and is read', async ({ page }) => {
    await page.goto('/#/stores')
    await page.getByRole('button', { name: /^Alerts/ }).click()
    await page.locator('.bell__panel .alert__title').first().click()

    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001\?shipment=1a2c5e98-262c-4ae9-b0a0-178b0b37234e$/)
    // Opening it marked it read: the bell counts one less
    await expect(page.getByRole('button', { name: 'Alerts, 4 unread' })).toBeVisible()
  })

  test('Mark all read empties the count', async ({ page }) => {
    await page.goto('/#/stores')
    await page.getByRole('button', { name: /^Alerts/ }).click()
    await page.getByRole('button', { name: 'Mark all read' }).click()
    await expect(page.getByRole('button', { name: 'Alerts, none unread' })).toBeVisible()
    await expect(page.locator('.bell__count')).toHaveCount(0)
  })

  test('Today shows the unread ones first thing, and hides them on ×', async ({ page }) => {
    await page.goto('/#/')
    const away = page.getByRole('region', { name: 'Unread alerts' })
    await expect(away.locator('.alert')).toHaveCount(6)
    await expect(away.locator('.alert__text').first()).toContainText('Call North Pole Confections again.')
    await expect(away.locator('.alert__delivery').first()).toHaveText('E-mail: sent')
    await away.getByRole('button', { name: 'Hide' }).click()
    await expect(away).toHaveCount(0)
  })

  test('back after a while: the alerts raised since then, under "While you were away"', async ({ page }) => {
    await page.addInitScript(() => localStorage.setItem('advent-desk:last-visit', '2026-12-12T18:00:00Z'))
    await page.goto('/#/')
    const away = page.getByRole('region', { name: 'While you were away' })
    await expect(away.locator('.hint')).toContainText('5 unread in all')
    await expect(away.locator('.alert').first()).toHaveClass(/alert--high/)
  })

  test('the screen: the list, the thresholds and the channels', async ({ page }) => {
    await page.goto('/#/')
    await page.getByRole('button', { name: /^Alerts/ }).click()
    await page.getByRole('link', { name: 'All alerts and settings →' }).click()
    await expect(page).toHaveURL(/#\/alerts$/)
    await expect(page.locator('.alerts-page__list .alert')).toHaveCount(6)
    await page.getByRole('button', { name: 'All', exact: true }).click()
    await expect(page).toHaveURL(/#\/alerts\?show=all$/)

    // A threshold moved: the answer says how many alerts the rules raised again
    const late = page.getByLabel('A truck on the road is likely late from')
    await expect(late).toHaveValue('50')
    await expect(page.getByRole('button', { name: 'Save' })).toBeDisabled()
    await late.fill('40')
    await page.getByRole('button', { name: 'Save' }).click()
    await expect(page.locator('.thresholds__done')).toHaveText('Saved. The rules looked again: 6 new alerts.')

    // E-mail is on and can be tested; Telegram says how to set it up
    const email = page.locator('.channel').filter({ hasText: 'E-mail' })
    await expect(email.locator('.channel__state')).toHaveText('On')
    await expect(email).toContainText('s***@crunchco.example')
    await email.getByRole('button', { name: 'Send a test' }).click()
    await expect(email.getByRole('status')).toHaveText('The test message went out.')

    const telegram = page.locator('.channel').filter({ hasText: 'Telegram' })
    await expect(telegram.locator('.channel__state')).toHaveText('Not configured')
    await expect(telegram.locator('.channel__hint')).toContainText('ADVENT_DESK_TELEGRAM_TOKEN')
    await expect(telegram.getByRole('button')).toHaveCount(0)
  })
})
