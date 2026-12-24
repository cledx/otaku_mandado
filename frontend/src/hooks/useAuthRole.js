import { useEffect, useState } from 'react'
import { fetchNavContext, getAuthToken } from '../api'

/**
 * Role of the signed-in user for pages that gate admin UI:
 * 'loading' | 'guest' | 'client' | 'admin'. Without a token it starts (and
 * stays) 'guest' and never calls the API.
 */
export default function useAuthRole() {
  const [authState, setAuthState] = useState(() => (getAuthToken() ? 'loading' : 'guest'))

  useEffect(() => {
    if (!getAuthToken()) return undefined

    let cancelled = false
    fetchNavContext()
      .then((ctx) => {
        if (!cancelled) setAuthState(ctx.role === 'admin' ? 'admin' : 'client')
      })
      .catch(() => {
        if (!cancelled) setAuthState('guest')
      })
    return () => {
      cancelled = true
    }
  }, [])

  return authState
}
