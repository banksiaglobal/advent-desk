// Where a coupon or a to-do of the API leads. `target` is the Screen enum of the
// contract, `params` says what to preselect there.

import type { DeskEvent, Screen } from '../api/types'

// The params of an event are those of a to-do plus the issue it is about
export function screenPath(target: Screen, params: DeskEvent['params'] = {}): string {
  switch (target) {
    case 'today':
      return '/'
    case 'lots':
      return params.item ? `/lots?item=${encodeURIComponent(params.item)}` : '/lots'
    case 'suppliers':
      return params.supplier ? `/suppliers/${encodeURIComponent(params.supplier)}` : '/suppliers'
    case 'issues':
      // Among all issues: one that was just closed is not among the open ones
      return params.issue ? `/issues?status=all&issue=${encodeURIComponent(params.issue)}` : '/issues'
    case 'baskets':
      return params.basket ? `/baskets/${encodeURIComponent(params.basket)}` : '/baskets'
    default:
      return `/${target}`
  }
}
