import { expect, test } from '@playwright/test'

// Ask the desk: the chat behind the button at the bottom left. The mock answers every question with the first example of
// the contract: the model on "Who should I call first?".

test.describe('Ask the desk', () => {
  test('the ready questions come from the server and one is asked as it is', async ({ page }) => {
    await page.goto('/#/')
    await page.getByRole('button', { name: 'Ask the desk' }).click()
    const ask = page.getByRole('dialog', { name: 'Ask the desk' })
    const ready = ask.getByRole('group', { name: 'Ready questions' }).getByRole('button')
    await expect(ready).toHaveCount(4)
    await expect(ready.first()).toHaveText('Who should I call first?')

    await ready.first().click()
    const answer = ask.locator('.ask-answer')
    await expect(answer.locator('.ask-answer__q')).toHaveText('“Who should I call first?”')
    await expect(answer.locator('.ask-answer__text')).toContainText('Call North Pole Confections first.')
    await expect(answer.locator('.ask-answer__by')).toContainText('Answered by the model claude-opus-5-5.')
    await expect(answer.locator('.ask-answer__by')).toContainText('From GET /today, GET /suppliers.')
    // Every number of the model's answer was found in what the desk read: "checked", never "verified"
    await expect(answer.locator('.ask-answer__figures')).toHaveText(/^✓ \d+ figures checked against the data of the desk$/)

    await answer.getByRole('link', { name: 'North Pole Confections →' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
  })

  test('a typed question: counted against the length, sent with Ask', async ({ page }) => {
    await page.goto('/#/')
    await page.getByRole('button', { name: 'Ask the desk' }).click()
    const ask = page.getByRole('dialog', { name: 'Ask the desk' })
    const input = ask.getByLabel('Your question, in plain words')
    await expect(input).toHaveAttribute('maxlength', '500')
    await expect(ask.getByRole('button', { name: 'Ask', exact: true })).toBeDisabled()
    await input.fill('Who is late?')
    await expect(ask.locator('.ask__meta')).toContainText('12/500')
    await ask.getByRole('button', { name: 'Ask', exact: true }).click()
    await expect(ask.locator('.ask-answer')).toBeVisible()
  })

  test('the chat at the bottom left: asked on one screen, still there on another', async ({ page }) => {
    await page.goto('/#/suppliers')
    const open = page.getByRole('button', { name: 'Ask the desk' })
    const chat = page.getByRole('dialog', { name: 'Ask the desk' })
    await expect(chat).toBeHidden()
    await open.click()
    await expect(open).toHaveAttribute('aria-expanded', 'true')
    await expect(chat.getByPlaceholder('Your question, in plain words')).toBeFocused()

    await chat.getByRole('group', { name: 'Ready questions' }).getByRole('button', { name: 'Who should I call first?' }).click()
    await expect(chat.locator('.chat__q')).toHaveText('Who should I call first?')
    await expect(chat.locator('.ask-answer__text')).toContainText('Call North Pole Confections first.')

    // The ready ones fold away once the talk has started
    await expect(chat.getByRole('group', { name: 'Ready questions' })).toBeHidden()
    await chat.getByText('Ready questions').click()
    await expect(chat.getByRole('group', { name: 'Ready questions' }).getByRole('button')).toHaveCount(4)

    // A second question goes under the first
    await chat.getByPlaceholder('Your question, in plain words').fill('Who is late?')
    await chat.getByRole('button', { name: 'Ask', exact: true }).click()
    await expect(chat.locator('.chat__turn')).toHaveCount(2)
    await expect(chat.locator('.ask-answer')).toHaveCount(2)
    // The ready ones folded away when it went, the new question in sight
    await expect(chat.getByRole('group', { name: 'Ready questions' })).toBeHidden()
    await expect(chat.locator('.chat__q').nth(1)).toBeInViewport()

    // A link of the answer leads away; the talk waits behind the button
    await chat.getByRole('link', { name: 'North Pole Confections →' }).first().click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001$/)
    await page.keyboard.press('Escape')
    await expect(chat).toBeHidden()
    await expect(open).toBeFocused()
    await open.click()
    await expect(chat.locator('.chat__turn')).toHaveCount(2)
  })
})
