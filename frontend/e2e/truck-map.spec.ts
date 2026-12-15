import { expect, test } from '@playwright/test'

// The map of the trucks: small on Suppliers, big on its own page. Google is not asked
// here: without map.browserKey the screen draws the coordinates itself
test('the map opens from Suppliers and a truck opens its popup on the map', async ({ page }) => {
  await page.route('https://maps.googleapis.com/**', (route) => route.abort())
  await page.goto('/#/suppliers')
  await expect(page.locator('.sup-map .truck-map')).toBeVisible()

  await page.getByRole('link', { name: 'Open the map →' }).click()
  await expect(page).toHaveURL(/#\/map$/)
  await expect(page.getByRole('heading', { name: 'Trucks on the road' })).toBeVisible()

  const first = page.locator('.map-list__item').first()
  const who = await first.locator('strong').innerText()
  await first.click()
  await expect(page).toHaveURL(/truck=/)
  const popup = page.getByRole('dialog', { name: 'Truck' })
  await expect(popup.locator('.truck-brief__who')).toHaveText(who)
  // Everything about it beside the map, in place of the list
  await expect(page.locator('.truck-card h2')).toHaveText(who)
  // Its way in km: by road with the driving time, or as the crow flies
  await expect(page.locator('.truck-card__facts')).toContainText(/\d km (by road|as the crow flies)/)
  // How late it can be and still be here by the horizon
  await expect(page.locator('.truck-card__slack')).toContainText(/to spare|any delay/)
  await expect(page.getByRole('link', { name: 'Open the truck →' })).toBeVisible()

  await popup.getByRole('button', { name: 'Close' }).click()
  await expect(popup).toHaveCount(0)
  await expect(page).not.toHaveURL(/truck=/)
  await expect(page.locator('.map-list')).toBeVisible()
})

test('the layers of the map switch trucks, plan and suppliers on and off', async ({ page }) => {
  await page.route('https://maps.googleapis.com/**', (route) => route.abort())
  await page.goto('/#/map')
  const layers = page.getByRole('group', { name: 'Layers' })
  const onTime = page.locator('.truck-map__truck--ok')
  await expect(onTime.first()).toBeVisible()

  await layers.getByRole('button', { name: /On time/ }).click()
  await expect(onTime).toHaveCount(0)
  await expect(layers.getByRole('button', { name: /On time/ })).toHaveAttribute('aria-pressed', 'false')

  await expect(page.locator('.truck-map__plan')).toHaveCount(0)
  await layers.getByRole('button', { name: 'Plan vs forecast' }).click()
  await expect(page.locator('.truck-map__plan').first()).toBeVisible()

  await layers.getByRole('button', { name: /Suppliers/ }).click()
  await expect(page.locator('.truck-map__supplier')).toHaveCount(0)
})

test('a supplier on the map opens its popup with its trucks', async ({ page }) => {
  await page.route('https://maps.googleapis.com/**', (route) => route.abort())
  await page.goto('/#/map')
  await page.locator('.truck-map__supplier').first().click()
  const popup = page.getByRole('dialog', { name: 'Supplier' })
  await expect(popup.locator('.supplier-brief__who')).not.toBeEmpty()
  await expect(popup.getByRole('link', { name: 'Open the supplier →' })).toHaveAttribute('href', /#\/suppliers\/.+/)
  await page.keyboard.press('Escape')
  await expect(popup).toHaveCount(0)
})

test('the humidity layer draws the forecast of the grid under the trucks, with its scale', async ({ page }) => {
  await page.route('https://maps.googleapis.com/**', (route) => route.abort())
  await page.goto('/#/map')
  const humidity = page.getByRole('group', { name: 'Layers' }).getByRole('button', { name: 'Humidity' })
  // Off until asked for
  await expect(humidity).toHaveAttribute('aria-pressed', 'false')
  await expect(page.locator('.truck-map__humidity')).toHaveCount(0)
  await expect(page.getByLabel('Humidity legend')).toHaveCount(0)

  await humidity.click()
  await expect(page.locator('.truck-map__humidity')).toHaveAttribute('href', /^data:image\/png/)
  await expect(page.getByLabel('Humidity legend')).toContainText('52 of 132 points above 80%')
  await expect(page.getByLabel('Humidity legend')).toContainText('Open-Meteo')
})
