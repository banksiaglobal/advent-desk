// Where a coupon or a to-do of the API leads. `target` is the Screen enum of the
// contract, `params` says what to preselect there.

import type { Screen, Todo } from '../api/types'

export function screenPath(target: Screen, params: Todo['params'] = {}): string {
  switch (target) {
    case 'today':
      return '/'
    case 'lots':
      return params.item ? `/lots?item=${encodeURIComponent(params.item)}` : '/lots'
    case 'suppliers':
      return params.supplier ? `/suppliers/${encodeURIComponent(params.supplier)}` : '/suppliers'
    case 'baskets':
      return params.basket ? `/baskets/${encodeURIComponent(params.basket)}` : '/baskets'
    default:
      return `/${target}`
  }
}
