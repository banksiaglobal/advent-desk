import { expect, test, type Page } from '@playwright/test'

// The tour "Monday, 7:45". Mock mode answers with the examples of the contract, so
// the records the tour picks are theirs: the night of the example, North Pole
// Confections, Butter Sugar Cookies, the rush order of the portfolio and the issue
// SCO raised about the supplier. The example has no truck of that supplier on the
// road, so the stop about its truck is left out here (live-tour.spec.ts has it).

// The tour, not the bell it opens: both are dialogs
const card = (page: Page) => page.locator('.tour[role="dialog"]')
const title = (page: Page) => page.locator('.tour__title')
const text = (page: Page) => page.locator('.tour__text')
const next = (page: Page) => page.getByRole('button', { name: 'Next →' })

/** Opens the tour and holds it, so that a test steps through it at its own pace */
async function open(page: Page, hash = '/#/tour') {
  await page.goto(hash)
  await page.getByRole('button', { name: 'Pause' }).click()
}

/** The ring stands around the element, with 8 px of room, and inside the window */
async function ringed(page: Page, selector: string) {
  await expect
    .poll(async () => {
      const ring = await page.locator('.tour__ring').boundingBox()
      const el = await page.locator(selector).first().boundingBox()
      if (!ring || !el) return 'no ring'
      const off = Math.max(Math.abs(ring.x - (el.x - 8)), Math.abs(ring.y - (el.y - 8)), Math.abs(ring.width - (el.width + 16)))
      return off < 2 && ring.y >= 0 ? 'around' : `off by ${off}, top at ${ring.y}`
    })
    .toBe('around')
}

