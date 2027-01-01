import test from 'node:test'
import assert from 'node:assert/strict'
import { CHAT_REASONING_EFFORT, askKind, effortFor, mayNeedWeb, newQuestion, reasoningEfforts } from './chat-effort.ts'

const kind = (q: string, tools = true) => askKind(q, { tools })

test('one setting holds the levels: medium by default, low for chit-chat, high for several steps and tools', () => {
  assert.equal(CHAT_REASONING_EFFORT, 'none,none,low')
  assert.deepEqual(reasoningEfforts({}), { quick: 'none', normal: 'none', hard: 'low' })
  assert.deepEqual(reasoningEfforts({ CHAT_REASONING_EFFORT: ' None, low ,MEDIUM ' }), { quick: 'none', normal: 'low', hard: 'medium' })
  assert.deepEqual(reasoningEfforts({ CHAT_REASONING_EFFORT: 'none' }), { quick: 'none', normal: 'none', hard: 'none' })
  for (const junk of ['', 'meduim', 'low,medium', 'low,medium,max', 'low,medium,high,high', ',,']) {
    assert.deepEqual(reasoningEfforts({ CHAT_REASONING_EFFORT: junk }), reasoningEfforts({}), junk)
  }
})

test('an app that stops waiting after 8 seconds never gets the hard level', () => {
  assert.equal(effortFor('hard', {}, true), 'low')
  assert.equal(effortFor('hard', {}, false), 'none')
  assert.equal(effortFor('normal', {}, false), 'none')
  assert.equal(effortFor('quick', {}, false), 'none')
})

test('only the new question counts, not the turns before it', () => {
  const prompt = 'Today is Wednesday.\n\nEarlier in this chat:\nUser: open Safari and then play jazz\nKiki: Done.\n\nUser: thanks!'
  assert.equal(newQuestion(prompt), 'thanks!')
  assert.equal(kind(newQuestion(prompt)), 'quick')
  assert.equal(newQuestion('What is DNS?'), 'What is DNS?')
})

test('chit-chat and a plain yes or no are quick', () => {
  for (const q of ['Hi', 'Hey Kiki!', 'hello there', 'Good morning, Kiki.', 'how are you?', "What’s up?", 'Thanks!', 'thank you so much', 'ok, thanks',
    'Good night', 'yes', 'Yeah, go ahead.', 'no', 'no thanks', 'no, thanks', 'never mind', "that's all", 'sure', 'Cool!', 'tell me a joke', 'lol',
    'yes please', "you're the best", 'nice to meet you', 'okay', 'got it', 'bye']) assert.equal(kind(q), 'quick', q)
})

test('a question on its own is normal', () => {
  for (const q of ['What is a monad?', 'who wrote Dune?', 'why is the sky blue', 'What happened at Tiananmen Square in 1989?', 'how do I boil an egg',
    'thanks, and what is DNS?', 'is a tomato a fruit', 'how tall is mount everest', "what's the capital of Peru", 'what does idempotent mean',
    'is it okay to eat eggs every day', 'no way, is that true?', 'I am sad', 'who are you']) assert.equal(kind(q), 'normal', q)
})

test('several steps are hard, with or without tools', () => {
  for (const q of ['open Notes and then play some jazz', 'compare rust and go', "what's the difference between TCP and UDP", 'pros and cons of renting',
    'plan a weekend in Lisbon', 'walk me through setting up git step by step', 'What is DNS? And how does caching work?',
    'if I leave at 3:40 and drive 95 km at 50 km an hour when do I arrive', 'write a python script that renames my files', 'which is better, tea or coffee',
    `summarise this: ${'a long story '.repeat(30)}`]) {
    assert.equal(kind(q), 'hard', q)
    assert.equal(kind(q, false), 'hard', q)
  }
})

test('what needs a tool is hard, and only when there are tools', () => {
  for (const q of ['open the figma site', 'Hey Kiki, can you put on something for studying?', 'please save this as a note', 'could you look up flights to Rome', 'remind me to call mom',
    'what tab am I on', 'what tab is my screen on rn', "what's on my screen", 'what am i looking at', 'what was i watching', 'which app is open', 'what song is this',
    "what's the weather today", 'I want to learn piano', "don't let me forget the milk", 'set a 5 minute timer for tea', 'I need a reminder for 5', 'find courses on YouTube in Brave']) {
    assert.equal(kind(q), 'hard', q)
    assert.equal(kind(q, false), 'normal', q)
  }
})

test('a question she can look up herself is a normal one, unless there is more to it', () => {
  const web = (q: string) => askKind(q, { tools: true, web: true })
  for (const q of ["what's the weather today", 'look up the weather in Paris', 'could you look up flights to Rome', 'search for weather today', 'find out who won last night',
    'any news about the election?', "what's the score", 'show me the news']) assert.equal(web(q), 'normal', q)
  for (const q of ["what's the weather and then start a 25 minute timer", 'compare the weather in Rome and Oslo', 'open the weather app', 'what tab am I on', 'find my notes about the news, then open Safari',
  ]) assert.equal(web(q), 'hard', q)
  assert.equal(web('thanks!'), 'quick')
})

test('the web is for live facts, not for chit-chat, known facts, or what is on their own Mac', () => {
  for (const q of ["what's the weather", 'who won the match last night', 'is the museum open on Sunday', "what's the latest iPhone", 'search for weather today',
    "what's the news today"]) assert.equal(mayNeedWeb(q), true, q)
  for (const q of ['hi', 'thanks!', 'yes', 'why is the sky blue', 'what tab am I on', 'what am I looking at', "what's on my screen", 'what song is this', 'which app is open', 'what was i watching',
    "what's the news on the website I have open"]) assert.equal(mayNeedWeb(q), false, q)
})
