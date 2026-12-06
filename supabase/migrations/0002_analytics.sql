-- HeyKiki website analytics (heykiki.lol only; the macOS app collects nothing and never writes here).
-- Run this once in Supabase: Dashboard > SQL Editor > New query > paste > Run. Safe to run twice.
-- Needs 0001_profiles.sql first (the dashboard shows e-mail addresses from public.profiles).
--
-- How it is locked down
--   * Row Level Security is ON for both tables and there are NO policies: the public API keys (anon / authenticated)
--     can neither insert nor read anything here.
--   * Rows are written only by the website's server route (/api/collect) with the secret key (the "service_role"),
--     which bypasses RLS. That route validates and sanitises every event first.
--   * Rows are read only through the analytics_* functions below, which only the service_role may execute. The website
--     calls them from the owner-only dashboard, after checking on the server that the signed-in e-mail is on the
--     ANALYTICS_ADMIN_EMAILS allowlist. So "nobody but the owner can read" is enforced by: no direct access + server gate.
--
-- What is NOT stored: IP addresses, user-agent strings, cookies, query strings, form text, page text, full referrer URLs.
-- Retention: events older than 180 days are deleted by analytics_purge() (the website calls it about every 6 hours; you
-- can also run `select public.analytics_purge(90);` by hand, or schedule it with pg_cron, see the end of this file).

-- ---------------------------------------------------------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.analytics_events (
  id            bigint generated always as identity primary key,
  created_at    timestamptz not null default now(),
  -- random per-tab-session id made in the visitor's browser (sessionStorage, rotates after 30 min idle)
  sid           text not null check (sid ~ '^[a-z0-9]{16,40}$'),
  -- anonymous per-day visitor id: sha256(random daily salt + ip + user agent), cut to 16 hex chars; the salt is deleted after ~2 days
  vid           text check (vid is null or vid ~ '^[0-9a-f]{16}$'),
  -- only set when the person is signed in; deleting the account deletes these rows too
  user_id       uuid references auth.users (id) on delete cascade,
  type          text not null check (type in ('pageview','click','section','scroll','leave','signin_start','signin_complete','signout','error')),
  name          text check (char_length(name) <= 80),      -- click: "download:hero"; section: "pricing"; error: "error"
  path          text check (char_length(path) <= 200),     -- "/pricing" style path, never a query string
  value         integer,                                   -- scroll: 25/50/75/100; leave: seconds the page was visible
  detail        text check (char_length(detail) <= 200),   -- click: host of an outside link; error: scrubbed message
  referrer      text check (char_length(referrer) <= 100), -- referrer HOST only (google.com)
  utm_source    text check (char_length(utm_source) <= 60),
  utm_medium    text check (char_length(utm_medium) <= 60),
  utm_campaign  text check (char_length(utm_campaign) <= 60),
  device        text check (device in ('desktop','mobile','tablet')),
  browser       text check (char_length(browser) <= 30),
  os            text check (char_length(os) <= 30),
  country       text check (country ~ '^[A-Z]{2}$')
);

create index if not exists analytics_events_created_idx on public.analytics_events (created_at);
create index if not exists analytics_events_type_created_idx on public.analytics_events (type, created_at);
create index if not exists analytics_events_sid_idx on public.analytics_events (sid, created_at);
create index if not exists analytics_events_user_idx on public.analytics_events (user_id, id) where user_id is not null;

-- one random salt per UTC day for the visitor hash; old ones are deleted so yesterday's ids can't be recomputed
create table if not exists public.analytics_salts (
  day   date primary key,
  salt  text not null
);

alter table public.analytics_events enable row level security;
alter table public.analytics_salts  enable row level security;
-- (deliberately no policies)
revoke all on public.analytics_events from public, anon, authenticated;
revoke all on public.analytics_salts  from public, anon, authenticated;
revoke all on sequence public.analytics_events_id_seq from public, anon, authenticated;
grant all on public.analytics_events to service_role;
grant all on public.analytics_salts  to service_role;
grant usage, select on sequence public.analytics_events_id_seq to service_role;
grant select on public.profiles to service_role;   -- the dashboard shows e-mail addresses (Supabase already grants this by default; explicit is safe)

