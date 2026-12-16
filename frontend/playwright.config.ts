import { defineConfig } from '@playwright/test'

// Uses the installed Google Chrome. Two projects:
// - mock: the mock dev server, where every API answer is an example of
//   api/openapi.yaml, so no backend is needed. Every spec but live-*.
// - live: the dev server in live mode, for what mock mode leaves out (the events
//   socket). No backend is needed either: the tests answer the API and the
//   socket themselves in the browser (page.route, page.routeWebSocket), so the
//   proxy of the dev server is never reached.
const MOCK = 'http://localhost:5174'
const LIVE = 'http://localhost:5176'

// A browser the desk has welcomed already: the dimmed first visit stays out of the
// way. The spec of the first visit starts with an empty storage instead.
const welcomed = (origin: string) => ({ origin, localStorage: [{ name: 'advent-desk:welcomed', value: '1' }] })

export default defineConfig({
  testDir: 'e2e',
  fullyParallel: true,
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    channel: 'chrome',
    trace: 'retain-on-failure',
  },
  projects: [
    { name: 'mock', testIgnore: /live-.*\.spec\.ts/, use: { baseURL: MOCK, storageState: { cookies: [], origins: [welcomed(MOCK)] } } },
    { name: 'live', testMatch: /live-.*\.spec\.ts/, use: { baseURL: LIVE, storageState: { cookies: [], origins: [welcomed(LIVE)] } } },
  ],
  webServer: [
    { command: 'npx vite --mode mock --port 5174 --strictPort', url: MOCK, reuseExistingServer: true },
    { command: 'npx vite --port 5176 --strictPort', url: LIVE, reuseExistingServer: true },
  ],
})
