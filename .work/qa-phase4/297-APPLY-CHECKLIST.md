# Apply 20261207120000_athlete_add_own_workout (iOS #297)

Project: Run-Smart `dxqglotcyirxzyqaxqln`
File: `supabase/migrations/20261207120000_athlete_add_own_workout.sql`
SHA256: `5aaba4922df01b524658b3214139bafc7426a0e4a13ee3427c0ad29cf48acfd0`
Rollback ready: `supabase/rollback/20261207120000_athlete_add_own_workout.sql`
Docs: `docs/plans/2026-12-01-coach-v2-apply-plan.md` (Batch C already applied), `docs/coach-v2-rollback.md` Own-workout section.

## Before (read-only)

```sql
-- Batch C present (expect workouts lock cols >= 1, coach_create_workout exists)
select
  (select count(*) from information_schema.columns
     where table_schema='public' and table_name='workouts' and column_name='locked') as workouts_locked_col,
  exists (
    select 1 from pg_proc
    where pronamespace='public'::regnamespace and proname='coach_create_workout'
  ) as coach_create_workout_exists;

-- Function must NOT exist yet (expect false)
select exists (
  select 1 from pg_proc
  where pronamespace='public'::regnamespace and proname='athlete_add_own_workout'
) as athlete_add_own_workout_exists;

-- Recent migration ledger tip (informational)
select version, name from supabase_migrations.schema_migrations order by version desc limit 5;
```

Stop if Batch C is missing or `athlete_add_own_workout` already exists.

## Apply

Apply only the contents of `20261207120000_athlete_add_own_workout.sql` (Supabase SQL editor or MCP `apply_migration` with name `athlete_add_own_workout`). Nothing else.

## After

```sql
-- Function exists (expect true)
select exists (
  select 1 from pg_proc
  where pronamespace='public'::regnamespace and proname='athlete_add_own_workout'
) as athlete_add_own_workout_exists;

-- Signature check
select pg_get_function_identity_arguments(p.oid) as args
from pg_proc p
where p.pronamespace='public'::regnamespace and p.proname='athlete_add_own_workout';

-- Read-only non-owner check: call as a signed-in user against another user's plan_id.
-- Expect return text 'not_owner' (not a raise). Replace the UUIDs with real test ids.
-- select public.athlete_add_own_workout(
--   '<someone_elses_active_plan_id>'::uuid,
--   current_date,
--   'easy',
--   5.0,
--   1800,
--   360,
--   'qa non-owner'
-- );
```

If anything looks wrong: stop. Do not improvise. Rollback file is ready (Nadav only).

## Ledger PR (iOS only; no web)

Update `docs/migration-ledger.md` section 3.1b and `docs/coach-v2-rollback.md` status to applied with date. Small PR, merge when green.
