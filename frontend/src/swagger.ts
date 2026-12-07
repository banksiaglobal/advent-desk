// The Swagger page, swagger.html next to the web interface: the API contract
// (api/openapi.yaml) shown with Swagger UI. It is a second page of the build, so the
// app itself does not carry Swagger UI, and the contract is read from the repository
// when the page is built: there is no second copy to keep.

import SwaggerUIBundle from 'swagger-ui-dist/swagger-ui-es-bundle.js'
import 'swagger-ui-dist/swagger-ui.css'
import { parse } from 'yaml'
import contract from '../../api/openapi.yaml?raw'

const spec = parse(contract)

// The contract names the local stack as the server. The page is served by the same
// host as the API, so "Try it out" calls the host the page came from: the local
// stack, the dev server (which proxies /api) or the online demo.
spec.servers = [{ url: '/api/advent-desk/v1', description: 'The server this page came from' }]

SwaggerUIBundle({
  spec,
  dom_id: '#swagger',
  deepLinking: true,
  // Sam's account, once given with Authorize, survives a reload of the page
  persistAuthorization: true,
})
