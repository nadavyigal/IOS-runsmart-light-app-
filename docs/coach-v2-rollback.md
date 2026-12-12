# Coach Experience v2: kill switch and rollback runbook

**Owner:** Nadav. Agents never run anything in this file against production.
**Created:** 2026-11-21 by story C7.0 (C7.12 folded in). Every later v2 migration PR adds its row and its batch section here.
**Source of truth for the switch:** `supabase/migrations/20261121100000_coach_v2_gate.sql`.

## 1. First move on a bad pilot day: flip the flag

Run these in the Supabase SQL editor for the production project. Each is one statement and needs no build.

Turn every v2 coach feature off:

```sql
update public.runtime_flags set enabled = false, updated_at = now(), note = 'off: <reason>' where key = 'coach_v2';
```

Turn it back on:

```sql
update public.runtime_flags set enabled = true, updated_at = now(), note = null where key = 'coach_v2';
```

Narrower switches (they leave the rest of v2 running):

```sql
-- Stop coach pushes only. Queued and deferred rows are kept and send when it is back on.
update public.runtime_flags set enabled = false, updated_at = now() where key = 'coach_v2_push';
-- Pause AI drafting and weekly summaries only.
update public.runtime_flags set enabled = false, updated_at = now() where key = 'coach_v2_ai';
```

Check the current values:

```sql
select key, enabled, updated_at, note from public.runtime_flags order by key;
```

### What happens when `coach_v2` is off

| Where | Effect | How fast |
|---|---|---|
| Server | `link_is_v2` returns false for every pair. v2 read RPCs return zero rows, v2 write RPCs raise `v2_unavailable`. | Next call, right away |
| Edge Functions | Functions that need the flag exit with 200 and log `skipped_kill_switch` (`supabase/functions/_shared/flags.ts`). Nothing is sent or deleted. | Next invocation |
| App | Shows the 1.2.6 coach UI. A pilot coach whose build would have v2 sees one line on the roster: "Some coach tools are paused for now." Queued outbox items stay queued. Solo users see nothing new. | Next foreground after the 15-minute flag cache expires |

The server side is the real gate, so data stops flowing at once even while an app still shows v2 for up to 15 minutes.

### When the switch is back on

The server answers at once. Apps keep reporting `coach_v2 = true` while the switch is off (they report what the build can do, and the server applies the switch), so every pair is v2 again right away on the server, including athletes who have not opened the app. Each app shows v2 again on its next foreground after its 15-minute cache. Outbox items flush from that point.

## 2. Pilot coach allowlist (decision N1 = B)

App Store builds turn v2 on only for coaches in `coach_v2_pilot_coaches` and for athletes with an active link to one. TestFlight and Debug builds do not need the list. The table ships empty. Add coaches only after TF-1a passes.

Find a coach's user id by email:

```sql
select u.id, u.email, cp.display_name
from auth.users u join public.coach_profiles cp on cp.user_id = u.id
where u.email = '<coach email>';
```

Add a pilot coach:

```sql
insert into public.coach_v2_pilot_coaches (coach_id) values ('<coach user id>') on conflict (coach_id) do nothing;
```

Remove a pilot coach (their App Store pairs turn off on the next server call; their apps follow within 15 minutes):

```sql
delete from public.coach_v2_pilot_coaches where coach_id = '<coach user id>';
```

List pilot coaches:

```sql
select p.coach_id, cp.display_name, p.added_at
from public.coach_v2_pilot_coaches p left join public.coach_profiles cp on cp.user_id = p.coach_id
order by p.added_at;
```

See which of a coach's athletes are v2-capable (the same data the roster line uses):

```sql
select l.athlete_id, c.coach_v2, c.channel, c.app_version, c.build, c.updated_at
from public.coach_athlete_links l left join public.client_capabilities c on c.user_id = l.athlete_id
where l.coach_id = '<coach user id>' and l.status = 'active';
```

## 3. Rollback files, one section per batch

Rules for every batch:

1. Flip the flag first (section 1). Most problems end there.
2. Roll back only the newest batch first, newest file first. Never roll back a batch while a later one is applied.
3. Rollback files live in `supabase/rollback/`, never in `supabase/migrations/`. They drop triggers, then functions, then policies, then new tables. They keep new columns on existing tables.
4. After a rollback, the migration can be applied again. It is idempotent and keeps the rows the rollback kept.