test.describe('Tour "Monday, 7:45"', () => {
  test('Today has the way in, and the tour starts with the bell of the morning', async ({ page }) => {
    await page.goto('/#/')
    await page.getByRole('link', { name: 'See how it works 90 s' }).click()

    await expect(page).toHaveURL(/#\/$/)
    await expect(card(page)).toBeVisible()
    await expect(page.locator('.tour__eyebrow')).toHaveText('Monday, 7:45 · decision 1 of 6')
    await expect(title(page)).toHaveText('What happened overnight')
    await expect(page.locator('.bell__panel .brief__text')).toContainText('8 expired lots')
    await expect(page.locator('.tour__behind')).toContainText('Written by claude-opus-5-5')
    await ringed(page, '.bell__panel')
    // The buttons of the card do not close the bell the tour opened
    await page.getByRole('button', { name: 'Pause' }).click()
    await expect(page.locator('.bell__panel')).toBeVisible()
  })

  test('after the first visit the way in is a quiet link, not a big button', async ({ page }) => {
    await page.goto('/#/')
    const way = page.getByRole('link', { name: 'See how it works 90 s' })
    await expect(way).toHaveClass(/today__tour-quiet/)
    await expect(way).not.toHaveClass(/btn-primary/)
    await way.click()
    await expect(title(page)).toHaveText('What happened overnight')
  })

  test('six decisions, each on its real screen with the record of the API', async ({ page }) => {
    await open(page)
    await expect(title(page)).toHaveText('What happened overnight')

    await next(page).click()
    await expect(page).toHaveURL(/#\/night$/)
    await expect(page.locator('.bell__panel')).toHaveCount(0)
    await expect(title(page)).toHaveText('What the desk did by itself')
    await expect(text(page)).toHaveText('While the desk was closed it did 1 thing itself and prepared 7 for a signature: 4 still wait. 1 thing was taken back. Sam signs what waits, or rejects it.')
    await ringed(page, 'section[aria-label="Waits for a signature"]')

    await next(page).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
    await expect(page.locator('.tour__count')).toHaveText('· decision 2 of 6')
    await expect(title(page)).toHaveText('Whom to call')
    await expect(text(page)).toHaveText('North Pole Confections delivered 15 of 56 on time in the last 7 days. That is the first call of the morning.')
    await expect(page.locator('.tour__behind')).toContainText('SCO Business KPI SupplierOnTimeDelivery')
    await ringed(page, '.verdict')

    await next(page).click()
    await expect(page).toHaveURL(/#\/lots\?item=PART003$/)
    await expect(page.locator('.tour__count')).toHaveText('· decision 3 of 6')
    await expect(title(page)).toHaveText('Which lot to pack first')
    await expect(text(page)).toHaveText('Pack LOT-003-006 of Butter Sugar Cookies (12 ct) first. Skipped on the way: 5 too close to their date to reach a store.')
    await ringed(page, '.next-lot')

    await next(page).click()
    await expect(page).toHaveURL(/#\/humidity$/)
    await expect(title(page)).toHaveText('Which days are too damp for the dock')
    await expect(text(page)).toHaveText('3 days of the next 7 are too damp for the dock: Tue 15, Wed 16 and Thu 17. Soft goods stay off it then.')
    await expect(page.locator('.tour__behind')).toContainText('Open-Meteo forecast')
    await expect(page.locator('.fc-alert__text')).toHaveText('3 damp days ahead')

    // The storm week of the own dataset, played on the same screen
    await next(page).click()
    await expect(title(page)).toHaveText('And when a damp week comes')
    await expect(page.locator('.tour__count')).toHaveText('· decision 4 of 6')
    await expect(text(page)).toHaveText('The storm week, played: 4 damp days, 93% at the peak, and what the desk would do about it. A preview only: nothing is stored and SCO raises no issue.')
    await expect(page.locator('.fc-alert__text')).toHaveText('4 damp days ahead')
    await expect(page.locator('.fc-storm')).toHaveText('storm drill')
    await expect(page.locator('.fc-day--above')).toHaveCount(4)
    await expect(page.locator('.fc-would')).toBeVisible()

    await next(page).click()
    await expect(page).toHaveURL(/#\/baskets$/)
    await expect(title(page)).toHaveText('Which baskets cannot be built in time')
    await expect(text(page)).toHaveText('2 of 8 baskets cannot be built by Dec 24 even if every truck arrives. 4 more wait for trucks.')
    await ringed(page, '.stat-strip')

    await next(page).click()
    await expect(page).toHaveURL(/#\/portfolio$/)
    await expect(title(page)).toHaveText('What to pay for tonight')
    await expect(text(page)).toHaveText('$4,093 is at stake. 1 action for $1,090 saves $3,179 on average, about 56 baskets.')
    await expect(page.locator('.tour__behind')).toContainText('weighed over 300 ways the days can go')
    await ringed(page, '.portfolio__pick')

    await next(page).click()
    await expect(page).toHaveURL(/#\/issues\?sort=severity$/)
    await expect(title(page)).toHaveText('What is still open')
    await expect(text(page)).toHaveText('3 issues are open, the most severe first. SCO raised this one by itself and wrote what to do about it.')
    await expect(page.locator('.tour__behind')).toContainText('raised from the Business KPI SuppliersOnNaughtyList')
    const issue = page.locator('.issue', { hasText: 'North Pole Confections: 1 of 20 deliveries on time' })
    await expect(issue).toContainText('SCO suggests:')
    await ringed(page, '.issue:has-text("North Pole Confections: 1 of 20")')

    // The tour presses "Seen this before?" on that card
    await next(page).click()
    await expect(page.locator('.tour__count')).toHaveText('· decision 6 of 6')
    await expect(title(page)).toHaveText('Seen this before?')
    await expect(issue.locator('.similar__case')).toHaveCount(3)
    await expect(page.locator('.tour__behind')).toContainText('IRIS Vector Search')
    await expect(page.locator('.similar__case')).toHaveCount(3)
  })

  test('the closing card points to the report, the questions, the floor, the chat and the menu', async ({ page }) => {
    await open(page, '/#/tour/6')
    await next(page).click()
    await next(page).click()

    await expect(page).toHaveURL(/#\/$/)
    await expect(title(page)).toHaveText('Six decisions, before the coffee is cold')
    await expect(page.locator('.tour__count')).toHaveCount(0)
    const more = page.locator('.tour__more')
    await expect(more.getByRole('link', { name: 'Questions to suppliers' })).toHaveAttribute('href', '#/requests')
    await expect(more.getByRole('link', { name: /On the floor/ })).toHaveCount(0)
    await expect(more).toContainText('Ask the desk')
    await expect(more).toContainText('in the top right corner')
    await more.getByRole('button', { name: 'The morning report as a PDF' }).click()
    await expect(more.getByRole('alert')).toHaveText('The report is made by the server, and mock mode has none.')

    await card(page).getByRole('link', { name: 'To the desk →' }).click()
    await expect(card(page)).toHaveCount(0)
    await expect(page).toHaveURL(/#\/$/)
    await expect(page.getByRole('heading', { name: 'Good morning, Sam.' })).toBeVisible()
  })

  test('a link of the closing card opens its screen and ends the tour', async ({ page }) => {
    await open(page, '/#/tour/6')
    await next(page).click()
    await next(page).click()
    await page.locator('.tour__more').getByRole('link', { name: 'Questions to suppliers' }).click()
    await expect(page).toHaveURL(/#\/requests$/)
    await expect(card(page)).toHaveCount(0)
  })

  test('plays by itself, Pause holds it, and it ends on the closing card', async ({ page }) => {
    await page.clock.install()
    await page.goto('/#/tour')
    await expect(title(page)).toHaveText('What happened overnight')
    // The first stop stays 8 seconds once its screen is there
    await page.clock.runFor(5000)
    await expect(title(page)).toHaveText('What happened overnight')
    await page.clock.runFor(4000)
    await expect(title(page)).toHaveText('What the desk did by itself')

    await page.getByRole('button', { name: 'Pause' }).click()
    await expect(page.getByRole('button', { name: 'Play' })).toHaveAttribute('aria-pressed', 'true')
    await page.clock.runFor(60_000)
    await expect(title(page)).toHaveText('What the desk did by itself')

    await page.getByRole('button', { name: 'Play' }).click()
    // Ten stops in mock mode, none longer than 9 seconds: about 90 seconds in all
    let seconds = 9
    for (let i = 0; i < 10 && (await page.locator('.tour__card--closing').count()) === 0; i++) {
      await page.clock.runFor(10_000)
      seconds += 10
    }
    await expect(title(page)).toHaveText('Six decisions, before the coffee is cold')
    expect(seconds).toBeLessThanOrEqual(105)
    await expect(page).toHaveURL(/#\/$/)
    // The closing card stays until Sam chooses
    await page.clock.runFor(60_000)
    await expect(card(page)).toBeVisible()
  })

  test('by keyboard: → and ← step, Space holds, Tab stays in the card, Esc leaves', async ({ page }) => {
    await page.goto('/#/tour/2')
    await expect(title(page)).toHaveText('Whom to call')
    await expect(page.locator('.tour__card')).toBeFocused()

    await page.keyboard.press('Space')
    await expect(page.getByRole('button', { name: 'Play' })).toBeVisible()
    await page.keyboard.press('ArrowRight')
    await expect(title(page)).toHaveText('Which lot to pack first')
    await page.keyboard.press('ArrowLeft')
    await expect(title(page)).toHaveText('Whom to call')
    await page.keyboard.press('ArrowLeft')
    await page.keyboard.press('ArrowLeft')
    await expect(title(page)).toHaveText('What happened overnight')
    await expect(page.getByRole('button', { name: '← Back' })).toBeDisabled()
    await page.keyboard.press('ArrowRight')
    await page.keyboard.press('ArrowRight')
    await expect(title(page)).toHaveText('Whom to call')

    // Leave, Play, Next, and round again: the screen behind is never reached
    for (let i = 0; i < 5; i++) {
      await page.keyboard.press('Tab')
      expect(await page.evaluate(() => !!document.activeElement?.closest('.tour__card'))).toBe(true)
    }
    await page.keyboard.press('Shift+Tab')
    expect(await page.evaluate(() => !!document.activeElement?.closest('.tour__card'))).toBe(true)

    await page.keyboard.press('Escape')
    await expect(card(page)).toHaveCount(0)
    // The screen the tour had opened is an ordinary screen again
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
    await page.getByRole('button', { name: 'Log a late-delivery issue' }).click()
    await expect(page.getByLabel('What went wrong')).toBeVisible()
  })

  test('#/tour/4 starts at the dock, and a number past the last decision at the last one', async ({ page }) => {
    await open(page, '/#/tour/4')
    await expect(page).toHaveURL(/#\/humidity$/)
    await expect(title(page)).toHaveText('Which days are too damp for the dock')

    await open(page, '/#/tour/9')
    await expect(title(page)).toHaveText('What is still open')
  })

  test('Back from the storm week is the forecast again, and so is the screen after Esc', async ({ page }) => {
    await open(page, '/#/tour/4')
    await next(page).click()
    await expect(page.locator('.fc-alert__text')).toHaveText('4 damp days ahead')
    await card(page).getByRole('button', { name: '← Back', exact: true }).click()
    await expect(title(page)).toHaveText('Which days are too damp for the dock')
    await expect(page.locator('.fc-alert__text')).toHaveText('3 damp days ahead')
    await expect(page.locator('.fc-would')).toHaveCount(0)

    // Left in the middle of the play, the screen says that it is a drill and leads back
    await next(page).click()
    await expect(page.locator('.fc-alert__text')).toHaveText('4 damp days ahead')
    await page.keyboard.press('Escape')
    await expect(card(page)).toHaveCount(0)
    await page.getByRole('button', { name: '← Back to the forecast' }).click()
    await expect(page.locator('.fc-alert__text')).toHaveText('3 damp days ahead')
  })

  test('going to another screen by the address ends the tour', async ({ page }) => {
    await open(page)
    await expect(title(page)).toHaveText('What happened overnight')
    await page.goto('/#/stores')
    await expect(page.getByRole('heading', { name: 'Store deliveries' })).toBeVisible()
    await expect(card(page)).toHaveCount(0)
  })

  test('with reduced motion the stops still come, each in its place at once', async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await open(page, '/#/tour/5')
    await expect(title(page)).toHaveText('Which baskets cannot be built in time')
    await ringed(page, '.stat-strip')
    await next(page).click()
    await expect(title(page)).toHaveText('What to pay for tonight')
    await ringed(page, '.portfolio__pick')
  })

  test.describe('on a phone', () => {
    test.use({ viewport: { width: 390, height: 844 } })

    test('the card is a sheet at the bottom, inside the screen, and the ring above it', async ({ page }) => {
      await open(page, '/#/tour/3')
      await expect(title(page)).toHaveText('Which lot to pack first')
      const sheet = (await page.locator('.tour__card').boundingBox())!
      expect(sheet.x).toBeGreaterThanOrEqual(0)
      expect(sheet.x + sheet.width).toBeLessThanOrEqual(390)
      expect(sheet.y + sheet.height).toBeLessThanOrEqual(844)
      await ringed(page, '.next-lot')
      const ring = (await page.locator('.tour__ring').boundingBox())!
      expect(ring.y + ring.height).toBeLessThanOrEqual(sheet.y)
      // Nothing of the page sticks out sideways
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390)
      await expect(next(page)).toBeVisible()
    })
  })
})

test.describe('The very first visit', () => {
  test.use({ storageState: { cookies: [], origins: [] } })

  test('the screen dims around the way into the tour, until a click elsewhere', async ({ page }) => {
    await page.goto('/#/')
    const way = page.getByRole('link', { name: 'See how it works 90 s' })
    await expect(page.locator('.today__spot')).toBeVisible()
    await expect(way).toBeFocused()
    await expect(page.getByText('New here? The desk shows itself in 90 seconds')).toBeVisible()
    await expect(way).toHaveClass(/btn-primary/)
    // The header stays lit above the shade
    const lit = await page.locator('.header').evaluate((h) => {
      const r = h.getBoundingClientRect()
      const top = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
      return !!top && h.contains(top)
    })
    expect(lit).toBe(true)
    // The way in is above the shade, everything else under it
    await page.mouse.click(30, 600)
    await expect(page.locator('.today__spot')).toHaveCount(0)
    await expect(way).toHaveClass(/today__tour--new/)
    // Once is enough
    await page.reload()
    await expect(page.getByRole('heading', { name: 'Good morning, Sam.' })).toBeVisible()
    await expect(page.locator('.today__spot')).toHaveCount(0)
    await expect(page.getByRole('link', { name: 'See how it works 90 s' })).toHaveClass(/today__tour-quiet/)
  })

  test('Not now, or Esc, closes it too, and the way in starts the tour', async ({ page }) => {
    await page.goto('/#/')
    await page.getByRole('button', { name: 'Not now' }).click()
    await expect(page.locator('.today__spot')).toHaveCount(0)

    await page.evaluate(() => localStorage.clear())
    await page.reload()
    await expect(page.locator('.today__spot')).toBeVisible()
    await page.keyboard.press('Escape')
    await expect(page.locator('.today__spot')).toHaveCount(0)

    await page.evaluate(() => localStorage.clear())
    await page.reload()
    await page.getByRole('link', { name: 'See how it works 90 s' }).click()
    await expect(title(page)).toHaveText('What happened overnight')
  })
})

test.describe('Humidity: the storm week, played', () => {
  test('Play the storm week shows the damp week and what the desk would do, and back', async ({ page }) => {
    await page.goto('/#/humidity')
    await expect(page.locator('.fc-alert__text')).toHaveText('3 damp days ahead')
    const play = page.getByRole('button', { name: 'Play the storm week' })
    await expect(play).toHaveAttribute('aria-pressed', 'false')
    await play.click()

    await expect(page.locator('.fc-alert__text')).toHaveText('4 damp days ahead')
    await expect(page.locator('.fc-alert')).toContainText('Above 80% on Mon 14, Tue 15, Wed 16 and Thu 17. Dampest: Thu 17, 93%.')
    await expect(page.locator('.fc-source')).toContainText('Storm drill: the days come from a scenario file of the own dataset')
    await expect(page.locator('.fc-play')).toContainText('Nothing is stored, and SCO raises no issue.')
    const would = page.getByRole('region', { name: 'What the desk would do' })
    await expect(would.locator('li')).toHaveCount(3)
    await expect(would).toContainText('Dampest day ahead: 93% Thu, storm scenario')
    await expect(would).toContainText('Clear the loading dock by Sunday evening')
    await expect(would).toContainText('4 issues, one for each damp day')
    // The threshold is not moved in a week that is only played
    await page.getByLabel('Alert when a day is above').fill('85')
    await expect(page.getByRole('button', { name: 'Save' })).toBeDisabled()

    await page.getByRole('button', { name: '← Back to the forecast' }).click()
    await expect(page.locator('.fc-alert__text')).toHaveText('3 damp days ahead')
    await expect(would).toHaveCount(0)
  })

  test('leaving the screen ends the play', async ({ page }) => {
    await page.goto('/#/humidity')
    await page.getByRole('button', { name: 'Play the storm week' }).click()
    await expect(page.locator('.fc-alert__text')).toHaveText('4 damp days ahead')
    await page.getByRole('link', { name: '← Back to today' }).click()
    await page.locator('a.coupon', { has: page.locator('.coupon__code', { hasText: 'HUM' }) }).click()
    await expect(page.locator('.fc-alert__text')).toHaveText('3 damp days ahead')
  })
})
