# CoachRunner agent work list (2026-12-20)

Who does what across Codex, Grok and Muse. Claude plans, writes the prompts and reviews every result. The founder pastes prompts in and brings the output back.

## Live state, checked 2026-12-20

| Item | State | How checked |
|---|---|---|
| App Store | **1.3.1 still live** (released 2026-12-14). 1.3.2 (62) is in App Review. | iTunes lookup, track 6768297840 |
| iOS main | `7fef1a7` (PR #336 merged: store copy without "RunSmart", review prompt after runs 1, 3, 6) | `git fetch` |
| Web main | `5c8d245d` (PR #228 merged: `scripts/check.sh`, `REVIEW.md`) | `git fetch` |
| Reels | Second cut exists: `~/Developer/coachrunner-cut-2/` (commit `8c2c772`). HRV and heart-rate rows cut out, Today route now 93% fit. Reel B still shows "Map limited". Repo has no remote. | `git log`, `docs/review.md` |
| Muse handoff | Reels A and C handoff ready in the vault: `02-Products/RunSmart/social-muse/2026-12-20-muse-handoff-reels.md`. Reel B held. | read file |
| Social posts | Held until the App Store shows 1.3.2. Profile fixes do not wait. | Muse kit section 0 |

Note: the web main checkout at `~/Developer/RunSmart` is on `chore/weekly-log-cleanup`, not `main`. Agents must work in their own branch or worktree.

---

## 1. Founder only

Nothing here goes to an agent.

1. **App Store Connect:** check whether 1.3.2 (62) is approved and released. When it is live, tell Claude; that opens the social queue.
2. **Paste the Muse kit addenda** (accounts, logging, cadence, replies, with Claude's 7 fixes) into the CoachRunner Muse thread. Do this before Muse task M1.
3. **Approve or reject each Muse draft** with "Approved" or "Needs more work". Publish yourself or approve Muse to publish that exact item.
4. **Merge decisions** (Claude's recommendation in section 6):
   - iOS #338 (store description drops "maps are off by default"). Recommend merge now: metadata only, ships with the next version.
   - Web #217, #218, #219 (mirror files for migrations already applied). Merge after Codex task C3 confirms they match.
5. **Reel repo remote:** decide if `remotion-coachrunner` gets a private GitHub repo. Recommend yes (private), so the reels are not one disk failure from gone. Creating the repo is yours.
6. **Migrations and deploys:** web #165 (weekly log cleanup) needs your yes to apply in production. Not this week.
7. **Supabase service key:** do not replace it before iOS #191 merges.

---

## 2. Codex

Every Codex task: open a PR, do not merge. Never deploy, run migrations, change App Store Connect or touch production data. Run `scripts/check.sh` before saying done and paste its last 20 lines in the PR body.

### C1. Commit the two loose iOS files (first prompt)

```
Repo: /Users/nadavyigal/Developer/IOS RunSmart light /IOS RunSmart app (GitHub nadavyigal/IOS-runsmart-light-app-).
Work in a new git worktree from origin/main, branch docs/health-plan-and-57-results. Do not switch branches in the main checkout and do not change anything there.

Two files exist only on disk in the main checkout:
- tasks/health-data-plan-2026-12-14.md
- tasks/testflight-1.3.1-57-results.md

Do this:
1. Copy tasks/health-data-plan-2026-12-14.md into the worktree at docs/plans/2026-12-14-health-data-plan.md. Do not edit its content.
2. Open PR #334 (branch claude/2026-12-16-device-check-notes). It also adds tasks/testflight-1.3.1-57-results.md, and the disk copy differs from it by about 27 lines. Show me the diff between the two. Do not change PR #334.
3. Copy the disk version of the results file to docs/qa/releases/1.3.1/testflight-57-results.md in your worktree, unedited.
4. Run scripts/check.sh --fast. It must pass.
5. Commit with message "docs: save health data plan and build 57 TestFlight results", push, and open a PR against main titled "docs: health data plan and 1.3.1 (57) TestFlight results". In the body, list both files, the diff from step 2, and the check.sh output.

Do not merge. Do not delete the original files from the main checkout. Do not touch PR #334.
Report: PR link, the diff from step 2, and the check.sh result.
```

### C2. Reel B, third cut with a real route

```
Repo: ~/Developer/coachrunner-cut-2/remotion-coachrunner (local, commit 8c2c772). Raw clips: ~/Developer/coachrunner-cut-2/coachrunner-marketing/raw-2026-12/. iOS source: /Users/nadavyigal/Developer/IOS RunSmart light /IOS RunSmart app at origin/main 7fef1a7, in a detached worktree only.

Problem: in reel-b.mp4 the "Route for Today" card shows "Map limited" because the preview fixture has no route points. That weakens the line "and a suggested route".

Do this:
1. In the Debug preview host only (not app code, not tests), give the Today route suggestion a fixture with real route geometry from the repo's existing test fixtures. Do not invent a new place name. Keep the 93% Riverside Loop pairing if a geometry fixture fits it; otherwise tell me and stop.
2. Re-record today.mp4 and route.mp4 on the iPhone 17 Pro simulator. The route card must show a map, not "Map limited".
3. Check every visible frame of reel B: no heart rate, HRV, sleep or Apple Watch data; no real names; no legacy hostname; no "RunSmart" anywhere.
4. Re-render reel-b.mp4 and its covers. Run node scripts/verify.mjs and node scripts/check-crops.mjs.
5. Update docs/review.md (section B) and commit with a clear message. Do not touch reel A or reel C.

No new packages. No music, no voice, no captions burned in beyond the existing timeline cards. Do not push anywhere; this repo has no remote.
Report: commit hash, contact sheet path, the "Text in order" list for B, and the verify output.
```

### C3. Check the web DB mirror PRs

```
Repo: /Users/nadavyigal/Developer/RunSmart (GitHub nadavyigal/Running-coach-). Read-only task. Do not run any migration and do not connect to any Supabase project.

Web PRs #217, #218 and #219 copy migrations that are already applied in production into the web repo's supabase folder. The source of truth is the iOS repo: /Users/nadavyigal/Developer/IOS RunSmart light /IOS RunSmart app, folder supabase/migrations on origin/main.

For each PR:
1. List the migration files it adds.
2. Confirm each file is byte-identical to the same-named file in the iOS repo (sha256 both). Name any that differ or are missing in iOS.
3. Check whether older open PRs #162, #163 and #164 add the same files. Say which of those three become redundant if #217 to #219 merge.
4. Run scripts/check.sh on each PR branch in its own worktree. Report pass or fail.

Do not push, comment on, merge or close any PR.
Report: one table per PR (file, sha match yes/no, check.sh result), plus the redundancy list for #162 to #164.
```

### C4. Rebase iOS #272 (goal change warning)

```
Repo: /Users/nadavyigal/Developer/IOS RunSmart light /IOS RunSmart app. PR #272, branch claude/c79-goal-change-warning.
Work in a new worktree. Rebase the branch on origin/main (7fef1a7 or newer). Resolve conflicts keeping main's behavior everywhere outside the goal-change warning. Run scripts/check.sh (full, not --fast). Push the rebased branch with --force-with-lease to the same PR.
Do not merge. Do not touch other branches.
Report: conflicts you resolved (file:line), check.sh summary line (passed, failed, skipped), and any test you had to change, with why.
```

### C5. Web #211 review threads (user-memory backups)

```
Repo: /Users/nadavyigal/Developer/RunSmart. PR #211, branch cursor/user-memory-account-backup. This touches user data, so it needs two AI reviews before the founder merges.
Work in a new worktree. Rebase on origin/main. Read every open review thread on #211 (gh pr view 211 --comments and gh api for review comments). Fix each one or reply in the thread with why not. Every backup must stay bound to the signed-in account; add a test that fails if one account can read another account's backup.
Run scripts/check.sh. Push to the same branch.
Do not merge. Do not run migrations. Do not change env vars.
Report: each thread with fixed / answered, the new test name, and the check.sh result.
```

### C6. Stale PR sweep (read-only)

```
Repos: nadavyigal/IOS-runsmart-light-app- and nadavyigal/Running-coach-. Read-only. Do not close, comment on or push to any PR.
For each PR below, say: still needed, superseded (by which merged PR or commit), or already in main. Give the evidence (commit hash or file that shows it).
iOS: #155, #162, #177, #178, #196, #219, #323.
Web: #140, #148, #152, #153.
Report: one table, one line per PR, with your verdict and evidence.
```

---

## 3. Grok

Grok's output is checked against the repo, not taken from chat. Grok writes to the vault only in `11-Journal`, and only through a PR.

### G1. Music for business accounts (first prompt)

```
I run a new Instagram and Facebook account for an iPhone running app. The account was just switched to a professional account. We plan short reels (about 20 seconds) with one calm, instrumental track from Instagram's own music library, added inside Instagram, never baked into the video file.

Research and answer, with a source link for each answer:
1. Can a Business account use the full Instagram music library on reels, or only Meta's royalty-free sound collection? Is a Creator account different?
2. Does the answer differ for accounts in Israel versus the US?
3. If a reel is first saved as a draft with a track and later published, can the track be removed or muted after publishing because of rights?
4. Same questions for the Facebook reel cross-post.
5. Your recommendation: Business or Creator for a small app brand that wants music in reels and a contact button. One paragraph.

Rules: only answer from Meta's own help pages or announcements dated 2025 or later. If you cannot find a source, say "not found" instead of guessing. No em dashes.
```

### G2. Revise the Hebrew captions (paste into the same Grok chat that wrote them)

```
Please revise your Hebrew captions for Carousel 2 and the 7 clips. Three fixes:

1. Restore the slogan you dropped, word for word from the version I approved earlier in this chat. Put it where it was.
2. Remove the ChatGPT mention entirely. We do not name other products or companies in public posts.
3. Rights: for every clip and every slide, list where each visual and each sound comes from. If anything is not our own app screen capture or our own brand asset, mark it "needs replacement". Do not suggest any track; music is added later from Instagram's library.

Keep everything else as it was. Never write "RunSmart"; the brand is CoachRunner. No numbers, ratings, user counts or quotes that are not in the original. No em dashes.
Return: the full revised captions, then the rights table (item, source, OK or needs replacement).
```

### G3. Journal note of this week (PR only)

```
Vault repo: /Users/nadavyigal/Developer/Nadav Builder OS. You may write only one new file, in 11-Journal/, and only through a pull request. Do not edit any other file.

Create 11-Journal/2026-12-20-coachrunner-social-desk.md with:
- What the CoachRunner social desk is: Claude plans and reviews; Grok, Muse and Codex produce; the founder approves and publishes.
- What was produced on 2026-12-20: three silent reels (second cut), Hebrew captions under revision, the Muse kit v2 and its addenda.
- What is held and why: posts wait until the App Store shows CoachRunner 1.3.2.
Use only facts from this prompt. Under 200 words. No em dashes.
Open a PR titled "journal: CoachRunner social desk, 2026-12-20". Do not merge it.
```

---

## 4. Muse (CoachRunner thread)

Muse drafts only. It never publishes, schedules, edits a profile or deletes anything without the founder's "Approved" on that exact item. Sources of truth: `02-Products/RunSmart/social-muse/coachrunner-muse-kit-v2.md` and `2026-12-20-muse-handoff-reels.md`. Brand: Route Pin. Never Resumely's brand. Claude runs `clean-copy` on every Muse draft before the founder sees it.

### M1. Profile check (first prompt, can run now)

```
Hi Muse. A quick profile check for CoachRunner on Instagram and Facebook. Work from the kit, section 4.2. Do not change anything yet.

For each item below, tell me what the profile shows now and what the kit says it should show:
1. Display name
2. Username (and which of the four options in the kit you got)
3. Bio, line by line
4. Link (App Store only)
5. Profile picture and Facebook cover
6. Facebook contact details (only support@runsmart-ai.com may show; no personal phone or email)
7. Old Instagram post (should be archived, not deleted)
8. Old Facebook post (archived or hidden if it shows the old name)
9. Instagram account type (professional)

Send me one table: item, now, should be, change needed yes/no. Add a screenshot of each profile.
Then list the changes you propose, one per line. I will answer "Approved" or "Needs more work" for each line. Do nothing until I do.
```

### M2. Reels A and C (send after G1 answers the music question)

Paste the full "Prompt for Muse" from `02-Products/RunSmart/social-muse/2026-12-20-muse-handoff-reels.md`. Attach the kit, `reel-a.mp4`, `reel-c.mp4` and `contact-sheet.png` from `~/Developer/coachrunner-cut-2/coachrunner-marketing/renders-2026-12/`. Add this line at the end if G1 says business accounts have a limited library:

```
Note: use only tracks your account type is allowed to use. If none fits, say so and propose the closest instrumental option from Meta's royalty-free collection.
```

### M3. Final versions of posts 1, 3 and 6

```
Hi Muse. Before anything goes live, I want to see the final version of three carousels again. Work from the kit, section 4.3.

For Post 1 (pinned welcome, 6 slides), Post 3 (missed a run, 6 slides) and Post 6 (coaches, 5 slides):
1. Send every slide as an image, in order.
2. Send the exact caption, copied from section 4.3. Do not rewrite it. If a slide no longer matches the caption, tell me which slide and why.
3. Check each slide against section 5 (Route Pin only, no older icons, no lime green, no "CR" monogram, no generated faces, no real customer names) and section 3 "Do NOT claim". List anything that fails.
4. Post 6 must include "DM 'COACH' for early coach access".

Do not post, schedule or share. Nothing goes public until the App Store shows CoachRunner 1.3.2.
I will answer "Approved" or "Needs more work" for each post.
```

### M4. Story Highlights

```
Hi Muse. Show me the Story Highlights draft again: the covers (Start Here, For Runners, For Coaches, Today's Run, Missed a Run?, Debriefs, Share a Run, FAQ) and the first story inside each.
For each highlight, give the text on every story frame. Check it against the kit sections 3 and 6 and list anything that fails.
Do not publish or add highlights to the profile. I will answer "Approved" or "Needs more work" for each highlight.
```

---

## 5. Not now

| Item | Waits on |
|---|---|
| Publishing any post or reel | App Store shows 1.3.2 |
| Reel B to Muse | Codex C2 (real route map), then Claude review |
| Answer-engine pages and outreach | Domain, trademark, APP289953 and coach-pilot gates |
| Web #158 (43-route audit) | Coach Mode done |
| Supabase service key rotation | iOS #191 merged |
| Web #165 weekly log cleanup | Founder yes to apply the migration in production |
| Web #148 Garmin readiness | No Garmin claims until Garmin work is picked up again; C6 says if still needed |
| iOS #219 Live Activity plan | Product decision after 1.3.2 is live |

---

## 6. Open PR triage (Claude's first pass, from titles, dates and merge state)

C3 and C6 confirm or overturn these. "Guess" means not yet checked against code.

| Repo | PR | Recommendation |
|---|---|---|
| iOS | #338 | Merge (founder). Metadata, CI green, ships with the next version. |
| iOS | #334 | Keep. Conflicting; C1 saves the newer results file. Close after C1 merges if nothing else is unique. |
| iOS | #323 | Guess: superseded by 1.3.1 (60). C6 checks. |
| iOS | #272 | Rebase (C4), then founder merge decision. |
| iOS | #219 | Not now (plan doc). |
| iOS | #196 | Guess: keep, Coach Mode QA stack. C6 checks. |
| iOS | #191 | Keep. Blocks the Supabase key rotation. |
| iOS | #178, #177 | Guess: old release branches, already shipped. Close after C6. |
| iOS | #162 | Guess: stale QA candidate. Close after C6. |
| iOS | #155 | Guess: stale progress note. Close after C6. |
| Web | #219, #218, #217 | Merge after C3 shows byte match. |
| Web | #211 | C5 fixes threads; needs two AI reviews (user data). |
| Web | #165 | Not now (production migration). |
| Web | #164, #163, #162 | Guess: superseded by #217 to #219. C3 checks. |
| Web | #158 | Parked until Coach Mode is done. |
| Web | #153 | Guess: stale progress note. Close after C6. |
| Web | #152 | Guess: audit docs; check if still useful. C6. |
| Web | #148 | Not now. |
| Web | #140 | Guess: conflicting cron fix, likely stale. C6. |

---

## 7. Review rules Claude applies to returned work

- **Codex:** PR exists, not merged; `scripts/check.sh` output in the body; diff touches only the named files; no migrations, deploys or env changes.
- **Grok:** every fact matched to the repo, the Muse kit or a linked source; no "RunSmart" in public copy; no competitor names; no invented numbers; vault writes only as a PR in `11-Journal`.
- **Muse:** draft only; caption matches kit section 4.3 word for word; Route Pin visuals only; no em dashes; `clean-copy` pass; coach posts carry the DM 'COACH' line.
- Verdict for each item: **accept**, **revise** (with exact fixes) or **reject**.
