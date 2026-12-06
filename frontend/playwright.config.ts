import { defineConfig } from '@playwright/test'

// Tests run against the mock dev server: every API answer is an example of
// api/openapi.yaml, so no backend is needed. Uses the installed Google Chrome.
export default defineConfig({
  testDir: 'e2e',
  fullyParallel: true,
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    baseURL: 'http://localhost:5174',
    channel: 'chrome',
    trace: 'retain-on-failure',
  },
  webServer: {
    command: 'npx vite --mode mock --port 5174 --strictPort',
    url: 'http://localhost:5174',
    reuseExistingServer: true,
  },
})
