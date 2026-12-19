# Review rules (RunSmart iOS)

How many AI reviews a PR needs: Agentic OS `GLOBAL-WORKFLOWS.md` section 7b.
This file says what a review must look for.

## Blockers (must be fixed before merge)

- A bug or a regression in behavior that worked before.
- A security hole: missing RLS, a cross-user read, a secret in source or logs.
- Anything that can lose, leak or mix up user data (runs, routes, plans, health data).
- Red CI, or `scripts/check.sh` not run or not passing.
- Scope creep: changes the PR description does not explain.

RunSmart iOS-specific blockers:

- Run recording: a change that can drop or corrupt a run in progress, or save
  a stale copy over newer data (state read before an `await` is stale after it).
- Account scoping: a local store not keyed by the signed-in account, or a
  coach/athlete read that can show another runner's data.
- A migration under `supabase/migrations` without a matching suite in the CI
  `db` job, or test-host code that sends events to live PostHog.

## Evidence

Every finding names `Path/File.swift:line` and what goes wrong, with an input
or step that shows it. No file:line evidence, no blocker.

## Nits
At most five nits per review, clearly marked as nits. They never block a merge.
