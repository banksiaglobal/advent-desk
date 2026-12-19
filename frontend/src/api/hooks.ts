// One hook per endpoint. Screens read data only through these.

import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { request, type Loaded, type Query } from './client'
import { usePreviewDay } from '../lib/preview'
import type {
  AlertChannel,
  Advent, AlertList, AlertSettings, AskAnswer, AskExamples, BasketDetail, CallSheet, NewPromise, SupplierPromise, BasketList, Humidity, HumidityGrid, HumidityHistory, Issue, IssueList, IssueSource, ItemList, LotList, Meta, ModelAccuracy, ContestChecklist, NewIssue, NextLot, StoreList, SupplierDetail,
  NightAction, NightPolicy, TodoMark, OrderProposal, OrderPlaced, OrderCancelled, OrderList, ShipmentScenario, Task, TaskAnswer, TaskList, SupplierRequestList, SupplierRequestStarted, SupplierWordList, NightPolicyChange, NightReport, NightRun, PortfolioChoice, PortfolioCurve, ShipmentDelay, SimilarCase, Summary, SupplierList, InboundShipmentList, Today, TruckMap, Writeoff, WriteoffResult,
} from './types'

function useGet<T>(path: string, query?: Query, enabled = true) {
  // The day Sam looks ahead to is part of the key: each day has its own answers,
  // and choosing another day reads the screen again (the client adds ?today=)
  const day = usePreviewDay()
  return useQuery({
    queryKey: [path, query ?? {}, day],
    queryFn: () => request<T>('GET', path, { query }),
    enabled,
  })
}

export const useMeta = () => useGet<Meta>('/meta')
export const useToday = () => useGet<Today>('/today')
/**
 * A line of the to-do list marked done for today, or the mark taken back. The line
 * stays in the list: the answer is the line as /today has it now and is put in its
 * place at once. A sample answer (mock mode) is one example whatever was sent, so
 * there only the mark Sam made is applied, and nothing is read again.
 */
export function useMarkTodo() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ key, done }: { key: string; done: boolean }) =>
      request<TodoMark>(done ? 'PUT' : 'DELETE', `/today/todos/${encodeURIComponent(key)}/done`),
    onSuccess: ({ data, sample }, { key, done }) => {
      client.setQueriesData<Loaded<Today>>({ queryKey: ['/today'] }, (old) =>
        old
          ? {
              ...old,
              data: {
                ...old.data,
                todos: old.data.todos.map((t) =>
                  t.key !== key ? t : sample ? { ...t, done: done ? { at: new Date().toISOString(), by: 'sam' } : null } : data.todo,
                ),
              },
            }
          : old,
      )
      // The brief and the report name the lines that are done
      if (!sample) client.invalidateQueries({ predicate: (q) => ['/today', '/summary'].includes(String(q.queryKey[0])) })
    },
  })
}
// The morning brief. Apart from /today: a language model may need a few seconds for it
export const useSummary = () => useGet<Summary>('/summary')
export const useItems = () => useGet<ItemList>('/items')
export const useLots = (item?: string) => useGet<LotList>('/lots', { item }, !!item)
export const useNextLot = (item?: string) => useGet<NextLot>('/lots/next', { item }, !!item)
export const useWriteoff = () => useGet<Writeoff>('/writeoff')
export const useSuppliers = () => useGet<SupplierList>('/suppliers')
export const useSupplier = (id?: string) => useGet<SupplierDetail>(`/suppliers/${encodeURIComponent(id ?? '')}`, undefined, !!id)
export const useInbound = (supplier?: string) => useGet<InboundShipmentList>('/shipments/inbound', { supplier })
/** The trucks on the road for the map, asked again every five minutes: they move */
// at: a moment ahead (ISO, UTC) gives a forecast of where the trucks will be; none is now
export function useShipmentMap(at?: string | null) {
  const day = usePreviewDay()
  return useQuery({
    queryKey: ['/shipments/map', day, at ?? null],
    queryFn: () => request<TruckMap>('GET', '/shipments/map', at ? { query: { at } } : undefined),
    refetchInterval: 5 * 60_000,
    // The map stays while the next moment comes
    placeholderData: keepPreviousData,
  })
}
/** The humidity forecast over the map at the same moment as the trucks; asked only while its layer is on */
export function useHumidityGrid(at: string | null, enabled: boolean) {
  const day = usePreviewDay()
  return useQuery({
    queryKey: ['/humidity/grid', day, at],
    queryFn: () => request<HumidityGrid>('GET', '/humidity/grid', at ? { query: { at } } : undefined),
    enabled,
    refetchInterval: 30 * 60_000,
    placeholderData: keepPreviousData,
  })
}
// What a truck on the road costs if it is late: the days it can lose for free and the
// price past them. Asked when Sam opens the truck, not for every row.
// While SCO counts it in its scenario analysis, asked again every few seconds.
export function useShipmentDelay(id: string, enabled: boolean) {
  const day = usePreviewDay()
  const path = `/shipments/${encodeURIComponent(id)}/delay`
  return useQuery({
    queryKey: [path, {}, day],
    queryFn: () => request<ShipmentDelay>('GET', path),
    enabled,
    refetchInterval: (q) => (q.state.data?.data.scenario?.status === 'queued' ? 4000 : false),
  })
}
// What Sam has in hand when calling a supplier: its trucks on the road, the dearest
// first, what each costs if it does not come, and the promises made so far
export const useCallSheet = (id?: string) =>
  useGet<CallSheet>(`/suppliers/${encodeURIComponent(id ?? '')}/call-sheet`, undefined, !!id)

