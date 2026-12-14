import test from 'node:test'
import assert from 'node:assert/strict'
import { REDACTED, redactSecrets } from './redact.ts'
import { ASSIST_SYSTEM_PROMPT, CHAT_SYSTEM_PROMPT } from './chat.ts'
import { CHAT_TOOL_CATALOG } from './chat-tools.ts'

// Made-up credentials in the shapes real ones have. None of them is real.
const FAKE = {
  apiKey: 'FAKEkey9f8e7d6c5b4a3',
  openai: 'sk-proj-FAKEfakeFAKEfake1234567890abcd',
  github: 'ghp_FAKEfakeFAKEfake1234567890abcdefgh',
  aws: 'AKIAFAKEFAKEFAKE1234',
  awsSecret: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYFAKEKEY',
  google: 'AIzaSyFAKE-fake1234567890abcdefghijklm',
  stripe: 'sk_live_FAKEfake1234567890abcd',
  jwt: 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJmYWtlLXVzZXIifQ.FAKEsignature1234567890abc',
  password: 'Hunter2-FAKE!',
}

test('the tester\'s repro: a selected api_key= line is redacted', () => {
  const out = redactSecrets(`api_key=${FAKE.apiKey}`)
  assert.equal(out, `api_key=${REDACTED}`)
  assert.ok(!out.includes(FAKE.apiKey))
})

test('keys, tokens, passwords, .env lines, private keys, JWTs and connection strings are removed', () => {
  const cases: [string, string][] = [
    [`STRIPE_SECRET_KEY=${FAKE.stripe}`, `STRIPE_SECRET_KEY=${REDACTED}`],
    [`export AWS_SECRET_ACCESS_KEY=${FAKE.awsSecret}`, `export AWS_SECRET_ACCESS_KEY=${REDACTED}`],
    ['DB_PASSWORD=sunshine\nPORT=3000\nNODE_ENV=production', `DB_PASSWORD=${REDACTED}\nPORT=3000\nNODE_ENV=production`],
    ['SECRET=two words # note', `SECRET=${REDACTED} # note`],
    [`# Stripe\nSTRIPE_KEY="${FAKE.stripe}"\nAPP_NAME=HeyKiki`, `# Stripe\nSTRIPE_KEY="${REDACTED}"\nAPP_NAME=HeyKiki`],
    [`{"api_key": "${FAKE.apiKey}", "model": "small"}`, `{"api_key": "${REDACTED}", "model": "small"}`],
    ['db:\n  password: sunshine\n  user: me', `db:\n  password: ${REDACTED}\n  user: me`],
    [`Your password: ${FAKE.password}`, `Your password: ${REDACTED}`],
    ['DATABASE_URL=postgres://admin:s3cr3tFAKE@db.example.com:5432/app', `DATABASE_URL=postgres://admin:${REDACTED}@db.example.com:5432/app`],
    ['mongodb+srv://user:FAKEpw99@cluster0.example.net/test', `mongodb+srv://user:${REDACTED}@cluster0.example.net/test`],
    ['Server=tcp:x.example.net;User ID=me;Password=Pa55FAKE!;Encrypt=True', `Server=tcp:x.example.net;User ID=me;Password=${REDACTED};Encrypt=True`],
    [`Authorization: Bearer ${FAKE.jwt}`, `Authorization: Bearer ${REDACTED}`],
    ['Authorization: Basic dXNlcjpwYXNz', `Authorization: Basic ${REDACTED}`],
    ['curl -H "x-api-key: abc123FAKE789" https://api.example.com', `curl -H "x-api-key: ${REDACTED}" https://api.example.com`],
    ['https://example.com/cb?state=xyz&access_token=FAKEtoken123&expires_in=3599', `https://example.com/cb?state=xyz&access_token=${REDACTED}&expires_in=3599`],
    [`token ${FAKE.jwt} here`, 'token [REDACTED JWT] here'],
    ['-----BEGIN RSA PRIVATE KEY-----\nMIIEpFAKE\n-----END RSA PRIVATE KEY-----', '[REDACTED PRIVATE KEY]'],
    ['-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaFAKE (cut off by the 4,000 character cap', '[REDACTED PRIVATE KEY]'],
    [`my key is ${FAKE.openai}`, `my key is ${REDACTED}`],
    [`${FAKE.github} ${FAKE.aws} ${FAKE.google}`, `${REDACTED} ${REDACTED} ${REDACTED}`],
    ['Cookie: session=abc123FAKE456; theme=dark', `Cookie: ${REDACTED}; theme=dark`],
    ['pin=4821', `pin=${REDACTED}`],
  ]
  for (const [input, expected] of cases) assert.equal(redactSecrets(input), expected, input)
})

