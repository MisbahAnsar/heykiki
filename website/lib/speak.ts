// Cartesia /tts/bytes output. Raw PCM so the Mac can play chunks as they arrive
// (https://docs.cartesia.ai/build-with-cartesia/capability-guides/tts-output-audio-format).
export const SPEAK_OUTPUT_FORMAT = {
  container: 'raw',
  encoding: 'pcm_s16le',
  sample_rate: 24_000,
} as const

export const SPEAK_CONTENT_TYPE = 'audio/l16; rate=24000; channels=1'
