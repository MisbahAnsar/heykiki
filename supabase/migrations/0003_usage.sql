-- HeyKiki usage limits: how much of today's and this month's allowance each licence has used.
-- Run this once in Supabase: Dashboard > SQL Editor > New query > paste > Run. Safe to run twice.
--
-- What is stored: a SHA-256 hash of the licence key (never the key), a counter name such as "vision:d:2026-12-13",
-- a number and when the row can be deleted. Nothing about what was asked, said or seen.
--
-- Row Level Security is ON with no policies, and only the service_role (the website server, with the secret key)
-- may run the functions, so the public API keys can neither read nor change anything here.

create table if not exists public.usage_counters (
  subject    text not null check (char_length(subject) <= 80),
  counter    text not null check (char_length(counter) <= 60),
  used       bigint not null default 0 check (used >= 0),
  expires_at timestamptz not null,
  primary key (subject, counter)
);
create index if not exists usage_counters_expires_idx on public.usage_counters (expires_at);

alter table public.usage_counters enable row level security;
revoke all on public.usage_counters from anon, authenticated;

-- p_counters: [{"key": "...", "amount": 1, "limit": 60, "expires_at": "..."}]
-- Adds every amount, or none of them when one would pass its limit. The rows are locked while it decides,
-- so two requests at the same moment cannot both take the last one.
create or replace function public.usage_consume(p_subject text, p_counters jsonb)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  item jsonb;
  current bigint;
  used jsonb := '[]'::jsonb;
  full_index int := -1;
  i int := 0;
begin
  for item in select * from jsonb_array_elements(p_counters) loop
    insert into public.usage_counters (subject, counter, used, expires_at)
    values (p_subject, item ->> 'key', 0, (item ->> 'expires_at')::timestamptz)
    on conflict (subject, counter) do nothing;

    select c.used into current from public.usage_counters c
    where c.subject = p_subject and c.counter = item ->> 'key'
    for update;

    used := used || to_jsonb(current);
    if full_index < 0 and current + (item ->> 'amount')::bigint > (item ->> 'limit')::bigint then
      full_index := i;
    end if;
    i := i + 1;
  end loop;

  if full_index >= 0 then
    return jsonb_build_object('ok', false, 'index', full_index, 'used', used);
  end if;

  used := '[]'::jsonb;
  for item in select * from jsonb_array_elements(p_counters) loop
    update public.usage_counters c set used = c.used + (item ->> 'amount')::bigint
    where c.subject = p_subject and c.counter = item ->> 'key'
    returning c.used into current;
    used := used || to_jsonb(current);
  end loop;

  -- Now and then, drop rows nobody needs any more (old days, months and minutes).
  if random() < 0.01 then
    delete from public.usage_counters where expires_at < now();
  end if;

  return jsonb_build_object('ok', true, 'used', used);
end;
$$;

create or replace function public.usage_refund(p_subject text, p_counters jsonb)
returns void
language plpgsql
security definer set search_path = ''
as $$
declare
  item jsonb;
begin
  for item in select * from jsonb_array_elements(p_counters) loop
    update public.usage_counters c set used = greatest(0, c.used - (item ->> 'amount')::bigint)
    where c.subject = p_subject and c.counter = item ->> 'key';
  end loop;
end;
$$;

-- The numbers for p_keys, in the same order (0 for a counter that does not exist yet).
create or replace function public.usage_read(p_subject text, p_keys text[])
returns jsonb
language sql
security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(coalesce(c.used, 0) order by k.ord), '[]'::jsonb)
  from unnest(p_keys) with ordinality as k(name, ord)
  left join public.usage_counters c on c.subject = p_subject and c.counter = k.name and c.expires_at > now();
$$;

revoke execute on function public.usage_consume(text, jsonb) from public, anon, authenticated;
revoke execute on function public.usage_refund(text, jsonb) from public, anon, authenticated;
revoke execute on function public.usage_read(text, text[]) from public, anon, authenticated;
grant execute on function public.usage_consume(text, jsonb) to service_role;
grant execute on function public.usage_refund(text, jsonb) to service_role;
grant execute on function public.usage_read(text, text[]) to service_role;