/**
 * POST /suppliers/{id}/promises: what the supplier promised on the phone. The desk
 * writes it into an issue of SCO and checks it the day after. With the real API the
 * screens are read again; a sample answer (mock mode) is only shown, as re-reading
 * would bring back the unchanged example.
 */
export function useMakePromise(supplier: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (body: NewPromise) =>
      request<SupplierPromise>('POST', `/suppliers/${encodeURIComponent(supplier)}/promises`, { body }),
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries()
    },
  })
}
/** What the late-delivery model said against what happened, over the last weeks.
 *  The period always ends on the day of the desk: a preview day changes nothing */
export const useLateAccuracy = (weeks: number) =>
  useQuery({
    queryKey: ['/model/late-delivery/accuracy', weeks],
    queryFn: () => request<ModelAccuracy>('GET', '/model/late-delivery/accuracy', { query: { weeks: String(weeks) }, anyDay: true }),
    placeholderData: keepPreviousData,
  })

/** The four tasks of the contest, each checked now. About the desk as it stands: no preview day */
export const useContest = () =>
  useQuery({
    queryKey: ['/contest'],
    queryFn: () => request<ContestChecklist>('GET', '/contest', { anyDay: true }),
  })

export const useStores = () => useGet<StoreList>('/stores')
// The week ahead at the warehouse, the alert threshold and the goods that go soft first
export const useHumidity = () => useGet<Humidity>('/humidity')
// The storm week of the own dataset, played: what /humidity and /today would say if
// it were the forecast. The server answers for the one request and stores nothing.
const STORM = { scenario: 'storm' }
export const useStormHumidity = (enabled: boolean) => useGet<Humidity>('/humidity', STORM, enabled)
export const useStormToday = (enabled: boolean) => useGet<Today>('/today', STORM, enabled)
// What the air at the warehouse was like, from the own dataset
export const useHumidityHistory = () => useGet<HumidityHistory>('/humidity/history')

/**
 * PUT /humidity/threshold. The real API judges the days again, so the forecast, the
 * history, the coupons and the issues are read again. A sample answer (mock mode) is
 * the example of the contract whatever was sent: the forecast in the cache is judged
 * against the threshold Sam chose instead.
 */
export function useSetHumidityThreshold() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (threshold: number) =>
      request<{ threshold: number }>('PUT', '/humidity/threshold', { body: { threshold } }),
    onSuccess: ({ sample }, threshold) => {
      if (!sample) {
        client.invalidateQueries()
        return
      }
      client.setQueriesData<Loaded<Humidity>>({ queryKey: ['/humidity'] }, (old) => {
        if (!old) return old
        const forecast = old.data.forecast.map((d) => ({ ...d, above: d.humidityPct > threshold }))
        return {
          ...old,
          data: { ...old.data, threshold, forecast, daysAbove: forecast.filter((d) => d.above).length },
        }
      })
    },
  })
}
export const useAdvent = () => useGet<Advent>('/advent')
// All issues, open and closed: the screen filters them, so one list stays in the cache
export const useIssues = () => useGet<IssueList>('/issues')
// Past cases like an issue, from IRIS Vector Search: asked for only when Sam opens them
export const useSimilarIssues = (id: string, enabled: boolean) =>
  useGet<{ cases: SimilarCase[] }>(`/issues/${encodeURIComponent(id)}/similar`, undefined, enabled)
