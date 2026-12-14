// Credentials removed from everything the app sends before it reaches the model provider or a log line: API keys,
// tokens, passwords, .env-style assignments, private keys, JWTs and credentials inside connection strings, plus card,
// Aadhaar and PAN numbers and one-time codes.
// The Mac app runs a similar redactor on some of its prompts; this one runs on the server for every request, so a
// selected .env line or a pasted key never leaves our server, whatever the app version.

export const REDACTED = '[REDACTED]'

type Rule = [RegExp, string | ((...m: string[]) => string)]

/** Tokens whose format alone says what they are. */
const TOKEN_RULES: Rule[] = [
  [/-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----[\s\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----|$)/g, '[REDACTED PRIVATE KEY]'],
  // Authorization headers: anything after a scheme, or a bare token ("Authorization: the act of..." stays).
  [/\b((?:Proxy-)?Authorization["']?[ \t]*[:=][ \t]*["']?)((?:Bearer|Basic|Digest|Token|Bot)[ \t]+)?([^\s"',;]+)/gi,
    (all, head, scheme, cred) => (scheme || looksLikeToken(cred) ? `${head}${scheme ?? ''}${REDACTED}` : all)],
  [/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/g, '[REDACTED JWT]'],
  [/\bsk-(?:proj-|ant-|svcacct-|admin-|free-|or-v1-)?[A-Za-z0-9_-]{16,}/g, REDACTED],
  [/\b(?:sk|rk|pk)_(?:live|test|prod|car)_[A-Za-z0-9_-]{10,}/g, REDACTED],
  [/\bwhsec_[A-Za-z0-9+/=_-]{16,}/g, REDACTED],
  [/\bgh[pousr]_[A-Za-z0-9]{20,}/g, REDACTED],
  [/\bgithub_pat_[A-Za-z0-9_]{20,}/g, REDACTED],
  [/\bglpat-[A-Za-z0-9_-]{20,}/g, REDACTED],
  [/\bxox[abposer]-[A-Za-z0-9-]{10,}/g, REDACTED],
  [/\bhooks\.slack\.com\/services\/[A-Za-z0-9/]+/g, `hooks.slack.com/services/${REDACTED}`],
  [/\b(?:AKIA|ASIA|AGPA|AIDA|AROA|ANPA|ANVA|AIPA)[0-9A-Z]{16}\b/g, REDACTED],
  [/\bAIza[0-9A-Za-z_-]{30,}/g, REDACTED],
  [/\bya29\.[0-9A-Za-z_-]{20,}/g, REDACTED],
  [/\bnpm_[A-Za-z0-9]{30,}/g, REDACTED],
  [/\bpypi-[A-Za-z0-9_-]{40,}/g, REDACTED],
  [/\bhf_[A-Za-z0-9]{30,}/g, REDACTED],
  [/\bsb_secret_[A-Za-z0-9_-]{16,}/g, REDACTED],
  [/\bdodo_(?:live|test)_[A-Za-z0-9_-]{10,}/g, REDACTED],
  [/\bSG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}/g, REDACTED],
  [/\bshp(?:at|ca|pa|ss)_[a-fA-F0-9]{32}\b/g, REDACTED],
  [/\bdop_v1_[a-f0-9]{64}\b/g, REDACTED],
  [/\b\d{8,10}:AA[A-Za-z0-9_-]{33}\b/g, REDACTED],
  // user:password@ in a connection string or URL (postgres://, mongodb+srv://, redis://:pw@, https://u:p@).
  [/\b([a-z][a-z0-9+.-]*:\/\/[^\s:/@]*:)[^\s@/]+@/gi, `$1${REDACTED}@`],
  // A bearer token anywhere else. It has a digit in it (or is long and mixed-case), so "Bearer bonds" stays.
  [/\b(Bearer)(\s+)([A-Za-z0-9._~+/-]{12,}=*)/g, (all, scheme, space, token) => (looksLikeToken(token) ? `${scheme}${space}${REDACTED}` : all)],
]

/** Luhn check, so only real-looking card numbers are removed (not order numbers or timestamps). */
function luhn(digits: string): boolean {
  let sum = 0
  for (let i = 0; i < digits.length; i++) {
    let d = Number(digits[digits.length - 1 - i])
    if (i % 2 === 1) { d *= 2; if (d > 9) d -= 9 }
    sum += d
  }
  return sum % 10 === 0
}

