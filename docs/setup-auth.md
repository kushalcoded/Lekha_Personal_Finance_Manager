# Auth setup (Supabase + Google)

> **Starting a new project?** Run [`supabase/setup.sql`](../supabase/setup.sql)
> once in the SQL editor. It creates every table, policy and function the app
> needs and replaces the SQL blocks further down, which are kept for their
> explanations. Check the project is empty first: one Supabase account can hold
> several apps.

Sign-in is **required** (Google or email). It powers cloud backup &
cross-device sync, and carries existing on-device data into the
account on first login.

## App identifiers

| Thing | Value |
|---|---|
| Package name | `app.lekhamoney` |
| Debug SHA-1 (also signs release builds) | `<your-debug-sha1>` |
| OAuth redirect (deep link) | `app.lekhamoney://login-callback` |
| Supabase project ref | `<your-project-ref>` |
| Supabase OAuth callback | `https://<your-project-ref>.supabase.co/auth/v1/callback` |

`SUPABASE_URL` / `SUPABASE_ANON_KEY` live in `.env` (not committed).

---

## Track 1 — Email / password (works out of the box)

Supabase project is already configured in `.env`. Optional:

- Supabase → **Authentication → Providers → Email** → turn **off "Confirm
  email"** for instant signup (otherwise users confirm via an emailed link
  before their first login).

---

## Track 2 — Google sign-in

Uses Supabase's **browser-based OAuth** (`signInWithOAuth`). Only a **Web**
OAuth client is required — no native Android client, no `google_sign_in`
package, no SHA-1 in code.

### A. Google Cloud — consent screen
1. https://console.cloud.google.com → create/select a project.
2. **APIs & Services → OAuth consent screen** → External → app name + your
   email → Save.
3. Add your Google account under **Test users** (needed while unpublished).

### B. Google Cloud — Web client
4. **Credentials → Create credentials → OAuth client ID → Web application**.
5. **Authorized redirect URIs** → add the Supabase OAuth callback:
   `https://<your-project-ref>.supabase.co/auth/v1/callback`
6. Create → copy the **Client ID** and **Client secret**.

> The **Android** client type is NOT needed for this flow — skip it.

### C. Supabase — enable Google
7. Supabase → **Authentication → Providers → Google** → enable.
8. Paste the Web **Client ID** + **Client secret** → Save.
   Leave "Skip nonce checks" and "Allow users without an email" off.

### D. Supabase — allow the app redirect (critical)
9. **Authentication → URL Configuration → Redirect URLs → Add URL**:
   `app.lekhamoney://login-callback` → Save.
   Without this the app can't receive the callback and login fails silently.

### E. Test
10. Rebuild + install the APK → **Continue with Google** → pick account →
    returns to the app signed in.

---

## Email sign-in (on since 13 December 2026)

People type their email, get a 6-digit code, and type it in. There are no
passwords. Supabase's built-in sender only writes to the project's own team, so
the app hides the email form unless `EMAIL_SIGN_IN` is on. How it was set up:

