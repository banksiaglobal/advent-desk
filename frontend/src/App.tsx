import { Link, Outlet, createHashRouter, RouterProvider, ScrollRestoration, useRouteError } from 'react-router-dom'
import { ApiError } from './api/client'
import { useMeta } from './api/hooks'
import { Header } from './components/Header'
import { SignIn } from './components/SignIn'
import './components/ui.css'
import { Santa } from './components/Santa'
import { Gift } from './components/Gift'
import { AdventPage } from './pages/Advent'
import { HumidityPage } from './pages/Humidity'
import { LotsPage } from './pages/Lots'
import { Placeholder } from './pages/Placeholder'
import { Issues } from './pages/Issues'
import { SupplierPage } from './pages/Supplier'
import { StoresPage } from './pages/Stores'
import { SuppliersPage } from './pages/Suppliers'
import { TodayPage } from './pages/Today'
import { WriteoffPage } from './pages/Writeoff'

// Hash routing: IRIS serves the built files as they are and has no fallback to
// index.html, so every screen lives behind /advent-desk/index.html#/...

function Layout() {
  // Every screen starts with /meta: a 401 there means nobody signed in yet
  const meta = useMeta()
  if (meta.error instanceof ApiError && meta.error.status === 401) return <SignIn />

  return (
    <>
      <Header />
      <main>
        <Outlet />
      </main>
      <Gift />
      <Santa />
      <ScrollRestoration />
    </>
  )
}

/** A screen that crashed shows this instead of a blank page */
function RouteError() {
  const error = useRouteError()
  return (
    <>
      <Header />
      <main className="page">
        <div className="state state--error" role="alert">
          <strong>Something on this screen broke.</strong>
          <span>{error instanceof Error ? error.message : String(error)}</span>
        </div>
        <p style={{ marginTop: 16 }}><Link to="/" className="btn btn-small">← Back to today</Link></p>
      </main>
    </>
  )
}

const router = createHashRouter([
  {
    element: <Layout />,
    errorElement: <RouteError />,
    children: [
      { index: true, element: <TodayPage /> },
      { path: 'lots', element: <LotsPage /> },
      { path: 'writeoff', element: <WriteoffPage /> },
      { path: 'suppliers', element: <SuppliersPage /> },
      { path: 'suppliers/:id', element: <SupplierPage /> },
      { path: 'stores', element: <StoresPage /> },
      { path: 'humidity', element: <HumidityPage /> },
      { path: 'issues', element: <Issues /> },
      { path: 'advent', element: <AdventPage /> },
      { path: 'baskets', element: <Placeholder code="BSK" title="Baskets at risk" stage="stage 4 (Dec 16–17)" /> },
      { path: 'baskets/:id', element: <Placeholder code="BSK" title="Basket" stage="stage 4 (Dec 16–17)" /> },
      { path: '*', element: <Placeholder title="Nothing here" stage="no stage at all, this address does not exist" /> },
    ],
  },
])

export function App() {
  return <RouterProvider router={router} />
}
