import test from 'node:test'
import assert from 'node:assert/strict'
import {
  ACCOUNT_FEATURES,
  FREE_VOICE_MONTHLY,
  PRO_MACS,
  daysLeftInUtcMonth,
  summariseSite,
  utcMonthLabel,
  voiceCap,
  type RawAccountEvent,
} from './stats.ts'

const now = new Date('2026-12-06T12:00:00.000Z')

function ev(partial: Partial<RawAccountEvent> & Pick<RawAccountEvent, 'type' | 'created_at'>): RawAccountEvent {
  return { name: null, path: null, country: null, device: null, sid: null, ...partial }
}

test('voice cap is 5,000 on free and unlimited on pro', () => {
  assert.equal(FREE_VOICE_MONTHLY, 5_000)
  assert.equal(voiceCap('free'), 5_000)
  assert.equal(voiceCap('pro'), null)
  assert.equal(PRO_MACS, 2)
})

test('UTC month label and days remaining', () => {
  assert.equal(utcMonthLabel(now), 'December 2026')
  assert.equal(daysLeftInUtcMonth(now), 26)
  assert.equal(daysLeftInUtcMonth(new Date('2026-12-31T18:00:00.000Z')), 1)
  assert.equal(daysLeftInUtcMonth(new Date('2026-01-01T00:00:00.000Z')), 31)
})

test('summariseSite counts pageviews, sessions, pages and a 30-day series', () => {
  const rows: RawAccountEvent[] = [
    ev({ type: 'pageview', created_at: '2026-12-06T10:00:00.000Z', path: '/account', sid: 's1', country: 'IN', device: 'desktop' }),
    ev({ type: 'click', created_at: '2026-12-06T10:01:00.000Z', name: 'download:hero', path: '/', sid: 's1' }),
    ev({ type: 'pageview', created_at: '2026-12-05T09:00:00.000Z', path: '/', sid: 's2', country: 'IN', device: 'desktop' }),
    ev({ type: 'pageview', created_at: '2026-12-05T09:05:00.000Z', path: '/', sid: 's2', country: 'IN', device: 'mobile' }),
    ev({ type: 'scroll', created_at: '2026-12-05T09:06:00.000Z', path: '/', sid: 's2' }),
    ev({ type: 'leave', created_at: '2026-12-05T09:07:00.000Z', path: '/', sid: 's2' }),
    ev({ type: 'pageview', created_at: '2026-10-01T00:00:00.000Z', path: '/old', sid: 's9' }),
  ]
  const s = summariseSite(rows, now, 30)
  assert.equal(s.pageviews, 3)
  assert.equal(s.sessions, 2)
  assert.equal(s.daysActive, 2)
  assert.equal(s.lastVisit, '2026-12-06T10:00:00.000Z')
  assert.deepEqual(s.pages, [{ path: '/', views: 2 }, { path: '/account', views: 1 }])
  assert.equal(s.countries[0]?.label, 'IN')
  assert.equal(s.countries[0]?.count, 3)
  assert.equal(s.series.length, 30)
  assert.equal(s.series[s.series.length - 1]?.day, '2026-12-06')
  assert.equal(s.series[s.series.length - 1]?.views, 1)
  assert.equal(s.series[s.series.length - 2]?.views, 2)
  assert.ok(s.recent.every((r) => r.type !== 'scroll' && r.type !== 'leave'))
  assert.equal(s.recent[0]?.type, 'pageview')
})

test('empty event list still returns a 30-day zero series', () => {
  const s = summariseSite([], now, 30)
  assert.equal(s.pageviews, 0)
  assert.equal(s.sessions, 0)
  assert.equal(s.daysActive, 0)
  assert.equal(s.lastVisit, null)
  assert.equal(s.series.length, 30)
  assert.ok(s.series.every((d) => d.views === 0))
})

test('account feature list covers free island and locked pro tools', () => {
  assert.ok(ACCOUNT_FEATURES.some((f) => f.free && f.id === 'island'))
  assert.ok(ACCOUNT_FEATURES.some((f) => f.voice && !f.free && f.id === 'voice'))
  assert.ok(ACCOUNT_FEATURES.some((f) => !f.free && f.id === 'talk'))
  assert.ok(ACCOUNT_FEATURES.some((f) => !f.free && f.id === 'rules'))
})
