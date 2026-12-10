# runsmart-ai.com inventory

No URL in this list changes in the 1.3.1 rebrand. After the lawyer decides the domain, switch these together.

## App links

`IOS RunSmart app/Services/Supabase/AppLinks.swift`

- Line 7: `inviteBase` = `https://www.runsmart-ai.com`
- Line 8: `marketing` = `https://www.runsmart-ai.com`
- Line 9: `support` = `https://www.runsmart-ai.com/support`
- Line 10: `privacy` = `https://www.runsmart-ai.com/privacy`
- Line 11: `terms` = `https://www.runsmart-ai.com/terms`
- Line 12: `accountDeletion` = `https://www.runsmart-ai.com/account-deletion`

Call sites that read those constants: `CoachModeService.swift` (invite link and share message), `CoachLinkService.swift` (invite route and pasted code), `SignInView.swift` (terms and privacy), `RunShareActivitySheet.swift` and `ShareRunView.swift` (App Store URL is separate).

## Info.plist and entitlements

`RunSmartInfo.plist`

- Line 57: `RUNSMART_GARMIN_GATEWAY_URL` = `https://www.runsmart-ai.com/api/devices/garmin/connect`
- Line 63: `RunSmartAPIBaseURL` = `https://www.runsmart-ai.com`

`RunSmart.entitlements`

- Line 13: `applinks:runsmart-ai.com`
- Line 14: `applinks:www.runsmart-ai.com`
- Line 15: `webcredentials:runsmart-ai.com`
- Line 16: `webcredentials:www.runsmart-ai.com`

## API fallback and auth callback

- `IOS RunSmart app/Services/Live/RunSmartAPIModels.swift` line 1332: fallback `https://www.runsmart-ai.com` when the plist value is missing
- `IOS RunSmart app/Services/Supabase/RunSmartSupabaseClient.swift` line 45: `https://www.runsmart-ai.com/auth/callback?source=ios`
- `IOS RunSmart app/Services/Supabase/RunSmartSupabaseClient.swift` line 58: host check `www.runsmart-ai.com`

## App Store metadata in the repo

- `fastlane/metadata/en-US/support_url.txt`: `https://www.runsmart-ai.com/support`
- `fastlane/metadata/en-US/privacy_url.txt`: `https://www.runsmart-ai.com/privacy`
- `fastlane/metadata/en-US/marketing_url.txt`: `https://www.runsmart-ai.com`

## Email

No HTML email templates ship in this repo. Sender and domain notes:

- `tasks/MEMORY.md` lines 165-166: `RunSmart <noreply@runsmart-ai.com>`, domain `runsmart-ai.com`
- `.agent-os/distribution/email-platform-brief.md` lines 16 and 47: same From address
- `.agent-os/distribution/email-drafts/welcome.md` line 5
- `.agent-os/distribution/email-drafts/plan-generated-nudge.md` line 5
- `.agent-os/distribution/email-drafts/2-day-no-show.md` line 6
- `docs/qa/releases/1.1.9/privacy-policy-native-draft.md` line 31: `support@runsmart-ai.com`
- `docs/superpowers/plans/2026-06-26-build18-asc-submission-and-garmin-resend.md` line 57: `nadav.yigal@runsmart-ai.com`

## Edge functions

`supabase/functions` does not contain `runsmart-ai.com`. Garmin worker calls the host from the web app, noted in:

- `docs/runbooks/2026-11-22-garmin-worker-500.md` line 10: `https://www.runsmart-ai.com/api/...`
- `supabase/migrations/20261122180000_pause_garmin_worker_drain.sql` line 11: comment naming `www.runsmart-ai.com`

## Tests that pin the host

- `IOS RunSmart appTests/APIBaseURLTests.swift` lines 10 and 15
- `IOS RunSmart appTests/RunSmartAuthCallbackTests.swift` lines 8, 14, 30, 41
- `IOS RunSmart appTests/GarminOAuthCallbackTests.swift` lines 18, 21, 26, 49, 50, 52, 95, 137, 138, 151
- `IOS RunSmart appTests/CoachModeTests.swift` line 39
- `IOS RunSmart appTests/CoachLinkTests.swift` line 598
- `IOS RunSmart appTests/VoiceCoachServiceTests.swift` lines 17, 22, 31, 39
- `IOS RunSmart appTests/CoachingToneCueTests.swift` line 175
- `IOS RunSmart appTests/RunLiveActivityCoordinatorTests.swift` line 452

## Docs that name the host

These are records, not runtime. Update them in the same switch if the public URLs change.

- `docs/coach-mode/invite-link-hosting.md` lines 7, 9, 13, 35, 45
- `docs/qa/releases/1.3.0/README.md` line 5
- `docs/qa/releases/1.2.6/README.md` line 27
- `docs/qa/app-store-connect-closeout-2026-05-24.md` lines 12-15
- `docs/qa/testflight-readiness-audit-2026-05-23.md` lines 23-27
- `docs/plans/2026-08-13-runsmart-1.1.6-release-plan.md` lines 25, 45, 62, 63, 107, 121
- `docs/qa/releases/1.1.9/README.md` line 49
- `docs/qa/releases/record-run-2026-10-23/setup.md` line 21
- `docs/qa/releases/record-run-2026-10-23/app-privacy.md` line 28
- `docs/qa/releases/record-run-2026-10-23/asc-published.txt` line 47
- `docs/qa/releases/record-run-2026-10-23/asc-preview-details.txt` line 48
- `docs/qa/releases/1.2.0/build37-submitted.txt` lines 145 and 149
- `docs/qa/releases/sharing-benchmarks/README.md` line 43
- `docs/superpowers/plans/01-runsmart-ios-archive-submit.md` lines 364-366
- `docs/plans/2026-07-13-ftux-upgrade-plan.md` line 299
- `docs/audits/first-time-user-journey-audit.md` line 12
- `docs/plans/2026-07-19-activation-cliff-fix-plan.md` line 24

## External places not in this repo

Supabase Auth redirect allowlist, Apple associated domains on the live site (`/.well-known/apple-app-site-association`), Vercel host `running-coach`, and Resend domain verification all use `runsmart-ai.com`. They are outside this inventory's file edits.
