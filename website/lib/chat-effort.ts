// How long the model thinks before it answers.
//
// One setting, three levels, "quick,normal,hard":
//   quick   chit-chat and a plain yes or no
//   normal  every other question
//   hard    several steps in one request, or one that needs a tool (a command, or a question about the user's own Mac)
//
// A question she can look up herself (chat-lookup.ts) is a normal one: it is one step, and the searching takes time already.
//
// More thinking means a later first word. Published figures for gpt-6-luna (Artificial Analysis, December 2026): about
// 2 s on low, 5 s on medium, 7 to 19 s on high. `npm run chat-times` measures it with your own key, and every request
// logs `effort` with its `first_word` and `usage` times.

/** The one place to tweak it: none, low, medium or high, three times, or one word for every request ("none" is how it was
 *  before). An environment variable of the same name wins, so it can be changed without a deploy of new code. */
export const CHAT_REASONING_EFFORT = 'none,none,low'

// The model also takes xhigh and max, but they think for half a minute and more, longer than the app waits.
const LEVELS = ['none', 'low', 'medium', 'high'] as const
export type Effort = (typeof LEVELS)[number]
export type AskKind = 'quick' | 'normal' | 'hard'

function parse(raw: string): Record<AskKind, Effort> | null {
  const words = raw.toLowerCase().split(',').map((w) => w.trim())
  const [quick, normal, hard] = words.length === 1 ? [words[0], words[0], words[0]] : words
  const known = (w: string | undefined): w is Effort => (LEVELS as readonly string[]).includes(w ?? '')
  return words.length !== 2 && words.length <= 3 && known(quick) && known(normal) && known(hard) ? { quick, normal, hard } : null
}

/** The levels in use. Anything that isn't a level leaves the default in place. */
export function reasoningEfforts(env: Record<string, string | undefined> = {}): Record<AskKind, Effort> {
  return parse(env.CHAT_REASONING_EFFORT ?? '') ?? parse(CHAT_REASONING_EFFORT)!
}

/**
 * The level for one request. `patient` is false for apps that stop waiting for the first word after 8 seconds (1.0.0 (16)
 * and older): they never get the hard level, which would often come too late for them.
 */
export function effortFor(kind: AskKind, env: Record<string, string | undefined>, patient: boolean): Effort {
  const levels = reasoningEfforts(env)
  return kind === 'hard' && !patient ? levels.normal : levels[kind]
}

/** The new question in the app's prompt, which starts with the date and the last few turns. */
export function newQuestion(prompt: string): string {
  const at = prompt.lastIndexOf('\nUser: ')
  return (at < 0 ? prompt : prompt.slice(at + 7)).trim()
}

const whole = (parts: string[]) => new RegExp(`^(?:${parts.join('|')})$`)

/** Said in passing. The Mac app keeps most of this for Apple's on-device model (ChatRouting.swift), where there is one. */
const QUICK = whole([
  "(hi|hello|hey|yo|hiya|howdy)( there)?",
  "(good )?(morning|afternoon|evening|night)( to you)?",
  "(it'?s )?(nice|good|great) to (see|meet) you",
  "how are you( doing)?( today| tonight)?", "how('s| is) it going", "how are things", "what'?s up", "how('s| is| was) your day( going)?",
  "(are )?you (there|awake)", "can you hear me", "(this is )?(just )?(a )?test(ing)?( one two( three)?)?",
  "(thanks|thank you|thankyou|thx|ty|cheers)( so much| very much| a lot| a bunch)?( for (that|the help|your help|helping))?",
  "(i )?appreciate (it|that)",
  "(that'?s |that is |that was |you'?re |you are )?(so |really |very )?(great|awesome|amazing|perfect|nice|cool|brilliant|lovely|sweet|cute|funny|fine|good|right|correct|the best)( job| work| one)?",
  "well done", "i (love|like) (you|it|that)", "(lol|haha+|hehe+|wow|oh|hm+|huh|oops|sorry)",
  "(bye|goodbye|good bye|see you|see ya|talk (to you )?later|night night)( later| tomorrow| soon)?",
  "(can you |could you |please )?(tell me|say|got|do you know) (a |another )?(funny |quick |short )?joke",
  // Plain answers to her.
  "(yes|yeah|yep|yup|sure|ok|okay|alright|all right|right|exactly|absolutely|of course|definitely|go ahead|go for it|do it|do that|please do|sounds good|got it|i see|makes sense)",
  "(no|nope|nah)( thanks| thank you)?", "(not now|not really|not yet|never ?mind|no worries|no problem|you'?re welcome|leave it|forget it|nothing|nothing else|that'?s (all|it)|i'?m (good|done|fine|okay|ok))",
])

/** More than one thing to work out or to do. */
const SEVERAL_STEPS = new RegExp([
  String.raw`\b(and|,) ?then\b`, String.raw`\bafter (that|you)\b`, String.raw`\bstep[ -]by[ -]step\b`, String.raw`\bonce (you|that|it)('s|'re)?\b`,
  String.raw`\b(compare|versus|vs)\b`, String.raw`\bdifferences? between\b`, String.raw`\bpros and cons\b`, String.raw`\btrade-?offs?\b`,
  String.raw`\b(which|what)( one)?('s| is| are) (better|best|cheaper|cheapest|faster|fastest)\b`,
  String.raw`\b(calculate|work out|figure out|solve|prove|debug|plan (a|an|my|our|the|out|for)|itinerary|schedule for)\b`,
  String.raw`\b(write|make|create|fix|build|give)\b.*\b(script|function|program|code|regex|query|algorithm|formula)\b`,
  String.raw`\?.*\?`,
].join('|'))