// Can the warehouse build what the demand plan asks for before the horizon
export const useBaskets = () => useGet<BasketList>('/baskets')
export const useBasket = (id?: string) => useGet<BasketDetail>(`/baskets/${encodeURIComponent(id ?? '')}`, undefined, !!id)

/** What the desk would order for a short basket. Asked when Sam opens "Order now", never before */
export const useOrderProposal = (id: string, enabled: boolean) =>
  useGet<OrderProposal>(`/baskets/${encodeURIComponent(id)}/order`, undefined, enabled)

/** The purchase orders the desk placed, and where each stands in SCO */
export const useOrders = () => useGet<OrderList>('/orders')

// After an order the baskets, Today, the issues and the orders all change: read them again
const afterOrder = (client: ReturnType<typeof useQueryClient>, sample: boolean) => {
  if (!sample) client.invalidateQueries()
}

/**
 * Order now: the desk places exactly what GET /baskets/{id}/order proposes. Nothing is
 * counted here: the only thing sent is Sam's note.
 */
export function usePlaceOrder(id: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (note: string) =>
      request<OrderPlaced>('POST', `/baskets/${encodeURIComponent(id)}/order`, { body: note.trim() ? { note: note.trim() } : {} }),
    onSuccess: ({ sample }) => afterOrder(client, sample),
  })
}

/** Take an order back while SCO still has it open */
export function useCancelOrder() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (orderId: string) => request<OrderCancelled>('POST', `/orders/${encodeURIComponent(orderId)}/cancel`),
    onSuccess: ({ sample }) => afterOrder(client, sample),
  })
}

/**
 * POST /writeoff with the lots Sam ticked. The screen never sends the form without
 * lotIds ("every expired lot"): that is for API users who know what they ask for.
 */
export function useWriteoffAction() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (lotIds: string[]) =>
      request<WriteoffResult>('POST', '/writeoff', { body: { lotIds } }),
    // Lots, items and the coupons on Today all change after a write-off
    onSuccess: () => client.invalidateQueries(),
  })
}

/**
 * After logging or closing an issue the list in the cache is patched with the answer,
 * so the screen changes at once. With the real API the list is then read again (the
 * open-issue coupon on Today changes too). A sample answer (mock mode) is the same
 * example whatever was sent, so it is merged with what Sam sent and nothing is re-read:
 * re-reading would bring back the unchanged example.
 */
function useIssueMutation<A>(
  send: (arg: A) => Promise<Loaded<Issue>>,
  apply: (issue: Issue, arg: A, list: IssueList) => IssueList,
  merge: (answer: Issue, arg: A) => Issue,
) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: send,
    onSuccess: ({ data, sample }, arg) => {
      const issue = sample ? merge(data, arg) : data
      client.setQueriesData<Loaded<IssueList>>({ queryKey: ['/issues'] }, (old) =>
        old ? { ...old, data: apply(issue, arg, old.data) } : old,
      )
      if (!sample) client.invalidateQueries()
    },
  })
}

// What the backend calls each source; only needed to fill a sample answer
const SOURCE_LABEL: Record<IssueSource, string> = {
  supplier: 'Supplier KPI',
  expiry: 'Expiry rule',
  humidity: 'Humidity',
  basket: 'Basket at risk',
  manual: 'Logged by Sam',
}

// Issues logged in mock mode get ISS-1042, ISS-1043, ... after the example of the contract
let mockLogged = 0

const openCount = (issues: Issue[]) => issues.filter((i) => i.status === 'open').length

/** POST /issues: log an issue in SCO Issue Management */
export function useCreateIssue() {
  return useIssueMutation<NewIssue>(
    (body) => request<Issue>('POST', '/issues', { body }),
    (issue, _arg, list) => {
      const issues = [issue, ...list.issues.filter((i) => i.id !== issue.id)]
      return { issues, openCount: openCount(issues) }
    },
    (answer, sent) => ({
      ...answer,
      ...sent,
      sourceLabel: SOURCE_LABEL[sent.source],
      kpi: null,
      recommendation: null,
      id: `ISS-${(Number(answer.id.replace(/\D/g, '')) || 1042) + mockLogged++}`,
      createdAt: new Date().toISOString(),
      status: 'open',
      closedAt: null,
    }),
  )
}

