// Short names for the schemas of api/openapi.yaml.
// schema.d.ts is generated: npm run gen:types after the contract changes.

import type { components } from './schema'

type S = components['schemas']

export type Meta = S['Meta']
export type Status = S['Status']
export type Screen = S['Screen']
export type Coupon = S['Coupon']
export type Todo = S['Todo']
export type Today = S['Today']
export type Summary = S['Summary']
export type Item = S['Item']
export type LotStatus = S['LotStatus']
export type Lot = S['Lot']
export type NextLot = S['NextLot']
export type LotList = S['LotList']
export type Writeoff = S['Writeoff']
export type WriteoffResult = S['WriteoffResult']
export type Supplier = S['Supplier']
export type SupplierList = S['SupplierList']
export type SupplierDetail = S['SupplierDetail']
export type InboundShipmentList = S['InboundShipmentList']
export type Impact = S['Impact']
export type ShipmentDelay = S['ShipmentDelay']
export type CallSheet = S['CallSheet']
export type AlertList = S['AlertList']
export type AskAnswer = S['AskAnswer']
export type AskExamples = S['AskExamples']
export type AskRefused = S['AskRefused']
export type Alert = S['Alert']
export type AlertSettings = S['AlertSettings']
export type AlertChannel = S['AlertChannel']
export type SupplierPromise = S['Promise']
export type NewPromise = S['NewPromise']
export type StoreList = S['StoreList']
export type Humidity = S['Humidity']
export type HumidityHistory = S['HumidityHistory']
export type Issue = S['Issue']
export type IssueList = S['IssueList']
export type NewIssue = S['NewIssue']
export type IssueSource = S['IssueSource']
export type Severity = S['Severity']
export type SimilarCase = S['SimilarCase']
// Event is a name the DOM has taken
export type DeskEvent = S['Event']
export type EventList = S['EventList']
export type Advent = S['Advent']
export type AdventWindow = S['AdventWindow']
export type BasketList = S['BasketList']
export type BasketDetail = S['BasketDetail']

export interface ItemList {
  items: Item[]
}
export type ModelAccuracy = S['ModelAccuracy']
export type ModelAccuracyBand = S['ModelAccuracyBand']
export type ModelAccuracyShare = S['ModelAccuracyShare']
export type ContestChecklist = S['ContestChecklist']
export type ContestTask = S['ContestTask']

/**
 * How the screen draws the map: the key of Google Maps in the browser, handed by the
 * server (never written in this code), and whether the ways are roads or arcs. Not in
 * the contract of main yet: until it is, the answer has no `map` and the screen draws
 * the trucks on a plain chart of the coordinates.
 */
export interface MapSetup {
  provider: string
  browserKey: string | null
  state: 'ready' | 'no-key'
  routes: 'google-routes' | 'arc'
  routesReason?: string | null
  routesNote?: string | null
  attribution?: string | null
  terms?: string | null
}
export type TruckMap = S['TruckMap'] & { map?: MapSetup | null }
export type MapTruck = S['MapTruck'] & { route: (NonNullable<S['MapTruck']['route']> & { encodedPolyline?: string | null }) | null }
export type MapPlace = S['MapPlace']
export type MapSupplier = S['TruckMap']['suppliers'][number]
