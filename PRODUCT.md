# Product

Last updated: 2026-12-25 (name corrected to CoachRunner; content from 2026-12-06). Sources: `.agents/product-marketing.md`, `audits/design-export-2026-06-25/DESIGN-BRIEF.md`, `audits/product-design-2026-06-25/audit-notes.md`, and founder answers from the Coach v2 redesign (December 2026).

## Register

product

## Users

Three kinds of people use the same native iOS app.

1. **The Rookie (28 to 45).** New or returning runner, runs 1 to 3 times a week, no wearable or a basic Apple Watch. Tried a free plan or another app, got hurt or lost motivation by week 3. Needs a plan that fits their body, visible proof of progress, and confidence they won't get hurt.
2. **The Striver (25 to 40) with a wearable.** Intermediate runner with Garmin or Apple Watch. Has data they don't fully trust. Left a rigid plan app when life got in the way. Needs adaptive coaching with a reason behind every change.
3. **The human coach (Coach v2).** A running coach who brings their own athletes into CoachRunner. Coaches run 1:1 athletes and clubs. Some coaches also follow their own training plan in the app. Their job: see which athletes need them today, change a plan in a few taps, and trust that CoachRunner won't overwrite what they set.

Context of use: outdoors, often one-handed, often in bright light, sometimes mid-run or just after. The core athlete moment is the morning question, "should I run today, and how hard?", answered in 30 seconds. The core coach moment is "who needs me right now?".

## Product Purpose

CoachRunner is an iOS running coach. It builds a plan around the runner's goal, says what to run today and why, records the run with GPS, and debriefs it in plain language. It reads recovery data from Garmin and Apple Health and adapts the plan when life gets in the way.

Coach v2 adds human coaches. An athlete can train with the AI only, or with a human coach who owns some or all of their plan. The AI still fills the gaps, but it never changes a workout the human coach set.

Success looks like:
- Plan to run conversion of at least 20% (`plan_generated` to `run_completed`).
- Users stay past week 2 because three things are true at once: the plan feels made for them, they can see progress, and they trust the app to hold them back with a reason.
- Coaches handle their athletes from Today without hunting through screens.

What CoachRunner is not: a chatbot wrapper, a step-tracker dashboard, a static PDF plan, a coach marketplace, or a tool for elite athletes. Coaches bring their own athletes; CoachRunner does not sell coaching.

## Brand Personality

Three words: **direct, calm, earned.**

- Talks to the runner as a capable adult. Says when a run was hard, not just "good job".
- Safety is framed as "here's what the data says", never "you can't do this".
- No hype. No "AI-powered" as a headline claim. No exclamation-mark cheerleading.
- Short, plain sentences. Many users and the founder are non-native English speakers.

Naming:
- The AI is called **AI Coach**, two words, both capitalized (founder confirmed 2026-12-03). Never just "Coach", because that is now ambiguous.
- A human coach is called by **first name** ("Dana"), never "your coach" in UI labels.
- Attribution is shown, not explained: a lock tag "From Dana", Dana's note in place of the AI's reason, Dana's messages in place of AI suggestions.

Emotional goal: the runner feels someone has their back. The coach feels in control.

Brand separation: CoachRunner and Resumely are separate brands. Never share copy, colors or examples between them.

## Anti-references

- **Runna-style rigid grids**: a fixed weekly schedule that ignores how the runner feels. Do not make claims about Runna that the battlecard rules forbid.
- **Data dashboards** (Garmin Connect, Strava stats walls): numbers without a decision. Every number on screen must lead to an action or a reason.
- **Generic AI chat UIs**: a big chat box as the home screen, or AI suggestions that compete with the workout for attention.
- **Admin-panel coach tools**: tables, filters and bulk actions. The coach view is the same app with athletes on top, not a separate back office.
- **The current app's own problems** (December 2026 audit, still open on main 2026-12-06): the week shown more than once on Today, contradictory messages, double headings, empty progress bars, a missing rest day, filler subtitles, and copy that says "Add a workout to your plan" on a sheet that actually logs a past run (the P4.6 Add sheet replaces it).

## Design Principles

1. **Today's run first.** The next workout and its Start action are the hero of Today. Readiness, AI suggestions and messages sit below it and support it. One or two confident taps from opening the app to running.
2. **One screen, two modes of ownership.** An athlete with a human coach and an athlete without one see almost the same screens. Only attribution changes. Never build a parallel coach-athlete UI when a tag will do.
3. **Show each thing once, and make it agree.** The week appears once per screen. Two messages on one screen never contradict each other. If the AI and the human coach disagree, the human coach wins and the AI stays quiet.
4. **Every number earns its place.** A metric is shown only if it changes what the runner or coach does next. Workout steps show time, not distance, because time is what a runner can follow mid-run.
5. **Safe by default, clear about why.** Destructive or plan-changing actions (finish run, delete workout, change a coach's workout) take a deliberate step and offer undo. The reason is always visible.

## Accessibility & Inclusion

- Target WCAG 2.2 AA. Secondary grey labels on dark cards must still pass 4.5:1.
- Support Dynamic Type, Bold Text, VoiceOver and Reduce Motion. Content must clear the floating tab bar at every text size.
- Touch targets of at least 44 pt, larger on run surfaces, because the app is used in motion and in sunlight.
- Never use color alone for status. Keep a text label beside every colored dot, badge or pin.
- Plain English for non-native speakers: short sentences, common words, no idioms in core flows.
- Keep the HealthKit disclosure on sign-in visible, and keep the PR #64 safety fixes (finish guard, protected tab bar during a run).
