import { useState, type FormEvent } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { signIn } from '../api/client'
import { Logo } from './Logo'
import './SignIn.css'

/** Shown instead of the screens until the API accepts the Advent Desk account */
export function SignIn() {
  const client = useQueryClient()
  const [user, setUser] = useState('sam')
  const [password, setPassword] = useState('')
  const [state, setState] = useState<'idle' | 'busy' | 'wrong' | 'error'>('idle')

  async function submit(e: FormEvent) {
    e.preventDefault()
    setState('busy')
    const result = await signIn(user.trim(), password)
    if (result === 'ok') {
      // Every answer so far was a 401: ask again, now with the account
      await client.resetQueries()
    } else {
      setState(result)
    }
  }

  return (
    <main className="signin">
      <form className="signin__card paper" onSubmit={submit}>
        <span className="signin__logo"><Logo size={72} /></span>
        <h1>Advent Desk</h1>
        <p className="signin__lead">Good morning, Sam. Sign in to see the warehouse.</p>

        <label className="signin__field">
          <span>User</span>
          <input value={user} onChange={(e) => setUser(e.target.value)} autoComplete="username" required />
        </label>
        <label className="signin__field">
          <span>Password</span>
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            autoComplete="current-password"
            autoFocus
            required
          />
        </label>

        {state === 'wrong' && <p className="signin__error" role="alert">That user and password did not work.</p>}
        {state === 'error' && <p className="signin__error" role="alert">The server did not answer. Is the stack up?</p>}

        <button type="submit" className="btn btn-primary signin__go" disabled={state === 'busy'}>
          {state === 'busy' ? 'Signing in…' : 'Sign in'}
        </button>
        <p className="signin__hint">The demo account is in the README.</p>
      </form>
    </main>
  )
}
