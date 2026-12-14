import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// The budget typed goes to the server as ?budget=, and a portfolio counted before the
// data changed is counted again. The test plays the server with the contract examples.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const choice = contract.paths['/portfolio'].get.responses['200'].content['application/json'].examples
const curve = contract.paths['/portfolio/curve'].get.responses['200'].content['application/json'].examples.dec14.value

test('a typed budget is asked for, and a stale portfolio is counted again', async ({ page }) => {
  const budgets: (string | null)[] = []
  let runs = 0
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const url = new URL(route.request().url())
    const path = url.pathname.replace(/.*\/v1/, '')
    if (path === '/portfolio') {
      const b = url.searchParams.get('budget')
      budgets.push(b)
      return route.fulfill({ json: b ? { ...choice.budget.value, budget: Number(b) } : { ...choice.noBudget.value, stale: runs === 0, staleNote: 'A truck has changed since the night.' } })
    }
    if (path === '/portfolio/curve') return route.fulfill({ json: curve })
    if (path === '/portfolio/run') { runs++; return route.fulfill({ json: { ...curve, stale: false } }) }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )

  await page.goto('/#/portfolio')
  await expect(page.locator('.portfolio__counted')).toContainText('A truck has changed since the night.')
  await page.getByRole('button', { name: 'Count again' }).click()
  await expect(page.getByRole('button', { name: 'Count again' })).toHaveCount(0)
  expect(runs).toBe(1)

  await page.getByLabel('Budget tonight in dollars').fill('1200')
  await expect(page).toHaveURL(/budget=1200/)
  await expect.poll(() => budgets.at(-1)).toBe('1200')
  await expect(page.locator('.stat').nth(1)).toContainText('of $1,200')
})
