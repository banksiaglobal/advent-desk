// Notifications of the browser, for an alert that is raised while the tab of the desk
// is in the background. The permission is asked for only when Sam presses the button
// on the Alerts screen: browsers refuse a request that no click started.

export const canNotify = () => typeof window !== 'undefined' && 'Notification' in window

export const notifyPermission = (): NotificationPermission | 'unsupported' =>
  canNotify() ? Notification.permission : 'unsupported'

export async function askToNotify() {
  if (!canNotify()) return 'unsupported' as const
  return Notification.requestPermission()
}

/** Shows one notification if the tab is hidden and Sam allowed them. A click brings the tab back */
export function notifyIfAway(title: string, body: string, open: () => void) {
  if (!canNotify() || Notification.permission !== 'granted' || document.visibilityState !== 'hidden') return
  const note = new Notification(title, { body, tag: title, icon: `${import.meta.env.BASE_URL}favicon.svg` })
  note.onclick = () => {
    window.focus()
    open()
    note.close()
  }
}
