/** SHA-256 of the one licence used to test HeyKiki. The key itself is not stored here. */
export const OWNER_LICENSE_HASH = 'ab1626c12fe0202f47176feb45ce442c2d1142a6ee11d4cc71e1bc009041322a'
/** The licence email that gets unlimited voice and AI. Other customers keep the normal caps. */
export const OWNER_LICENSE_EMAIL = 'zainabansariii444@gmail.com'

export function isUnlimitedLicense(keyHash: string | undefined, email?: string | null): boolean {
  if (keyHash && keyHash === OWNER_LICENSE_HASH) return true
  return Boolean(email && email.trim().toLowerCase() === OWNER_LICENSE_EMAIL)
}
