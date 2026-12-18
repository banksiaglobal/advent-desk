import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// The price of a decision on the to-do list of Today. The mock answers /today with
// the first example of the contract, which shows the list as it was before. Here the
// test plays the server with the example "ranked", the answer of the real server on
// Dec 11: safety lines first, then the lines by the revenue that depends on them.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const RANKED = contract.paths['/today'].get.responses['200'].content['application/json'].examples.ranked.value

test.beforeEach(async ({ page }) => {
  await page.route('**/api/advent-desk/v1/**', (route) =>
    new URL(route.request().url()).pathname.endsWith('/today')
      ? route.fulfill({ json: RANKED })
      : route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } }),
  )
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )
})

test('every to-do carries its price, in the order and with the rule of the server', async ({ page }) => {
  await page.goto('/#/')
  const huddle = page.locator('.huddle')
  await expect(huddle.locator('.hint')).toHaveText('5 things, by what is at stake')
  await expect(huddle.locator('.huddle__order')).toHaveText(RANKED.todoOrder)

  const lines = huddle.locator('.huddle__line')
  await expect(lines).toHaveCount(5)
  await expect(lines.locator('.huddle__title')).toHaveText([
    'Pull 8 expired lots off the shelves',
    'Clear the loading dock by Sunday evening',
    'Order 1,969 more Dark Chocolate Santas today',
    'Call North Pole Confections',
    'Pack Butter Sugar Cookies from LOT-003-006',
  ])
  // Safety lines say so instead of a zero; an honest zero looks quieter than a sum
  await expect(lines.locator('.impact-figure')).toHaveText([
    'Safety first, $24,601 of stock', 'Safety first, $164,965 of stock', '553 baskets, $31,609', '96 baskets, $5,489', 'No baskets at stake; $80,300 of stock',
  ])
  await expect(lines.nth(0).locator('.impact-figure')).toHaveClass(/impact-figure--safety/)
  await expect(lines.nth(2).locator('.impact-figure')).toHaveClass(/impact-figure--revenue/)
  await expect(lines.nth(4).locator('.impact-figure')).toHaveClass(/impact-figure--zero/)
})

test('a safety line opens to what it protects, a call to the baskets, parts and trucks behind it', async ({ page }) => {
  await page.goto('/#/')
  const lines = page.locator('.huddle__line')

  const safety = lines.nth(0)
  await safety.getByText('What depends on it').click()
  await expect(safety.locator('.impact__protects')).toHaveText(RANKED.todos[0].impact.protects)
  // A safety line has no baskets, parts or trucks: at most the stock it touches, priced
  const stock = (RANKED.todos[0].impact as { stock?: { display: string } }).stock
  await expect(safety.locator('.impact__table')).toHaveCount(stock ? 1 : 0)
  if (stock) await expect(safety.locator('.impact__table caption')).toHaveText(`Stock at purchase price: ${stock.display}`)

  const call = lines.nth(3)
  await expect(call.locator('.impact')).toBeHidden()
  await call.getByText('What depends on it').click()
  await expect(call.locator('.impact__summary')).toHaveText(RANKED.todos[3].impact.summary)
  await expect(call.locator('.impact__steps li')).toHaveCount(RANKED.todos[3].impact.explain.steps.length)
  await expect(call.locator('.impact__how')).toContainText('How it is counted.')
  await expect(call.locator('caption')).toHaveText(['Baskets that change', 'Parts behind it', 'Trucks on the road'])

  // The rows lead to their screens
  const basket = RANKED.todos[3].impact.explain.baskets[0]
  await call.getByRole('link', { name: basket.name }).click()
  await expect(page).toHaveURL(new RegExp(`#/baskets/${basket.id}$`))
})

test('the line itself still opens its screen', async ({ page }) => {
  await page.goto('/#/')
  await page.locator('.huddle__item').nth(3).click()
  await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
})
