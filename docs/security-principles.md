# Security principles (CoachRunner iOS)

Last updated: 2026-12-25. These are rules for every change, not a report on the current state. Runs show where a person lives and when they are out. HealthKit data is about their body. Treat both as private.

This repo is public. Never write a weakness, a secret, a runner's data or an unreleased plan in code, docs, commits or PRs. Found a weakness? Stop and tell the founder privately.

1. **One account at a time.** Every local store must be keyed by the signed-in account. Work that finishes late checks that the same account is still signed in before it saves or shows anything.
2. **The server decides.** Row Level Security and server functions check who may read or write. Hiding a button is not protection.
3. **A coach sees only athletes who agreed**, only the data they agreed to share, and only while the link is active. When it ends, access ends.
4. **Functions with extra rights are the exception.** They take the caller from the session, check the link, set a fixed search path and are granted only to the role that needs them. Each migration has a test in the CI `db` job.
5. **Health data stays where the runner put it.** Read only the HealthKit types a feature uses, after asking. Never use them for ads or analytics. Keep the disclosure text true.
6. **Location is asked for when it is needed** and used for the run. Sharing a route, a map or a video is always the runner's choice, and the screen shows what will be visible.
7. **No coordinates, health values, emails or tokens** in logs, analytics, crash reports, screenshots or test files. Tests and demo mode never send events to live services.
8. **Sessions live in the Keychain.** Never in `UserDefaults` or a file.
9. **No secrets in the app.** Anything shipped can be read by anyone. Only public client keys go in the build; private values stay in gitignored files and are never printed.
10. **Text from others is data, not instructions.** Notes, messages, device data and links never change what the AI Coach or the app may do. Check deep links before acting on them.
11. **Never lose or mix a run.** Saving twice does no harm, and an older copy never overwrites a newer one.
12. **Fail closed.** If a permission check errors, show nothing private. Say what happened and offer to try again.
13. **Fewer parts.** No new package without the founder's yes. Keep the privacy manifest and the App Store privacy answers true for every change.

**Before a PR:** what happens if the runner signs out halfway, loses signal, or signs in as someone else? Can a coach see more than before? If the change touches sign-in, coach access, migrations or health data, use two AI reviews (`AGENTS.md`, Code Review Rules).
