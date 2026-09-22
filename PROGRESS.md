# Shared pages — build progress

A link you send to someone who does **not** use Lekha. They see the ledger you
share with them, add an expense, and settle up. Everything they do arrives in
your app as something you accept or dismiss — nothing writes to your books on
its own.

Full design: `~/.claude/plans/swift-bubbling-conway.md`.

---

## Ground rules this build follows

- **Anyone using Lekha can share a link, and whoever created it controls it.**
  There is no admin account. A forgotten PIN goes to the person who made the
  link, and only they can approve the reset.
- **One identity per person per creator.** The same Rahul, the same PIN, across
  his one-to-one page and every group you put him in. A different Lekha user
  sharing with their own Rahul is a separate identity; neither can touch the
  other's.
- **The PIN is four digits on purpose.** No money moves through the page — it
  records who owes whom, it does not transfer anything. The claim screen has to
  say plainly that the session lasts a week and the PIN will be asked for again,
  so people pick one they will remember.
- **Guests can never write to your ledger.** Their entries queue as pending and
  you accept them, the same way a detected SMS works.
- **Nothing is granted to `anon`.** The anon key ships inside the app bundle and
  is fully public. Guests reach data only through one Edge Function.

---

## Steps

### 1. Debts tab, made usable — **done** (`000e5f3`, `ce7dc95`)

- [x] One `showAddDebtSheet` replaces the chooser and both add modals. Amount
      first and autofocused, ranked people pills, direction as two pills, and a
      line spelling out who ends up owing whom.
- [x] **Bug fixed:** `+ Add a debt` sat inside the `else` of the empty check, so
      settling your last debt left no way to record another one — under an empty
      state telling you to "tap +", which is a different button entirely.
- [x] Long-press pin/hide extracted to `widgets/common/person_menu.dart` and
      shared with the split sheet instead of copied.
- [x] Deleted ~2,580 lines of unreachable payables/receivables UI.
- [x] `test/add_debt_direction_test.dart`, `mobile_add_debt` golden.
- [x] Pinned the `mobile_ledger` golden, which re-shot itself every day.

### 2. Schema — **done**, run on the live project

- [x] `SETUP_SHARE.md`: `shared_spaces`, `shared_people`, `shared_participants`,
      `shared_entries`, owner-scoped RLS, `revoke select (pin_hash, pin_salt)`.
      The owner's net sits on the participant row, not the space, so a group
      needs no new column.
- [x] Run in the Supabase SQL editor. Confirmed live: an unauthenticated call
      reaches the tables and is correctly refused.

### 3. Edge function — **done**, deployed with Verify JWT off

- [x] `supabase/functions/share/index.ts`, one function, actions `open` /
      `claim` / `login` / `add` / `forgot`. PBKDF2 + a server-side pepper,
      lockout after 5 wrong PINs that doubles, a stateless 7-day session revoked
      by bumping `pin_version`. Type-checks clean under `--strict`.
- [x] Deployed, both secrets set. Verified end to end against production:
      claim, add, settle, and the lockout — four warnings, then locked for 15
      minutes, and the **correct** PIN does not buy a way past the wait.

### 4. The guest page — **done** (`e01b98b`), ships on the next push

- [x] `web/s/index.html`, one file, no framework, no build step. **23 KB raw,
      7 KB gzipped.**
- [x] Token in the fragment, cleared from the address bar on first read —
      verified in a browser.
- [x] System font stack, not Inter (876 KB). Money uses the same
      two-decimals-only-if-needed rule as `AppFormatters.formatCurrency`.
- [x] Reads the project URL from `/assets/.env` rather than keeping a second
      copy — verified resolving against the real project.
- [x] Verified in a browser at 375px: no sideways scroll, 46px minimum tap
      target, claim / login / ledger / add / settle / forgot / error all render,
      exact-split validation catches shares that don't add up.

### 5. Owner side in the app — **done** (`7abe7c6`)

- [x] A link action on the person ledger. **Changed from the plan:** its own
      action rather than appended to the AI reminder — a link at the end of a
      nudge about money reads like part of the nudge, and this is an invitation.
- [x] Pending cards on the person ledger, styled like the detected-SMS cards,
      each saying in words what accepting would do ("you would owe Rahul ₹600").
      PIN-reset requests appear beside them; allowing one bumps `pin_version`
      and signs out any week-old session.
