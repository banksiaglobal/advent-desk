import { expect, test } from '@playwright/test'

test.describe('Issues', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/issues')
  })

  const TITLES = [
    'Dock door 3 sticks – call maintenance',
    'North Pole Confections: 1 of 20 deliveries on time, Dec 7–11',
    'Chocolate Covered Pretzels (8 oz): lot expired Nov 21, 230 units still on the shelf',
  ]

  test('shows the open issues of the example in two columns, newest first: left, right, left', async ({ page }) => {
    await expect(page.locator('.issue')).toHaveCount(3)
    const columns = page.locator('.iss-list__column')
    await expect(columns).toHaveCount(2)
    await expect(columns.nth(0).locator('.issue__title')).toHaveText([TITLES[0], TITLES[2]])
    await expect(columns.nth(1).locator('.issue__title')).toHaveText([TITLES[1]])
    await expect(page.getByRole('button', { name: 'Open 3' })).toHaveAttribute('aria-pressed', 'true')
    await expect(page.locator('.issue', { hasText: 'North Pole' })).toContainText('SCO suggests: Call North Pole Confections')
  })

  test('the columns grow each on its own: past cases on the left move nothing on the right', async ({ page }) => {
    const right = page.locator('.iss-list__column').nth(1).locator('.issue').first()
    const before = await right.boundingBox()
    await page.locator('.iss-list__column').nth(0).getByRole('button', { name: /Seen this before/ }).first().click()
    await expect(page.locator('.similar__case').first()).toBeVisible()
    expect(await right.boundingBox()).toEqual(before)
  })

  test('Most severe first puts the high ones on top, and the address keeps it', async ({ page }) => {
    await page.getByRole('button', { name: 'Most severe first' }).click()
    await expect(page).toHaveURL(/sort=severity/)
    await expect(page.getByRole('button', { name: 'Most severe first' })).toHaveAttribute('aria-pressed', 'true')
    const columns = page.locator('.iss-list__column')
    // High, high, low: left, right, left
    await expect(columns.nth(0).locator('.issue__title')).toHaveText([TITLES[1], TITLES[0]])
    await expect(columns.nth(1).locator('.issue__title')).toHaveText([TITLES[2]])
    // The filter keeps the order
    await page.getByRole('button', { name: /^All/ }).click()
    await expect(page).toHaveURL(/status=all/)
    await expect(page).toHaveURL(/sort=severity/)
    await page.getByRole('button', { name: 'Newest first' }).click()
    await expect(page).not.toHaveURL(/sort=/)
  })

  test('a narrow screen has one column in the order of the list', async ({ page }) => {
    await page.setViewportSize({ width: 700, height: 900 })
    await expect(page.locator('.iss-list__column')).toHaveCount(0)
    await expect(page.locator('.issue__title')).toHaveText(TITLES)
  })

  test('an issue logged from the desk shows its number, one SCO raised shows no GUID', async ({ page }) => {
    await expect(page.locator('.issue', { hasText: 'Dock door 3' }).locator('.issue__id')).toHaveText('ISS-1001')
    await expect(page.locator('.issue', { hasText: 'North Pole' }).locator('.issue__id')).toHaveCount(0)
    await expect(page.locator('.iss-list')).not.toContainText('DECEBAF7')
  })

  test('similar past cases open under an issue on request', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'North Pole Confections' })
    const toggle = card.getByRole('button', { name: /Seen this before\?/ })
    await expect(toggle).toHaveAttribute('aria-expanded', 'false')
    await expect(card.locator('.similar__case')).toHaveCount(0)
    await toggle.click()
    await expect(toggle).toHaveAttribute('aria-expanded', 'true')
    const cases = card.locator('.similar__case')
    await expect(cases).toHaveCount(3)
    await expect(cases.first()).toContainText('81% alike')
    await expect(cases.first()).toContainText('Dec 2025')
    await expect(cases.first()).toContainText('North Pole Confections late all week')
    await expect(cases.first()).toContainText('What worked: Called their dispatcher on Monday')
    await toggle.click()
    await expect(card.locator('.similar__case')).toHaveCount(0)
  })

  test('the supplier issue links to the supplier card', async ({ page }) => {
    await page.getByRole('link', { name: 'Supplier SUP-0001' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
  })

  test('resolving an issue moves it to Closed', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'North Pole Confections' })
    await card.getByRole('button', { name: 'Resolve' }).click()
    await card.getByLabel('What was done (optional)').fill('Two trucks moved to Monday.')
    await card.getByRole('button', { name: 'Close issue' }).click()

    await expect(page.locator('.issue')).toHaveCount(2)
    await expect(page.getByRole('button', { name: 'Open 2' })).toBeVisible()
    await page.getByRole('button', { name: 'Closed 1' }).click()
    await expect(page).toHaveURL(/status=closed/)
    await expect(page.locator('.issue')).toHaveCount(1)
    await expect(page.locator('.issue')).toContainText('North Pole Confections')
    await expect(page.locator('.issue')).toContainText('Closed')
    await expect(page.locator('.issue').getByRole('button', { name: 'Resolve' })).toHaveCount(0)
  })

  test('cancel keeps the issue open', async ({ page }) => {
    const card = page.locator('.issue', { hasText: 'Chocolate Covered Pretzels' })
    await card.getByRole('button', { name: 'Resolve' }).click()
    await card.getByRole('button', { name: 'Cancel' }).click()
    await expect(card.getByRole('button', { name: 'Resolve' })).toBeVisible()
    await expect(page.locator('.issue')).toHaveCount(3)
  })

  test('logs an issue by hand', async ({ page }) => {
    await page.getByRole('button', { name: 'Log an issue' }).click()
    const submit = page.getByRole('button', { name: 'Log to SCO' })
    await expect(submit).toBeDisabled()
    await page.getByLabel('What went wrong').fill('Dock door 3 does not close')
    await page.getByRole('radio', { name: 'Low' }).check()
    await submit.click()

    // The form closes and the new issue is on top of the open list
    await expect(page.getByLabel('What went wrong')).toHaveCount(0)
    const first = page.locator('.issue').first()
    await expect(first).toContainText('Dock door 3 does not close')
    await expect(first).toContainText('Logged by Sam')
    await expect(first.locator('.sev-tag')).toHaveText('low')
    await expect(page.getByRole('button', { name: 'Open 4' })).toBeVisible()
  })

  test('the Open issues coupon on Today leads here', async ({ page }) => {
    await page.goto('/#/')
    await page.locator('a.coupon', { hasText: 'Open issues' }).click()
    await expect(page).toHaveURL(/#\/issues$/)
  })
})
