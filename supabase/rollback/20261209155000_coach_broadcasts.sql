-- Rollback for 20261209155000_coach_broadcasts.sql (C8.12, M9, Batch E).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first.
--
-- Data-preserving:
--   * coach_broadcasts and coach_broadcast_reads stay, with every row. RLS stays on.
--     Re-applying the migration finds them and does not rewrite the text.
--   * purge_coach_data_for_deleted_account goes back to C7.7's body. A deleted coach's
--     messages still go, because coach_broadcasts.coach_id cascades from coach_profiles.
--     A deleted athlete's reads still go when auth.users is deleted.
--   * The broadcast RPCs are dropped.
--
-- What clients see after this runs: the composer and the athlete list get "function
-- not found" and show nothing. Messages already on the phone stay until the next
-- refresh. Older builds see no change.

begin;

drop trigger if exists coach_notify_broadcasts on public.coach_broadcasts;

drop function if exists public.coach_broadcast_audience(uuid);
drop function if exists public.send_coach_broadcast(uuid, text);
drop function if exists public.coach_list_broadcasts(uuid);
drop function if exists public.delete_coach_broadcast(uuid);
drop function if exists public.my_coach_broadcasts();
drop function if exists public.mark_coach_broadcast_read(uuid);
drop function if exists public.coach_broadcast_push_targets(uuid);
drop function if exists public.coach_broadcast_athlete_can_see(uuid, uuid);

-- C7.7's purge, unchanged. Kept in full so a later re-apply is the only difference.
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

revoke all on function public.purge_coach_data_for_deleted_account(uuid) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.purge_coach_data_for_deleted_account(uuid) to service_role;
  end if;
end $$;

-- Optional, destructive. Export first. Not part of the normal rollback.
-- drop table if exists public.coach_broadcast_reads;
-- drop table if exists public.coach_broadcasts;

commit;