- [x] Accept goes through `computeSplit` + `createSplitDebts` — the same pair
      the add-expense form uses, so there is no second way for money to enter
      the app. `test/shared_entry_accept_test.dart` covers both directions and
      the cases where one person covered the whole bill.
- [x] A sibling 60s poll, plus an immediate refresh when the Debts tab opens.

### 6. Simplify debts — **done** (`52f76a1`), wired to nothing on purpose

- [x] `simplify_debts.dart` + test. Called from nowhere until groups exist:
      with two people it can only ever return the number already on screen, and
      a Simplify button that never changes anything is worse than no button.

### 8. Fixes found by actually using the pairwise flow

- [x] **Reload looked like a dead link** (`604801d`). The token is wiped from
      the address bar for privacy, but nothing kept a copy, so a reload found an
      empty fragment and failed closed. Remembered now, and cleared on a 404 so
      a revoked link cannot leave the page permanently broken.
- [x] **The guest saw a balance with nothing behind it** (`f4e0424`). Only the
      net was being pushed. The app now projects its open items too, skipping
      anything the guest already submitted so shared bills do not appear twice,
      and removing rows for debts deleted locally.
- [x] **The reset card never appeared** (`f4e0424`) — a server-side
      `not.is.null` filter that did not match. Filtered in Dart now.
- [x] **The date field defaulted to yesterday** (`99c654a`). `toISOString()` is
      UTC, so east of Greenwich it returns the previous day all morning. Built
      from the local calendar now, shown as dd/mm/yyyy, and tapping it opens the
      native picker instead of asking you to type.
- [x] **The link only fired the share sheet** (`ccd3980`). Now a dialog with the
      URL visible, a Copy button, and Share. Copy must be its own tap: a
      clipboard write on web only works inside a live user gesture.

### 7. Groups — **done**

- [x] A group is a shared space with a title and more than one person on it. No
      new schema: identity already hung off the person, so somebody already in a
      one-to-one share keeps the PIN they set instead of collecting one per
      group.
- [x] **Group entries count immediately.** Waiting on the owner to approve a cab
      two other people shared would be absurd, so `status` there means "the
      owner has filed this in their own books", not "this is real".
- [x] That is why a group can be summed on the server when a pairwise share
      cannot: a group starts empty, so no history in anyone's Hive can
      contradict the total.
- [x] The page shows where you stand, where everyone else stands, and the fewest
      payments that clear it — the same greedy reduction as `simplifyDebts`.
- [x] Accepting generalises to N people, driven by the shares rather than by who
      submitted it. Tested, including somebody who paid without eating any of it.
- [x] App: "+ New group" on Debts, a per-member link with Copy and Share, and
      entries that involve you waiting in the group sheet.
- **Not done:** exact amounts inside a group (equal among whoever is ticked
      only). It needs a field per person; left until somebody wants it.

---

## What needs you, and when

| What | Why it needs you |
|---|---|
| Mark Electricity as a bill, add it as recurring | The committed/everyday split only means something once your own bills are marked |
| Drive a group split with a real member | Only a second person can confirm the group page shows it, once |
| See the restore screen on a real reinstall | Needs a wiped device |

### 9. Fixes found by actually using groups

Groups shipped in v1.2.0 and everything below came out of trying to use one.

- [x] **Entries the owner is not in demanded a decision from them** (`15a8994`).
      A group lets guests split between themselves; those rows still landed in
      the owner's inbox, where accepting them did nothing at all.
- [x] **The owner could not see their own group** (`b5d9f28`). They have no
      share link, correctly — but the group sheet showed only the links and the
      cards waiting on them, so the person who created it was the one person who
      could not see it. Now shows where everyone stands and the fewest payments
      that settle it, using `simplifyDebts`.
- [x] **No way to tell who had joined** (`b5d9f28`). Four states per member, three
      of them from the server (`last_seen_at`, `pin_set_at`) and one recorded
      locally when you take the link — nothing can know whether a message was
      actually delivered.
- [x] **The group was read-only** (`fd15eed`). Adding an expense from the app now
      books the split by the same path accepting does — one shared function — and
      publishes the row so everyone's page shows it. Settling needed no new
      screen: a group's debts are ordinary receivables and payables once they
      land, and names tap through to the ledger where Record a payment lives.
- [x] **"Shared with Kushal" in Kushal's own ledger** (`dabf5f9`). The
      description fell back to the entry's author, which for anything the owner
      added is the owner. Falls back to the group's name now. The same field
      would also have booked the owner a debt with themselves on an expense they
      were alone in.

