-- Lekha backend, from nothing. Paste into the Supabase SQL editor and run.
--
-- Safe to re-run: tables use `if not exists` and every policy is dropped
-- before it is recreated. The editor runs the whole file as one transaction,
-- so either all of it lands or none of it does.
--
-- This replaces the SQL scattered through docs/setup-auth.md, docs/setup-sharing.md and
-- app_errors.sql. Two things are stricter here than they were there:
--
--   * A share row must belong to the same owner as the space and person it
--     points at. Before, only `owner_id` was checked, so any signed-in user who
--     learned a space's id could attach their own rows to somebody else's group.
--   * Guests' PIN hashes are unreadable by the app. The old column-level revoke
--     did nothing, because a table-level grant still covered the column.

-- ------------------------------------------------------------ account snapshot

create table if not exists public.user_backups (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  snapshot   jsonb not null,
  updated_at timestamptz not null default now()
);

-- -------------------------------------------------------- detected transactions

-- Keyed by user as well as id: screenshot ids are built from the date, amount
-- and shop, so two people can produce the same one, and a clash on a global key
-- made the whole batch fail.
create table if not exists public.detected_transactions (
  id                text not null,
  user_id           uuid not null references auth.users(id) on delete cascade,
  amount            numeric not null,
  occurred_at       timestamptz not null,
  raw_body          text not null,
  merchant          text,
  status            text not null default 'pending',  -- pending|added|dismissed
  linked_expense_id text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  primary key (user_id, id)
);

-- What [amount] is in. Added later, so it is its own statement.
alter table public.detected_transactions
  add column if not exists currency text not null default 'INR';

create index if not exists detected_transactions_user_status_idx
  on public.detected_transactions (user_id, status, occurred_at desc);

-- ----------------------------------------------------------------- bank emails

-- One code per person. Whoever holds it can add "Detected" cards to that
-- account and nothing else, so it is long, random, and made here: the app may
-- ask for a row but not choose the code. Deleting the row replaces it.
create table if not exists public.email_codes (
  user_id          uuid primary key references auth.users(id) on delete cascade,
  code             text not null unique
                     default replace(gen_random_uuid()::text, '-', ''),
  paused           boolean not null default false,
  last_received_at timestamptz,
  created_at       timestamptz not null default now()
);

-- ---------------------------------------------------------------- shared pages

-- One shared ledger. One-to-one is a space with a single participant and no
-- title; a group is the same thing with a title and several.
create table if not exists public.shared_spaces (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null references auth.users(id) on delete cascade,
  title       text,
  owner_name  text not null,
  created_at  timestamptz not null default now(),
  archived_at timestamptz,
  unique (id, owner_id)
);
-- What the owner keeps their books in, so a guest sees the right symbol.
alter table public.shared_spaces
  add column if not exists currency text not null default 'INR';

-- A guest's identity, one per person per owner, so one PIN works everywhere.
create table if not exists public.shared_people (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null references auth.users(id) on delete cascade,
  name         text not null,
  name_key     text not null,
  pin_hash     text,
  pin_salt     text,
  -- Bumping this signs the person out everywhere.
  pin_version  int not null default 1,
  pin_set_at   timestamptz,
  failed_count int not null default 0,
  locked_until timestamptz,
  pin_reset_requested_at timestamptz,
  created_at   timestamptz not null default now(),
  unique (owner_id, name_key),
  unique (id, owner_id)
);

-- Membership plus the share link. The two-column foreign keys are what stop a
-- row being attached to a space or person that belongs to somebody else.
create table if not exists public.shared_participants (
  token        text primary key,
  owner_id     uuid not null references auth.users(id) on delete cascade,
  space_id     uuid not null,
  person_id    uuid not null,
  -- The owner's net with this person, positive when the owner is owed. Written
  -- by the app; the server never works it out.
  owner_net    numeric not null default 0,
  revoked_at   timestamptz,
  last_seen_at timestamptz,
  created_at   timestamptz not null default now(),
  unique (space_id, person_id),
  foreign key (space_id, owner_id)
    references public.shared_spaces (id, owner_id) on delete cascade,
  foreign key (person_id, owner_id)
    references public.shared_people (id, owner_id) on delete cascade
);

create table if not exists public.shared_entries (
  id                uuid primary key default gen_random_uuid(),
  owner_id          uuid not null references auth.users(id) on delete cascade,
  space_id          uuid not null,
  author_person_id  uuid,
  kind              text not null default 'expense',
  total             numeric not null,
  payer_name        text not null,
  shares            jsonb not null default '{}'::jsonb,
  note              text,
  occurred_on       date not null default current_date,
  status            text not null default 'pending',
  linked_expense_id text,
  created_at        timestamptz not null default now(),
  decided_at        timestamptz,
  foreign key (space_id, owner_id)
    references public.shared_spaces (id, owner_id) on delete cascade,
  foreign key (author_person_id, owner_id)
    references public.shared_people (id, owner_id)
    on delete set null (author_person_id)
);

create index if not exists shared_entries_owner_status_idx
  on public.shared_entries (owner_id, status, created_at desc);
create index if not exists shared_entries_space_idx
  on public.shared_entries (space_id);
create index if not exists shared_spaces_owner_idx
  on public.shared_spaces (owner_id) where archived_at is null;

-- ---------------------------------------------------- crash reports, AI metering

create table if not exists public.app_errors (
  id          bigint generated always as identity primary key,
  user_id     uuid references auth.users (id) on delete set null,
  version     text,
  platform    text,
  message     text not null,
  stack       text,
  created_at  timestamptz not null default now()
);

