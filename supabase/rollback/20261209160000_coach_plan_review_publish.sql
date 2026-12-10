-- Rollback for 20261209160000_coach_plan_review_publish.sql (C8.7).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first.
-- Roll this back before M7's rollback.
--
-- Data-preserving:
--   * Drops coach_clone_live_plan, coach_update_draft_workout, coach_list_plan_versions.
--   * Leaves coach_get_plan_version / coach_publish_plan_version as the C8.7 bodies
--     (superset of M7: coach_changed in workouts, replaced_coach_set + push queue).
--     Re-apply M7 if you need the exact M7 bodies without the push insert.
--   * Keeps coach_changed column and values (default false is harmless).
--   * Does not delete deferred_pushes rows already queued.

begin;

drop function if exists public.coach_update_draft_workout(
  uuid, integer, date, text, numeric, integer, integer, text, jsonb, text, text, boolean);
drop function if exists public.coach_clone_live_plan(uuid);
drop function if exists public.coach_list_plan_versions(uuid);

commit;