**Not done in groups:** exact amounts (equal among whoever is ticked only), and
a guest cannot be removed from a group once added.

### 10. Groups from the split sheet, and the sync that lost web expenses

- [x] **Web expenses vanished under Android's copy** (`33e73a8`, `c4bf1b0`).
      Leaving the app uploaded unconditionally and resuming never pulled, so a
      stale phone overwrote the cloud. A clean device now never uploads; both
      sides changed merges record by record; uploads are compare-and-swap.
- [x] **`_syncSpace` could delete a group's entries** (`33e73a8`) by landing on
      the group space for anyone in a group.
- [x] **Split into a group while adding an expense** (`7569cb9`). Group row in
      the split sheet, offer to add non-members, offline publish queue, "Add
      past splits", payments recorded on a ledger reach the group page, and a
      group bill no longer also shows on each member's one-to-one page. The
      separate group expense sheet is deleted.
- [x] Notices at the top instead of over the + button; uniform category bars;
      no scroll jump when multi-selecting detected SMS (`e25efaa`).
- [x] **Payments from a screenshot** and merchant names on detected cards
      (`a352c19`); AI summary as status rows (`de2bb51`).

Done on the live project (2026-09-15): the `merchant` column was added and
`gemini-proxy` and `ingest-sms` re-pasted. Verified the column exists.

### 11. Fixes found by using 1.3.0 on two devices (2026-09-15)

- [x] **A skipped download counted as seen** (`fa418e1`). Leaving the app runs a
      push-only sync; finding the cloud changed, it skipped the download but
      recorded the new cloud stamp. The phone then said "Already up to date"
      forever while missing an expense the web had uploaded. Diagnosed over adb:
      phone 261 expenses, cloud 262, identical stamps.
- [x] **Self-heal** (`160c206`): a clean device whose record counts differ from
      the cloud pulls anyway. This is what repaired the phone.
- [x] **Sync details** (`da76242`): tap the Sync row in Settings to see what the
      last sync decided, counts here and in the cloud, and both stamps. Also
      logged as `[sync] …` (readable with `adb logcat -s flutter`).
- [x] Every Sync button reports its result; the sidebar says "Sync failed"
      instead of the last success time.
- [x] "Already here" on screenshot import says where (`7d8c767`): in Detected,
      already an expense, or dismissed before.
- [x] Insights chart labels no longer overlap (`00b3845`) — spaced by measured
      label width, latest point always labelled.
- [x] Detected payments no longer prefill the merchant into the expense note —
      the user asked; merchant stays on the card only.
- [x] **One summary card on Home** (`045cc8e`): Needs Attention removed at the
      user's call, the AI summary kept. The app's alerts are fed into the AI
      prompt, and the card shows those alerts itself when there is no AI answer.

