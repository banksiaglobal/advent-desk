import { expect, test } from '@playwright/test'

import type { Page } from '@playwright/test'

const coupon = (page: Page, code: string) =>
  page.locator('a.coupon', { has: page.locator('.coupon__code', { hasText: code }) })

test.describe('Today', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/#/')
  })

  test('header shows the date, countdown and mock marker, and the menu in the corner', async ({ page }) => {
    const header = page.locator('header.header')
    await expect(header.getByText('Friday, December 11')).toBeVisible()
    await expect(header.locator('.header__days')).toHaveText('13')
    await expect(header.getByText('days to')).toBeVisible()
    await expect(header.getByText('mock data')).toBeVisible()
    // The menu is the last thing of the header, right of the days
    const days = (await header.locator('.header__countdown').boundingBox())!
    const menu = (await header.getByRole('button', { name: 'Menu' }).boundingBox())!
    expect(menu.x).toBeGreaterThan(days.x + days.width)
  })

  test('renders the 7 coupons with their numbers', async ({ page }) => {
    const coupons = page.locator('a.coupon')
    await expect(coupons).toHaveCount(7)
    await expect(coupons.locator('.coupon__code')).toHaveText(['BSK', 'SUP', 'LOT', 'EXP', 'HUM', 'STR', 'ISS'])
    await expect(coupon(page, 'SUP').locator('.coupon__value')).toHaveText('34.6%')
    await expect(coupon(page, 'LOT').locator('.coupon__value')).toHaveText('51 / 119')
    await expect(coupon(page, 'BSK').locator('.coupon__value')).toHaveText('2 / 8')
    await expect(coupon(page, 'STR').locator('.coupon__value')).toHaveText('1,054')
  })

  test('the morning brief opens with the bell, above the alerts', async ({ page }) => {
    await expect(page.locator('section.brief')).toHaveCount(0)
    await page.getByRole('button', { name: /^Alerts, / }).click()
    const brief = page.getByRole('dialog', { name: 'Alerts' }).locator('section.brief')
    await expect(brief.locator('.brief__text')).toContainText('8 expired lots with 5,091 units are still on the shelves')
    await expect(brief.locator('.brief__text')).toContainText('then call North Pole Confections.')
    await expect(brief.locator('.brief__by')).toHaveText(/^Written by AI from the numbers of Today\. Every number in it was checked against them\./)
    await expect(brief.locator('.sample-badge')).toHaveText('sample')
  })

  test('sample badge is visible', async ({ page }) => {
    await expect(page.locator('.sample-badge').first()).toBeVisible()
    await expect(page.locator('.today__lead .sample-badge')).toHaveText('sample')
    await expect(page.locator('a.coupon .sample-badge')).toHaveCount(7)
  })

  for (const [code, hash] of [
    ['SUP', '#/suppliers'],
    ['EXP', '#/writeoff'],
    // The coupon of lots too close to ship opens the part its figure is about
    ['LOT', '#/lots\\?item=PART003'],
    ['STR', '#/stores'],
    ['HUM', '#/humidity'],
    ['ISS', '#/issues'],
    ['BSK', '#/baskets'],
  ] as const) {
    test(`coupon ${code} leads to ${hash}`, async ({ page }) => {
      await page.locator('a.coupon', { has: page.locator('.coupon__code', { hasText: code }) }).click()
      await expect(page).toHaveURL(new RegExp(`${hash}$`))
    })
  }

  test('huddle has 5 to-dos linking to screens with params', async ({ page }) => {
    const items = page.locator('a.huddle__item')
    await expect(items).toHaveCount(5)
    await expect(items.nth(0)).toHaveAttribute('href', '#/lots?item=PART003')
    await expect(items.nth(1)).toHaveAttribute('href', '#/baskets/PROD008')
    await expect(items.nth(2)).toHaveAttribute('href', '#/writeoff')
    await expect(items.nth(3)).toHaveAttribute('href', '#/suppliers/SUP-0001')
    await expect(items.nth(4)).toHaveAttribute('href', '#/humidity')
  })

  test('to-do 1 opens Lots for PART003', async ({ page }) => {
    await page.locator('a.huddle__item').nth(0).click()
    await expect(page).toHaveURL(/#\/lots\?item=PART003$/)
    await expect(page.getByRole('heading', { name: 'Pick next lot' })).toBeVisible()
  })

  test('to-do 4 opens the supplier card', async ({ page }) => {
    await page.locator('a.huddle__item').nth(3).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
    await expect(page.getByRole('heading', { name: 'North Pole Confections', exact: true })).toBeVisible()
  })

  test('Today has no Ask block, no Monday-morning test and no alerts list: the bell and the button at the bottom have them', async ({ page }) => {
    await expect(page.getByRole('region', { name: 'Ask the desk' })).toHaveCount(0)
    await expect(page.getByText('Monday-morning test')).toHaveCount(0)
    await expect(page.getByRole('region', { name: 'Unread alerts' })).toHaveCount(0)
    await expect(page.getByRole('button', { name: /^Alerts, \d+ unread/ })).toBeVisible()
    await expect(page.getByRole('button', { name: 'Ask the desk' })).toBeVisible()
  })

  test('On the floor is not on Today: it is in the menu, with the warehouse', async ({ page }) => {
    await expect(page.getByRole('link', { name: /On the floor/ })).toHaveCount(0)
    await page.getByRole('button', { name: 'Menu' }).click()
    const menu = page.getByRole('navigation', { name: 'All pages' })
    await expect(menu.getByRole('link', { name: 'On the floor' })).toHaveAttribute('href', '#/pick')
  })

  test('Esc closes the menu and the bell, and the focus goes back to their buttons', async ({ page }) => {
    const menuButton = page.getByRole('button', { name: 'Menu' })
    await menuButton.click()
    await page.keyboard.press('Escape')
    await expect(page.getByRole('navigation', { name: 'All pages' })).toHaveCount(0)
    await expect(menuButton).toBeFocused()

    const bell = page.getByRole('button', { name: /^Alerts/ })
    await bell.click()
    await page.keyboard.press('Escape')
    await expect(bell).toBeFocused()
  })

  test('the menu gives the address of the MCP server for an AI assistant', async ({ page }) => {
    await page.getByRole('button', { name: 'Menu' }).click()
    const ai = page.getByRole('region', { name: 'Connect an AI assistant' })
    await expect(ai.locator('.pages__ai-url')).toHaveText(/\/api\/advent-desk\/v1\/mcp$/)
    await ai.getByText('For Claude Code').click()
    await expect(ai.locator('.pages__ai-cmd')).toContainText('claude mcp add --transport http advent-desk')
    await expect(ai.locator('.pages__ai-cmd')).not.toContainText('cookies')
  })

  test('Lots expiring: the how panel prices the stock, part by part', async ({ page }) => {
    const info = page.getByRole('button', { name: 'How “Lots expiring in 3 weeks” is counted' })
    await info.click()
    const how = page.getByRole('region', { name: 'How “Lots expiring in 3 weeks” is counted' })
    const stock = how.locator('.coupon-how__stock')
    await expect(stock).toContainText('$317,034 of stock')
    await expect(stock.locator('tbody tr')).toHaveCount(15)
    await expect(stock.locator('tbody tr').first()).toContainText('Butter Sugar Cookies (12 ct)')
  })

  test('the game waits below the to-do list', async ({ page }) => {
    const list = (await page.locator('.today__columns').boundingBox())!
    const game = (await page.locator('.rr').first().boundingBox())!
    expect(game.y).toBeGreaterThanOrEqual(list.y + list.height)
  })

  test('Download PDF says that mock mode has no report', async ({ page }) => {
    await page.getByRole('button', { name: /Download PDF/ }).click()
    await expect(page.getByRole('alert')).toHaveText('The report is made by the server, and mock mode has none.')
  })

  test('revenue by basket lists 8 baskets', async ({ page }) => {
    await expect(page.locator('.revenue__list li')).toHaveCount(8)
    await expect(page.locator('.revenue__list li').first()).toContainText('$79,641')
  })

  test('a line of the list is marked done for today and stays in its place, dimmed; a second click takes it back', async ({ page }) => {
    const lines = page.locator('.huddle__line')
    const first = lines.first()
    const title = await first.locator('.huddle__title').textContent()
    const check = first.getByRole('checkbox', { name: `Done: ${title}` })
    await expect(check).toHaveAttribute('aria-checked', 'false')
    await check.click()
    await expect(check).toHaveAttribute('aria-checked', 'true')
    await expect(first).toHaveClass(/huddle__line--done/)
    await expect(first.locator('.huddle__done-at')).toHaveText(/^Done \d\d:\d\d, sam$/)
    await expect(lines.first().locator('.huddle__title')).toHaveText(title!)
    await expect(page.locator('.huddle .hint')).toContainText(`left`)
    await check.click()
    await expect(check).toHaveAttribute('aria-checked', 'false')
    await expect(first.locator('.huddle__done-at')).toHaveCount(0)
  })

  test('the calls to make: no link while none is open, and the Call line keeps its call sheet', async ({ page }) => {
    // The example has calls.open 0
    await expect(page.locator('.huddle').getByRole('link', { name: /to make →/ })).toHaveCount(0)
    const call = page.locator('.huddle__line', { hasText: 'Call North Pole Confections' })
    await expect(call.getByRole('link', { name: '☎ Call sheet' })).toHaveAttribute('href', '#/suppliers/SUP-0001/call')
  })
})
