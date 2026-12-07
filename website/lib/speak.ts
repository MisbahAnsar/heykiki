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