### Batch A (R1: coach sees how athletes feel)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261121100000_coach_v2_gate.sql` (M0 + M0b) | C7.0 + C7.12 | `supabase/rollback/20261121100000_coach_v2_gate.sql` | written (draft PR) |
| `20261121110000_coach_consent_v2.sql` (M5a) | C7.8 | `supabase/rollback/20261121110000_coach_consent_v2.sql` | written (draft PR) |
| `20261121120000_athlete_run_sharing.sql` (M1a) | C7.3 | `supabase/rollback/20261121120000_athlete_run_sharing.sql` | merged (iOS #238, web #171); not applied |
| `20261121130000_coach_last_seen_and_events.sql` (M3) | C7.2 | `supabase/rollback/20261121130000_coach_last_seen_and_events.sql` | merged (iOS #239, web #172); not applied |
| `20261121150000_athlete_run_flags.sql` (M1b) | C7.4 | `supabase/rollback/20261121150000_athlete_run_flags.sql` | merged (iOS #242, web #173); not applied |
| `20261121160000_coach_link_end.sql` (M5b) | C7.11 | `supabase/rollback/20261121160000_coach_link_end.sql` | merged (iOS #244, web #175); not applied |
| `20261121170000_coach_milestones.sql` (M13, only if needed) | C7.16 | added by C7.16 | not written |
| `20261121180000_coach_feedback_replies.sql` (M4, renamed from `20261121140000`) | C7.7 | `supabase/rollback/20261121180000_coach_feedback_replies.sql` | written (draft PR) |

#### M0: `20261121100000_coach_v2_gate.sql`

1. **Flag to flip first:** `coach_v2` to false.
2. **Safe with the flag off:** every pair is non-v2 on the server. Capability reports keep arriving, so the server knows which clients are v2 when the flag returns. The pilot list and the flag values are untouched. No athlete data is shared through v2 while the flag is off.
3. **Rollback file:** `supabase/rollback/20261121100000_coach_v2_gate.sql`. It drops the five functions (`coach_v2_roster_status`, `link_is_v2`, `coach_v2_pilot_access`, `get_runtime_flags`, `report_client_capabilities`). It keeps the three tables and their rows: `client_capabilities`, `runtime_flags`, `coach_v2_pilot_coaches`. RLS stays on and clients keep no write access. Dropping the tables is a commented, optional step at the end of the file; export first if you ever run it.
4. **When not to roll back:** while any later v2 migration is applied. Every later v2 RPC calls `link_is_v2`, so dropping it breaks them. Flip `coach_v2` instead.
5. **After the rollback, the app:** fails its flag read, treats v2 as off, and shows the 1.2.6 coach UI in every build. Nothing else changes for users.
6. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-21: the rollback dropped all five functions, kept the pilot row and a flag value set to false, and a re-apply restored the functions without changing either.

#### M5a: `20261121110000_coach_consent_v2.sql`

1. **Flag to flip first:** `coach_v2` to false. With it off, `my_coach_consent_status` reports no P9 and no sharing, `ack_coach_consent` raises `v2_unavailable`, `coach_v2_sharing_allowed` is false for every pair, and the join screen shows the A3 copy (`coach_invite_consent_version` returns 1).
2. **Safe with the flag off:** every ack already given stays in `coach_athlete_links` (`consent_version`, `consent_acknowledged_at`). Athletes who have not acked see P9 again when the flag returns. Joins keep working: 1.2.6 and flag-off clients use Story 1.3's `join_coach`.
3. **Rollback file:** `supabase/rollback/20261121110000_coach_consent_v2.sql`. It restores Story 1.3's `join_coach` body (same signature, same payload), then drops `my_coach_consent_status`, `ack_coach_consent`, `coach_invite_consent_version`, `join_coach_v2` and `coach_v2_sharing_allowed`. It keeps both columns, their values and both check constraints. Dropping the columns is a commented, optional step that deletes every ack; export first if you ever run it.
4. **When not to roll back:** while M1a (`20261121120000_athlete_run_sharing.sql`) or any later file that calls `coach_v2_sharing_allowed` is applied. Roll those back first, or flip `coach_v2` instead.
5. **After the rollback, the app:** v2 builds fail the status read, so P9 never shows; the join screen falls back to the A3 copy and `join_coach`. 1.2.6 apps see no change.
6. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-22: with an acked link in place, the rollback dropped the five functions, kept the link's `consent_version = 2` and its ack time, and the restored `join_coach` joined a new athlete at consent v1 with the Story 1.3 payload. Re-applying the migration kept the ack unchanged, and `coach_consent_v2.sql` passed again.

#### M1a: `20261121120000_athlete_run_sharing.sql`

1. **Flag to flip first:** `coach_v2` to false. With it off, `coach_get_athletes_runs` keeps returning runs exactly as Story 2.2 did, but `rpe` is null and `has_note` is false; `coach_get_run_notes` returns zero rows; the athlete's effort and note writes raise `v2_unavailable`, so the app keeps them queued. Hiding a note still works.
2. **Safe with the flag off:** every effort and note already synced stays in `runs`, unreadable by any coach. Changes made while the flag is off wait on the athlete's phone and flush when it returns. A note hidden while the flag is off stays hidden after.
3. **Rollback file:** `supabase/rollback/20261121120000_athlete_run_sharing.sql`. It restores Story 2.2's ten-column `coach_get_athletes_runs` and Story 1.5's `purge_coach_data_for_deleted_account`, then drops `coach_get_run_notes`, `athlete_set_run_note_hidden`, `athlete_set_run_note`, `athlete_set_run_rpe`, `athlete_sharing_ack_time` and `athlete_own_run_id`. It keeps `runs.rpe`, `runs.athlete_note`, `runs.note_hidden_from_coach`, their values and both check constraints. Dropping the columns is a commented, optional step that deletes every synced effort and note; export first if you ever run it.
4. **When not to roll back:** while M1b (`20261121150000_athlete_run_flags.sql`) or any later file that relies on these columns is applied. Roll those back first, or flip `coach_v2` instead. M5a (`coach_v2_sharing_allowed`) must stay applied while M1a is.
5. **After the rollback, the app:** v2 athlete apps get "function not found" on the sharing writes and keep them queued; coach apps read runs without effort or notes. 1.2.6 apps see no change.
6. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-22: with a run holding `rpe = 7`, a note and the hide flag, the rollback dropped the six functions, restored the ten-column `coach_get_athletes_runs` and the Story 1.5 purge, and kept all three values. Re-applying the migration kept the values unchanged and restored the functions.

#### M3: `20261121130000_coach_last_seen_and_events.sql`

1. **Flag to flip first:** `coach_v2` to false. With it off, `coach_roster_summary` and `coach_get_athlete_events` return zero rows (no "new" markers), and `coach_mark_athlete_seen` and `athlete_log_goal_change` raise `v2_unavailable` and write nothing.
2. **Safe with the flag off:** every seen time and every event stays. Apps keep queued seen and goal-change writes in their outbox and send them when the flag returns, so no goal change is lost. Coach Today falls back to the 1.2.6 roster.
3. **Rollback file:** `supabase/rollback/20261121130000_coach_last_seen_and_events.sql`. It drops `coach_roster_summary`, `coach_get_athlete_events`, `athlete_log_goal_change` and `coach_mark_athlete_seen`. It keeps both tables (`coach_athlete_seen`, `coach_athlete_events`) and their rows, with RLS on and no client access. Dropping the tables is a commented, optional step that deletes every seen time and event; export first if you ever run it.
4. **When not to roll back:** while M4, M1b, M5b or any later file that reads or writes `coach_athlete_events` or replaces `coach_roster_summary` is applied. Roll those back first, or flip `coach_v2` instead.
5. **After the rollback, the app:** v2 coach builds fail the counts read and show Coach Today without markers; seen and goal-change writes stay queued on the phone and are dropped after 14 days. 1.2.6 apps see no change.
6. **Account deletion:** both tables reference `auth.users` with `on delete cascade`, so `delete_account` (which deletes the auth user last) removes the rows. `purge_coach_data_for_deleted_account` is not replaced by M3.
7. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-22: `coach_last_seen.sql` and the M3 case in `kill_switch.sql` pass; the rollback dropped the four functions and kept a seen row and an event row; re-applying the migration restored the functions without changing either row, and `coach_last_seen.sql` passed again.

#### M1b: `20261121150000_athlete_run_flags.sql`

1. **Flag to flip first:** `coach_v2` to false. With it off, `coach_get_athlete_flags` returns zero rows, `coach_roster_summary` returns zero rows (so no flag count), and `athlete_flag_run` and `coach_resolve_flag` raise `v2_unavailable` and change nothing. `athlete_remove_flag` still works: removing is a privacy action, like hiding a note.
2. **Safe with the flag off:** every flag already sent stays in `athlete_run_flags`, unreadable by any coach. New flags and "Mark handled" taps wait in the phones' outboxes and send when the flag returns, so no pain flag is lost. The athlete still sees their own flags (owner select).
3. **Rollback file:** `supabase/rollback/20261121150000_athlete_run_flags.sql`. It restores C7.2's `coach_roster_summary` (same signature, `new_flags` 0) and C7.3's `purge_coach_data_for_deleted_account`, then drops `coach_resolve_flag`, `coach_get_athlete_flags`, `athlete_remove_flag` and `athlete_flag_run`. It keeps `athlete_run_flags` with every row, RLS on and its owner-select policy. A deleted athlete's flags still go, through the `on delete cascade` from `auth.users`.
4. **When not to roll back:** while M5b (`20261121160000_coach_link_end.sql`) or any later file that replaces `coach_roster_summary` or the purge, or reads `athlete_run_flags`, is applied. Roll those back first, or flip `coach_v2` instead. M1a and M3 must not be rolled back while M1b is applied: M1b calls M1a's `athlete_sharing_ack_time` and `athlete_own_run_id` and replaces M3's summary.
5. **After the rollback, the app:** v2 athlete apps get "function not found" on flag sends and removals and keep them queued (dropped after 14 days); v2 coach apps fail the flags read and show "Pain flags didn't load. Try again." on Coach Today. 1.2.6 apps see no change.
6. **Account deletion and link end:** the purge deletes the athlete's flags and clears `resolved_by` where the deleted user was the coach. Leaving or being removed keeps the rows; every coach read needs the flag's own link to be active, so the coach sees none of them, and a rejoin (a new link row) does not bring them back. `leave_coach` is not replaced.
7. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-22: `athlete_run_flags.sql` and the M1b case in `kill_switch.sql` pass, and `coach_last_seen.sql` and `athlete_run_sharing.sql` still pass with M1b applied; the rollback dropped the four functions, kept a flag row, RLS and the policy, restored C7.2's summary and C7.3's purge, and a re-apply restored the functions.

#### M5b: `20261121160000_coach_link_end.sql`

1. **Flag to flip first:** `coach_v2` to false. With it off, the removed athlete's one-time line is hidden (`my_coach_link_notice` returns zero rows, `mark_link_notice_seen` raises `v2_unavailable`). Removal (`coach_remove_athlete`) and leaving (`leave_coach`) keep working on purpose: the switch never blocks ending a link.
2. **Safe with the flag off:** every ended link keeps `ended_by` and `ended_notice_seen_at`, and every `left` / `removed` event stays in `coach_athlete_events`. A line not seen while the flag is off shows once when it is back on. 1.2.6 athletes leave exactly as before.
3. **Rollback file:** `supabase/rollback/20261121160000_coach_link_end.sql`. It restores Story 1.5's `leave_coach` body (same signature, void return, same errors), then drops `coach_remove_athlete`, `mark_link_notice_seen`, `my_coach_link_notice`, `coach_link_notice_allowed` and `end_coach_link`. It keeps both columns, their values and the `ended_by` check. Dropping the columns is a commented, optional step that deletes who ended each link; export first if you ever run it.
4. **When not to roll back:** while M6b (`20261127110000_coach_plan_locks.sql`) or M7 is applied: both replace `end_coach_link`. Roll those back first, or flip `coach_v2` instead. M3 must stay applied while M5b is (the link end writes `coach_athlete_events`).
5. **After the rollback, the app:** v2 coach builds get "function not found" from Remove {Athlete} and show the remove error; the athlete stays linked. v2 athlete builds fail the notice read and show nothing. 1.2.6 apps see no change.
6. **Account deletion:** both columns live on `coach_athlete_links`, which `purge_coach_data_for_deleted_account` already deletes. M5b does not replace the purge.
7. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-22: `coach_link_end.sql`, the M5b case in `kill_switch.sql` and Story 1.5's `leave_coach.sql` (run with M5b on top) pass. With a removed link in place, the rollback dropped the five functions and kept `ended_by = 'coach'`; the restored `leave_coach` ended another link with `ended_by` left null. Re-applying the migration kept the values and the unseen line showed again.

#### M4: `20261121180000_coach_feedback_replies.sql`

1. **Flag to flip first:** `coach_v2` to false. With it off, `coach_get_feedback_replies` returns zero rows, `coach_roster_summary` returns zero rows (so no reply count), `coach_mark_reply_read` marks nothing, and `athlete_reply_to_feedback` raises `v2_unavailable` and stores nothing. `my_feedback_replies` still works: it is the athlete's own text.
2. **Safe with the flag off:** every reply already sent stays in `coach_feedback_replies`, unreadable by any coach. New replies wait in the athletes' outboxes ("Waiting to send") and send when the flag returns, so no reply is lost. The athlete still sees their own replies.
3. **Rollback file:** `supabase/rollback/20261121180000_coach_feedback_replies.sql`. It restores C7.4's `coach_roster_summary` (same signature, `new_replies` 0) and C7.4's `purge_coach_data_for_deleted_account`, then drops `coach_mark_reply_read`, `coach_get_feedback_replies`, `my_feedback_replies` and `athlete_reply_to_feedback`. It keeps `coach_feedback_replies` with every row, RLS on and its owner-select policy. A deleted user's replies still go, through the `on delete cascade` from `auth.users` and from `coach_feedback`.
4. **When not to roll back:** while any later file that replaces `coach_roster_summary` or the purge, or reads `coach_feedback_replies`, is applied. Roll those back first, or flip `coach_v2` instead. M1a, M3 and M1b must not be rolled back while M4 is applied: M4 calls M1a's `athlete_sharing_ack_time` and replaces M1b's summary and purge.
5. **After the rollback, the app:** v2 athlete apps get "function not found" on reply sends and keep them queued (dropped after 14 days); replies already on the phone stay readable there. v2 coach apps fail the replies read and show notes without replies. 1.2.6 apps see no change.
6. **Account deletion and link end:** the purge deletes the user's replies and the replies on a deleted coach's notes. Leaving or being removed keeps the rows; every coach read needs the reply's own link to be active, so the coach sees none of them, and a rejoin (a new link row) does not bring them back. `leave_coach` is not replaced.
7. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-22: `coach_feedback_replies.sql` and the M4 case in `kill_switch.sql` pass, and `athlete_run_flags.sql`, `coach_last_seen.sql`, `athlete_run_sharing.sql`, `coach_consent_v2.sql`, `client_capabilities.sql`, `coach_feedback.sql`, `athlete_feedback_read.sql` and `coach_welcome_note.sql` still pass with M4 applied; the rollback dropped the four functions, kept a reply row, RLS and the policy, restored C7.4's summary and purge (identical function definitions), and a re-apply restored the functions and kept the row.

### Batch B (R2: coach gets told)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261122100000_push_tokens_and_prefs.sql` (M2a) | C7.10 | `supabase/rollback/20261122100000_push_tokens_and_prefs.sql` | merged (iOS #248, web #178); not applied |
| `20261122110000_notification_log_and_deferred.sql` (M2b) | C7.5 | `supabase/rollback/20261122110000_notification_log_and_deferred.sql` | merged (iOS #250, web #180); not applied |
| `20261122120000_workout_adherence_state.sql` | C7.6 | `supabase/rollback/20261122120000_workout_adherence_state.sql` | written (draft PR) |

First move: `coach_v2_push` to false. Senders keep their queue.

#### M2a: `20261122100000_push_tokens_and_prefs.sql`

1. **Flag to flip first:** `coach_v2_push` to false (stops every sender; queued rows wait). For a wider problem, `coach_v2` to false: the app then shows the 1.2.6 coach UI and makes no token or prefs call at all. M2a's functions do not read the flags themselves: a token or a prefs row shares nothing with anyone, and the senders apply the switch at send time.
2. **Safe with the flag off:** every token and every prefs row stays. Devices keep their tokens, so pushes reach them again as soon as the flag is back on, with no re-prompt.
3. **Rollback file:** `supabase/rollback/20261122100000_push_tokens_and_prefs.sql`. It drops `register_push_token`, `unregister_push_token`, `my_notification_prefs`, `set_notification_time_zone`, `update_notification_prefs` and the internal `notification_time_zone_ok`. It keeps both tables (`push_tokens`, `notification_prefs`) with every row, RLS on and their owner-select policies. Dropping the tables is a commented, optional step that deletes every device token and every user's settings; export first if you ever run it.
4. **When not to roll back:** while M2b (`20261122110000_notification_log_and_deferred.sql`) or any later file or Edge Function that reads `push_tokens` or `notification_prefs` is applied or deployed. Roll those back first, or flip `coach_v2_push` instead.
5. **After the rollback, the app:** v2 apps get "function not found" on token registration and the prefs read, keep the token on the phone and retry on the next foreground. Nothing is shown to the user. Sign-out still works; the unregister call fails quietly and the stale row moves to the next account that registers that device. 1.2.6 apps see no change.
6. **Account deletion:** both tables reference `auth.users` with `on delete cascade`, so `delete_account` (which deletes the auth user last) removes the rows. `purge_coach_data_for_deleted_account` is not replaced by M2a.
7. **APNs secrets:** `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY`, `APNS_BUNDLE_ID` are Edge Function secrets Nadav sets. Removing them makes `_shared/apns.ts` refuse to send (`apns_not_configured`) without touching any row. `push_selftest` is dev-only and is not in any deploy script.
8. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-23: `push_tokens_and_prefs.sql` passes (migration applied twice first); with a token and a changed prefs row in place, the rollback dropped the six functions and kept both rows, RLS and both policies; a re-apply restored the functions and kept both rows unchanged.

#### M2b: `20261122110000_notification_log_and_deferred.sql`

1. **Flag to flip first:** `coach_v2_push` to false. `coach_notify` then sends nothing, holds nothing new and deletes nothing: every row in `deferred_pushes` waits, and goes out at the next flush after the flag is back on if its link is still active and v2. With `coach_v2` off the result is the same (the function needs both flags), so held rows are never dropped by the kill switch.
2. **Safe with the flag off:** both tables keep every row. No client reads them. Webhook events that arrive while the flag is off are not held (the function returns `skipped_kill_switch`); the app still shows the runs, flags, notes and replies as "new" (C7.2).
3. **Rollback file:** `supabase/rollback/20261122110000_notification_log_and_deferred.sql`. Unschedule `coach_notify_flush` and delete the four `coach_notify_*` webhooks first (`docs/coach-v2-batch-b-runbook.md` section 7). It drops `coach_notify_claim`, `coach_notify_defer` and `coach_notify_link_state`. It keeps `coach_notification_log` and `deferred_pushes` with every row, RLS on, no policy and no client grant. Dropping the tables is a commented, optional step that deletes the push metrics and every held push.
4. **When not to roll back:** while C7.6 (`coach_evening_summary`) or any later sender that writes `coach_notification_log` is deployed. Undeploy those first, or flip `coach_v2_push` instead. M2a must stay applied while M2b is.
5. **After the rollback, the app:** nothing changes. No client calls these functions or reads these tables. Coaches and athletes get no coach push until the file is re-applied.
6. **Account deletion:** every user column (`recipient_id`, `athlete_id`, `coach_id`) references `auth.users` with `on delete cascade`, so `delete_account` (which deletes the auth user last) removes a deleted user's rows. `purge_coach_data_for_deleted_account` is not replaced by M2b.
7. **Link end:** leaving or a removal deletes nothing here (v1.3 §3.1). The flush re-checks each held row's `link_id` against the athlete's active link and the v2 gates, and drops the rows that fail (C7.5 AC9), so a rejoin never delivers old events.
8. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-23: `notification_log_and_deferred.sql` passes on top of the coach read fixture, every Batch A file and M2a (M2b applied twice first).

#### C7.6: `20261122120000_workout_adherence_state.sql`

1. **Flag to flip first:** `coach_v2_push` to false. `coach_evening_summary` then sends nothing, holds nothing new and deletes nothing: held summaries wait and go out at the next run after the flag is back on (as "Yesterday:" only until 20:00 the next day, then dropped as stale). To stop only the summary, unschedule `coach_evening_summary_hourly` (`docs/coach-v2-batch-b-runbook.md` section 7). Coaches can also turn it off themselves (T5 "Evening summary at 20:00").
2. **Safe with the flag off:** nothing to keep beyond M2b's rows. The file adds functions only: no table, column, policy or row.
3. **Rollback file:** `supabase/rollback/20261122120000_workout_adherence_state.sql`. Unschedule `coach_evening_summary_hourly` first. It drops `coach_evening_summary_counts`, `workout_adherence_state` and `workout_adherence_boundary`. Held summary rows (`deferred_pushes`, kind `coachEveningSummary`) and summary log rows stay.
4. **When not to roll back:** while `coach_evening_summary` is deployed with its cron scheduled; unschedule first. M2b and M2a must stay applied while this file is.
5. **After the rollback, the app:** nothing changes. No client calls these functions. Coaches get no evening summary until the file is re-applied; a tap on an old summary push still opens Coach Today filtered to "Missed today".
6. **Account deletion:** no user data here. A deleted coach's held summary and log rows go with M2b's `on delete cascade`.
7. **Server-only:** the three functions are revoked from `public`, `anon` and `authenticated` and granted to `service_role` only. `coach_evening_summary_counts` is security definer with `search_path = ''` and returns three integers, never a name.
8. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-23: `workout_adherence_state.sql` passes on top of the coach read fixture, every Batch A file, M2a and M2b (this file applied twice first).

### Names fix (outside the batches, 2026-11-26)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261126100000_coach_display_name.sql` | names fix | `supabase/rollback/20261126100000_coach_display_name.sql` | written; applied 2026-11-26 (prod 20261126140919) |

#### `20261126100000_coach_display_name.sql`

1. **Flag to flip first:** none. The file adds one RPC, `set_coach_display_name(text)`, that writes only the caller's own `coach_profiles.display_name`. It is not behind `coach_v2`.
2. **Safe with the flag off:** yes; nothing reads the flag.
3. **Rollback file:** `supabase/rollback/20261126100000_coach_display_name.sql`. It drops the function. Every name a coach saved stays in `coach_profiles.display_name`.
4. **When not to roll back:** while a released build shows Coach > menu > Your name; that screen then fails to save.
5. **After the rollback, the app:** Coach > Your name shows "Couldn't save your name". Athletes keep seeing the last saved coach name.
6. **Account deletion:** no new data. `coach_profiles` rows go with `delete_account` as before.
7. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-26: `coach_display_name.sql` passes on top of the coach read fixture, coach_role_and_invites, coach_athlete_links, leave_coach, coach_read_rpcs and 20261120100000_athlete_display_name_placeholder (this file applied twice first); the rollback dropped the function.

### Batch C (R3: coach builds workouts)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261127100000_coach_workout_locks.sql` (M6a; reserved as `20261201100000`, renamed unapplied because `check_migrations.py` rejects timestamps more than 24h ahead) | C8.1a | `supabase/rollback/20261127100000_coach_workout_locks.sql` | written; applied 2026-12-02 (prod ledger 20261127100000; first recorded as 20261202130811, re-versioned 2026-12-02) |
| `20261127110000_coach_plan_locks.sql` (M6b; reserved as `20261201110000`, renamed unapplied for the same reason) | C8.1b | `supabase/rollback/20261127110000_coach_plan_locks.sql` | written; applied 2026-12-02 (prod ledger 20261127110000; first recorded as 20261202131005, re-versioned 2026-12-02) |

Warning carried from v1.3 §3.7: once athletes have coach-published workouts, dropping the M6 triggers exposes them to the AI and to 1.2.6 writers. Flip `coach_v2` instead. Existing locks stay enforced by the triggers with the flag off. Unlocking is a separate Nadav-only script, `supabase/rollback/release_all_coach_locks.sql`, added by C8.1a.

#### `20261127100000_coach_workout_locks.sql`

1. **Flag to flip first:** `coach_v2` to false. Coach create / edit / move / delete then raise `v2_unavailable` and change nothing; the app keeps the edits queued. The trigger does not read the flag, so every locked row stays protected.
2. **Safe with the flag off:** yes. Solo users and unlocked rows behave exactly as before either way (`supabase/tests/coach_workout_locks.sql`, AC6).
3. **Rollback file:** `supabase/rollback/20261127100000_coach_workout_locks.sql`. It drops the trigger `workouts_protect_coach_rows`, the four coach write RPCs and the seven internal helpers (including `coach_workout_owner`). It keeps every new `workouts` column with its values, the partial indexes (locked plan-day, and `idx_workouts_coach_id` / `idx_athlete_plan_update_queue_coach_id`, which back the `coach_id` foreign keys that stay), and `athlete_plan_update_queue` with its rows. Re-applying the migration afterwards changes none of them.
4. **When not to roll back:** while M6b is applied (roll it back first), and while any athlete has a locked workout, unless you want those rows exposed: after the rollback the AI, 1.2.6 clients and the web sync can overwrite or delete them. Flip `coach_v2` instead.
5. **To unlock on purpose:** `supabase/rollback/release_all_coach_locks.sql` (owner role, SQL editor). It sets `locked = false` on every locked workout and, once M6b exists, `plans.coach_published = false`. It keeps the planned fields, `source`, `coach_id` and `coach_revision`, deletes nothing, prints counts before and after, and commits only if no row is still locked. To unlock one athlete, put their id on the `RELEASE_ATHLETE` line at the top of the file. The plan locks, the before count, the update, the plans block and the after check all use that one filter, so other athletes' locks never make it roll back. A workout's athlete is `coalesce(workouts.auth_user_id, plans.auth_user_id, plans.profile_id)`, as in the coach RPCs, so rows with a null `auth_user_id` are released too. It locks the affected plans `FOR UPDATE` before touching workouts (the coach RPCs' lock order), so it waits for a running coach write instead of deadlocking with it. Tested by `supabase/tests/coach_lock_release.sh` (a CI db matrix row).
6. **After the rollback, the app:** v2 coach screens that write workouts fail with "function not found" and keep the edits queued. Athletes keep seeing coach workouts. 1.2.6 apps see no change.
7. **Account deletion:** an athlete's delete works as before: `delete_account` deletes `workouts` with the service role, which the trigger allows, and FK cascades pass. A coach's delete sets `workouts.coach_id` to null on their rows (ON DELETE SET NULL, let through by the trigger as a referential action); those rows stay locked coach rows until M6b's lock release or `release_all_coach_locks.sql`. `athlete_plan_update_queue` rows go with the athlete (`on delete cascade`); a deleted coach's `coach_id` there becomes null.
8. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-27: the migration applied twice, then `coach_workout_locks.sql` and `kill_switch.sql` passed; with two locked rows, an owner UPDATE without the setting changed nothing, `release_all_coach_locks.sql` unlocked both (counts 2 then 0) and kept their plan; the rollback left 0 triggers, 0 M6a functions, all 9 columns, the queue table and both coach rows; the migration then re-applied cleanly. Re-verified after the Codex review fixes (P1-a link lock, P1-b id, P2-a plan lock, P2-b unlock filter): both suites pass; `coach_workout_locks_race.sh` passes all 4 two-connection cases; the single-athlete release unlocked athlete X (2 rows) and left athlete Y's lock in place, then the all-athletes release unlocked the rest (1 then 0). Re-verified after the second Codex review (auth.users lock 0, unlock-script lock order and null owner, race waits checked in pg_stat_activity): both suites pass, `coach_workout_locks_race.sh` 5/5 and `coach_lock_release.sh` 3/3 pass; against the previous head, race case 5 hit `deadlock detected` and the release test failed its lock-order check.

#### `20261127110000_coach_plan_locks.sql`

1. **Flag to flip first:** `coach_v2` to false. `athlete_change_coach_workout` then raises `v2_unavailable` and changes nothing; the app keeps the skip or move queued. The plans trigger does not read the flag, so published plans and plans with locked future rows stay protected. `athlete_replace_training_plan` and every link end (`leave_coach`, `coach_remove_athlete`) keep working with the flag off, and the link end still releases the locks (`kill_switch.sql`).
2. **Safe with the flag off:** yes. Solo users and unlocked plans behave exactly as before either way (`supabase/tests/coach_plan_locks.sql`, AC6).
3. **Rollback file:** `supabase/rollback/20261127110000_coach_plan_locks.sql`. Roll it back **before** M6a's. It drops the triggers `plans_protect_coach_plans` and `coach_links_release_locks_on_delete`, the two athlete RPCs and the two helpers, and restores `end_coach_link`, `leave_coach` and `coach_remove_athlete` to their M5b bodies and `replace_group_training_plan` to its Story 1.8 body, with their grants. It keeps `plans.coach_published` and `plans.coach_id` with their values, every `coach_athlete_events` row and every workout's athlete-change columns. Re-applying the migration afterwards changes none of them.
4. **When not to roll back:** while any athlete has a published plan or locked future rows, unless you want them exposed: after the rollback, `persistGeneratedPlan`, 1.2.6 clients and the web sync can deactivate or delete those plans (a plan delete cascades to its locked workouts), and ending a link no longer unlocks rows. Flip `coach_v2` instead. While M7 is applied, roll M7 back first (it replaces `end_coach_link` again).
5. **To unlock on purpose:** `supabase/rollback/release_all_coach_locks.sql`, as for M6a. With M6b applied, ending one athlete's link (`coach_remove_athlete` as the coach) unlocks that athlete's future rows and clears their `coach_published`.
6. **After the rollback, the app:** v2 athletes get "function not found" on skip, move and plan replacement and keep them queued. Plan regeneration through the old direct path works again. 1.2.6 apps see no change.
7. **Account deletion:** an athlete's delete works as before: `delete_account` deletes `plans` with the service role, which the trigger allows, and FK cascades pass. A coach's delete removes their links (in `purge_coach_data_for_deleted_account`, or by FK cascade from `coach_profiles`); the `coach_links_release_locks_on_delete` trigger then unlocks each athlete's future rows and clears `coach_published`, and `plans.coach_id` becomes null (ON DELETE SET NULL, let through by the trigger). A row left locked with `coach_id` null by a coach deleted before M6b is unlocked when that athlete's link ends.
8. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-11-27: the migration applied twice on top of M6a, then `coach_plan_locks.sql`, `kill_switch.sql`, `coach_link_end_after_m6b.sql` (C7.11 parity) and `coach_workout_locks.sql` passed; the rollback left 0 M6b triggers and functions, both `plans` columns, the M5b `end_coach_link` and the Story 1.8 `replace_group_training_plan` with their grants; `coach_link_end.sql` passed after the rollback; the migration then re-applied cleanly and the parity suite passed again; the M6b then M6a rollbacks ran in order and `coach_link_end.sql` still passed. Two-connection `supabase/tests/coach_plan_locks_race.sh` (manual) passed 7/7: the athlete RPCs and `leave_coach` / `coach_remove_athlete` wait at the coach's `auth.users` row before locking a plan or workout, a coach account delete and a plan replacement finish in either order without a deadlock, and a racing skip retry returns `duplicate`.

### Own-workout add (outside the batches, 2026-12-07)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261207120000_athlete_add_own_workout.sql` | P4.6 follow-up (#294 review), not phase 4 | `supabase/rollback/20261207120000_athlete_add_own_workout.sql` | **applied to production 2026-12-08** on founder yes (dxqglotcyirxzyqaxqln; ledger `20261207120000`) |

#### `20261207120000_athlete_add_own_workout.sql`

1. **Flag to flip first:** none. The function writes only the caller's own active plan and is not behind `coach_v2`. A runner with no coach uses it too.
2. **Safe with the flag off:** yes; nothing reads the flag. Its rows are ordinary unlocked AI workouts.
3. **Rollback file:** `supabase/rollback/20261207120000_athlete_add_own_workout.sql`. It drops the function. Every row it wrote stays. Batch C is not touched.
4. **When not to roll back:** no dependency; nothing else calls it. Rolling it back only brings the two-request client path back (not atomic against a coach write on the same day).
5. **After the rollback, the app:** gets PGRST202 from `athlete_add_own_workout` and falls back to the P4.6 client path silently. Older builds see no change.
6. **Account deletion:** no new data. Rows go with `workouts` as before.
7. **Verified:** not run locally (no Docker daemon on the writing machine on 2026-12-07). CI runs `athlete_add_own_workout` and `athlete_add_own_workout_race` on a throwaway database (the migration applied twice first).

### Batch D (R4: AI drafts and publish)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261209150000_coach_plan_versions.sql` (M7) | C8.6 (and the C8.7 publish contract) | `supabase/rollback/20261209150000_coach_plan_versions.sql` | applied 2026-12-10 (prod 20261210111522) |
| `20261209160000_coach_plan_review_publish.sql` (M7b) | C8.7 | `supabase/rollback/20261209160000_coach_plan_review_publish.sql` | written, not applied |

#### `20261209150000_coach_plan_versions.sql`

1. **Flag to flip first:** `coach_v2_ai` to false. `coach_save_ai_plan_draft` then raises `ai_paused` and writes nothing; existing drafts stay and can still be reviewed, discarded and published. To stop publish too, flip `coach_v2`: save, publish and `coach_get_plan_version` raise `v2_unavailable`, and `coach_get_open_draft` returns null. To stop new AI drafts without the pause copy, set the cap to 0: `update public.runtime_settings set value = 0, updated_at = now() where key = 'coach_ai_draft_daily_cap';` (default 5; the same line changes it).
2. **Safe with the flag off:** yes. Drafts are invisible to athletes either way (INV-1: no athlete policy, no client grant on the version workouts). Published plans stay locked by the M6 triggers, which do not read the flags.
3. **Rollback file:** `supabase/rollback/20261209150000_coach_plan_versions.sql`. Roll it back **before** M6b's. It drops the seven M7 functions and the `coach_plan_versions_select_own` policy and client grant, and restores `end_coach_link` to its M6b body and `purge_coach_data_for_deleted_account` to its C7.7 body. It keeps `coach_plan_versions`, `coach_plan_version_workouts`, `runtime_settings` and `coach_ai_draft_usage` with their rows, their indexes, and the `workouts.published_version_id` foreign key. Re-applying the migration changes none of them.
4. **When not to roll back:** while coaches rely on drafts. After the rollback, ending a link no longer deletes that coach's drafts (D14 / PRD FR-5). They stay unreadable by any client, and the rollback file has the owner-only `delete` that removes drafts whose link has ended. Published plans are not affected: they live in `plans` and `workouts` and stay locked (M6b).
5. **After the rollback, the app:** v2 coach screens get "function not found" on drafting, opening a draft and publishing. Athletes see no change, because they read only `plans` and `workouts`. 1.2.6 apps see no change.
6. **Account deletion:** `purge_coach_data_for_deleted_account` (called by `delete_account`) deletes every version where the user is the coach or the athlete (their workouts cascade) and the user's AI draft counter. Workouts that pointed at a deleted version keep their rows with `published_version_id` null (ON DELETE SET NULL, which M6a's trigger lets through as a referential action). After a rollback, the user columns still cascade from `auth.users`, which `delete_account` deletes last.
7. **Verified:** on a throwaway local Postgres (supabase/postgres 17.6.1.158), 2026-12-09. The migration applied twice on top of Batch C, `20261203120000` and `20261207120000`. Then `coach_plan_versions.sql`, `coach_link_end_after_m7.sql` (C7.11 parity with the drafts tables) and `coach_plan_locks.sql` passed. `coach_link_end.sql` and `coach_link_end_after_m6b.sql` still pass without M7. The rollback ran, `coach_link_end_after_m6b.sql` passed on the restored M6b `end_coach_link`, the migration re-applied cleanly and `coach_link_end_after_m7.sql` passed again. Mutation checks: an `end_coach_link` without the draft delete fails both suites (AC9), and a save that rewrites one athlete workout fails INV-2. Not run: a two-connection race suite for save / publish / link end (the lock order is documented in the migration header).

### Batch E (clubs and broadcasts)

| File | Story | Rollback file | Status |
|---|---|---|---|
| `20261209140000_coach_groups.sql` (M11) | C8.14 | `supabase/rollback/20261209140000_coach_groups.sql` | written (C8.14 PR); not applied |
| `20261209155000_coach_broadcasts.sql` (M9) | C8.12 | `supabase/rollback/20261209155000_coach_broadcasts.sql` | applied 2026-12-10 (prod 20261210121317) |

#### M11: `20261209140000_coach_groups.sql`

1. **Flag to flip first:** none required. Clubs are not behind `coach_v2`, but roster v2 features still respect the flag as today.
2. **Safe with the flag off:** yes. `coach_groups` rows stay; legacy Plan Mode RPCs are replaced but mirrored from the default club. Apps without the clubs UI keep using Story 1.7 paths when M11 is not applied.
3. **Rollback file:** `supabase/rollback/20261209140000_coach_groups.sql`. Restores Story 1.7 / 1.8 / M5a function bodies, drops club RPCs, reinstates one-active-invite-per-coach (deactivating extra club invites first). Keeps `coach_groups`, `group_id` columns and values.
4. **When not to roll back:** while M9 (`coach_broadcasts`, C8.12) is applied — it reads `coach_groups` and link `group_id`. Roll M9 back first.
5. **After the rollback, the app:** club screens fail load; join consent drops the club line; Plan Mode locks again at the RPC. Default-club invite through Story 1.7 keeps working.
6. **Verified:** CI runs `supabase/tests/coach_groups.sql` on a throwaway database (migration applied twice, then test).

#### M9: `20261209155000_coach_broadcasts.sql`

1. **Flag to flip first:** none required to apply the file. Pushes still need `coach_v2` and `coach_v2_push`, the same as other coach notifications.
2. **Safe with the flag off:** yes. The tables stay. Clients that call the RPCs before the file is applied get "function not found" and show no messages.
3. **Rollback file:** `supabase/rollback/20261209155000_coach_broadcasts.sql`. Restores C7.7's `purge_coach_data_for_deleted_account` and drops the broadcast RPCs. Keeps `coach_broadcasts`, `coach_broadcast_reads` and their rows.
4. **When not to roll back:** no later migration depends on it yet. Roll this file back before rolling back M11.
5. **After the rollback, the app:** the composer and the athlete lists get "function not found" and show nothing. A message already on the phone stays until the next refresh.
6. **Account deletion:** the migration's purge deletes the athlete's reads and the coach's messages. After rollback, deleting a coach still removes messages through the `coach_profiles` cascade, and deleting an athlete still removes their reads when `auth.users` goes.
7. **Verified:** CI runs `supabase/tests/coach_broadcasts.sql` on a throwaway database (migration applied twice, then test). Not applied to production or staging.

### Batches D, F and M10

Rows are added when Nadav picks those stories after TF-2.

## 4. Kill-switch drill (TF-1b)

Run once on TestFlight with Nadav's two phones before pilot coaches get push (refined plan §1, TF-1b). Time each step and write the times here.

1. Coach phone and athlete phone both on v2. Confirm a v2 screen shows on the coach phone.
2. Run the "turn off" line from section 1. Note the time.
3. Background and reopen both apps after 15 minutes. Expect the 1.2.6 coach UI and the paused line on the coach roster.
4. Run the "turn back on" line. Background and reopen after 15 minutes. Expect v2 back and any queued items sent.

| Step | Expected | Time taken | Date |
|---|---|---|---|
| Off to flag-off UI | at most 15 minutes plus one foreground | Off 19:32:52 Israel time; server gate off at once (both links `link_is_v2` false); paused roster line seen on the coach phone after 19:48 | 2026-11-26 |
| On to v2 back | at most 15 minutes plus one foreground | On 20:08:10; pilot pair v2 again at once on the server; v2 screens back on the coach phone after 20:23 | 2026-11-26 |

Drill notes (2026-11-26, build 51 on both phones, run from the overseer session on Nadav's yes):

- A run saved while the switch was off (run 1434, 19:39) logged `skipped_kill_switch` in `coach_notify` 0.15 s later. Nothing went to APNs and nothing was held in `deferred_pushes`, so that run never pushes, as section 1 says. The every-minute flush also logged `skipped_kill_switch` each minute.
- The "turn back on" line in section 1 sets `note = null`. The drill restored the original note text instead; keep that text when turning the switch back on.
