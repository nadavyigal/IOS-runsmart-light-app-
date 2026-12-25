# AGENTS.md - RunSmart iOS (native SwiftUI)

**Run `scripts/check.sh` before saying done** (`--fast` builds without the simulator run). Review rules: `REVIEW.md`.

> Read tasks/progress.md, tasks/todo.md, and tasks/session-log.md at session start.
> Update tasks/progress.md before ending any session that changes project state.

## Before you change what a user sees or how data is handled
- Read `PRODUCT.md` (who it is for, what it may promise) and `DESIGN.md` (colors, type, components).
- Data, sign-in, payments, uploads or AI input: read `docs/security-principles.md`.
- Before you commit a change a user can see or feel, run the `verify` skill (`.agents/skills/verify/SKILL.md`): it runs the app and tries to break the change.

## Release Backend Gate

Before uploading a release or TestFlight build, run `python3 scripts/verify-release-backend.py <built-app-path>` against the actual archived/exported app. A nonempty key is insufficient: require the live check to pass. Check ignored xcconfig overrides when the packaged key differs from committed defaults.

## Session End Rule: Nothing Stays Local

Every session that produces committed code ends with a push and an open PR (or an explicit handoff) before declaring done. No exceptions. This applies to Claude Code, Codex, and Cursor alike.

1. Before declaring done, run `git status --short --branch` and `git log --oneline @{u}..` and report the output in the final message.
2. If you cannot push or open a PR, end with exactly: "N commits are local-only on branch X - you need to push and open a PR."
3. Never leave work in a worktree without reporting the worktree path and branch in the final message.
4. Safety net: the Agentic OS Stranded Work board (`./agentic-os refresh`, then PROJECT-STATUS.md) lists every unpushed branch, local-only commit, and leftover worktree across all projects. It runs as part of the morning brief.

## Code Review Rules

- Ordinary code needs one completed AI review. Sensitive changes need two independent reviews by distinct AI models. No human review, founder attestation or `deep-reviewed` label is required.
- Each review identifies the full head SHA and reviewer/model, gives PASS, PASS WITH NOTES or CHANGES REQUIRED, and records material finding dispositions. Report `P0/P1/P2 | path:line | impact | fix or validation`.
- Read the diff and relevant callers, tests and access boundaries. An implementer's own reading is not an independent review. Bot walkthroughs, skipped reviews, reactions and rate-limit notices do not count.
- Review evidence must cover the current head. Reuse completed reviews and request only missing coverage. Resolve material findings and pass required checks before merge.
- The Steward may merge eligible PRs after verifying the evidence, head, base, prerequisites and side effects. Review-only agents do not merge, label, push, edit files or operate production.
- Canonical policy: [Agentic OS GLOBAL-WORKFLOWS.md §7b](https://github.com/nadavyigal/Agentic-OS/blob/main/GLOBAL-WORKFLOWS.md#7b-pr-pre-check-by-risk-tier-before-the-pr-steward) (private).
