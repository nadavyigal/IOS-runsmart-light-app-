-- Rollback for 20261209130000_coach_workout_templates.sql (C8.10 templates, M8).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first.
--
-- NOT data-preserving for templates: dropping the table deletes every coach's
-- saved templates. Export them first if they matter:
--   copy (select * from public.coach_workout_templates) to stdout with csv header;
-- Workouts already added from a template, or through coach_assign_workout, are
-- ordinary locked coach workouts and stay as they are. Batch C is not touched.
--
-- What clients see after this runs: a build with C8.10 gets PGRST202 / 42P01 on
-- the template calls and shows the templates list's error state ("Couldn't load
-- templates. Try again"). Assign (C8.11) fails with "Couldn't add the workout.
-- Nothing changed for anyone." Older builds see no change.

begin;

drop function if exists public.coach_assign_workout(uuid[], date, uuid, text, numeric, integer, integer, text, jsonb, text);
drop function if exists public.coach_delete_template(uuid);
drop function if exists public.coach_save_template(uuid, text, text, numeric, integer, integer, text, jsonb, text);
drop table if exists public.coach_workout_templates;

commit;
