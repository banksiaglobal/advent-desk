// Google Maps in the browser. The key is not in this code: the server hands it to the
// screen in `map.browserKey` of GET /shipments/map (FRONTEND_GOOGLE_MAPS_API_KEY of
// the server), restricted to the Maps JavaScript API and the addresses of the site.

const CALLBACK = '__adventDeskMapsReady'

let loading: Promise<void> | null = null
let authFailed = false
const authListeners = new Set<() => void>()

declare global {
  interface Window {
    [CALLBACK]?: () => void
    gm_authFailure?: () => void
  }
}

/** Loads the Maps JavaScript API once for the page */
export function loadGoogleMaps(key: string): Promise<void> {
  if (window.google?.maps?.Map) return Promise.resolve()
  if (loading) return loading
  loading = new Promise<void>((resolve, reject) => {
    window[CALLBACK] = () => {
      Promise.all([google.maps.importLibrary('maps'), google.maps.importLibrary('geometry')])
        .then(() => resolve())
        .catch(reject)
    }
    // Google calls this when the key is refused (wrong key, wrong site, API not on)
    window.gm_authFailure = () => {
      authFailed = true
      authListeners.forEach((listener) => listener())
    }
    const script = document.createElement('script')
    script.src = `https://maps.googleapis.com/maps/api/js?key=${encodeURIComponent(key)}&v=weekly&loading=async&callback=${CALLBACK}`
    script.async = true
    script.onerror = () => {
      loading = null
      script.remove()
      reject(new Error('Google Maps did not load.'))
    }
    document.head.appendChild(script)
  })
  return loading
}

/** Calls back when Google refuses the key; true at once when it already has */
export function onMapsAuthFailure(listener: () => void): () => void {
  if (authFailed) listener()
  authListeners.add(listener)
  return () => authListeners.delete(listener)
}

/** The night of the desk: dark ground and water, roads and borders barely there */
export const NIGHT_STYLE: google.maps.MapTypeStyle[] = [
  { elementType: 'geometry', stylers: [{ color: '#151c42' }] },
  { elementType: 'labels.text.fill', stylers: [{ color: '#8a90bd' }] },
  { elementType: 'labels.text.stroke', stylers: [{ color: '#0e1430' }] },
  { featureType: 'administrative', elementType: 'geometry.stroke', stylers: [{ color: '#3d3f8a' }] },
  { featureType: 'administrative.country', elementType: 'geometry.stroke', stylers: [{ color: '#5a5c9e' }] },
  { featureType: 'administrative.land_parcel', stylers: [{ visibility: 'off' }] },
  { featureType: 'administrative.neighborhood', stylers: [{ visibility: 'off' }] },
  { featureType: 'landscape.natural', elementType: 'geometry', stylers: [{ color: '#172049' }] },
  { featureType: 'poi', stylers: [{ visibility: 'off' }] },
  { featureType: 'road', elementType: 'geometry', stylers: [{ color: '#232c60' }] },
  { featureType: 'road', elementType: 'labels', stylers: [{ visibility: 'off' }] },
  { featureType: 'road.highway', elementType: 'geometry', stylers: [{ color: '#2c3570' }] },
  { featureType: 'transit', stylers: [{ visibility: 'off' }] },
  { featureType: 'water', elementType: 'geometry', stylers: [{ color: '#0a0f26' }] },
  { featureType: 'water', elementType: 'labels.text.fill', stylers: [{ color: '#3d3f8a' }] },
]
