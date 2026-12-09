# CLAUDE.md - RunSmart iOS (native SwiftUI)

> Read tasks/progress.md, tasks/todo.md, and tasks/session-log.md at session start.
> Update tasks/progress.md before ending any session that changes project state.
> Global rules: ~/.claude/CLAUDE.md (auto-loaded).

## Second Brain (Builder OS vault)

Vault: `/Users/nadavyigal/Developer/Nadav Builder OS`. Product context, past decisions and lessons live there, not in this repo. Added 2026-12-09: in the 60 days before, no session opened it.

- **Before planning** a feature, release, pricing or strategy change: read `02-Products/RunSmart/RunSmart Brain Map.md` (short, regenerated daily), then `grep -ril "<topic>"` the vault and open only the matching notes. Do not read `wiki-index.md` whole (about 14k tokens).
- **After** a release, a durable decision or a lesson: add one dated line to `02-Products/RunSmart/RunSmart.md` under Current State, and one entry to `wiki-log.md`. The vault is backed up nightly; do not commit it from this repo.
- Skip the vault for small fixes, copy edits and test-only work.

## Session End Rule: Nothing Stays Local

Every session that produces committed code ends with a push and an open PR (or an explicit handoff) before declaring done. No exceptions. This applies to Claude Code, Codex, and Cursor alike.

1. Before declaring done, run `git status --short --branch` and `git log --oneline @{u}..` and report the output in the final message.
2. If you cannot push or open a PR, end with exactly: "N commits are local-only on branch X - you need to push and open a PR."
3. Never leave work in a worktree without reporting the worktree path and branch in the final message.
4. Safety net: the Agentic OS Stranded Work board (`./agentic-os refresh`, then PROJECT-STATUS.md) lists every unpushed branch, local-only commit, and leftover worktree across all projects. It runs as part of the morning brief.

PR review: see the self-contained Code Review Rules in AGENTS.md and follow the canonical Agentic OS policy linked there.
