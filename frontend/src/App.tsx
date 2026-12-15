import { useEffect } from 'react'
import { Link, Outlet, useLocation, createHashRouter, RouterProvider, ScrollRestoration, useRouteError } from 'react-router-dom'
import { ApiError } from './api/client'
import { useMeta } from './api/hooks'
import { Header } from './components/Header'
import { PreviewNote } from './components/DayPicker'
import { SignIn } from './components/SignIn'
import './components/ui.css'
import { Santa } from './components/Santa'
import { AskChat } from './components/Ask'
import { Tour, TourStart } from './components/Tour'
import { LiveEvents } from './components/LiveEvents'
import { AdventPage } from './pages/Advent'
import { AlertsPage } from './pages/Alerts'
import { CallSheetPage } from './pages/CallSheet'
import { ContestPage } from './pages/Contest'
import { TruckMapPage } from './pages/TruckMap'
import { BasketPage, BasketsPage } from './pages/Baskets'
import { HumidityPage } from './pages/Humidity'
import { LotsPage } from './pages/Lots'
import { NotFound } from './pages/NotFound'
import { PortfolioPage } from './pages/Portfolio'
import { NightPage } from './pages/Night'
import { ReplyPage } from './pages/Reply'
import { RequestsPage } from './pages/Requests'
import { TasksPage } from './pages/Tasks'
import { LabelsPage, PickItemPage, PickPage } from './pages/Pick'
import { Issues } from './pages/Issues'
import { SupplierPage } from './pages/Supplier'
import { StoresPage } from './pages/Stores'
import { SuppliersPage } from './pages/Suppliers'
import { TodayPage } from './pages/Today'
import { WriteoffPage } from './pages/Writeoff'
import { setPreviewDay, usePreviewDay } from './lib/preview'

// Hash routing: IRIS serves the built files as they are and has no fallback to
// index.html, so every screen lives behind /advent-desk/index.html#/...

function Layout() {
  // Every screen starts with /meta: a 401 there means nobody signed in yet
  const meta = useMeta()
  const ahead = usePreviewDay()
  // The screens of the warehouse floor are for a phone in one hand: no chat, no Santa
  const floor = /^\/(pick|labels)\b/.test(useLocation().pathname)
  // A day the API no longer takes (it has passed overnight): back to today
  const refused = ahead && meta.error instanceof ApiError && meta.error.status === 400
  useEffect(() => {
    if (refused) setPreviewDay(null)
  }, [refused])
  if (meta.error instanceof ApiError && meta.error.status === 401) return <SignIn />

  return (
    <>
      <Header />
      {meta.data && <PreviewNote meta={meta.data.data} />}
      <main>
        <Outlet />
      </main>
      {/* Only once signed in: listening takes one of the few places IRIS has */}
      {meta.data && <LiveEvents />}
      {/* The tour "Monday, 7:45" plays over whatever screen it has opened */}
      {meta.data && <Tour />}
      {/* Bottom left, opposite Santa: ask the desk from any screen */}
      {meta.data && !floor && <AskChat />}
      {!floor && <Santa />}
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
  // The page a supplier answers on: no sign-in and nothing of the desk around it
  { path: 'reply/:token', element: <ReplyPage /> },
  {
    element: <Layout />,
    errorElement: <RouteError />,
    children: [
      { index: true, element: <TodayPage /> },
      { path: 'lots', element: <LotsPage /> },
      { path: 'writeoff', element: <WriteoffPage /> },
      { path: 'suppliers', element: <SuppliersPage /> },
      { path: 'suppliers/:id', element: <SupplierPage /> },
      { path: 'suppliers/:id/call', element: <CallSheetPage /> },
      { path: 'stores', element: <StoresPage /> },
      { path: 'humidity', element: <HumidityPage /> },
      { path: 'issues', element: <Issues /> },
      { path: 'alerts', element: <AlertsPage /> },
      { path: 'contest', element: <ContestPage /> },
      { path: 'map', element: <TruckMapPage /> },
      { path: 'advent', element: <AdventPage /> },
      { path: 'baskets', element: <BasketsPage /> },
      { path: 'baskets/:id', element: <BasketPage /> },
      { path: 'portfolio', element: <PortfolioPage /> },
      { path: 'night', element: <NightPage /> },
      { path: 'requests', element: <RequestsPage /> },
      { path: 'tasks', element: <TasksPage /> },
      { path: 'pick', element: <PickPage /> },
      { path: 'pick/:item', element: <PickItemPage /> },
      { path: 'labels', element: <LabelsPage /> },
      // The tour "Monday, 7:45", from the first decision or from the one named
      { path: 'tour', element: <TourStart /> },
      { path: 'tour/:step', element: <TourStart /> },
      { path: '*', element: <NotFound /> },
    ],
  },
])

export function App() {
  return <RouterProvider router={router} />
}
