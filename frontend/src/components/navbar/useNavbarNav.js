import { useCallback, useEffect, useMemo, useState } from 'react'
import { fetchNavContext, getAuthToken } from '../../api'
import { buildNavbarLinks } from './navLinks'

const REFRESH_MS = 60_000
const CHANGE_PASSWORD_HASH = '#change-password'

export default function useNavbarNav(signedIn) {
  const [role, setRole] = useState(null)
  const [visibility, setVisibility] = useState({})

  const refresh = useCallback(async () => {
    if (!getAuthToken()) {
      setRole(null)
      setVisibility({})
      return
    }

    try {
      const data = await fetchNavContext()
      // Accounts on the admin-issued default password must change it first;
      // the API refuses everything else until they do.
      if (data.must_change_password && window.location.hash !== CHANGE_PASSWORD_HASH) {
        window.location.hash = CHANGE_PASSWORD_HASH
      }
      setRole(data.role === 'admin' ? 'admin' : 'client')
      setVisibility({
        current_sale: Boolean(data.current_sale),
        upcoming_sale: Boolean(data.upcoming_sale),
      })
    } catch {
      setRole(null)
      setVisibility({})
    }
  }, [])

  // When signed out, links come out empty below (they require signedIn), so
  // stale role/visibility state is never shown and needs no reset here.
  useEffect(() => {
    if (!signedIn) return undefined

    // eslint-disable-next-line react-hooks/set-state-in-effect -- refresh sets state from the nav_context response
    void refresh()
    const id = window.setInterval(() => void refresh(), REFRESH_MS)
    return () => window.clearInterval(id)
  }, [signedIn, refresh])

  const links = useMemo(() => {
    if (!signedIn || !role) return []
    return buildNavbarLinks(role, visibility)
  }, [signedIn, role, visibility])

  const applyUser = useCallback((user) => {
    if (user?.role === 'admin' || user?.role === 'client') {
      setRole(user.role)
    }
    void refresh()
  }, [refresh])

  return { links, applyUser, refresh }
}
