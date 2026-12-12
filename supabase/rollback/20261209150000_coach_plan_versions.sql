-- Rollback for 20261209150000_coach_plan_versions.sql (C8.6, M7, Batch D).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first:
-- flipping runtime_flags.coach_v2_ai to false is the first move (AI drafting
-- pauses); coach_v2 = false also stops save and publish (v2_unavailable).
--
-- Run this before the M6b rollback (20261127110000_coach_plan_locks.sql): it
-- restores M6b's end_coach_link, which M6b's rollback then replaces with M5b's.
--
-- WARNING: after this file, ending a link no longer deletes that coach's drafts
-- (D14 / PRD FR-5). The drafts stay in coach_plan_versions, unreadable by any
-- client (the policy and the client grant are removed here). To delete the
-- drafts of links that ended while rolled back, run as the owner:
--   delete from public.coach_plan_versions v
--   where v.status = 'draft'
--     and not exists (select 1 from public.coach_athlete_links l
--                     where l.coach_id = v.coach_id and l.athlete_id = v.athlete_id
--                       and l.status = 'active');
--
-- Data-preserving:
--   * The seven M7 functions are dropped: coach_ai_draft_daily_cap,
--     coach_ai_draft_quota, coach_reserve_ai_draft_attempt, coach_get_plan_version, coach_get_open_draft,
--     coach_discard_plan_version, coach_save_ai_plan_draft,
--     coach_publish_plan_version.
--   * end_coach_link is restored to its M6b body (20261127110000) and
--     purge_coach_data_for_deleted_account to its C7.7 body (20261121180000), same
--     signatures and grants.
--   * The policy coach_plan_versions_select_own and the client select grant go.
--   * The tables coach_plan_versions, coach_plan_version_workouts,
--     runtime_settings and coach_ai_draft_usage stay with their rows, and so do
--     their indexes, the foreign key workouts.published_version_id and
--     idx_workouts_published_version_id. Account deletion still removes a deleted
--     user's versions and counter rows: their user columns cascade from
--     auth.users, which delete_account deletes last.
--   * Published plans and their locked workouts are untouched (M6b keeps them).
--   * Re-applying the migration later finds the tables and changes no row in them.
--
-- What clients see after this runs: v2 coach screens get "function not found" on
-- drafting, opening a draft and publishing. Athletes see no change: they read
-- plans and workouts only.

begin;

drop function if exists public.coach_publish_plan_version(uuid, integer);
drop function if exists public.coach_save_ai_plan_draft(uuid, jsonb, jsonb);
drop function if exists public.coach_discard_plan_version(uuid);
drop function if exists public.coach_get_open_draft(uuid);
drop function if exists public.coach_get_plan_version(uuid);
drop function if exists public.coach_ai_draft_quota();
drop function if exists public.coach_reserve_ai_draft_attempt();
drop function if exists public.coach_ai_draft_daily_cap();

drop policy if exists coach_plan_versions_select_own on public.coach_plan_versions;
revoke all on table public.coach_plan_versions from public, anon, authenticated;

-- end_coach_link: the M6b body (20261127110000_coach_plan_locks.sql), verbatim.
create or replace function public.end_coach_link(p_link_id uuid, p_ended_by text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_coach uuid;
  v_athlete uuid;
begin
  if p_link_id is null then
    raise exception 'missing link' using errcode = '22023';
  end if;
  if p_ended_by is null or p_ended_by not in ('athlete', 'coach') then
    raise exception 'invalid ended_by' using errcode = '22023';
  end if;

  update public.coach_athlete_links
  set status = 'revoked',
      revoked_at = now(),
      ended_by = p_ended_by
  where id = p_link_id
    and status = 'active'
  returning coach_id, athlete_id into v_coach, v_athlete;

  if not found then
    return false;
  end if;

  insert into public.coach_athlete_events (coach_id, athlete_id, kind)
  values (v_coach, v_athlete, case p_ended_by when 'athlete' then 'left' else 'removed' end);

  -- M6b (C8.1b): unlock this athlete's future workouts and clear coach_published,
  -- in the same transaction, after the link UPDATE above (lock 1, then the
  -- release takes 2 plans and 3 workouts). The workouts stay (G17). This also covers rows whose
  -- coach_id became null when a coach account was deleted (M6a).
  perform public.coach_release_athlete_locks(v_athlete);

  -- Later create or replace files add here: M7 (C8.6) deletes this athlete's
  -- drafts for v_coach.

  return true;
end;
$$;

-- purge_coach_data_for_deleted_account: the C7.7 body (20261121180000), verbatim.
create or replace function public.purge_coach_data_for_deleted_account(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_user_id is null then
    raise exception 'missing user' using errcode = '22023';
  end if;

  -- C7.7: replies first, while their notes still exist. As the athlete their replies
  -- go; as the coach the replies to their notes go with the notes.
  if to_regclass('public.coach_feedback_replies') is not null then
    delete from public.coach_feedback_replies r
    where r.author_id = p_user_id
       or exists (
         select 1 from public.coach_feedback f
         where f.id = r.feedback_id
           and (f.coach_id = p_user_id or f.athlete_id = p_user_id)
       );
  end if;

  -- C7.4: flags first, while their links still exist. As the athlete the flags go;
  -- as the coach only the "handled by" reference goes (the flag is the athlete's).
  if to_regclass('public.athlete_run_flags') is not null then
    delete from public.athlete_run_flags
    where athlete_id = p_user_id;

    update public.athlete_run_flags
       set resolved_by = null
     where resolved_by = p_user_id;
  end if;

  delete from public.coach_athlete_links
  where athlete_id = p_user_id
     or coach_id = p_user_id;

  -- Coach profile row. Invites cascade from coach_profiles.
  delete from public.coach_profiles
  where user_id = p_user_id;

  -- Later stories. Skip entirely until the table exists.
  if to_regclass('public.coach_feedback') is not null then
    delete from public.coach_feedback
    where athlete_id = p_user_id
       or coach_id = p_user_id;
  end if;

  if to_regclass('public.coach_plan_drafts') is not null then
    delete from public.coach_plan_drafts
    where athlete_id = p_user_id
       or coach_id = p_user_id;
  end if;

  -- delete_account deletes run rows, so an uploaded route stored on runs.route
  -- goes away with the row. If any run row for this user is still present,
  -- drop that column. Guarded so this works before the column exists.
  if to_regclass('public.runs') is not null
     and exists (
       select 1
       from information_schema.columns
       where table_schema = 'public'
         and table_name = 'runs'
         and column_name = 'route'
     )
     and exists (
       select 1
       from information_schema.columns
       where table_schema = 'public'
         and table_name = 'runs'
         and column_name = 'auth_user_id'
     ) then
    execute 'update public.runs set route = null where auth_user_id = $1'
      using p_user_id;
  end if;

  -- C7.3: effort and the athlete's note on any run row that is still present.
  if to_regclass('public.runs') is not null
     and exists (
       select 1
       from information_schema.columns
       where table_schema = 'public'
         and table_name = 'runs'
         and column_name = 'athlete_note'
     ) then
    execute 'update public.runs set rpe = null, athlete_note = null, note_hidden_from_coach = false '
            'where auth_user_id = $1'
      using p_user_id;
  end if;
end;
$$;

revoke all on function public.end_coach_link(uuid, text) from public, anon, authenticated;
revoke all on function public.purge_coach_data_for_deleted_account(uuid) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.purge_coach_data_for_deleted_account(uuid) to service_role;
  end if;
end $$;

commit;
