# HeyKiki: two ideas parked for later

## 3. Internet / web search

**Status (16 December 2026):** built, with OpenAI's own web search behind our server and a daily cap per licence. See "Looking
things up" in `TECHNICAL.md`. What follows is the original note.

**What it is:** "Hey Kiki, who won the match last night?" or "what's the weather in Pune?" answered with current facts.

**Why it's not in yet:** the on-device model knows nothing recent, and HeyKiki's promise is that your voice and files stay on your Mac. A search sends the *question* to a server.

**Options**
1. **Search API behind our own server** (Brave Search, Tavily, Exa, or Serper). Our `/api/search` takes the question, fetches top results, returns 3 short snippets; the on-device model summarises them. Cost is roughly $3–8 per 1,000 searches, so limit it (e.g. 30 a month on Pro). Only the query text leaves the Mac, never audio, files or clipboard.
2. **Direct, keyless sources for narrow topics:** weather (Open-Meteo, free), currency, time zones, Wikipedia summaries (free, no key). Zero cost and no account. Good first step.
3. **Let a bigger remote model search** (user-supplied key, already supported as an optional provider). Most capable, but the user pays and the text goes to that provider.

**Recommendation:** ship option 2 first (weather, Wikipedia "who/what is", currency), then option 1 as a Pro-only, capped feature with a clear "this question will be sent to search" line in the notch.

**Risks:** pages can contain prompt-injection text (only pass snippets, never let results trigger actions), cost abuse (per-licence limits on the server), and privacy wording on the website.

## 5. Customisable notch

**What it is:** the user shapes their own notch: which widgets show, their order, colours, and small custom widgets ("show my steps", "show unread count").

**Tiers, easiest to hardest**
1. **Voice layout changes (small, safe):** "put music first", "hide the battery", "make the notch quieter". Maps to existing preferences. A few days of work.
2. **Widget specs from a description:** "show a widget with my next meeting and the time left". The model outputs a small JSON spec (title, source, format, refresh) that the app renders with fixed building blocks. Like Kiki Rules: data, never code. About 1–2 weeks.
3. **Shortcuts-driven widgets:** a widget that runs a user's Shortcut on a timer and displays its text output. Powerful, since Shortcuts reaches almost anything, but needs rate limits and a clear permission.
4. **Themes and skins:** colours, shapes, a ghost wardrobe. Cheap, popular, and a possible paid pack.

**Recommendation:** tiers 1 and 4 first (cheap, visible, shareable), then 2.

**Risks:** the notch is tiny, so too many widgets feel cluttered (cap at 3 visible); never run model-written code (specs only); keep a one-click "reset layout".