test('ordinary prose and code are not changed', () => {
  const same = [
    'Password: must be at least 8 characters long',
    'Token: the smallest unit of text a model reads',
    'The secret: love.',
    'Use a password manager: 1Password or Bitwarden.',
    'The token is valid for 24 hours.',
    'Set your API key in Settings > API keys, then restart.',
    'Bearer bonds are paper. Basic understanding of algebra. Bearer authentication uses tokens.',
    'Authorization: the act of granting permission',
    'const token = await getToken()',
    'self.token = token',
    'password = getpass.getpass("Password: ")',
    'token = os.environ["GITHUB_TOKEN"]',
    'api_key = process.env.OPENAI_API_KEY',
    'max_tokens = 400',
    'count = 5; total_tokens = 1234567',
    'fetch(url, { credentials: "same-origin", method: "POST" })',
    '{ key: "Enter", ctrl: true }',
    'sort_key=created_at',
    'TOKEN_LIMIT=4000',
    'password_reset_url=https://x.example.com/reset',
    'secret: ${{ secrets.NPM_TOKEN }}',
    'git commit 3f2a9c1d7e8b4a6f0c5d2e1b9a8c7d6e5f4a3b2c fixed the bug',
    'uuid 123e4567-e89b-12d3-a456-426614174000',
    'https://docs.google.com/document/d/1aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789abcdEf/edit',
    'what does key=value mean in a query string?',
    'Today is Monday 14 December 2026 at 9:00.\n\nEarlier in this chat:\nUser: set a timer for 5 minutes\nKiki: Done.\n\nUser: I have a school assignment on the Tiananmen Square protests of 1989. What happened?',
  ]
  for (const text of same) assert.equal(redactSecrets(text), text, text)
})

test('redacting twice changes nothing more', () => {
  const text = `api_key=${FAKE.apiKey}\nAuthorization: Bearer ${FAKE.jwt}\npassword: sunshine\npostgres://u:pw1234@h/db`
  const once = redactSecrets(text)
  assert.equal(redactSecrets(once), once)
})

test('the prompts and tool definitions hold no credential', () => {
  for (const text of [CHAT_SYSTEM_PROMPT, ASSIST_SYSTEM_PROMPT, JSON.stringify(CHAT_TOOL_CATALOG)]) {
    assert.equal(redactSecrets(text), text)
    assert.doesNotMatch(text, /sk-|sk_|eyJ|api[_-]?key\s*[=:]|BEGIN .*PRIVATE KEY/i)
  }
})

test('card, Aadhaar and PAN numbers and one-time codes are removed', () => {
  const cases: [string, string][] = [
    ['card 4111 1111 1111 1111 exp 12/29', `card ${REDACTED} exp 12/29`],
    ['5555555555554444', REDACTED],
    ['378282246310005 amex', `${REDACTED} amex`],
    ['Aadhaar 2345 6789 0124', `Aadhaar ${REDACTED}`],
    ['aadhaar: 234567890124', `aadhaar: ${REDACTED}`],
    ['my PAN is AAAPL1234C', `my PAN is ${REDACTED}`],
    ['Your OTP is 482913', `Your OTP is ${REDACTED}`],
    ['verification code: 4821', `verification code: ${REDACTED}`],
    ['482913 is your login code', `${REDACTED} is your login code`],
    ['PIN 4821', `PIN ${REDACTED}`],
  ]
  for (const [input, expected] of cases) assert.equal(redactSecrets(input), expected, input)
})

test('numbers that only look like those stay: failed checksums, codes that are not secrets, dates', () => {
  const same = [
    'card 4111-1111-1111-1112',
    'order 4000500060007000',
    'timestamp 1797262059123',
    'ISBN 978-0-306-40615-7',
    'call +91 98765 43210',
    'phone 919876543210',
    'number 2345 6789 0123',
    'ABCDE1234F',
    'error code 1004',
    'status code 200',
    'zip code 94107',
    'area code 415',
    'Use code SAVE20 at checkout',
    'the code 2048 is a game',
    'Version 1.0.0 (15)',
    'Room 4021',
    '2026-12-14 10:00:00',
  ]
  for (const text of same) assert.equal(redactSecrets(text), text, text)
})
