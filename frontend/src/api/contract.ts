// Example answers from the API contract, api/openapi.yaml.
//
// The contract is the single source for mock data: `npm run dev:mock` answers every
// call from here, and in live mode an endpoint that is not built yet (501) falls back
// to its example, marked as sample on the screen. The YAML is loaded on first use
// only, so it is a separate chunk of the build.

import type { HttpMethod } from './client'

type Example = { status: number; body: unknown }

interface Operation {
  responses?: Record<string, {
    content?: Record<string, { example?: unknown; examples?: Record<string, { value: unknown }> }>
  }>
}

let paths: Promise<Record<string, Record<string, Operation>>> | null = null

function loadPaths() {
  paths ??= Promise.all([
    import('../../../api/openapi.yaml?raw'),
    import('yaml'),
  ]).then(([raw, yaml]) => yaml.parse(raw.default).paths)
  return paths
}

/** "/suppliers/SUP-0001" matches "/suppliers/{id}" */
function matches(template: string, path: string) {
  const a = template.split('/')
  const b = path.split('/')
  return a.length === b.length && a.every((part, i) => part.startsWith('{') || part === b[i])
}

/**
 * The example of the first 2xx answer of an operation. When an operation lists
 * several named examples, the first one is taken (for /lots/next it is "found").
 */
export async function contractExample(method: HttpMethod, path: string): Promise<Example | null> {
  const all = await loadPaths()
  const template = Object.keys(all).find((t) => matches(t, path))
  const operation = template ? all[template][method.toLowerCase()] : undefined
  if (!operation?.responses) return null
  for (const [code, response] of Object.entries(operation.responses)) {
    if (!code.startsWith('2')) continue
    const json = response.content?.['application/json']
    if (!json) continue
    if (json.example !== undefined) return { status: Number(code), body: json.example }
    const first = json.examples && Object.values(json.examples)[0]
    if (first) return { status: Number(code), body: first.value }
  }
  return null
}