create index if not exists app_errors_created_at_idx
  on public.app_errors (created_at desc);

create table if not exists public.ai_usage (
  user_id uuid not null,
  day     date not null default current_date,
  count   int  not null default 0,
  primary key (user_id, day)
);

-- One row, touched once a day by a scheduled job so a quiet week does not get
-- the project paused.
create table if not exists public.keepalive (
  id         int primary key default 1 check (id = 1),
  touched_at timestamptz not null default now()
);

-- ------------------------------------------------------------------ functions

-- The Edge Function's daily cap. Service role only.
create or replace function public.increment_ai_usage(uid uuid)
returns int
language sql
set search_path = ''
as $$
  insert into public.ai_usage (user_id, day, count)
  values (uid, current_date, 1)
  on conflict (user_id, day)
  do update set count = ai_usage.count + 1
  returning count;
$$;

-- Counts a PIN attempt BEFORE it is checked. Counting afterwards let a burst of
-- simultaneous guesses all read the same old number and slip past the lockout.
-- The fifth attempt in a row sets the lock; the caller clears it on a correct
-- PIN. Returns seconds still locked (0 = go ahead) and the attempt number.
create or replace function public.begin_pin_attempt(person uuid)
returns table (locked_for int, attempt int)
language plpgsql
set search_path = ''
as $$
declare
  fails int;
  until timestamptz;
begin
  select p.failed_count, p.locked_until into fails, until
  from public.shared_people p where p.id = person for update;

  if until is not null and until > now() then
    return query select ceil(extract(epoch from until - now()))::int, fails;
    return;
  end if;

  fails := coalesce(fails, 0) + 1;
  update public.shared_people p
  set failed_count = fails,
      locked_until = case when fails >= 5
        then now() + make_interval(
          mins => least(15 * (2 ^ least(fails - 5, 10))::int, 1440))
        else null end
  where p.id = person;
  return query select 0, fails;
end;
$$;

-- Harmless for anyone to call: it can only stamp the one row above.
create or replace function public.touch_keepalive()
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.keepalive (id, touched_at) values (1, now())
  on conflict (id) do update set touched_at = now();
$$;

-- ------------------------------------------------------------ who may do what

alter table public.user_backups          enable row level security;
alter table public.detected_transactions enable row level security;
alter table public.email_codes           enable row level security;
alter table public.shared_spaces         enable row level security;
alter table public.shared_people         enable row level security;
alter table public.shared_participants   enable row level security;
alter table public.shared_entries        enable row level security;
alter table public.app_errors            enable row level security;
alter table public.ai_usage              enable row level security;
alter table public.keepalive             enable row level security;

-- Start from nothing. The public key ships inside the app, so a grant to anon
-- is a grant to the internet.
revoke all on public.user_backups, public.detected_transactions,
  public.email_codes,
  public.shared_spaces, public.shared_people, public.shared_participants,
  public.shared_entries, public.app_errors, public.ai_usage, public.keepalive
  from anon, authenticated;

grant select, insert, update, delete
  on public.user_backups, public.detected_transactions, public.shared_spaces,
     public.shared_participants, public.shared_entries
  to authenticated;

-- Every column except the PIN hash, its salt and the lockout state.
grant insert, update, delete on public.shared_people to authenticated;
grant select (id, owner_id, name, name_key, pin_version, pin_set_at,
              pin_reset_requested_at, created_at)
  on public.shared_people to authenticated;

-- The code itself can be read but never set.
grant select, delete on public.email_codes to authenticated;
grant insert (user_id), update (paused) on public.email_codes to authenticated;

grant insert on public.app_errors to authenticated;

grant all on public.user_backups, public.detected_transactions,
  public.email_codes,
  public.shared_spaces, public.shared_people, public.shared_participants,
  public.shared_entries, public.app_errors, public.ai_usage, public.keepalive
  to service_role;

revoke execute on function public.increment_ai_usage(uuid),
  public.begin_pin_attempt(uuid), public.touch_keepalive()
  from public, anon, authenticated;
grant execute on function public.increment_ai_usage(uuid),
  public.begin_pin_attempt(uuid) to service_role;
grant execute on function public.touch_keepalive() to anon, service_role;

drop policy if exists "Users manage their own backup" on public.user_backups;
create policy "Users manage their own backup"
  on public.user_backups for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "Users manage their own detected transactions"
  on public.detected_transactions;
create policy "Users manage their own detected transactions"
  on public.detected_transactions for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "Users manage their own email code" on public.email_codes;
create policy "Users manage their own email code"
  on public.email_codes for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "Owners manage their own spaces" on public.shared_spaces;
create policy "Owners manage their own spaces"
  on public.shared_spaces for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

drop policy if exists "Owners manage their own people" on public.shared_people;
create policy "Owners manage their own people"
  on public.shared_people for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

drop policy if exists "Owners manage their own participants"
  on public.shared_participants;
create policy "Owners manage their own participants"
  on public.shared_participants for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

drop policy if exists "Owners manage their own shared entries"
  on public.shared_entries;
create policy "Owners manage their own shared entries"
  on public.shared_entries for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

drop policy if exists "Anyone signed in can file a report" on public.app_errors;
create policy "Anyone signed in can file a report"
  on public.app_errors for insert to authenticated
  with check (user_id is null or (select auth.uid()) = user_id);

-- ai_usage and keepalive have no policies on purpose: only the service role and
-- touch_keepalive() reach them.

select public.touch_keepalive();
