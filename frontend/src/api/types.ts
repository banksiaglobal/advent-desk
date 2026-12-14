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