/** POST /issues/{id}/resolve: close an issue, with an optional comment */
export function useResolveIssue() {
  return useIssueMutation<{ issue: Issue; comment?: string }>(
    ({ issue, comment }) =>
      request<Issue>('POST', `/issues/${encodeURIComponent(issue.id)}/resolve`, {
        body: comment ? { comment } : {},
      }),
    (closed, _arg, list) => {
      const issues = list.issues.map((i) => (i.id === closed.id ? closed : i))
      return { issues, openCount: openCount(issues) }
    },
    (answer, { issue }) => ({ ...issue, status: 'closed', closedAt: answer.closedAt ?? new Date().toISOString() }),
  )
}

// Alerts (GET /alerts): kept on the desk until read, the same whatever day Sam looks
// at, so they are asked for without ?today=. Every event reads them again (LiveEvents).
type AlertChannelName = 'email' | 'telegram'

export const useAlerts = (query: Query = {}, enabled = true) =>
  useQuery({
    queryKey: ['/alerts', query],
    queryFn: () => request<AlertList>('GET', '/alerts', { query, anyDay: true }),
    enabled,
  })

export const useAlertSettings = () =>
  useQuery({
    queryKey: ['/alerts/settings'],
    queryFn: () => request<AlertSettings>('GET', '/alerts/settings', { anyDay: true }),
  })

/** POST /alerts/read: the named alerts, or all of them. One mark for the whole desk */
export function useMarkAlertsRead() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (which: { ids: number[] } | { all: true }) =>
      request<{ marked: number; unread: number; total: number }>('POST', '/alerts/read', { body: which }),
    onSuccess: ({ sample }, which) => {
      if (!sample) {
        client.invalidateQueries({ queryKey: ['/alerts'] })
        return
      }
      // A sample answer marks nothing: the cache is marked instead, so the bell moves
      const ids = 'ids' in which ? new Set(which.ids) : null
      client.setQueriesData<Loaded<AlertList>>({ queryKey: ['/alerts'] }, (old) => {
        if (!old) return old
        const alerts = old.data.alerts.map((a) => (!ids || ids.has(a.id) ? { ...a, read: true } : a))
        const marked = old.data.alerts.filter((a) => !a.read && (!ids || ids.has(a.id))).length
        return { ...old, data: { ...old.data, alerts, unread: Math.max(0, old.data.unread - marked) } }
      })
    },
  })
}

/** PUT /alerts/settings: a threshold, or a channel on or off. The rules look again at once */
export function useSetAlertSettings() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (body: { thresholds?: Partial<AlertSettings['thresholds']>; channels?: Partial<Record<AlertChannelName, { enabled: boolean }>> }) =>
      request<AlertSettings & { raised?: number; noLongerTrue?: number }>('PUT', '/alerts/settings', { body }),
    onSuccess: ({ sample }, body) => {
      if (!sample) {
        client.invalidateQueries()
        return
      }
      // A sample answer (mock mode) changes nothing: the screen keeps the thresholds it sent
      client.setQueriesData<Loaded<AlertSettings>>({ queryKey: ['/alerts/settings'] }, (old) =>
        old && body.thresholds ? { ...old, data: { ...old.data, thresholds: { ...old.data.thresholds, ...body.thresholds } } } : old,
      )
    },
  })
}

/** POST /alerts/test: one test message over a channel */
export function useTestAlertChannel() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (channel: AlertChannelName) =>
      request<{ channel: AlertChannelName; sent: boolean; error: string | null; state: AlertChannel }>('POST', '/alerts/test', { body: { channel } }),
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries({ queryKey: ['/alerts/settings'] })
    },
  })
}

// A question in plain words (POST /ask). Who would answer and the ready questions come
// from GET /ask/examples, the same whatever day Sam looks at.
/** Asked for once the chat opens: no call on a screen where nobody asks */
export const useAskExamples = (enabled = true) =>
  useQuery({
    queryKey: ['/ask/examples'],
    enabled,
    queryFn: () => request<AskExamples>('GET', '/ask/examples', { anyDay: true }),
  })

export function useAsk() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (question: string) => request<AskAnswer>('POST', '/ask', { body: { question } }),
    // The limit of the day moved
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries({ queryKey: ['/ask/examples'] })
    },
  })
}