1. Make a free account with an email sender, such as [Resend](https://resend.com).
2. In it, add the domain `lekhamoney.app` and put the DNS records it shows you
   where the domain is managed. Wait until it says verified.
3. Resend → **Settings → Integrations → Connect to Supabase** → this project →
   the domain. It makes the key and fills in Supabase's SMTP settings itself.
   Sender `hello@lekhamoney.app`, name `Lekha`. Then, in **Authentication →
   Rate Limits**, put "minimum interval per user" back to `60` seconds: the
   integration sets it to 1.
4. **Authentication → Sign In / Providers → Email**: "Email OTP length" `6` and
   "Email OTP expiration" `900`. Both are repeated at the top of
   `lib/screens/auth/login_screen.dart`.
5. **Authentication → Emails → Templates** (locked until step 3 is done): put
   `supabase/emails/sign-in-code.html` in both "Magic link or OTP" (people who
   have an account) and "Confirm sign up" (a new address), each with the subject
   `{{ .Token }} is your Lekha code`. There is no link in it on purpose: from an
   iPhone's home screen a link opens Safari, which is signed in separately.
6. GitHub → the repository → **Settings → Secrets and variables → Actions →
   Variables** → add `EMAIL_SIGN_IN` with the value `true`, and run **Deploy web
   to GitHub Pages** again.
7. Try it twice with an address that is not yours: once new, once signed up.

Supabase then sends at most 25 emails an hour (**Authentication → Rate Limits**),
and Resend's free plan 100 a day.

---

## Track 4 — Cloud sync (run this SQL once)

Sync stores the whole account as one JSON snapshot per user (same data as
Export/Import: expenses, debts, budgets, salary cycles + history, categories,
pending SMS, settings). Create the table + row-level security so each user can
only touch their own snapshot.

Supabase → **SQL Editor** → run:

```sql
create table if not exists public.user_backups (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  snapshot   jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.user_backups enable row level security;

create policy "Users manage their own backup"
  on public.user_backups
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
```

How it flows:
- **Sign in** → local offline data is carried into the account, then pushed up.
- **App backgrounded / manual sync** → pushes the latest snapshot.
- **Another device signs in** (or a device with older data opens) → pulls the
  newer snapshot and restores everything.

When two devices both changed something, the snapshots are merged record by
record and the newer edit wins; see `lib/services/sync/snapshot_merge.dart`.

### Moving to another Supabase project

Every account id changes, so everyone signs up again. The app finds data on the
device filed under another id and offers to bring it in (`claimDeviceData` in
`lib/main.dart`); nothing is deleted if they say no. What has to change:

1. `supabase/setup.sql`, then both Edge Functions and their secrets.
2. The Google provider, plus the new callback URL in Google Cloud.
3. `SUPABASE_URL` and `SUPABASE_ANON_KEY` in the GitHub Actions secrets.

Shared links and guest PINs do not survive a move.

## Track 5 — AI proxy (run once; keeps the Gemini key off clients)

All AI features call the `gemini-proxy` Edge Function instead of Google
directly, so the Gemini key lives server-side and never ships in the web
bundle or APK. Only signed-in users can call it (the function checks). The proxy
tries Gemini first, falls back to Groq (Llama 3.3 70B) when Gemini's quota
runs out, and enforces a per-user daily call cap.

1. Supabase → **Edge Functions → Create a function** → name `gemini-proxy` →
   paste `supabase/functions/gemini-proxy/index.ts` → Deploy.
2. In its settings, turn **"Verify JWT with legacy secret" OFF**. That switch only
   knows tokens signed the old way, so on current projects it refuses real
   users. The function asks the auth server who is calling instead.
3. **Edge Functions → Secrets** → add:
   - `GEMINI_API_KEY` = your Google AI Studio key
   - `GEMINI_MODEL` = optional (defaults to gemini-3.1-flash-lite)
   - `GROQ_API_KEY` = optional fallback key (free at console.groq.com →
     API Keys)
   - `GROQ_MODEL` = optional (defaults to llama-3.3-70b-versatile)
   - `AI_DAILY_LIMIT` = optional calls per user per day (defaults to 50)
4. **SQL Editor** → run this once for the per-user daily cap (without it the
   proxy still works, just uncapped):

```sql
create table if not exists public.ai_usage (
  user_id uuid not null,
  day     date not null default current_date,
  count   int  not null default 0,
  primary key (user_id, day)
);

-- Only the service role (the Edge Function) touches this table.
alter table public.ai_usage enable row level security;

create or replace function public.increment_ai_usage(uid uuid)
returns int language sql as $$
  insert into public.ai_usage (user_id, day, count)
  values (uid, current_date, 1)
  on conflict (user_id, day)
  do update set count = ai_usage.count + 1
  returning count;
$$;

revoke execute on function public.increment_ai_usage(uuid)
  from public, anon, authenticated;
grant execute on function public.increment_ai_usage(uuid) to service_role;
```

5. Remove `GEMINI_API_KEY` from the GitHub Actions secrets and from local
   `.env` — the app no longer reads them.

## Phone OTP — removed

Phone login was tried and removed; the app ships **email + Google only**. If you
ever want it back, it's `signInWithOtp`/`verifyOTP` on the app side plus a
Supabase "Send SMS" hook to a gateway (Twilio / MSG91 / 2Factor). Clean up any
leftover Supabase config: disable **Auth → Providers → Phone** and the
**Auth → Hooks → Send SMS** hook.

---

## How it hangs together (code)

- `lib/services/auth/auth_service.dart` — email/password + `signInWithGoogle()`
  (Supabase OAuth), exposes `onAuthChange` stream.
- `lib/providers/auth/auth_provider.dart` — mirrors the Supabase auth stream,
  runs `reassignUserData` (local → account) on first sign-in.
- `lib/screens/auth/login_screen.dart` — signing in, and the first screen a visitor sees.
- `android/app/src/main/AndroidManifest.xml` — deep-link intent filter for the
  OAuth redirect.