const VERHOEFF_D = [
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 2, 3, 4, 0, 6, 7, 8, 9, 5], [2, 3, 4, 0, 1, 7, 8, 9, 5, 6], [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
  [4, 0, 1, 2, 3, 9, 5, 6, 7, 8], [5, 9, 8, 7, 6, 0, 4, 3, 2, 1], [6, 5, 9, 8, 7, 1, 0, 4, 3, 2], [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
  [8, 7, 6, 5, 9, 3, 2, 1, 0, 4], [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
]
const VERHOEFF_P = [
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 5, 7, 6, 2, 8, 3, 0, 9, 4], [5, 8, 0, 3, 7, 9, 6, 1, 4, 2], [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
  [9, 4, 5, 3, 1, 2, 6, 8, 7, 0], [4, 2, 8, 6, 5, 7, 3, 9, 0, 1], [2, 7, 9, 3, 8, 0, 6, 4, 1, 5], [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
]

/** Verhoeff check (Aadhaar's last digit). */
function verhoeff(digits: string): boolean {
  let c = 0
  for (let i = 0; i < digits.length; i++) c = VERHOEFF_D[c][VERHOEFF_P[i % 8][Number(digits[digits.length - 1 - i])]]
  return c === 0
}

const digitsOf = (s: string) => s.replace(/\D/g, '')

/** Card numbers, Aadhaar and PAN numbers, and one-time codes. */
const PERSONAL_RULES: Rule[] = [
  // 13 to 19 digits with an issuer's first digit (2-6, or 81/82 RuPay), spaces or dashes allowed, Luhn-valid.
  [/\b(?:[2-6]|8[12])\d(?:[ -]?\d){11,17}\b/g, (all) => {
    const d = digitsOf(all)
    return d.length >= 13 && d.length <= 19 && luhn(d) ? REDACTED : all
  }],
  // Aadhaar: 12 digits starting 2-9 with a Verhoeff check digit, written 4-4-4, or run together after the word Aadhaar.
  [/\b[2-9]\d{3}([ -])\d{4}\1\d{4}\b/g, (all) => (verhoeff(digitsOf(all)) ? REDACTED : all)],
  [/(\b(?:aadhaa?r|uidai|uid)\b[^\d\n]{0,20})([2-9]\d{11})\b/gi, (all, head, num) => (verhoeff(num) ? `${head}${REDACTED}` : all)],
  // PAN: five letters (the fourth says who holds it), four digits, a letter.
  [/\b[A-Z]{3}[ABCFGHJLPT][A-Z]\d{4}[A-Z]\b/g, REDACTED],
  // One-time codes and PINs: "OTP is 482913", "verification code: 4821", "PIN 4821", "482913 is your code".
  [/(\b(?:OTP|PIN|passcode|one[- ]time (?:password|passcode|code)|(?:verification|security|login|sign[- ]?in|auth(?:entication)?|confirmation|2FA|access|one[- ]time|your) code)(?:[ \t]*(?:is|was|:|=|-)?[ \t]*))(\d{4,8})\b/gi, `$1${REDACTED}`],
  [/\b\d{4,8}(?=[ \t]+is[ \t]+your[ \t]+(?:[A-Za-z-]+[ \t]+){0,2}(?:OTP|code|passcode|password|PIN)\b)/gi, REDACTED],
]

function looksLikeToken(v: string): boolean {
  if (/\d/.test(v) && /[A-Za-z]/.test(v)) return true
  return v.length >= 24 && /[a-z]/.test(v) && /[A-Z]/.test(v)
}

/** Names whose value is a credential whatever it looks like. */
const STRONG_NAME = /(api[_-]?key|apikey|secret|token|passw(?:or)?d|passwd|passphrase|pwd|credential|creds|private[_-]?key|privatekey|access[_-]?key|accesskey|auth[_-]?key|signing[_-]?key|encryption[_-]?key|master[_-]?key|session[_-]?key)/i
/** Name parts that are only a credential when the value looks like one (`sort_key=name` and `key: Enter` stay). */
const WEAK_PARTS = new Set(['key', 'pass', 'pw', 'auth', 'authorization', 'cookie', 'session', 'sessionid', 'sid', 'sig', 'signature', 'dsn', 'pin', 'otp', 'salt', 'jwt', 'bearer', 'license', 'licence'])
/** Counters and settings that merely mention tokens (`max_tokens = 400`). */
const NOT_SECRET_NAME = /(?:^|[_.-])(?:max|num|total|count|limit|type|length|size|ttl|expiry|expires|endpoint|url|uri|path|file|name|id|header|prefix|format|usage|budget)(?:$|[_.-])|tokenizer|tokens?_?(?:count|limit|used|budget|usage|per)/i

function nameParts(name: string): string[] {
  return name.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toLowerCase().split(/[^a-z0-9]+/).filter(Boolean)
}

function secretName(name: string): 'strong' | 'weak' | null {
  if (STRONG_NAME.test(name)) return NOT_SECRET_NAME.test(name) ? null : 'strong'
  return nameParts(name).some((p) => WEAK_PARTS.has(p)) ? 'weak' : null
}

const PLACEHOLDER = /^(?:null|none|nil|undefined|true|false|yes|no|on|off|required|optional|string|\*+|x{3,}|\.{2,}|<[^>]*>|\$\{?[A-Za-z_]\w*\}?|%[A-Za-z_]\w*%|\{\{[^}]*\}\}|\[REDACTED[^\]]*\]|(?:process\.env|os\.environ|os\.getenv|ENV|env|import\.meta\.env|System\.getenv|Deno\.env)\b.*)$/i
const AUTH_SCHEME = /^(?:bearer|basic|digest|token)$/i

function looksSecret(value: string): boolean {
  if (value.length < 6) return false
  const digit = /\d/.test(value), letter = /[A-Za-z]/.test(value), lower = /[a-z]/.test(value), upper = /[A-Z]/.test(value)
  if (digit && letter) return true
  if (/[^A-Za-z0-9\s]/.test(value) && letter && value.length >= 8 && !/^[a-z]+(?:[._-][a-z]+)*[.!?]?$/i.test(value)) return true
  return value.length >= 16 && lower && upper
}

const NAME_SEP = /(["']?)([A-Za-z_][A-Za-z0-9_.-]{0,80})\1([ \t]*(?::=|=>|=|:)[ \t]*)/g
const QUOTED_VALUE = /^(?:"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`[^`\n]*`)/
const BARE_VALUE = /^[^\s,;&#"'`(){}[\]<>]+/
/** What may follow a bare value in a config line, a query string or a connection string (not more code). */
const VALUE_END = /^[ \t]*(?:$|[\r\n&;,#"'`)}\]<>|])/
const IDENTIFIER = /^[A-Za-z_][A-Za-z_.]*$/

function isSecretValue(kind: 'strong' | 'weak', name: string, sep: string, value: string, quoted: boolean, after: string, lineHead: string): boolean {
  if (!value.trim() || PLACEHOLDER.test(value.trim()) || AUTH_SCHEME.test(value)) return false
  if (/credentials$/i.test(name) && /^(?:same-origin|include|omit)$/.test(value)) return false
  if (/^\d+$/.test(value)) return /^\d{4,8}$/.test(value) && /pin|otp|pass|pwd|code/i.test(name)
  if (kind === 'weak') return looksSecret(value)
  if (quoted) return true
  // Code that reads a value (`token = getToken()`, `password = os.environ["PW"]`) is not a credential.
  if (/^[([.]/.test(after)) return false
  if (sep.trim() === ':') {
    // "Token: the smallest unit" and "The secret: love." are prose; "password: hunter2" and a YAML line are not.
    if (looksSecret(value)) return true
    return !after.split('\n')[0].trim() && /^[ \t]*(?:-[ \t]*)?["']?$/.test(lineHead)
  }
  // KEY=value with nothing around the `=` is an .env line or a query string: always a credential.
  if (!/\s/.test(sep)) return true
  // `token = await fetchToken()` and `self.token = token` are code; `password = hunter2` in a config file is not.
  if (!VALUE_END.test(after)) return false
  return !IDENTIFIER.test(value) || looksSecret(value)
}

function redactAssignments(text: string): string {
  let out = ''
  let copied = 0
  NAME_SEP.lastIndex = 0
  for (let m = NAME_SEP.exec(text); m; m = NAME_SEP.exec(text)) {
    const [head, , name, sep] = m
    const start = m.index + head.length
    const kind = secretName(name)
    const rest = text.slice(start)
    const q = QUOTED_VALUE.exec(rest)
    const b = q ? null : BARE_VALUE.exec(rest)
    let raw = q?.[0] ?? b?.[0] ?? ''
    if (!kind || !raw) continue
    const lineHead = text.slice(text.lastIndexOf('\n', m.index) + 1, m.index)
    // An unquoted .env value runs to the end of its line (minus a trailing comment).
    if (b && !/\s/.test(sep) && sep.trim() === '=' && /^[ \t]*(?:export[ \t]+)?$/.test(lineHead)) {
      raw = rest.split(/\r?\n/)[0].replace(/[ \t]+#.*$/, '').replace(/[ \t]+$/, '')
    }
    const quoted = Boolean(q)
    const value = quoted ? raw.slice(1, -1) : raw
    const after = rest.slice(raw.length)
    if (!isSecretValue(kind, name, sep, value, quoted, after, lineHead)) continue
    out += text.slice(copied, start) + (quoted ? `${raw[0]}${REDACTED}${raw[raw.length - 1]}` : REDACTED)
    copied = start + raw.length
    NAME_SEP.lastIndex = copied
  }
  return out + text.slice(copied)
}

/** Text with every credential or personal number it recognises replaced by [REDACTED]. Ordinary prose and code come back unchanged. */
export function redactSecrets(text: string): string {
  if (!text) return text
  let out = text
  for (const [re, to] of TOKEN_RULES) out = out.replace(re, to as never)
  out = redactAssignments(out)
  for (const [re, to] of PERSONAL_RULES) out = out.replace(re, to as never)
  return out
}
