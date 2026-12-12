-- Rollback for 20261207120000_athlete_add_own_workout.sql (atomic own-workout add).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first.
--
-- Data-preserving: the migration created one function and no table or column.
-- Rows it wrote are ordinary unlocked AI workouts on the runner's own plan and
-- stay as they are. Batch C (M6a, M6b) is not touched.
--
-- What clients see after this runs: a build with this RPC gets PGRST202 from
-- athlete_add_own_workout and falls back to the P4.6 client path (read the day,
-- then insert or fill), which works but is not atomic against a coach write on
-- the same day. Older builds see no change.

begin;

drop function if exists public.athlete_add_own_workout(uuid, date, text, numeric, integer, integer, text);

commit;
