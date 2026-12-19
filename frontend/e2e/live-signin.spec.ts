import { expect, test } from '@playwright/test'

// The sign-in screen only shows on the built site served by IRIS (no credentials in
// the browser), never on vite, whose proxy signs in by itself. So these specs go to
// the stack at :52773 and need it running. They only read: signing in is a GET /meta.
const SITE = 'http://localhost:52773/advent-desk/index.html'

test.describe('Sign in and sign out on the built site', () => {
  test('the screen offers the demo account, and one click enters the desk', async ({ page }) => {
    await page.goto(SITE)
    await expect(page.getByRole('heading', { name: 'Advent Desk' })).toBeVisible()
    const go = page.getByRole('button', { name: 'Sign in as Sam' })
    await expect(go).toBeVisible()
    // The password of the offered account is used, never shown
    await expect(page.locator('body')).not.toContainText('cookies-before-coffee')
    await go.click()

    await expect(page.getByRole('heading', { name: 'Advent Desk' })).toHaveCount(0)
    await page.getByRole('button', { name: 'Menu' }).click()
    const menu = page.getByRole('navigation', { name: 'All pages' })
    await expect(menu.getByText('Signed in as')).toContainText('sam')
    // The same menu carries the MCP block
    await expect(page.getByRole('region', { name: 'Connect an AI assistant' })).toBeVisible()

    // The API docs of this tab keep a copy of the account: sign out forgets it too
    await page.evaluate(() => sessionStorage.setItem('api-docs:auth:/api/advent-desk/v1', 'copy'))
    // Sign out: the account is forgotten and the sign-in screen is back
    await menu.getByRole('button', { name: 'Sign out' }).click()
    await expect(page.getByRole('button', { name: 'Sign in as Sam' })).toBeVisible()
    expect(await page.evaluate(() => sessionStorage.getItem('advent-desk:auth'))).toBeNull()
    expect(await page.evaluate(() => sessionStorage.getItem('api-docs:auth:/api/advent-desk/v1'))).toBeNull()
  })

  test('a wrong password is refused with its words, and nothing is kept', async ({ page }) => {
    await page.goto(SITE)
    await page.getByLabel('User').fill('sam')
    await page.getByLabel('Password').fill('not-the-password')
    await page.getByRole('button', { name: 'Sign in', exact: true }).click()
    await expect(page.getByRole('alert')).toHaveText('That user and password did not work.')
    expect(await page.evaluate(() => sessionStorage.getItem('advent-desk:auth'))).toBeNull()
  })

  test('without an account on offer the screen asks for a name and a password', async ({ page }) => {
    await page.route('**/api/advent-desk/public/v1/welcome', (route) =>
      route.fulfill({ status: 200, contentType: 'application/json', body: '{"app":"advent-desk"}' }),
    )
    await page.goto(SITE)
    await expect(page.getByRole('button', { name: 'Sign in', exact: true })).toBeVisible()
    await expect(page.getByRole('button', { name: /Sign in as/ })).toHaveCount(0)
    await expect(page.getByText('The demo account is in the README.')).toBeVisible()
  })
})
