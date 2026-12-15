import { expect, test } from '@playwright/test'

// The calls to make, with the example of the contract: one open task of SCO Workflow.

test('a task of SCO names the call, and what the supplier said closes it', async ({ page }) => {
  await page.goto('/#/tasks')
  await expect(page.getByRole('heading', { name: 'Calls to make' })).toBeVisible()
  const task = page.locator('.task').first()
  await expect(task).toContainText('Call Cocoa Ridge Chocolatiers')
  await expect(task.locator('.task__kind')).toContainText('SCO scenario analysis')

  const close = task.getByRole('button', { name: 'Close the task' })
  await expect(close).toBeDisabled()
  await task.getByText('It comes on another day').click()
  await expect(close).toBeDisabled()
  await task.getByLabel('The day').fill('2026-12-19')
  await expect(close).toBeEnabled()
})
