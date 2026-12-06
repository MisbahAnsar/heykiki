export type ThanksOutcome = 'success' | 'pending' | 'failure'

const FAILURE = new Set(['failed', 'cancelled', 'canceled', 'expired'])
const SUCCESS = new Set(['succeeded', 'active', 'trialing', ''])

/** How /thanks should present a Dodo checkout redirect status. */
export function thanksOutcome(status: string): ThanksOutcome {
  const value = status.trim().toLowerCase()
  if (FAILURE.has(value)) return 'failure'
  if (value === 'pending') return 'pending'
  if (SUCCESS.has(value)) return 'success'
  // Unknown statuses are not treated as failure.
  return 'pending'
}

export function isTrialCheckout(status: string) {
  const value = status.trim().toLowerCase()
  return value === 'trialing' || thanksOutcome(value) === 'success'
}
