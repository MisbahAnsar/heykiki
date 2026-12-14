// Cartesia /tts/bytes output. Raw PCM so the Mac can play chunks as they arrive
// (https://docs.cartesia.ai/build-with-cartesia/capability-guides/tts-output-audio-format).
export const SPEAK_OUTPUT_FORMAT = {
  container: 'raw',
  encoding: 'pcm_s16le',
  sample_rate: 24_000,
} as const

export const SPEAK_CONTENT_TYPE = 'audio/l16; rate=24000; channels=1'

// Builds 1.0.0 (4) and (5) play the whole reply with AVAudioPlayer(data:), which needs a WAV file.
// Only apps that send SPEAK_PCM_HEADER get raw streaming PCM; everyone else keeps the old WAV reply.
export const SPEAK_PCM_HEADER = 'x-heykiki-audio'
export const WAV_OUTPUT_FORMAT = { container: 'wav', encoding: 'pcm_s16le', sample_rate: 24_000 } as const
export const WAV_CONTENT_TYPE = 'audio/wav'

export function speakFormatFor(headers: Headers) {
  const wantsPcm = (headers.get(SPEAK_PCM_HEADER) ?? '').trim().toLowerCase() === 'pcm'
  return wantsPcm
    ? { output: SPEAK_OUTPUT_FORMAT, contentType: SPEAK_CONTENT_TYPE }
    : { output: WAV_OUTPUT_FORMAT, contentType: WAV_CONTENT_TYPE }
}

/** Cartesia id for Kiki. Unknown client-sent voice_id values are ignored. */
export const KIKI_VOICE_ID = '9626c31c-bec5-4cca-baa8-f8ba9e84c8bc'

export function speakVoiceId(requested: unknown, fallback: string): string {
  return typeof requested === 'string' && requested.trim() === KIKI_VOICE_ID ? KIKI_VOICE_ID : fallback
}

// Kiki's introduction, the one line the app speaks for someone whose licence doesn't include her voice: the "Hear Kiki"
// button (any plan, or none). Same text as KikiPersona.intro in Sources/NudgeCore/Pro.swift, after VoiceRequest.speakable.
const INTRO_REST = " I'm Kiki. I live in your notch. I'll keep an eye on your day and tell you what matters. " +
  'Hold control and space whenever you want to talk to me, and let go when you are done.'

/** "Hi there! I'm Kiki. …" or "Hi <first name>! I'm Kiki. …", exactly as the app sends it. */
export function isIntroLine(text: string): boolean {
  const t = text.replace(/\u2019/g, "'")
  if (!t.endsWith(INTRO_REST)) return false
  return /^Hi [^\n]{1,80}!$/.test(t.slice(0, -INTRO_REST.length))
}