/** A request to do something, however politely it starts. */
const COMMAND = new RegExp(
  String.raw`^((hey|ok|okay|so|and|now|please|just|also|well|um|uh|kiki|can you|could you|would you|will you|can we|let'?s|i (want|need|would like|'d like) you to|i'd like you to|go ahead and|try to|help me( to)?) )*`
  + String.raw`(open|launch|start|run|begin|go to|go back|take me to|bring up|pull up|show|play|put on|queue|pause|resume|continue|stop|skip|next|previous|mute|unmute|turn|set|raise|lower|increase|decrease|crank`
  + String.raw`|search|google|look up|look for|find|save|note|jot|write down|keep|remember|remind|add|schedule|book|log|close|quit|switch|change|send|call|text|email|message|watch|listen|download|delete|recommend|suggest)\b`)

/** The commands that ask for an answer, not for something to be done. */
const SEEKS = /^((hey|ok|okay|so|and|now|please|just|also|well|um|uh|kiki|can you|could you|would you|will you|i (want|need|would like|'d like) you to|i'd like you to|go ahead and|try to|help me( to)?) )*(search|google|look up|look for|find( out)?|show me|check|tell me)\b/

/** Other ways to ask for something only a tool can do. */
const WANTS = new RegExp([
  String.raw`\bi('d| would)? ?(want|need|wanna|like|feel like|am trying|'m trying)( to)? (hear|hearing|listen|watch|learn|read|study|open|some music|a (song|timer|reminder|break))`,
  String.raw`\b(make|take|leave|set|add) (me )?(a|an|another) (quick )?(note|reminder|timer|alarm)\b`,
  String.raw`\bdon'?t (let me forget|forget)\b`, String.raw`\b(any|some|good) (recommendations?|suggestions?)\b`,
].join('|'))

/** Live information: a search is the only way to it, hers (chat-lookup.ts) or one in the browser. */
const LIVE = /\b(weather|forecasts?|news|headlines?|(stock|share|petrol|gas|gold|silver|bitcoin|house) prices?|exchange rates?|traffic|scores?|who won|election results?)\b/

/** About what is on the user's own Mac. */
const ABOUT_MAC = new RegExp([
  String.raw`\b(my|this|that|the|which|what|current|open|active|other|all|these|those) (current |open |active |browser |chrome |safari |other )?(tabs?|pages?|web ?sites?|sites?|windows?|screen|apps?|browser|mac|macbook|laptop|volume|battery|clipboard|calendar)\b`,
  String.raw`\b(song|track|music|artist|video|movie|episode|podcast) ((is|was) )?(this|that|playing|on)\b`, String.raw`\b(this|that|the current) (song|track|video|movie|episode|podcast)\b`,
  String.raw`\b(am|was|were) (i|we) (just )?(on|in|at|doing|looking at|watching|reading|listening to|working on|playing|browsing)\b`,
  String.raw`\b(on|in) (my|the) (screen|mac|browser|notch)\b`, String.raw`\b(now|currently) playing\b`, String.raw`\bwhat('s| is) (open|playing|running|on screen)\b`,
].join('|'))

const LONG = 300

function read(question: string) {
  const q = question.toLowerCase().replace(/[‘’]/g, "'").replace(/\s+/g, ' ').trim()
  const parts = q.split(/[,.!?;:()"–—]+|\s-\s/).map((p) => p.replace(/(^| )(hey )?kiki(?= |$)/g, ' ').replace(/ please$/, '').replace(/\s+/g, ' ').trim()).filter(Boolean)
  // Every part between punctuation has to be chit-chat: "thanks, and what is DNS?" is not.
  return { q, parts, plain: q.replace(/^[^a-z0-9]+/, ''), chitChat: parts.every((p) => QUICK.test(p)) }
}

/**
 * What kind of request this is. `tools`: the app can act on this one (nothing selected, no picture). `web`: she can look
 * things up for it, so live information doesn't take a tool on the Mac.
 */
export function askKind(question: string, opts: { tools: boolean; web?: boolean }): AskKind {
  const { q, parts, plain, chitChat } = read(question)
  if (chitChat) return 'quick'
  if (q.length > LONG || SEVERAL_STEPS.test(q) || (q.match(/\d+([.,:]\d+)*/g)?.length ?? 0) >= 3) return 'hard'
  const command = (p: string) => COMMAND.test(p) && !(opts.web && SEEKS.test(p))
  return opts.tools && (parts.some(command) || command(plain) || WANTS.test(q) || ABOUT_MAC.test(q) || (!opts.web && LIVE.test(q))) ? 'hard' : 'normal'
}

/** Whether the web could have the answer: live facts, not chit-chat, not what is on their own Mac, and not a fact the model already knows. */
export function mayNeedWeb(question: string): boolean {
  const { q, chitChat } = read(question)
  if (chitChat || ABOUT_MAC.test(q)) return false
  return LIVE.test(q) || /\b(today|tonight|right now|currently|latest|this week|yesterday|open now|open on|opening hours)\b/.test(q)
}
