import { expect, test, type Page, type WebSocketRoute } from '@playwright/test'

// The events of the desk, on the dev server in live mode. The tests play the
// server: every API call answers 501, so the screens show the examples of the
// contract, and the sign-in, GET /events and the socket answer what each test needs.

function event(id: number, title: string, params: Record<string, string> = {}) {
  return { id, at: '2026-12-11T08:15:04Z', type: 'issue.closed', title, target: 'issues', params }
}

async function desk(page: Page, signIn: 'ok' | 'busy') {
  await page.route('**/api/advent-desk/v1/**', (route) =>
    route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } }),
  )
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    signIn === 'ok'
      ? route.fulfill({ json: { user: 'sam', socket: 'AdventDesk.Events.Socket.cls', lastId: 5 } })
      : route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )
}

/** How the events arrive, as the menu of pages shows it; the menu closes again */
async function liveIs(page: Page, text: string) {
  await page.getByRole('button', { name: 'Menu' }).click()
  await expect(page.locator('.header__live')).toHaveText(text)
  await page.keyboard.press('Escape')
}

/** Opens a screen with a socket the test holds: events are sent through it */
async function withSocket(page: Page, hash = '/#/'): Promise<{ socket: () => WebSocketRoute; url: () => string }> {
  await desk(page, 'ok')
  let socket: WebSocketRoute | undefined
  await page.routeWebSocket(/AdventDesk\.Events\.Socket\.cls/, (ws) => {
    socket = ws
  })
  await page.goto(hash)
  await liveIs(page, 'live')
  return { socket: () => socket!, url: () => socket!.url() }
}

test.describe('Live events', () => {
  test('signed in, the socket starts after the newest event and its news shows up', async ({ page }) => {
    const { socket, url } = await withSocket(page, '/#/stores')
    expect(url()).toContain('?after=5')

    socket().send(JSON.stringify(event(6, 'Closed: Dock door 3 sticks', { issue: 'ISS-1001' })))
    const notes = page.locator('.live-event')
    await expect(notes).toHaveCount(1)
    await expect(notes).toContainText('Closed: Dock door 3 sticks')

    // The same event again, and an older one, are no news
    socket().send(JSON.stringify(event(6, 'Closed: Dock door 3 sticks', { issue: 'ISS-1001' })))
    socket().send(JSON.stringify(event(4, 'Something from before')))
    socket().send('not an event')
    await page.waitForTimeout(300)
    await expect(notes).toHaveCount(1)
  })

  test('Open leads to the issue among all issues, marked', async ({ page }) => {
    const { socket } = await withSocket(page)
    socket().send(JSON.stringify(event(6, 'Closed: Dock door 3 sticks', { issue: 'ISS-1001' })))
    await page.locator('.live-event').getByRole('link', { name: 'Open →' }).click()

    await expect(page).toHaveURL(/#\/issues\?status=all&issue=ISS-1001$/)
    await expect(page.locator('#issue-ISS-1001')).toHaveClass(/issue--marked/)
    await expect(page.getByRole('button', { name: /^All/ })).toHaveAttribute('aria-pressed', 'true')
    // The note has done its work
    await expect(page.locator('.live-event')).toHaveCount(0)
  })

  test('at most three notes at a time, and × closes one', async ({ page }) => {
    const { socket } = await withSocket(page)
    for (const id of [6, 7, 8, 9]) socket().send(JSON.stringify(event(id, `Event ${id}`)))

    const notes = page.locator('.live-event')
    await expect(notes).toHaveCount(3)
    await expect(notes.first()).toContainText('Event 7')
    await notes.first().getByRole('button', { name: 'Close' }).click()
    await expect(notes).toHaveCount(2)
    await expect(notes.first()).toContainText('Event 8')
  })

  test('a socket closed at once means no room: the screen asks instead', async ({ page }) => {
    await desk(page, 'ok')
    await page.routeWebSocket(/AdventDesk\.Events\.Socket\.cls/, (ws) => ws.close())
    await page.goto('/#/')
    await liveIs(page, 'every 15 s')
  })

  test('no room for a socket: GET /events every 15 seconds brings the news', async ({ page }) => {
    await page.clock.install()
    await desk(page, 'busy')
    const asked: string[] = []
    await page.route('**/api/advent-desk/v1/events*', (route) => {
      const url = new URL(route.request().url())
      asked.push(url.search)
      const after = url.searchParams.get('after')
      route.fulfill({
        json: after === '5'
          ? { lastId: 6, events: [event(6, 'Closed: Dock door 3 sticks')] }
          : { lastId: 5, events: [] },
      })
    })

    await page.goto('/#/')
    await liveIs(page, 'every 15 s')
    await expect.poll(() => asked.length).toBe(1)
    // The first answer only says where to start from
    expect(asked[0]).not.toContain('after=')
    await expect(page.locator('.live-event')).toHaveCount(0)

    await page.clock.fastForward(15_000)
    await expect(page.locator('.live-event')).toContainText('Closed: Dock door 3 sticks')
    expect(asked[1]).toContain('after=5')
    expect(asked[1]).toContain('limit=50')
  })

  test('a broken promise and the alert it raises share a title: one note, not two', async ({ page }) => {
    const { socket } = await withSocket(page)
    const title = 'North Pole Confections broke its promise: the truck promised for Dec 16 is not here'
    const params = { supplier: 'SUP-0001' }
    socket().send(JSON.stringify({ ...event(6, title, params), type: 'promise.broken', target: 'suppliers' }))
    socket().send(JSON.stringify({ ...event(7, title, { ...params, alert: '95' }), type: 'alert.raised', target: 'suppliers' }))
    const notes = page.locator('.live-event')
    await expect(notes).toHaveCount(1)
    await expect(notes).toHaveAttribute('data-type', 'promise.broken')
  })
})