**Still unverified live:** the group split flow with a real member, and the
restore screen on a real reinstall. Screenshot import was used once ("10
already here"); the new breakdown message has not been seen yet.

### 12. Money that isn't spending, and three loose ends (2026-09-16)

**Released as v1.4.0 (`1.4.0+16`) on 2026-09-16**, at `87de1bf`. Web deployed on
the same commit. The APK was built from a clean worktree of that commit, because
another session had uncommitted app code in the main checkout.

**The one idea behind five of these.** Every expense counted the same way:
filter by date, fold `amount`, exclude nothing. Rent competed with food, a SIP
read as a blowout, a card bill would have counted twice, refunds were
impossible and income was a single number in Settings. Every category now
carries a **kind** — everyday · a bill · investment · moving money · money in —
and `spendable(kinds)` is how every total asks. It lives on the category
because categories ride the settings map, so it syncs, merges and backs up with
no new plumbing, and it survives a rename.

- [x] **Home leads with "left to spend"** (`9784efc`), over a bullet meter:
      bills, then everyday, then what's left, with a hairline where the bills
      were expected to end. Bills and everyday are budgeted apart, so a heavy
      electricity month no longer reads as overspending.
- [x] **Bills & SIPs due on Home.** Nothing generated a recurring expense on its
      own and the only button was behind an app-bar icon on another screen. Tap
      **Paid** for the usual amount, tap the **amount** for a different one —
      the whole answer to an electricity bill that is never the same twice.
- [x] **Investments out of spending**, shown as their own line.
- [x] **Refunds** — a Refund button on any expense, stored as a negative amount,
      so every total, chart, export and sync nets it off unchanged.
- [x] **Income entries** via a Spent/Received switch; `actualSavings` stops
      being an estimate.
- [x] ~~Spread a yearly bill~~ — **removed the same day**, see below.
- [x] **Credit cards** (`fbe65d1`) — a Cards section in Debts, a ledger shaped
      like the person ledger, partial payments that carry over. The balance is
      spending minus transfers on that method, all time; no new box.
- [x] **Swipe between tabs** (`ee66c9b`). The Insights scope swipe was removed
      so one horizontal gesture means one thing.
- [x] **Delete a group** (`16409f0`) — the bills and debts stay in your books;
      only the shared page goes.
- [x] **Reopening the app resumes it** (`0ca6a90`). `android:taskAffinity=""`,
      there since the first commit, made the launcher icon start a new activity
      rather than resume the running one.

### 12a. What using it on the phone changed (2026-09-16)

Everything above was built against a derived budget: the user set one figure
for everything, and the everyday allowance was `budget − bills`. Fifteen
minutes on a real phone killed it.

- [x] **The budget you set IS the everyday allowance** (`dd74866`). The derived
      allowance was a number nobody had typed and nobody recognised, the bills
      row read "₹20,338.90 / ₹20,338.90" — X out of X, which looks like a limit
      reached — and the ₹30,000 the user had actually set appeared nowhere on
      the screen. Bills are now shown beside the budget and never taken out of
      it. **Spreading a yearly bill went with it**: it existed to stop an annual
      premium eating one cycle's budget, and bills are no longer in the budget.
- [x] **Everything measured against the budget moved to everyday spending**
      (`f95fd14`) — including the AI card, which was still doing the old sum and
      printed "₹4,190.81 left" directly beneath a hero saying "₹24,529.71 left".
      Two answers to one question, on one screen. The burn-rate projection was
      extrapolating the rent as though it recurred daily.
- [x] **Insights is about everyday spending** (`3c61838`). Top category: Rent.
      Biggest slice: Rent. Tallest bar: Rent. Ranking categories against each
      other could only ever say that. The panels are everyday-only and labelled
      so; bills get **Where the money went**, a share-of-spending bar where the
      division is the point. Home's category bars follow the same rule.
- [x] **Swipe on Insights steps the scopes first** (`1514f19`), then carries on
      to the next tab at the edge. The pager stands down on that screen — two
      horizontal drag recognisers competing for one gesture is a coin toss.
- [x] **A notice stuck to the screen forever** — "✓ Added — synced to all
      devices", across every tab, after adding a detected payment. **The first
      fix (`1bdc71c`) blamed tickers pausing in the background and was wrong**;
      the bug survived it on the phone. The real cause (`359f4be`): saving
      posts two notices in one synchronous run, and replacing the first only
      removed it if it was *mounted* — which an overlay entry is not until a frame
      builds it. So it was skipped, built a frame later, and orphaned. Now tracks
      overlay membership instead. The old replace test waited 100 ms between
      notices, which is exactly why it never caught this. Present since 1.3.0.
- [x] **Payment methods name the instrument, not the app**: UPI, Net Banking, Cash,
      Debit Card, Credit Card. Stored lists stay the user's, but `Bank Transfer`
      and `Card` are renamed in place, carrying their expenses.
- [x] **Cards show in Debts even when none is set up** — the user went looking
      for the section and it wasn't there.

**Two bars were drawing nothing at all.** A `ColoredBox` with no child takes the
smallest size it is offered; inside a `Row` (centre alignment) or a
`FractionallySizedBox` that is zero height. The Home meter's fill and the whole
split bar shipped invisible, and eyeballing the goldens missed it twice —
scanning the pixels found it.

### 12b. Spread a payment across months — v1.4.1 (2026-09-16)

**Released as v1.4.1 (`1.4.1+17`) on 2026-09-16**, at `d2e550c`, built from a
clean worktree of that commit. Web deployed. Installed on the phone; spreading
itself has not yet been used on a device.

- [x] **Any expense can be spread over any number of months** (`d2e550c`), from
      a SPREAD tile on the add sheet or a row on the edit sheet. Insights draws
      it one slice a month from the day it was paid, so an annual premium stops
      showing up as a single spike.
- [x] **Charts only, by the user's choice.** Home, the budget, Budget Health and
      the expense list still count the full payment in its month. When a
      spread payment is inside the window, Insights says "spread by month" under
      its spend figure, so the two disagreeing never reads as a bug.

This is the second attempt: 1.4.0's "spread a yearly bill" changed the budget
and was deleted when bills left the budget.

**Traps, all pinned by `test/spread_for_charts_test.dart`:**
- Insights windows have no upper bound, so slices dated after today must be
  dropped, or all twelve land in this cycle at once.
- Each slice is shifted from the *original* date. Stepping from the previous
  slice compounds the clamp: Jan 31 → Feb 28 → Mar 28. Caught while writing it,
  before any test ran.
- Slicing has to happen before the window is applied, which is why the cycle
  scope now reads every expense rather than the cycle's own list.

### 12c. Renaming a payment method — v1.4.2 (2026-09-22)

**Released as v1.4.2 (`1.4.2+18`) on 2026-09-22**, built from a clean worktree
of its commit. The fix was installed on the phone first, but not yet tried
there.

The user reported that editing a payment method did not save the new name. The
rename itself worked; two cases bailed out **without a word**, so the dialog
closed as if saved:
- a change of case only ("Gpay" → "GPay") — the duplicate check matched the
  method against itself;
- a name already in the list ("GPay" → "UPI"). If the edit also touched the
  card switch, those card settings then landed on the *other* method.

- [x] **Case-only renames save.** `clashingMethod` ignores the method being
      renamed.
- [x] **Renaming onto an existing name offers to merge**: expenses and
      recurring templates move across, the old name leaves the list, the
      default star follows, and the target keeps its own card settings.
- [x] **The edit dialog says how many expenses follow the name**, and a notice
      confirms the result ("Renamed to X · 12 expenses updated").
- [x] **Tap a method to edit it**, like categories. Not via `GlassCard.onTap`:
      its ink layer covers the whole card and would swallow the star and the
      drag handle.

**Trap, found by the new real-Hive test:** `PaymentMethodsNotifier` invalidated
`defaultPaymentMethodProvider` and `cardsProvider`, which both watch its own
list. Riverpod asserts that as a circular dependency — in debug only, so the
release APK never showed it. It now republishes a copy of the list instead,
which re-runs both.

**Still open:** the design goldens read the real clock, so nine of them fail
since the calendar moved past 2026-09-16 (the "Start a new cycle?" card, day
counts). Unrelated to this change; they need a fixed "now".

**Caught in review or by the tests, worth remembering**

- `max(committedSpent, committedPlanned)` silently stops reserving the second
  bill the moment the first one generates. It is addition, with a regression
  test.
- Reshaping `paymentMethods` to hold card settings would **corrupt data** on an
  older build — `getPaymentMethods` maps every entry through `toString()`. Card
  config lives in its own `cards` settings key.
- The design goldens caught a crash: the pager's `PageController` was a `late
  final` reading `ref`, and on desktop it was first touched in `dispose()`.
- Renaming a capped category silently dropped its cap — `categoryBudgets` is
  keyed by name and the migration never moved it. Fixed in passing.

**Known, accepted:** `categories` is one atomic settings key, so editing
categories on a build without kinds writes a kind-less list and the merge takes
it. A name table restores the seeded ones; a kind set on a custom category is
lost. There is a test that says so.

**Needs the user, once:** mark Electricity (and any other own-bill category) as
*A bill* in Settings → Categories, and add it as a recurring bill so it appears
under "Due now". Everything else surfaces on its own — Received only once an
income category exists, Cards only once a payment method is marked as one.

**Verified on the phone:** the hero and its rows against real data, the
everyday/bills split, the AI card agreeing with the hero, swipe between tabs,
a fresh install booting.

**Still unverified:** cards end to end, refunds, income entry, group delete,
the screenshot-import breakdown, the restore screen.

## Android

**v1.3.1 is the latest GitHub release** (2026-09-16, `1.3.1+15`). It carries
everything in section 11. Same signing key (certificate SHA-256
`748f8027…b920b3`), so it updates in place. The web app at lekhamoney.app runs
the same code.

A phone still on v1.2.x or v1.3.0 has sync bugs fixed since (blind uploads on
v1.2.x; the skipped-download stamp on v1.3.0). The self-heal on 1.3.1 repairs a
device that is already out of step.

No new dependencies were added anywhere in this work, which matters on this
machine: Gradle cannot fetch new artifacts through the TLS-inspecting proxy, so
a build that needs nothing new is a build that works.
