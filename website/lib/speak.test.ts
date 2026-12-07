import test from 'node:test'
import assert from 'node:assert/strict'
import { SPEAK_CONTENT_TYPE, SPEAK_OUTPUT_FORMAT } from './speak.ts'

test('speak output is raw 24 kHz 16-bit PCM, not a WAV container', () => {
  assert.equal(SPEAK_OUTPUT_FORMAT.container, 'raw')
  assert.equal(SPEAK_OUTPUT_FORMAT.encoding, 'pcm_s16le')
  assert.equal(SPEAK_OUTPUT_FORMAT.sample_rate, 24_000)
  assert.equal(SPEAK_CONTENT_TYPE.includes('24000'), true)
  assert.equal(SPEAK_CONTENT_TYPE.toLowerCase().includes('wav'), false)
})
