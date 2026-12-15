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
 * several named examples, the one asked for by name is taken (for /humidity it is
 * "storm" when the storm week is played), else the first one (for /lots/next it
 * is "found").
 */
export async function contractExample(method: HttpMethod, path: string, name?: string): Promise<Example | null> {
  const all = await loadPaths()
  // A path of its own (/suppliers/word) before a template that also takes it (/suppliers/{id})
  const template = all[path] ? path : Object.keys(all).find((t) => matches(t, path))
  const operation = template ? all[template][method.toLowerCase()] : undefined
  if (!operation?.responses) return null
  for (const [code, response] of Object.entries(operation.responses)) {
    if (!code.startsWith('2')) continue
    const json = response.content?.['application/json']
    if (!json) continue
    if (json.example !== undefined) return { status: Number(code), body: json.example }
    const named = json.examples && ((name && json.examples[name]) || Object.values(json.examples)[0])
    if (named) return { status: Number(code), body: named.value }
  }
  return null
}
