# CoachRunner health and recovery data: findings and plan (2026-12-14)

Read-only investigation. No app code, PRs or migrations. No device was touched.

Code checked: build 60, commit e38bd77 (PR #333, now merged).
File:line refs are relative to `IOS RunSmart app/` unless marked. Web = `Running-coach-` @ origin/main.
Database = production [REDACTED-project-ref], SELECT only.

Sizes: S = under 1 day, M = 1 to 3 days, L = about a week or more.

## Read this first: what is wrong today

These are from reading the code. None was reproduced on a device.

| # | Problem | Where | Effect | Size |
|---|---|---|---|---|
| B1 | Sleep window starts yesterday 00:00 and sums every asleep sample that overlaps it. No clipping, no overlap merge, no source pick. | `Services/HealthKit/HealthKitSyncService.swift:1026`, `:1073-1087` | Can add two nights, plus double counting when two apps write sleep. Sleep tile too high, readiness gets the +15 sleep bonus it did not earn. | S |
| B2 | Latest Garmin row is used with no age limit. | `Services/Supabase/SupabaseRunSmartServices.swift:2666-2700` | An old body battery becomes "today's" readiness and overrides Health. Production sample [REDACTED-health]. A freshness check exists (`:2998`) but only the morning check-in uses it. | S |
| B3 | Health snapshot is shown without checking its date. It is refreshed only inside a Health import (Sync button, connect, or a new workout in the background). | `HealthKitSyncService.swift:563-571`; `SupabaseRunSmartServices.swift:2114-2123`, `:1402-1427` | Steps, sleep and resting HR can be days old and look like today. | S |
| B4 | Coach chat stores the recovery context, including Health values, in `conversation_messages.metadata` and sends it to OpenAI. | repo `supabase/functions/coach_message/index.ts:391`, `:521-522`, `:699-708` | Conflicts with the 2026-12-07 decision "HealthKit-derived metrics stay on device for now" (web `specs/runsmart-training-analytics.md` section 7) and iOS consent option not yet built. Production sample [REDACTED-health]. | M, sensitive |

Recommendation: fix B1 to B3 as one small PR before any new analytics. Decide B4 (question Q1).

## 1. Existing plans found

You remembered right. The planned feature is the **analytics program** of 2026-11-29 (stages 1 to 7).

| Document | Planned | Shipped | Not shipped |
|---|---|---|---|
| Web `tasks/runsmart-master-plan-2026-11-29.md` (PR #194) | Stage 1 Garmin fixes, 1.5 honest numbers, 2 Health background import, 3 analytics spec, 4 honest load, 5 strength, 6 coach, 7 paywall. Decisions D1 to D12. | 1.5 (iOS #267, web #198), 2 (iOS #293), 3 (web #199), 4 core (iOS #269, #270, web #200) | Stored per-run load (migration freeze), stages 5 to 7 |
| Web `specs/runsmart-training-analytics.md` (Stage 3) | Resting HR trend (7 vs 28 day), HRV trend, sleep trend, personal-range readiness in words. All need daily history ("bucket C"). | Load model, neutral metric names, on-device debrief | **All four daily trends and personal readiness are "Proposed", not built.** This is your feature. |
| Web `specs/runsmart-workout-sync.md` 6.2 | One "Share detailed health data with your coach" switch, default off, delete on revoke (recommended). | Nothing | The switch |
| iOS `docs/2026-08-30-training-load-feature-plan.md` | Training load screen, load ratio, load focus, exercise load | `Features/TrainingLoad/`, `Services/TrainingLoadCalculator.swift` | Load focus (needs HR streams) |
| iOS `docs/specs/2026-07-18-adaptive-coach-phase1.md` | Recovery and load aware coach card, flag off | iOS #99 | Flag state not checked |
| iOS `docs/specs/e7-garmin-wearable-depth.md` | 7-day Garmin HRV and readiness trends | Wellness Trends, Recovery tiles | Health history backfill (explicit non-goal) |
| iOS `tasks/prd-hrv-dual-source-attribution-2026-06-22.md` | Garmin vs Apple HRV attribution | #56 | n/a |
| iOS `docs/product/runsmart-sync-and-adapt-strategy.md`, `docs/backlog/apple-garmin-sync-adapt-backlog.md` | Recovery-aware adjustment, `RecoveryContext` model with freshness | Partial | `RecoveryContext` and freshness gating |
| iOS `tasks/prd-garmin-readiness-2026-06-20.md` | Garmin readiness gate | Partial | Garmin is now deferred (Activity-only, not before Q1 2027) |
| iOS issue #331 | Follow-up on missing history and Health re-sync | Open | Device checks skipped |

Web docs `docs/stories/7.4.advanced-recovery-metrics.md` and `docs/api/recovery-endpoints.md` are older web-app designs. Not read in detail.

## 2. Verified current state

| Your finding | Verdict |
|---|---|
| Read request: HR, resting HR, HRV, steps, active energy, sleep (`HealthKitSyncService.swift:487-497`) | **Correct, incomplete.** Also workouts, workout routes, walking+running distance. Body mass is requested separately (`:702-726`), latest sample of any age, used for calories (`Services/RunnerWeightStore.swift:23`). |
| Snapshot reads resting HR and HRV today only, sleep since yesterday midnight (`:1017-1049`) | **Correct.** See B1: the sleep window is wrong, not just narrow. |
| HR only as per-run average (`:967`) | **Correct.** |
| Only Sleep is shown, as a Today tile (`TodayTabView.swift:202`, `:1492`) | **Wrong.** The same card shows steps, active kcal and sleep (`:1501-1503`). |
| `HealthDailySummary` has no RHR/HRV (`Models/RunSmartModels.swift:1728`) | **Correct.** |
| Resting HR stored in `stress` (`SupabaseRunSmartServices.swift:2146`) | **Correct.** It is also put in `WellnessSnapshot.mood` (`:2201`), and active kcal goes into `hydration`, steps into `calories` (`:2196-2203`). The coach receives these names. |
| Shown only in Wellness Trends behind "Connect Garmin" (`ProfileTabView.swift:340`) | **Label correct.** The entry reads "Connect Garmin to view insights" for Health-only users. The screen text also says "Latest Garmin sleep value" (`Features/Wellness/WellnessTrendsView.swift`, Sleep panel). |
| Recovery readiness is built mainly on HRV | **Wrong for the headline number.** `Services/ReadinessScore.swift:12-56` already scores from sleep + resting HR without HRV. But the two trend tiles (HRV, Training Readiness) stay empty for Health-only users (`Features/Recovery/RecoveryDashboardView.swift`, `SupabaseRunSmartServices.swift:2218`). |
| Nothing is uploaded to Supabase, so no history and the coach does not see it | **Half wrong.** No daily history table is written. But the coach does see today's values (B4). |

More facts that shape the plan:

- Readiness thresholds are fixed for everyone (sleep 6h/7h, HRV 35/50 ms, resting HR 55/70). Base score 65. Any one signal produces a number.
- Garmin path: if a Garmin row exists but has no body battery, readiness is 0 even when Health has sleep and resting HR (`SupabaseRunSmartServices.swift:2153-2163`, Recovery screen).
- Workout import is running only (`HealthKitSyncService.swift:892`, `:917`). Cycling and swimming workouts are ignored.
- The local snapshot is stored per account (`Services/Production/RunSmartProductionServices.swift:44`).
- Production samples from `garmin_daily_metrics`, `wellness_checkins` and `training_derived_metrics` are [REDACTED-health]. All three have RLS on. The `_deduped` view is `security_invoker=true`, one row per user per date.

## 3. Health type map

"Coach" = reaches the `coach_message` request today.

| Type Garmin writes | Read | Shown | Stored | Coach | Value | Why |
|---|---|---|---|---|---|---|
| Workouts | Running only | Yes | Yes (`runs`) | Yes | High | Load, plan matching. Cross-training is missing from load. |
| Sleep | Yes (B1) | Today, Wellness | Local; chat metadata | Yes | High | Readiness and how hard to train. |
| Resting Heart Rate | Today only | Wellness, mislabelled | Local; chat metadata | Yes, as "stress"/"mood" | High | 7 vs 28 day rise is the best fatigue signal you have without HRV. |
| Heart Rate | Per-run average | Run detail, load | `runs` average | Run level | High | Time in zones needs samples, not the average. |
| Walking+Running Distance | Permission only, never queried | No | No | No | Low | Runs already carry distance. |
| Weight | Separate request, latest | Calorie settings | Local | No | Medium | Pace context and calories. Sensitive wording risk. |
| Active Energy | Today sum | Today, Wellness | Local; chat metadata | Yes, as "hydration" | Low | Non-run load hint only. |
| Steps | Today sum | Today, Wellness | Local; chat metadata | Yes, as "calories" | Low | Non-run fatigue hint. |
| Cycling Distance | No | No | No | No | Medium | Cross-training load (better from workouts). |
| Swimming Distance | No | No | No | No | Low | Same, smaller audience. |
| Resting Energy | No | No | No | No | Low | No coaching use. |
| Flights Climbed | No | No | No | No | Low | Elevation comes from routes. |
| Body Fat % | No | No | No | No | Low | Noisy, sensitive, no coaching action. |
| BMI | No | No | No | No | Low | Do not read. Not useful for a runner. |
| Blood Pressure | No | No | No | No | Low | Medical. Reading it invites medical claims and review risk. |
| Water | No | No | No | No | Low | Sparse manual data. |
| HRV (not from Garmin) | Today average | Recovery, Today label | Local; chat metadata | Yes | High if present | Apple Watch users only. |
| VO2 max (not from Garmin) | No | No | No | No | n/a | Skip. |

Recommendation: do not add Body Fat, BMI, Blood Pressure, Water, Flights or Resting Energy. Apple expects each requested type to have a visible use.

## 4. Phase 1: app only, no database change

| # | Item | Detail | Size |
|---|---|---|---|
| 1.0 | Fix B1, B2, B3 | Sleep: last night only (window yesterday 18:00 to today 12:00, clip to window, merge overlapping intervals). Garmin: apply the today/yesterday check to readiness, Recovery and wellness. Snapshot: hide or label if not from today. Tests for each. | S |
| 1.1 | Refresh on foreground | Daily read on app active, throttled (30 min), separate from workout import. No new permission prompt. | S |
| 1.2 | Latest within 7 days | Resting HR, HRV, weight: newest sample in 7 days, keep its date, show "from Tue" when older than today. Sleep: last night, else none (do not carry old sleep into readiness). | S |
| 1.3 | 28-day on-device series | `HKStatisticsCollectionQuery` daily resting HR, sleep, steps. Keep per account on device. Gives trends and baselines with no upload. | M |
| 1.4 | Readiness without HRV | Personal ranges from 1.3: resting HR 7-day mean vs 28-day, last night's sleep vs 28-day mean, plus training load from `TrainingLoadCalculator`. Show words ("normal / take it easier") and the reasons. Need 5 of 7 and 14 of 28 days, else keep the current rule. Do not call it "Training Readiness". | M |
| 1.5 | Correct names | Add `restingHeartRate` and `steps`/`activeEnergy` fields; stop reusing `stress`, `mood`, `hydration`, `calories`. Coordinate with `coach_message` `pickRecord` (keep old keys until old builds age out). | M |
| 1.6 | Show it | Today: sleep + resting HR with delta. Recovery: replace empty HRV/Readiness tiles with sleep and resting HR trends when HRV is absent. Training Load screen: resting HR and sleep lines under load. Profile: rename to "Recovery trends", remove "Connect Garmin". Attribution "From Apple Health". | M |
| 1.7 | Cross-training in load | Import cycling and swimming workouts as load only, not as runs. Separate PR: it touches plan matching and history. | L |

Check copy in English and Hebrew, and RTL charts. No injury or medical claims.

Order: 1.0, 1.1, 1.2, 1.3, 1.4, 1.6, 1.5. Leave 1.7 out unless you ask.

## 5. Phase 2: history, analytics, coach (SENSITIVE)

You apply production migrations. Nothing here runs without your yes.

### 5.1 Table (size M)

New table `daily_health_metrics`. Do not write Health data into `garmin_daily_metrics`: it is keyed on a legacy bigint `user_id`, it feeds Garmin attribution, and Garmin data has its own rules.

```sql
create table public.daily_health_metrics (
  auth_user_id        uuid not null references auth.users(id) on delete cascade,
  date                date not null,              -- runner's local day; sleep = wake date
  source              text not null default 'apple_health' check (source in ('apple_health')),
  time_zone           text not null,
  resting_hr          smallint check (resting_hr between 25 and 150),
  sleep_duration_s    integer  check (sleep_duration_s between 0 and 57600),
  hrv_sdnn_ms         real     check (hrv_sdnn_ms between 1 and 400),
  steps               integer  check (steps >= 0),
  active_energy_kcal  real     check (active_energy_kcal >= 0),
  weight_kg           real     check (weight_kg between 25 and 300),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  primary key (auth_user_id, date, source)
);
alter table public.daily_health_metrics enable row level security;
create policy daily_health_metrics_own on public.daily_health_metrics
  for all to authenticated
  using (auth_user_id = (select auth.uid()))
  with check (auth_user_id = (select auth.uid()));
revoke all on public.daily_health_metrics from anon;
```

- No coach policy. A linked coach cannot read it (the app already promises "Not shared: health data", `Services/Coach/CoachLinkService.swift:475`).
- Add an `updated_at` trigger in the real migration.
- Add the table to `supabase/functions/delete_account/index.ts` (list near `:80-102`) in the same release.
- Migration goes in iOS `supabase/migrations/` and is mirrored in the web repo.

### 5.2 Dedupe with Garmin (size S)

View `daily_recovery_metrics` with `security_invoker = true`: full join on `(auth_user_id, date)` of `garmin_daily_metrics_deduped` and this table. Per field: direct Garmin value wins when present, else Apple Health. Return a `_source` column per field so attribution stays correct. Never average two sources. Keep HRV sources apart (Garmin RMSSD and Apple SDNN are not comparable).

### 5.3 Upload and backfill (size M)

- Only after the runner turns on the consent switch (default off).
- On opt-in: 90 days of daily buckets, batched upsert on the primary key.
- Then: re-upsert the last 7 days on each foreground refresh (late Garmin writes).
- Recheck the signed-in account before every write, as the workout import does.
- Switch off: delete all the runner's rows, stop uploading.
- HealthKit cannot tell you read access was denied. Treat "no data" as unknown, and never overwrite a stored value with null.

### 5.4 Trends screens (size M)

28 and 90 day resting HR, sleep, weight (weight opt-in, hidden by default), with the personal range band and load beside them. Empty states say which data is missing.

### 5.5 Coach context (size M, sensitive)

Send derived summaries, not rows: `resting_hr_delta_bpm`, `sleep_7d_avg_h`, `sleep_vs_usual_h`, `signals_count`, `data_age_days`. No weight unless the runner asks about it. Gate all of it on the same switch. Stop persisting health fields in `conversation_messages.metadata`: strip them before the insert at `coach_message/index.ts:391`.

### 5.6 Not in Phase 2

HR streams and time in zones (separate consent item in spec 6.2), server-side readiness, coach-visible health data.

## 6. Privacy

| Item | Rule | Size |
|---|---|---|
| Isolation | RLS per `auth.uid()`, per-account local storage, two-account test before release | S |
| PostHog | Yes/no flags only, for example `has_sleep`, `has_resting_hr`, `health_sharing_on`. No values, deltas, scores or weight. Today's `healthkit_*` events send counts, coarse source class and error strings only (`Services/Analytics/AnalyticsEvents.swift:633-662`). Add a test that rejects health keys. | S |
| App Store privacy label | `PrivacyInfo.xcprivacy` already declares Health, linked, not tracking, app functionality. No new category expected. Confirm App Store Connect answers match (not checked). Never add an analytics purpose to Health. | S |
| Usage string | `RunSmartInfo.plist:39` must name each new type (resting heart rate; cycling and swimming workouts if 1.7). Weight is already named. | S |
| Privacy policy | Must say health summaries are stored, sent to the AI provider, how long, and how to delete. Needed before 5.3, and arguably now because of B4. Live policy not checked. | S |
| Apple 5.1.3, GDPR art. 9 | No advertising or data-mining use. Explicit, revocable consent for upload. | n/a |
| Garmin via Health | Health data keeps "Apple Health" attribution (current policy, `HealthKitSyncService.swift` snapshot note). Do not label it Garmin without a new brand decision. | n/a |

## 7. Open questions for you

| # | Question | My recommendation |
|---|---|---|
| Q1 | B4: stop saving Health values in chat metadata, and gate sending them to the AI behind the switch? | Yes. Stop saving now (small function change, needs a deploy). Gate sending with 5.5. |
| Q2 | Do B1 to B3 as their own fix release before Phase 1? | Yes. |
| Q3 | One consent switch for daily health history, or per type? | One, default off (matches your D10 recommendation; approval of D10 itself not found). |
| Q4 | Is the migration freeze from 2026-11-29 still on? | Unknown. Coach migrations were applied 2026-12-08, so check before planning 5.1. |
| Q5 | Read weight into trends? | Only as opt-in, hidden by default. |
| Q6 | Cycling and swimming in training load (1.7)? | Later. |
| Q7 | Does the observed Garmin connection belong to the test account [REDACTED-account]? | If so, verify B2 on that device. |
| Q8 | Retention for daily rows? | Keep while the account and switch are on. Delete on switch off or account deletion. |

## Not verified

- Nothing run on a device or simulator. B1 to B3 are code reading.
- What Garmin Connect actually writes to Health is taken from your list.
- App Store Connect privacy answers, live privacy policy, feature flag values, deployed version of `coach_message`.
