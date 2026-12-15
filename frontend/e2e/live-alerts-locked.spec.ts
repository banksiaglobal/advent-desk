import { readFileSync } from 'node:fs'
import { expect, test } from '@playwright/test'
import { parse } from 'yaml'

// A public server keeps its channels (ADVENT_DESK_ALERTS_LOCKED): the switch is shown
// as a fact, not offered, and a public Telegram channel leads to itself. The test plays
// the server for the settings; everything else is the real stack.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const EMAIL_ON = contract.paths['/alerts/settings'].get.responses['200'].content['application/json'].examples.emailOn.value

test('a locked channel has no switch, and a public Telegram channel is a link', async ({ page }) => {
  const settings = structuredClone(EMAIL_ON)
  settings.channels.telegram = {
    ...settings.channels.email,
    configured: true, enabled: true, state: 'on', to: '@advent_desk_alerts', hint: null, lastError: null, lastErrorAt: null, locked: true,
  }
  settings.channels.email = { ...settings.channels.email, locked: false }
  await page.route('**/api/advent-desk/v1/alerts/settings**', (route) =>
    route.request().method() === 'GET' ? route.fulfill({ json: settings }) : route.fallback())
  await page.goto('/#/alerts')

  const telegram = page.locator('.channel').filter({ hasText: 'Telegram' })
  await expect(telegram.locator('.channel__locked')).toHaveText('Kept on by the server')
  await expect(telegram.getByRole('button', { name: /Switch/ })).toHaveCount(0)
  await expect(telegram.getByRole('button', { name: 'Send a test' })).toBeVisible()
  await expect(telegram.getByRole('link', { name: /@advent_desk_alerts/ })).toHaveAttribute('href', 'https://t.me/advent_desk_alerts')

  // Not locked: the switch as before, the address as text
  const email = page.locator('.channel').filter({ hasText: 'E-mail' })
  await expect(email.getByRole('button', { name: 'Switch off' })).toBeVisible()
  await expect(email.locator('.channel__to a')).toHaveCount(0)
})