-- ---------------------------------------------------------------------------------------------------------------------
-- functions (all: SECURITY INVOKER, fixed search_path, executable by service_role only)
-- ---------------------------------------------------------------------------------------------------------------------

-- The salt for one UTC day (created on first use).
create or replace function public.analytics_salt(p_day date)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
declare s text;
begin
  insert into public.analytics_salts (day, salt)
  values (p_day, replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
  on conflict (day) do nothing;
  select salt into s from public.analytics_salts where day = p_day;
  return s;
end;
$$;

-- Delete old events and old salts. Returns how many rows went.
create or replace function public.analytics_purge(p_keep_days integer default 180)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare ev bigint; sa bigint;
begin
  delete from public.analytics_events where created_at < now() - make_interval(days => greatest(p_keep_days, 1));
  get diagnostics ev = row_count;
  delete from public.analytics_salts where day < (now() at time zone 'utc')::date - 2;
  get diagnostics sa = row_count;
  return jsonb_build_object('events', ev, 'salts', sa);
end;
$$;

-- Everything the dashboard's main view needs, in one round trip. p_tz is an IANA zone ("Asia/Kolkata"), p_bucket 'hour'|'day'.
create or replace function public.analytics_overview(p_from timestamptz, p_to timestamptz, p_tz text, p_bucket text)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with ev as materialized (
    select * from public.analytics_events where created_at >= p_from and created_at < p_to
  ),
  pv as (select * from ev where type = 'pageview'),
  first_pv as (select distinct on (sid) * from pv order by sid, created_at, id),
  tot as (
    select
      (select count(distinct vid) from pv)                                                              as visitors,
      (select count(distinct sid) from pv)                                                              as sessions,
      (select count(*) from pv)                                                                         as pageviews,
      (select count(distinct user_id) from ev where user_id is not null)                                as signed_in_users,
      (select count(*) from ev where type = 'click' and name like 'download:%')                         as downloads,
      (select count(distinct sid) from ev where type = 'click' and name like 'download:%')              as download_sessions,
      (select count(*) from ev where type = 'click' and name like 'checkout:%')                         as checkouts,
      (select count(distinct sid) from ev where type = 'click' and name like 'checkout:%')              as checkout_sessions,
      (select count(*) from ev where type = 'signin_complete')                                          as signins,
      (select count(distinct sid) from ev where type = 'signin_complete')                               as signin_sessions,
      (select count(*) from ev where type = 'error')                                                    as errors,
      (select round(avg(value))::int from ev where type = 'leave')                                      as avg_seconds
  ),
  series as (
    select
      to_char(g.t, 'YYYY-MM-DD"T"HH24:MI')                                                              as t,
      count(*) filter (where e.type = 'pageview')                                                       as pageviews,
      count(distinct e.vid) filter (where e.type = 'pageview')                                          as visitors,
      count(distinct e.sid) filter (where e.type = 'pageview')                                          as sessions,
      count(*) filter (where e.type = 'click' and e.name like 'download:%')                             as downloads,
      count(*) filter (where e.type = 'click' and e.name like 'checkout:%')                             as checkouts,
      count(*) filter (where e.type = 'signin_complete')                                                as signins
    from generate_series(
           date_trunc(p_bucket, p_from at time zone p_tz),
           date_trunc(p_bucket, (p_to - interval '1 microsecond') at time zone p_tz),
           case when p_bucket = 'hour' then interval '1 hour' else interval '1 day' end
         ) as g(t)
    left join ev e on date_trunc(p_bucket, e.created_at at time zone p_tz) = g.t
    group by g.t
  ),
  pages as (
    select path,
           count(*) filter (where type = 'pageview')                          as views,
           count(distinct sid) filter (where type = 'pageview')               as sessions,
           round(avg(value) filter (where type = 'leave'))::int               as avg_seconds
    from ev
    where type in ('pageview', 'leave') and path is not null
    group by path
    having count(*) filter (where type = 'pageview') > 0
    order by views desc, path
    limit 15
  ),
  src as (
    select coalesce(utm_source, referrer, '(direct)') as label, count(*) as count
    from first_pv group by 1 order by count desc, label limit 10
  ),
  camp as (
    select coalesce(utm_source, '') as source, coalesce(utm_medium, '') as medium, coalesce(utm_campaign, '') as campaign, count(*) as sessions
    from first_pv
    where utm_source is not null or utm_medium is not null or utm_campaign is not null
    group by 1, 2, 3 order by sessions desc, source, medium, campaign limit 10
  ),
  ctry as (select coalesce(country, 'unknown') as label, count(*) as count from first_pv group by 1 order by count desc, label limit 12),
  dev  as (select coalesce(device,  'unknown') as label, count(*) as count from first_pv group by 1 order by count desc, label limit 5),
  brw  as (select coalesce(browser, 'unknown') as label, count(*) as count from first_pv group by 1 order by count desc, label limit 8),
  sys  as (select coalesce(os,      'unknown') as label, count(*) as count from first_pv group by 1 order by count desc, label limit 8),
  clk  as (
    select case when type = 'click' then name else type end as name, count(*) as clicks, count(distinct sid) as sessions
    from ev
    where type in ('click', 'signin_start', 'signin_complete', 'signout')
    group by 1 order by clicks desc, name limit 80
  ),
  scr  as (select value::text as label, count(*) as count from ev where type = 'scroll' group by value order by value),
  err  as (
    select coalesce(name, 'error') as name, coalesce(detail, '') as detail, coalesce(path, '') as path, count(*) as count, max(created_at) as last_seen
    from ev where type = 'error'
    group by 1, 2, 3 order by count desc, last_seen desc limit 10
  )
  select jsonb_build_object(
    'totals',    (select to_jsonb(tot) from tot),
    'series',    (select coalesce(jsonb_agg(to_jsonb(s) order by s.t), '[]'::jsonb) from series s),
    'pages',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.views desc, x.path), '[]'::jsonb) from pages x),
    'sources',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.count desc, x.label), '[]'::jsonb) from src x),
    'campaigns', (select coalesce(jsonb_agg(to_jsonb(x) order by x.sessions desc, x.source, x.medium, x.campaign), '[]'::jsonb) from camp x),
    'countries', (select coalesce(jsonb_agg(to_jsonb(x) order by x.count desc, x.label), '[]'::jsonb) from ctry x),
    'devices',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.count desc, x.label), '[]'::jsonb) from dev x),
    'browsers',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.count desc, x.label), '[]'::jsonb) from brw x),
    'systems',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.count desc, x.label), '[]'::jsonb) from sys x),
    'clicks',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.clicks desc, x.name), '[]'::jsonb) from clk x),
    'scroll',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.label::int), '[]'::jsonb) from scr x),
    'errors',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.count desc, x.last_seen desc), '[]'::jsonb) from err x),
    'funnel',    jsonb_build_array(
      jsonb_build_object('key', 'visit',    'label', 'visited the site',       'sessions', (select count(distinct sid) from pv)),
      jsonb_build_object('key', 'pricing',  'label', 'saw the pricing section', 'sessions', (select count(distinct sid) from ev where type = 'section' and name = 'pricing')),
      jsonb_build_object('key', 'download', 'label', 'clicked download',       'sessions', (select count(distinct sid) from ev where type = 'click' and name like 'download:%')),
      jsonb_build_object('key', 'checkout', 'label', 'clicked get pro',        'sessions', (select count(distinct sid) from ev where type = 'click' and name like 'checkout:%')),
      jsonb_build_object('key', 'signin',   'label', 'signed in',              'sessions', (select count(distinct sid) from ev where type = 'signin_complete'))
    )
  );
