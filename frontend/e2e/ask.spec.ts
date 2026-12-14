import { expect, test } from '@playwright/test'

// Ask the desk, on Today. The mock answers every question with the first example of
// the contract: the model on "Who should I call first?".

test.describe('Ask the desk', () => {
  test('the ready questions come from the server and one is asked as it is', async ({ page }) => {
    await page.goto('/#/')
    const ask = page.getByRole('region', { name: 'Ask the desk' })
    const ready = ask.getByRole('group', { name: 'Ready questions' }).getByRole('button')
    await expect(ready).toHaveCount(4)
    await expect(ready.first()).toHaveText('Who should I call first?')

    await ready.first().click()
    const answer = ask.locator('.ask-answer')
    await expect(answer.locator('.ask-answer__q')).toHaveText('“Who should I call first?”')
    await expect(answer.locator('.ask-answer__text')).toContainText('Call North Pole Confections first.')
    await expect(answer.locator('.ask-answer__by')).toContainText('Answered by the model claude-opus-5-5.')
    await expect(answer.locator('.ask-answer__by')).toContainText('From GET /today, GET /suppliers.')

    await answer.getByRole('link', { name: 'North Pole Confections →' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
  })

  test('a typed question: counted against the length, sent with Ask', async ({ page }) => {
    await page.goto('/#/')
    const ask = page.getByRole('region', { name: 'Ask the desk' })
    const input = ask.getByLabel('Your question, in plain words')
    await expect(input).toHaveAttribute('maxlength', '500')
    await expect(ask.getByRole('button', { name: 'Ask', exact: true })).toBeDisabled()
    await input.fill('Who is late?')
    await expect(ask.locator('.ask__meta')).toContainText('12/500')
    await ask.getByRole('button', { name: 'Ask', exact: true }).click()
    await expect(ask.locator('.ask-answer')).toBeVisible()
  })
})
