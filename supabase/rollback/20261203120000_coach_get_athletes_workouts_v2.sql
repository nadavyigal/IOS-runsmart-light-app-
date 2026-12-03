-- Rollback for 20261203120000_coach_get_athletes_workouts_v2.sql (C8.4).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first.
--
-- Data-preserving: the migration created one read function and no table, so
-- there is no data to keep. v1 (coach_get_athletes_workouts) is not touched.
--
-- What clients see after this runs: a C8.4 build gets PGRST202 for v2, falls
-- back to v1 and shows the coach plan read-only (no Edit / Move / Delete).

begin;

drop function if exists public.coach_get_athletes_workouts_v2(date, date, uuid[]);

commit;
