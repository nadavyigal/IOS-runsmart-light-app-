-- C8.6 (M7) AC9: C7.11's coach_link_end suite, run again with M6a, M6b and M7 on
-- top, so the parity test and every M5b case stay green against the M7
-- end_coach_link (draft deletion added). With M7 applied, coach_link_end.sql also
-- seeds a draft per athlete, includes the drafts reads in its parity test and
-- checks the drafts and their workouts are deleted after the removal and the leave.
-- CI's matrix row applies the same files as coach_link_end_after_m6b, then
-- 20261127110000_coach_plan_locks and 20261209150000_coach_plan_versions (twice),
-- on coach_plan_locks_fixture.sql.
--
-- THROWAWAY DATABASES ONLY. coach_link_end.sql refuses a non-empty auth.users.

\ir coach_link_end.sql
