import { expect, test } from '@playwright/test'

// The call sheet of a supplier, on the example "call" of the contract: North Pole
// Confections with 13 trucks on the road, two of them with an open promise.

test.describe('Call sheet', () => {
  test('the supplier card opens it: the headline, the price and the trucks, dearest first', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0001')
    await page.getByRole('link', { name: '☎ Call' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001\/call$/)
    await expect(page.locator('h1')).toHaveText('Call North Pole Confections')
    await expect(page.locator('.call__headline')).toContainText('13 trucks on the road, 3 past the committed date.')
    await expect(page.locator('.call__total .impact-figure')).toHaveText('96 baskets, $5,489')

    const trucks = page.locator('.call-truck')
    await expect(trucks).toHaveCount(13)
    await expect(trucks.first().locator('.call-truck__slack')).toHaveText('Promised for Dec 15: it can be 9 days late and still be here by Dec 24.')
    await expect(trucks.first().locator('.call-truck__price .impact-figure')).toHaveText('81 baskets, $4,629')
    // A truck past its date says by how much
    await expect(trucks.nth(2).locator('.call-truck__overdue')).toHaveText('7 days overdue')
  })

  test('a truck with an open promise shows it and takes no second one', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0001/call')
    const first = page.locator('.call-truck').first()
    await expect(first.locator('.call-promise--open .call-promise__verdict')).toHaveText('Promised for Dec 16. The desk checks it on Dec 17.')
    await expect(first.getByRole('link', { name: 'its issue in SCO' })).toHaveAttribute('href', /#\/issues\?status=all&issue=/)
    await expect(first.getByRole('button', { name: /Write down/ })).toHaveCount(0)

    // Below the trucks, the open promises with the truck they are about
    await expect(page.locator('.call__promises h2')).toHaveText(['Open promises'])
    await expect(page.locator('.call__promises .call-promise')).toHaveCount(2)
  })

  test('writing a promise down: the date and what was said, then the promise on the truck', async ({ page }) => {
    await page.goto('/#/suppliers/SUP-0001/call')
    const truck = page.locator('.call-truck').nth(1)
    await truck.getByRole('button', { name: 'Write down a promise' }).click()

    const form = truck.getByRole('form', { name: 'A promise about this truck' })
    await expect(form.getByLabel('Here on')).toHaveValue('2026-12-16')
    await form.getByLabel(/What was said/).fill('Dispatcher: at our dock on the 16th.')
    await expect(form.getByText('36/500')).toBeVisible()
    await form.getByRole('button', { name: 'Save the promise' }).click()

    // The mock answers with the example of the contract
    await expect(form).toHaveCount(0)
    await expect(truck.locator('.call-promise--open .call-promise__verdict')).toHaveText('Promised for Dec 16. The desk checks it on Dec 17.')
    await expect(truck.getByRole('button', { name: /Write down/ })).toHaveCount(0)
  })

  test('the call line of the huddle on Today opens the sheet', async ({ page }) => {
    await page.goto('/#/')
    const call = page.locator('.huddle__line').filter({ hasText: 'Call North Pole Confections' })
    await call.getByRole('link', { name: '☎ Call sheet' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0001\/call$/)
  })
})
