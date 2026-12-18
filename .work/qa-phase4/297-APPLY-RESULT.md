# 297 apply result (production dxqglotcyirxzyqaxqln)

Date: 2026-12-08
File: supabase/migrations/20261207120000_athlete_add_own_workout.sql
SHA256: 5aaba4922df01b524658b3214139bafc7426a0e4a13ee3427c0ad29cf48acfd0

## Before
workouts_locked_col=1, coach_create_workout_exists=true, athlete_add_own_workout_exists=false
Ledger tip: 20261203124216 coach_get_athletes_workouts_v2

## Apply
Management API database/query with exact file contents. Response 201 [].

## After
athlete_add_own_workout_exists=true
args: p_plan_id uuid, p_date date, p_type text, p_distance numeric, p_duration integer, p_pace integer, p_notes text
schema_migrations: version 20261207120000 name athlete_add_own_workout

## Ledger branch (docs only; no PR opened by agent)
Branch: cursor/ledger-297-applied
Commit: 182a0f2
