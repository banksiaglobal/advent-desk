import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'

// The built files are served by IRIS from the web application /advent-desk, which
// has no fallback to index.html: hence a relative base and hash routing in the app.
//
// During development the API is proxied to the docker compose stack, so the browser
// never makes a cross-origin call. The proxy signs in with the application account,
// the same defaults as docker-compose.yml (override in frontend/.env.local).
// Keep the dev server on localhost: with `vite --host` anyone on the network could
// use the API as that account through the proxy.
export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '')
  const target = env.ADVENT_DESK_API ?? 'http://localhost:52773'
  const user = env.ADVENT_DESK_USER ?? 'sam'
  const password = env.ADVENT_DESK_PASSWORD ?? 'cookies-before-coffee'
  const auth = 'Basic ' + Buffer.from(`${user}:${password}`).toString('base64')

  return {
    base: './',
    plugins: [react()],
    server: {
      port: 5173,
      // The mock layer reads the API contract from ../api/openapi.yaml
      fs: { allow: ['..'] },
      proxy: {
        '/api': {
          target,
          changeOrigin: true,
          headers: { Authorization: auth },
        },
        // The events of the desk: the page that signs the browser in, and the
        // WebSocket that follows in the session it started (src/api/events.ts)
        '/advent-desk/AdventDesk.Events': {
          target,
          changeOrigin: true,
          ws: true,
          headers: { Authorization: auth },
        },
      },
    },
    build: {
      outDir: 'dist',
      emptyOutDir: true,
      // Two pages: the app, and the Swagger page with the API contract (src/swagger.ts)
      rolldownOptions: {
        input: ['index.html', 'swagger.html'],
      },
    },
  }
})
