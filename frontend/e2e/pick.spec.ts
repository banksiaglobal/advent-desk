import { expect, test } from '@playwright/test'

// The screens of the warehouse floor, on a phone

test.describe('Pick on the floor', () => {
  test.use({ viewport: { width: 390, height: 844 } })

  test('#/pick lists the parts as big buttons, and one opens the lot to take', async ({ page }) => {
    await page.goto('/#/pick')
    await expect(page.getByRole('note')).toHaveText('This is what the storekeeper sees, by the QR on the shelf.')
    await expect(page.getByRole('heading', { name: 'What are you picking?' })).toBeVisible()
    const parts = page.locator('.pick__part')
    await expect(parts).toHaveCount(2)
    await expect(parts.nth(1)).toContainText('Butter Sugar Cookies (12 ct)')
    expect((await parts.first().boundingBox())!.height).toBeGreaterThanOrEqual(64)
    // No chat and no Santa over the parts
    await expect(page.locator('.chat-open')).toHaveCount(0)
    await expect(page.locator('a.santa')).toHaveCount(0)

    await parts.nth(1).click()
    await expect(page).toHaveURL(/#\/pick\/PART003$/)
    await expect(page.locator('.pick-lot__code')).toHaveText('LOT-003-006')
    await expect(page.locator('.pick-lot__facts dd')).toHaveText(['2,960', 'Jan 11, 2027'])
    await expect(page.locator('.pick__skip')).toHaveText('Leave on the shelf: 5 lots under 21 days to the date.')
  })

  test('QR labels at the top of #/pick opens the sheet of labels', async ({ page }) => {
    await page.goto('/#/pick')
    await page.getByRole('link', { name: '▦ QR labels' }).click()
    await expect(page).toHaveURL(/#\/labels$/)
    await expect(page.locator('.label svg')).toHaveCount(2)
  })

  test('the lot screen leads back to the parts and on to every lot', async ({ page }) => {
    await page.goto('/#/pick/PART003')
    await expect(page.getByRole('link', { name: 'Every lot of this part' })).toHaveAttribute('href', '#/lots?item=PART003')
    await page.getByRole('link', { name: '← All parts' }).click()
    await expect(page).toHaveURL(/#\/pick$/)
  })

  test('another part shows the example and says so', async ({ page }) => {
    await page.goto('/#/pick/PART001')
    await expect(page.locator('.pick__sample')).toContainText('The contract has an example only for PART003')
  })
})

test('on a wide screen the parts stand in two columns', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 800 })
  await page.goto('/#/pick')
  const [a, b] = await Promise.all([0, 1].map((i) => page.locator('.pick__part').nth(i).boundingBox()))
  expect(a!.y).toBe(b!.y)
  expect(b!.x).toBeGreaterThan(a!.x + a!.width)
})

test.describe('Shelf labels', () => {
  test('one QR label per part, each opening its pick screen on this desk', async ({ page }) => {
    await page.goto('/#/labels')
    const labels = page.locator('.label')
    await expect(labels).toHaveCount(2)
    await expect(labels.nth(1)).toContainText('PART003')
    await expect(labels.nth(1).getByRole('img')).toHaveAttribute('aria-label', 'QR code: the pick screen of Butter Sugar Cookies (12 ct)')
    await expect(page.getByRole('button', { name: 'Print' })).toBeVisible()
  })

  test('on paper only the labels are left', async ({ page }) => {
    await page.goto('/#/labels')
    await page.emulateMedia({ media: 'print' })
    await expect(page.locator('.header')).toBeHidden()
    await expect(page.locator('.labels__head')).toBeHidden()
    await expect(page.locator('.label').first()).toBeVisible()
  })

  test('the labels say who they are for, lead back to Pick next lot, and the note stays off the paper', async ({ page }) => {
    await page.goto('/#/labels')
    await expect(page.getByRole('note')).toHaveText('These go on the shelves: the storekeeper scans one and sees the lot to take.')
    await page.emulateMedia({ media: 'print' })
    await expect(page.getByRole('note')).toBeHidden()
    await page.emulateMedia({ media: 'screen' })
    await page.getByRole('link', { name: '← Pick next lot' }).click()
    await expect(page).toHaveURL(/#\/lots$/)
  })
})

test.describe('Hand to the floor, on Pick next lot', () => {
  test('the QR of the part: what the storekeeper scans, and the screen it opens', async ({ page }) => {
    await page.goto('/#/lots?item=PART003')
    await expect(page.getByRole('link', { name: /On the floor/ })).toHaveCount(0)
    const hand = page.getByRole('button', { name: 'Hand to the floor' })
    await hand.click()
    await expect(hand).toHaveAttribute('aria-expanded', 'true')
    await page.getByRole('button', { name: /Show the QR of this part/ }).click()
    await expect(hand).toHaveAttribute('aria-expanded', 'false')
    const qr = page.getByRole('region', { name: 'QR of Butter Sugar Cookies (12 ct)' })
    await expect(qr.getByRole('img', { name: 'QR code: the pick screen of Butter Sugar Cookies (12 ct)' })).toBeVisible()
    await expect(qr).toContainText('the lot to take, LOT-003-006')
    await qr.getByRole('link', { name: 'See it as the storekeeper does →' }).click()
    await expect(page).toHaveURL(/#\/pick\/PART003$/)
    await expect(page.locator('.pick-lot__code')).toHaveText('LOT-003-006')
  })

  test('the shelf labels, and the list closes on Escape', async ({ page }) => {
    await page.goto('/#/lots?item=PART003')
    const hand = page.getByRole('button', { name: 'Hand to the floor' })
    await hand.click()
    await page.keyboard.press('Escape')
    await expect(hand).toHaveAttribute('aria-expanded', 'false')
    await hand.click()
    await page.getByRole('link', { name: /Print the shelf labels/ }).click()
    await expect(page).toHaveURL(/#\/labels$/)
    await expect(page.locator('.label svg')).toHaveCount(2)
  })
})
