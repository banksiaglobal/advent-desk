import { readFileSync } from 'node:fs'
import { expect, test, type Page } from '@playwright/test'
import { parse } from 'yaml'

// Ask the desk against answers the test gives: the rules that did not know the
// question, and the limit of the day.

const contract = parse(readFileSync(new URL('../../api/openapi.yaml', import.meta.url), 'utf8'))
const ask = contract.paths['/ask'].post.responses
const OTHER = ask['200'].content['application/json'].examples.templateOther.value
const LIMITED = ask['429'].content['application/json'].example ?? Object.values(ask['429'].content['application/json'].examples as Record<string, { value: unknown }>)[0].value

async function desk(page: Page, answer: { status: number; json: unknown }) {
  const sent: unknown[] = []
  await page.route('**/api/advent-desk/v1/**', (route) => {
    const request = route.request()
    if (new URL(request.url()).pathname.endsWith('/ask') && request.method() === 'POST') {
      sent.push(request.postDataJSON())
      return route.fulfill(answer)
    }
    return route.fulfill({ status: 501, json: { error: { code: 'not_implemented', message: 'Not built in this test' } } })
  })
  await page.route('**/AdventDesk.Events.Session.cls', (route) =>
    route.fulfill({ status: 503, json: { error: { code: 'busy', message: 'Every place is taken' } } }),
  )
  return sent
}

test('the rules did not know the question: the answer says so and points to the ready ones', async ({ page }) => {
  const sent = await desk(page, { status: 200, json: OTHER })
  await page.goto('/#/')
  await page.getByRole('button', { name: 'Ask the desk' }).click()
  const panel = page.getByRole('dialog', { name: 'Ask the desk' })
  await panel.getByLabel('Your question, in plain words').fill('  What is the meaning of Christmas?  ')
  await panel.getByRole('button', { name: 'Ask', exact: true }).click()

  await expect(panel.locator('.ask-answer__text')).toHaveText(OTHER.answer)
  await expect(panel.locator('.ask-answer__by')).toContainText('no language model is set up on this server')
  await expect(panel.locator('.ask-answer__hint')).toContainText('One of the ready questions works for sure.')
  expect(sent).toEqual([{ question: 'What is the meaning of Christmas?' }])
})

test('the limit of the day: the words of the server, and no asking until it is back', async ({ page }) => {
  await desk(page, { status: 429, json: LIMITED })
  await page.goto('/#/')
  await page.getByRole('button', { name: 'Ask the desk' }).click()
  const panel = page.getByRole('dialog', { name: 'Ask the desk' })
  await panel.getByRole('group', { name: 'Ready questions' }).getByRole('button').first().click()

  await expect(panel.getByRole('alert')).toContainText(LIMITED.error.message)
  await expect(panel.getByRole('alert')).toContainText('You can ask again in 3 h 55 min.')
  await expect(panel.getByRole('button', { name: 'Ask', exact: true })).toBeDisabled()
})