// The portfolio of decisions: what to pay for tonight under a budget. The server counts
// it at night and keeps it; these read what is kept. No budget: the set that leaves the most
export const usePortfolio = (budget: number | null) => {
  const day = usePreviewDay()
  return useQuery({
    queryKey: ['/portfolio', budget, day],
    queryFn: () => request<PortfolioChoice>('GET', '/portfolio', budget == null ? undefined : { query: { budget: String(budget) } }),
    // The answer stays while the next budget is asked
    placeholderData: keepPreviousData,
  })
}
export const usePortfolioCurve = () => useGet<PortfolioCurve>('/portfolio/curve')
/** Counts it again from the data as it is now; orders nothing and pays for nothing */
export function useRunPortfolio() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: () => request<PortfolioCurve>('POST', '/portfolio/run'),
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries({ predicate: (q) => String(q.queryKey[0]).startsWith('/portfolio') })
    },
  })
}

// The night shift: what the desk did by itself while it was closed and what waits for
// a signature. Every change reads the report and the morning brief again.
export const useNight = () => useGet<NightReport>('/night')
export const useNightPolicy = () => useGet<NightPolicy>('/night/policy')
function useNightChange<A, T>(fn: (arg: A) => Promise<{ data: T; sample: boolean }>) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: fn,
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries({ predicate: (q) => ['/night', '/night/policy', '/summary'].includes(String(q.queryKey[0])) })
    },
  })
}
/** Runs the night shift now; a second run of the day adds nothing */
export const useRunNight = () => useNightChange(() => request<NightRun>('POST', '/night/run'))
/** approve, reject or cancel (take back) one action of the journal */
export const useNightDecision = () =>
  useNightChange(({ id, how }: { id: number; how: 'approve' | 'reject' | 'cancel' }) =>
    request<NightAction>('POST', `/night/actions/${id}/${how}`))
/** What the desk may do by itself, kind by kind; null puts a kind back to its default */
export const useSetNightPolicy = () =>
  useNightChange((levels: NightPolicyChange['levels']) => request<NightPolicy>('PUT', '/night/policy', { body: { levels } }))

// The questions to suppliers: when a truck comes, asked by the desk, answered on a page
// of their own (the reply door). Every question started reads the list again.
export const useSupplierRequests = (status?: string, supplier?: string) =>
  useGet<SupplierRequestList>('/supplier-requests', { status: status === 'all' ? undefined : status, supplier })
export const useSupplierWord = () => useGet<SupplierWordList>('/suppliers/word')
function useRequestChange<A>(fn: (arg: A) => Promise<{ data: SupplierRequestStarted; sample: boolean }>) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: fn,
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries({ predicate: (q) => ['/supplier-requests', '/suppliers/word', '/night'].includes(String(q.queryKey[0])) })
    },
  })
}
/** Asks the supplier of a truck when it comes; hold: nothing is sent, the link is ours to answer */
export const useAskSupplier = () =>
  useRequestChange(({ shipment, hold }: { shipment: string; hold: boolean }) =>
    request<SupplierRequestStarted>('POST', `/shipments/${encodeURIComponent(shipment)}/request`, { body: { hold } }))
/** "I am the supplier": a fresh question about the dearest truck nothing is open about, with its link */
export const useDemoRequest = () => useRequestChange(() => request<SupplierRequestStarted>('POST', '/supplier-requests/demo'))

// SCO's own count of a late truck: an issue analysed by its scenario analysis module.
// The answer comes at once as queued; the delay of the truck carries the result.
export function useAskScenario(shipment: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (days?: number) =>
      request<ShipmentScenario>('POST', `/shipments/${encodeURIComponent(shipment)}/scenario`, days ? { body: { days } } : undefined),
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries({ queryKey: [`/shipments/${encodeURIComponent(shipment)}/delay`] })
    },
  })
}

/** The Workflow tasks of the warehouse manager in SCO: call the supplier */
export const useTasks = (status: 'open' | 'done' | 'all') => useGet<TaskList>('/tasks', { status: status === 'open' ? undefined : status })
export function useCompleteTask() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ id, answer }: { id: number; answer: TaskAnswer }) => request<Task>('POST', `/tasks/${id}/complete`, { body: answer }),
    onSuccess: ({ sample }) => {
      if (!sample) client.invalidateQueries()
    },
  })
}
