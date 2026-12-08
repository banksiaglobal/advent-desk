import { expect, test } from '@playwright/test'

// The morning report as a PDF, on the dev server in live mode: the test plays the server

test('Download PDF fetches the report with the account and saves it under its name', async ({ page }) => {
  await page.route('**/api/advent-desk/v1/**', (route) =>
    route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } }),
  )
  await page.route('**/AdventDesk.Events.Session.cls', (route) => route.fulfill({ status: 503, body: '' }))
  const asked: string[] = []
  await page.route('**/api/advent-desk/v1/report.pdf*', (route) => {
    asked.push(route.request().url())
    const day = new URL(route.request().url()).searchParams.get('today') ?? '2026-12-11'
    route.fulfill({
      status: 200,
      headers: { 'Content-Type': 'application/pdf', 'Content-Disposition': `attachment; filename="advent-desk-${day}.pdf"` },
      body: '%PDF-1.4\n%%EOF\n',
    })
  })

  await page.goto('/#/')
  const [file] = await Promise.all([page.waitForEvent('download'), page.getByRole('button', { name: /Download PDF/ }).click()])
  expect(file.suggestedFilename()).toBe('advent-desk-2026-12-11.pdf')

  // Looking ahead, the report is the one of that day
  await page.locator('.day-picker__button').click()
  await page.getByRole('button', { name: /In a week/ }).click()
  const [later] = await Promise.all([page.waitForEvent('download'), page.getByRole('button', { name: /Download PDF/ }).click()])
  expect(later.suggestedFilename()).toBe('advent-desk-2026-12-18.pdf')
  expect(asked[1]).toContain('today=2026-12-18')
})

test('a report the server could not make says why', async ({ page }) => {
  await page.route('**/api/advent-desk/v1/**', (route) =>
    route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } }),
  )
  await page.route('**/AdventDesk.Events.Session.cls', (route) => route.fulfill({ status: 503, body: '' }))
  await page.route('**/api/advent-desk/v1/report.pdf*', (route) =>
    route.fulfill({ status: 500, json: { error: { code: 'internal', message: 'The report could not be laid out.' } } }),
  )
  await page.goto('/#/')
  await page.getByRole('button', { name: /Download PDF/ }).click()
  await expect(page.getByRole('alert')).toHaveText('The report could not be laid out.')
})