$$;

-- Recent activity feed (newest first, keyset pagination on id). Returns up to p_limit + 1 rows so the caller can tell if there is more.
create or replace function public.analytics_activity(p_from timestamptz, p_to timestamptz, p_before bigint, p_limit integer)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]'::jsonb)
  from (
    select e.id, e.created_at, e.type, e.name, e.path, e.value, e.detail, e.sid, e.user_id, p.email, e.country, e.device
    from public.analytics_events e
    left join public.profiles p on p.id = e.user_id
    where e.created_at >= p_from and e.created_at < p_to
      and e.type not in ('scroll', 'leave')
      and (p_before is null or e.id < p_before)
    order by e.id desc
    limit least(greatest(p_limit, 1), 100) + 1
  ) x;
$$;

-- Signed-in users that have events, newest activity first. p_q matches e-mail or name (substring) or the exact user id.
create or replace function public.analytics_users(p_q text, p_offset integer, p_limit integer)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with u as (
    select user_id, min(created_at) as first_seen, max(created_at) as last_seen, count(*) as events, count(distinct sid) as sessions
    from public.analytics_events
    where user_id is not null
    group by user_id
  ),
  j as (
    select u.user_id, p.email, p.full_name as name, p.plan, u.first_seen, u.last_seen, u.events, u.sessions
    from u
    left join public.profiles p on p.id = u.user_id
    where coalesce(p_q, '') = ''
       or p.email ilike '%' || replace(replace(replace(p_q, '\', '\\'), '%', '\%'), '_', '\_') || '%'
       or p.full_name ilike '%' || replace(replace(replace(p_q, '\', '\\'), '%', '\%'), '_', '\_') || '%'
       or u.user_id::text = lower(p_q)
  )
  select jsonb_build_object(
    'total', (select count(*) from j),
    'rows',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.last_seen desc, x.user_id), '[]'::jsonb)
              from (select * from j order by last_seen desc, user_id offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x)
  );
$$;

-- One user's timeline: their own events plus the anonymous events of the same browser sessions BEFORE they signed in.
-- Events of the same session that belong to a different signed-in user are not included.
create or replace function public.analytics_timeline(p_user uuid, p_before bigint, p_limit integer)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'user', case when p_before is null then (
      select to_jsonb(h) from (
        select e.user_id, p.email, p.full_name as name, p.plan, min(e.created_at) as first_seen, max(e.created_at) as last_seen,
               count(*) as events, count(distinct e.sid) as sessions
        from public.analytics_events e
        left join public.profiles p on p.id = e.user_id
        where e.user_id = p_user
        group by e.user_id, p.email, p.full_name, p.plan
      ) h
    ) else null end,
    'rows', (
      select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]'::jsonb)
      from (
        select e.id, e.created_at, e.type, e.name, e.path, e.value, e.detail, e.sid, e.user_id, p.email, e.country, e.device,
               (e.user_id is not null) as signed_in
        from public.analytics_events e
        left join public.profiles p on p.id = e.user_id
        where (e.user_id = p_user
               or (e.user_id is null and e.sid in (select sid from public.analytics_events where user_id = p_user)))
          and e.type not in ('scroll', 'leave')
          and (p_before is null or e.id < p_before)
        order by e.id desc
        limit least(greatest(p_limit, 1), 200) + 1
      ) x
    )
  );
$$;

-- Only the service_role (the website server) may call these. (Functions are executable by PUBLIC by default, so revoke.)
revoke all on function public.analytics_salt(date)                                          from public, anon, authenticated;
revoke all on function public.analytics_purge(integer)                                      from public, anon, authenticated;
revoke all on function public.analytics_overview(timestamptz, timestamptz, text, text)      from public, anon, authenticated;
revoke all on function public.analytics_activity(timestamptz, timestamptz, bigint, integer) from public, anon, authenticated;
revoke all on function public.analytics_users(text, integer, integer)                       from public, anon, authenticated;
revoke all on function public.analytics_timeline(uuid, bigint, integer)                     from public, anon, authenticated;
grant execute on function public.analytics_salt(date)                                          to service_role;
grant execute on function public.analytics_purge(integer)                                      to service_role;
grant execute on function public.analytics_overview(timestamptz, timestamptz, text, text)      to service_role;
grant execute on function public.analytics_activity(timestamptz, timestamptz, bigint, integer) to service_role;
grant execute on function public.analytics_users(text, integer, integer)                       to service_role;
grant execute on function public.analytics_timeline(uuid, bigint, integer)                     to service_role;

-- Optional: purge automatically every night instead of relying on the website (Dashboard > Database > Extensions > enable pg_cron):
--   select cron.schedule('analytics-purge', '17 3 * * *', $$select public.analytics_purge(180)$$);
--
-- To remove the feature completely:
--   drop function if exists public.analytics_salt(date), public.analytics_purge(integer),
--     public.analytics_overview(timestamptz, timestamptz, text, text), public.analytics_activity(timestamptz, timestamptz, bigint, integer),
--     public.analytics_users(text, integer, integer), public.analytics_timeline(uuid, bigint, integer);
--   drop table if exists public.analytics_events, public.analytics_salts;
