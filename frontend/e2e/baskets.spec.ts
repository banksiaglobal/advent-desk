import { expect, test } from '@playwright/test'

test.describe('Baskets', () => {
  test('the board counts the baskets and puts the short ones first', async ({ page }) => {
    await page.goto('/#/baskets')
    await expect(page.getByRole('heading', { name: 'Baskets at risk' })).toBeVisible()
    await expect(page.locator('.stat__value')).toHaveText(['2', '4', '2'])
    const rows = page.locator('.bsk-table__row')
    await expect(rows).toHaveCount(4)
    await expect(rows.nth(0)).toContainText('Office Party Sharing Tray')
    await expect(rows.nth(0)).toContainText('Not enough Dark Chocolate Santas even with every truck')
    await expect(rows.nth(0).locator('.bsk-table__short')).toHaveText('313')
    await expect(rows.nth(2)).toContainText('Needs the trucks with Candy Canes (12 ct)')
    await expect(rows.nth(3)).toContainText('Every part is on the shelf.')
  })

  test('the demand bar splits a basket into shelf, trucks and missing', async ({ page }) => {
    await page.goto('/#/baskets')
    await expect(page.locator('.bsk-table__row').nth(0).locator('.bsk-bar')).toHaveAttribute(
      'aria-label',
      'Office Party Sharing Tray: 60 from the shelf, 301 with the trucks, 313 missing, of 674',
    )
  })

  test('a row opens the card of its basket', async ({ page }) => {
    await page.goto('/#/baskets')
    await page.getByRole('link', { name: 'Chocolate Deluxe Basket' }).click()
    await expect(page).toHaveURL(/#\/baskets\/PROD003$/)
  })

  test('the card shows the verdict, the parts and the trucks', async ({ page }) => {
    await page.goto('/#/baskets/PROD003')
    await expect(page.getByRole('heading', { name: 'Chocolate Deluxe Basket' })).toBeVisible()
    await expect(page.locator('.verdict__text')).toContainText('Order more today.')
    await expect(page.locator('.verdict__facts dd')).toHaveText(['517', '46', '277', '240'])
    await expect(page.locator('.bsk-parts .grid-table__row:not(.grid-table__row--head)')).toHaveCount(2)
    await expect(page.locator('.bsk-parts')).toContainText('Short')
    await expect(page.getByRole('heading', { name: 'Trucks with Dark Chocolate Santas' })).toBeVisible()
    await expect(page.locator('.bsk-trucks')).toContainText('Past due')
    await expect(page.locator('.bsk-trucks')).toContainText('93%')
  })

  test('a part opens Lots for that item, a truck its supplier', async ({ page }) => {
    await page.goto('/#/baskets/PROD003')
    await page.getByRole('link', { name: 'Dark Chocolate Santas' }).click()
    await expect(page).toHaveURL(/#\/lots\?item=PART008$/)
    await page.goBack()
    await page.getByRole('link', { name: 'Prairie Crunch Snacks' }).click()
    await expect(page).toHaveURL(/#\/suppliers\/SUP-0005$/)
  })

  test('the to-do on Today leads to the basket card', async ({ page }) => {
    await page.goto('/')
    await page.locator('a.huddle__item').nth(1).click()
    await expect(page).toHaveURL(/#\/baskets\/PROD008$/)
    await expect(page.getByRole('link', { name: '← All baskets' })).toBeVisible()
  })

  test('Order now on a short basket: the proposal of the server, confirmed, and the order is in SCO', async ({ page }) => {
    await page.goto('/#/baskets/PROD003')
    await page.getByRole('button', { name: 'Order now' }).click()
    const dialog = page.getByRole('dialog', { name: 'Order for Chocolate Deluxe Basket' })
    await expect(dialog).toContainText('Order 264 Dark Chocolate Santas from Ribbon & Box Packaging for $858.00')
    await expect(dialog.getByRole('region', { name: 'Order from Ribbon & Box Packaging' })).toContainText('264 Dark Chocolate Santas')
    await expect(dialog).toContainText('Saves 74 baskets, $4,214.')
    await dialog.getByLabel(/Note/).fill('Agreed with purchasing by phone.')
    await dialog.getByRole('button', { name: 'Place the order in SCO' }).click()
    await expect(dialog).toBeHidden()
    await expect(page.getByRole('status')).toHaveText('Purchase order ADV-PO-1001 is in SCO.')
  })

  test('Cancel closes the order window and orders nothing', async ({ page }) => {
    await page.goto('/#/baskets/PROD003')
    await page.getByRole('button', { name: 'Order now' }).click()
    const dialog = page.getByRole('dialog', { name: /Order for/ })
    await dialog.getByRole('button', { name: 'Cancel' }).click()
    await expect(dialog).toBeHidden()
    await expect(page.locator('.order-now__placed')).toHaveCount(0)
  })

  test('the purchase orders of the desk are listed under the board, with where each stands in SCO', async ({ page }) => {
    await page.goto('/#/baskets')
    const panel = page.getByRole('region', { name: 'Purchase orders of the desk' })
    await expect(panel).toContainText('1 taken back')
    await expect(panel).toContainText('9 of 10 left today')
    const order = panel.locator('.basket-orders__order')
    await expect(order).toHaveCount(1)
    await expect(order).toContainText('ADV-PO-1001')
    await expect(order).toContainText('taken back by sam')
    await expect(order.getByRole('button', { name: 'Take back' })).toHaveCount(0)
    await expect(order.getByRole('link', { name: 'Office Party Sharing Tray →' })).toHaveAttribute('href', '#/baskets/PROD008')
  })
})
