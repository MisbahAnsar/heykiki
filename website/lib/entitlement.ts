// Who may use the voice server. Today every request is allowed (trial + dev). The Dodo licence check
// plugs in here later: verify the licence key the app sends in `x-heykiki-license` and return false if invalid.
export function isEntitled(req: Request): boolean {
  void req
  return true
}
