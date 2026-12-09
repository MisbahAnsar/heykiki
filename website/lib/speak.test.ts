import test from 'node:test'
import assert from 'node:assert/strict'
import { KIKI_VOICE_ID, SPEAK_CONTENT_TYPE, SPEAK_OUTPUT_FORMAT, SPEAK_PCM_HEADER, speakFormatFor, speakVoiceId } from './speak.ts'

test('speak output is raw 24 kHz 16-bit PCM, not a WAV container', () => {
  assert.equal(SPEAK_OUTPUT_FORMAT.container, 'raw')
  assert.equal(SPEAK_OUTPUT_FORMAT.encoding, 'pcm_s16le')
  assert.equal(SPEAK_OUTPUT_FORMAT.sample_rate, 24_000)
  assert.equal(SPEAK_CONTENT_TYPE.includes('24000'), true)
  assert.equal(SPEAK_CONTENT_TYPE.toLowerCase().includes('wav'), false)
})

test('older apps (no header) keep getting WAV; new apps that ask get raw PCM', () => {
  const old = speakFormatFor(new Headers())
  assert.equal(old.output.container, 'wav')
  assert.equal(old.contentType, 'audio/wav')
  const fresh = speakFormatFor(new Headers({ [SPEAK_PCM_HEADER]: 'pcm' }))
  assert.equal(fresh.output.container, 'raw')
  assert.equal(fresh.contentType, SPEAK_CONTENT_TYPE)
  assert.equal(speakFormatFor(new Headers({ [SPEAK_PCM_HEADER]: 'nope' })).output.container, 'wav')
})

test('only the known Kiki voice_id is accepted; unknown ids keep the server default', () => {
  assert.equal(speakVoiceId(KIKI_VOICE_ID, 'env-default'), KIKI_VOICE_ID)
  assert.equal(speakVoiceId(` ${KIKI_VOICE_ID} `, 'env-default'), KIKI_VOICE_ID)
  assert.equal(speakVoiceId('some-other-voice', 'env-default'), 'env-default')
  assert.equal(speakVoiceId(undefined, 'env-default'), 'env-default')
})
