// How long Kiki's answers take, and what they cost: without thinking or look-ups (how it was) and with what is in use now.
//
//   npm run chat-times            every question 3 times
//   npm run chat-times -- 5       5 times
//   npm run chat-times -- 1 high  once, with one level for everything
//
// It sends real requests with the OPENAI_API_KEY from .env.local or the shell (about 10 cents for the default run, most of it
// for the web searches), built and read by the same code as /api/chat, so it also shows whether OpenAI accepts them. Run it
// before deploying a change.
import { type Effort, askKind, effortFor, mayNeedWeb, newQuestion } from '../lib/chat-effort.ts'
import { LOOKUP_EVENT, type Source } from '../lib/chat-lookup.ts'
import { type ReplyTokens, responsesToChat } from '../lib/chat-responses.ts'
import { CHAT_TOOL_CATALOG } from '../lib/chat-tools.ts'
import { chatUpstreamBody, maxReplyChars, openAIConfig, sseDelta } from '../lib/chat.ts'

const QUESTIONS = [
  'thanks, kiki!',
  'why is the sky blue?',
  'how long should I boil an egg if I like it soft?',
  'what tab am I on?',
  'can you put on something calm and then start a 25 minute timer',
  'if I leave at 3:40 and drive 95 km at 50 km an hour with a 20 minute stop, when do I arrive?',
  "what's the weather in London right now?",
  'who won the last Formula 1 race?',
]
/** Dollars per million tokens for gpt-6-luna, and for one web search (December 2026): https://developers.openai.com/api/docs/pricing */
const PRICE = { input: 0.1, cached: 0.01, output: 0.5, search: 0.01 }

type Run = { first: number; total: number; tokens: ReplyTokens; reply: string }

const target = openAIConfig(process.env)
if (!target) {
  console.error('No OPENAI_API_KEY in .env.local or the shell (or OPENAI_BASE_URL is not https).')
  process.exit(1)
}

async function ask(question: string, effort: Effort, web: boolean): Promise<Run> {
  const prompt = `Today is ${new Date().toLocaleString('en-GB', { dateStyle: 'full', timeStyle: 'short' })}.\n\nUser: ${question}`
  const started = performance.now()
  const res = await fetch(target!.url, {
    method: 'POST',
    headers: { Authorization: `Bearer ${target!.key}`, 'content-type': 'application/json', accept: 'text/event-stream' },
    body: JSON.stringify(chatUpstreamBody(prompt, target!.model, [...CHAT_TOOL_CATALOG], { effort, web: web ? {} : undefined })),
  })
  if (!res.ok || !res.body) throw new Error(`OpenAI answered ${res.status}: ${(await res.text()).slice(0, 500)}`)
  let first = 0
  let trouble = ''
  let tokens: ReplyTokens = { prompt_tokens: 0, cached_tokens: 0, completion_tokens: 0, reasoning_tokens: 0 }
  const text = await new Response(res.body.pipeThrough(responsesToChat({
    maxText: maxReplyChars(false),
    onFirst: () => { first = performance.now() - started },
    onUsage: (t) => { tokens = t },
    onTrouble: (code) => { trouble = code },
  }))).text()
  const total = performance.now() - started
  const lines = text.split('\n')
  const calls = lines.filter((l) => l.includes('"tool_calls":')).map((l) => {
    const f = JSON.parse(l.slice(5)).choices[0].delta.tool_calls[0].function as { name: string; arguments: string }
    return `[${f.name} ${f.arguments}]`
  })
  const pages = lines.filter((l) => l.startsWith('data: {')).map((l) => JSON.parse(l.slice(5)) as { object?: string; sources?: Source[] })
    .flatMap((e) => (e.object === LOOKUP_EVENT ? e.sources ?? [] : [])).map((s) => `<${new URL(s.url).hostname}>`)
  const reply = [lines.map(sseDelta).join('').trim(), ...pages, ...calls, trouble && `(${trouble})`].filter(Boolean).join(' ')
  return { first: first || total, total, tokens, reply: reply || '(nothing)' }
}

const median = (v: number[]) => [...v].sort((a, b) => a - b)[Math.floor(v.length / 2)]
const seconds = (ms: number) => `${(ms / 1000).toFixed(1)} s`
const cost = (t: ReplyTokens) => (t.searches ?? 0) * PRICE.search
  + ((t.prompt_tokens - t.cached_tokens) * PRICE.input + t.cached_tokens * PRICE.cached + t.completion_tokens * PRICE.output) / 1e6

const times = Math.max(1, Math.min(20, Number(process.argv[2]) || 3))
const levels = { ...process.env, ...(process.argv[3] ? { CHAT_REASONING_EFFORT: process.argv[3] } : {}) }
const row = (cells: string[]) => console.log('  ' + cells.map((c, i) => c.padEnd([16, 12, 12, 10, 10, 10][i] ?? 0)).join(''))

console.log(`${target.model}, each question ${times} time${times === 1 ? '' : 's'}, median\n`)
const sums = { before: [0, 0, 0], after: [0, 0, 0] }
for (const question of QUESTIONS) {
  const web = mayNeedWeb(question)
  const kind = askKind(newQuestion(question), { tools: true, web })
  const now = effortFor(kind, levels, true)
  console.log(`${question}  (${kind})`)
  row(['', 'first word', 'all of it', 'thinking', 'searches', 'cost'])
  for (const [when, effort] of [['before', 'none'], ['after', now]] as const) {
    const runs: Run[] = []
    for (let i = 0; i < times; i++) runs.push(await ask(question, effort, web && when === 'after'))
    const first = median(runs.map((r) => r.first))
    const total = median(runs.map((r) => r.total))
    const dollars = runs.reduce((sum, r) => sum + cost(r.tokens), 0) / runs.length
    sums[when][0] += first
    sums[when][1] += total
    sums[when][2] += dollars
    row([`${when} (${effort})`, seconds(first), seconds(total), String(median(runs.map((r) => r.tokens.reasoning_tokens))),
      String(median(runs.map((r) => r.tokens.searches ?? 0))), `$${dollars.toFixed(5)}`])
    console.log(`    ${runs[runs.length - 1].reply.replace(/\s+/g, ' ').slice(0, 220)}`)
  }
  console.log()
}
for (const when of ['before', 'after'] as const) {
  const [first, total, dollars] = sums[when].map((v) => v / QUESTIONS.length)
  console.log(`${when.padEnd(8)}on average: first word ${seconds(first)}, all of it ${seconds(total)}, $${dollars.toFixed(5)} a chat`)
}
