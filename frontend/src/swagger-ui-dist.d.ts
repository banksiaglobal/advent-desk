// swagger-ui-dist ships no types. The page uses one call of it (src/swagger.ts).
declare module 'swagger-ui-dist/swagger-ui-es-bundle.js' {
  const SwaggerUIBundle: (config: Record<string, unknown>) => unknown
  export default SwaggerUIBundle
}
