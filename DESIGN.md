# DESIGN.md: RunSmart iOS light theme (CoachRunner canvas)

Frozen 2026-12-03 (redesign step 0). Source: the founder's canvas, artifact slug
`642a4066-b500-4938-95d2-4c61d202e74a`, version `1796323518-7ef2`. All 69 boards are
light (cream and berry); none use lime.

Rules for this file:
- The app keeps the name RunSmart until legal clears CoachRunner. Do not change
  `RunSmartBrand.appName`, the app icon, App Store text, bundle id, Supabase or domains.
  Write the name as `RunSmartBrand.appName`, never a new "RunSmart" literal.
- Light theme only. No dark variant in this rollout.
- Step 1 swaps token values in place. Swift names stay the same, so about 1,600 call
  sites move with no edits. New names below are additions, not renames.
- Contrast numbers are WCAG ratios, measured on 2026-12-03.

Swift files:
- Colors, radius, spacing, cards, buttons, chips, tab bar:
  `IOS RunSmart app/DesignSystem/RunSmartDesignSystem.swift`
- Fonts: `IOS RunSmart app/DesignSystem/RunSmartTypography.swift`
- Brand aliases: `IOS RunSmart app/DesignSystem/RunSmartBrand.swift`

## 1. Color

### Brand (from `BrandSymbol.dc.html`)

| Token | Hex | Use | Contrast |
|---|---|---|---|
| Brand Pink | `#E03068` | The mark, logo fills, large brand surfaces. Not for text under 18 pt. | 4.43 on cream |
| Berry text | `#C42A5E` | Brand-sheet value for small text | 5.16 on cream |
| Berry action | `#B3245A` | What the screen boards use for every CTA, label, link and selected state (305 uses) | 5.97 on cream, 6.33 white on it |
| Berry pressed | `#9C1E4E` | Pressed and hover | |
| Night | `#171726` | Primary text, offline banner | 16.69 on cream |
| Cream | `#FFF7F0` | App background | |

Decision taken from the boards: UI uses Berry action `#B3245A` for text and fills,
because it passes AA at every size. Brand Pink `#E03068` is for the mark and large brand surfaces only.

### Map to Swift (`RunSmartDesignSystem.swift:3-35`)

| Swift name (today) | Today | New value | Board evidence |
|---|---|---|---|
| `surfaceBase` | `#06060A` | `#FFF7F0` cream | page background, every board |
| `surfaceElevated` | `#0C0C14` | `#F4ECEF` soft berry-grey | avatar circles, empty-state icon disc, inactive week bars, segmented track |
| `surfaceCard` | `#11111C` | `#FFFFFF` | `.card` |
| `surfaceDeepCard` | `#030504` | `#FFFFFF` | used by `RunSmartBrand.card`; same as card |
| `surfaceGreenBlack` | `#040E09` | `#F4ECEF` | used by `RunSmartBrand.secondaryCard` |
| `accentPrimary` | `#CCFF00` | `#B3245A` | CTA fill, section labels, selected tab, links |
| `accentLime` | `#BFFF00` | `#E03068` | Brand Pink, large brand surfaces only |
| `accentEnergy` | `#FB923C` | `#FB923C` (keep) | tempo and interval tiles, chip tint |
| `accentRecovery` | `#60A5FA` | `#60A5FA` (keep) | strength tile, coach (Dana) identity tint |
| `accentHeart` | `#FB7185` | `#F05252` | pain and danger tint (`rgba(240,82,82,0.16)`) |
| `accentSuccess` | `#2DDC82` | `#2DDC82` (keep) | easy-run tile, warm-up step dot. Fill only, never text |
| `accentAmber` | `#FB923C` | `#FBBF24` | warnings, streak flame tint |
| `accentMagenta` | `#A78BFA` | `#A78BFA` (keep) | long-run tile |
| `textPrimary` | `#F2F2FF` | `#171726` Night | titles, values |
| `textSecondary` | `#85859E` | `#5C5C72` | meta lines, `.mut` (6.14 on cream) |
| `textTertiary` | `#505066` | `#6B6B80` | tab labels, day letters (4.9 on cream) |
| `border` | white 7% | `rgba(23,23,38,0.08)` | card border, row separators |
| `borderSubtle` | white 5% | `rgba(23,23,38,0.05)` | |
| `shimmer` | white 8% | `#F1E7EB` | skeleton base |
| aliases `ink`, `inkElevated`, `inkCard`, `lime`, `electricGreen`, `mutedText`, `hairline` | | follow their targets | no change needed |

New tokens to add in step 1 (only where a board needs a value no old token holds):

| New Swift name | Value | Board evidence |
|---|---|---|
| `accentPrimaryPressed` | `#9C1E4E` | link hover, pressed CTA |
| `accentPrimarySoft` | `#FCE4EC` | AI Coach button fill, hero card gradient start |
| `backgroundWash` | `#FCE8EF` | top of the page gradient (to cream at 34%) |
| `textBody` | `#3F3F55` | card body copy `.sub` (10.2 on white) |
| `textDisabled` | `#B9B0B7` | rest-day dash. Decorative only (1.99), never for words |
| `borderStrong` | `rgba(23,23,38,0.14)` | secondary button, planned-day ring |
| `controlDisabled` | `#D9CDD3` | disabled button fill, label `#5C5C72` |
| `accentEnergyText` | `#B45309` | orange chip text (5.02 on white) |
| `accentRecoveryText` | `#1D4ED8` | coach-blue chip text (6.7 on white) |
| `accentRecoverySoft` | `#DCE8FB` | coach avatar and note fill |
| `accentHeartText` | `#C0262D` | pain chip text (5.9 on white) |
| `shimmerHighlight` | `#F8F0F3` | skeleton sweep |

`RunSmartBrand.swift` aliases (`primaryLime`, `background`, `card`, `secondaryCard`,
`success`, `warning`) follow their targets. Renaming `primaryLime` waits for step 5.

### Workout type tiles (38 pt, radius 11, 135° gradient, white glyph)

| Type | Gradient |
|---|---|
| Easy, Recovery | `#34D399` to `#2DDC82` |
| Tempo, Intervals, Hills | `#FACC15` to `#FB923C` |
| Strength | `#5EEAD4` to `#60A5FA` |
| Long | `#34D399` to `#A78BFA` |
| Rest | no tile, `#B9B0B7` dash |

## 2. Type

Boards set every screen in `-apple-system` (SF Pro, `.default` design). Only the brand
sheet uses `ui-rounded`. Numbers are bold SF Pro, not monospaced.

Recommendation for step 1 (founder to confirm): `.default` for text, `.rounded` only for
`displayXL` and the hero metric, and `.monospacedDigit()` on live numbers instead of the
monospaced design.

Map to `RunSmartTypography.swift:3-22`:

| Swift name | Today | New | Board evidence |
|---|---|---|---|
| `displayXL` | 56 black rounded | 40 heavy rounded | brand and finish numbers |
| `displayLG` | 42 bold | 34 heavy, tracking -0.02em | hero "8.2 km tempo" |
| `displayMD` | 34 bold | 27 heavy, tracking -0.01em | "Good morning, Alex", screen titles |
| `headingLG` | 24 semibold | 21 heavy | empty and error titles, sheet titles |
| `headingMD` | 20 semibold | 17 bold | card titles, athlete names `.nm` |
| `bodyLG` | 17 regular | 16 regular | list rows |
| `bodyMD` | 15 regular | 15 regular (keep) | state copy |
| new `bodySM` | | 14 regular | most common body size (94 uses) |
| `labelLG` | 13 heavy | 13 semibold | chips, meta |
| `labelSM` | 11 bold | 12 bold, uppercase, tracking 1.7 pt (0.14em) | section label `.lbl` |
| new `tabLabel` | | 11 semibold | tab bar, day letters |
| `metric` | 28 semibold mono | 28 bold + `monospacedDigit` | |
| `metricLG` | 42 semibold mono | 34 heavy + `monospacedDigit` | |
| `metricSM` | 17 medium mono | 19 bold + `monospacedDigit` | stat tiles (steps, sleep) |
| `metricXS` | 12 medium mono | 12 semibold + `monospacedDigit` | |
| `buttonLabel` | 16 bold | 16 heavy (hero CTA 17 heavy) | `.btn` |

`displayTightTracking` and `runSmartSectionLabelTracking` (`RunSmartTypography.swift:25-32`)
return `tracking(0)` today. Step 1 makes them apply the values above.

## 3. Spacing (`RunSmartSpacing`, `RunSmartDesignSystem.swift:37-43`)

Keep the scale (6, 10, 16, 24, 32) so layouts do not shift. Board values:

| Use | Value | Swift |
|---|---|---|
| Screen side padding | 16 (header 18) | `md` |
| Gap between cards | 12 | new `cardGap = 12` |
| Hero card padding | 20 | new `heroPadding = 20` |
| Compact card padding | 14 to 16 | `md` |
| Grid gap (stat tiles) | 8 | new `gridGap = 8` |
| Chip gap | 8 | |

## 4. Radius (`RunSmartRadius`, `RunSmartDesignSystem.swift:45-50`)

| Swift name | Today | New | Board evidence |
|---|---|---|---|
| `sm` | 14 | 14 (keep) | banners, AI Coach button, nudge chips |
| `md` | 20 | 22 | sheets, menu cards, secondary cards |
| `lg` | 28 | 26 | the card radius (`.card`) |
| `pill` | 999 | 999 (keep) | buttons, chips |
| new `tile` | | 18 | stat tiles, nudge row |
| new `icon` | | 11 | workout type tile |
| tab bar | 34 (literal) | 34 (keep) | |

## 5. Components

### Card (`ContentCard`, `HeroCard`, `GlassCard`, `RunSmartPanel`)
- White, 1 px `border` (`rgba(23,23,38,0.08)`), radius 26, no shadow, no gradient stroke.
- Hero (today's workout): border `rgba(179,36,90,0.45)`, fill gradient 160° from
  `#FCE4EC` to white at 60%, padding 20.
- Nudge row: radius 18, fill `rgba(179,36,90,0.06)`, border `rgba(179,36,90,0.18)`.
- Quote box (coach note): fill `rgba(23,23,38,0.04)`, radius 16, text `#2A2A3A`.
- Remove the dark glows: `HeroCard` accent shadow, `ContentCard` black shadow,
  `RunSmartPanel` white sheen.

### Buttons (`NeonButtonStyle`, `RunSmartDesignSystem.swift:501-544`)

| Kind | Fill | Text | Size |
|---|---|---|---|
| Primary | `#B3245A`, pill | white, 16 heavy | min height 50, padding 15 |
| Hero CTA ("Start run", "Save as draft") | same | 17 to 18 heavy | padding 16 to 18, shadow `0 8 30 rgba(179,36,90,0.25)` |
| Secondary | white, 1 px `borderStrong` | Night, 15 bold | min height 48 |
| Tertiary | none | `#5C5C72`, 15 semibold | min height 44 |
| Disabled | `#D9CDD3` | `#5C5C72` | |
| Destructive | white, 1 px `borderStrong` | `#C0262D`, 16 heavy | step 1 default; boards do not draw one |

Drop the lime-to-green gradient and glow. Pressed: `#9C1E4E` plus the existing 0.98 scale.

### Chips (`StatusChip`, `MetricPill`)
Pill, 13 semibold, padding 6 x 11, tint fill plus dark text:

| Kind | Fill | Text |
|---|---|---|
| Berry (distance, plan) | `rgba(179,36,90,0.14)` | `#B3245A` |
| Energy (pace) | `rgba(251,146,60,0.16)` | `#B45309` |
| Coach and phase | `rgba(96,165,250,0.16)` | `#1D4ED8` |
| Pain and danger | `rgba(240,82,82,0.16)` | `#C0262D` |

`StatusChip` today uses `tint.opacity(0.14)` for both: on light, text needs the darker
`*Text` token. Tappable chips keep a 44 pt minimum height.

### Section label (`SectionLabel`, `RunSmartDesignSystem.swift:546-565`)
12 bold, uppercase, tracking 1.7, `#B3245A`. Trailing text 13 `#5C5C72`.

### Segmented picker (`SegmentedPillPicker`)
Track `#F4ECEF`, selected pill white with Night text, others `#5C5C72`.

### Tab bar (`CustomTabBar`, `RunSmartDesignSystem.swift:716-798`)
- Floating: inset 12 left and right, 14 from the bottom, white, 1 px `border`,
  radius 34, padding 10 x 6, no material blur, no shadow. The boards say white at 97%;
  step 1 made it opaque because scrolled text showed through on device.
- Five equal tabs: Today, Plan, Run, Report, Profile (Coach replaces a tab for coaches).
  Run is a normal tab: no raised 64 pt button.
- Each icon sits in a 34 pt circle with a 1.5 px `rgba(23,23,38,0.22)` ring. Selected:
  berry-filled circle, white glyph, berry label. Label 11 semibold `#6B6B80`.
- Glyphs are line icons (sun, calendar, play, bars, person), not the "RS" mark.
- Badge: berry capsule, white 11 bold text.

### Header
Greeting 27 heavy plus a meta line (14, `#5C5C72`, streak flame `#FB923C`). AI Coach
button on the right: 44 x 44, radius 14, fill `#FCE4EC`, border `rgba(179,36,90,0.3)`,
berry sparkle glyph. The AI is called "AI Coach".

### Week strip
30 pt dots. Done: berry fill, white check. Today: 2 px berry ring, berry letter.
Planned: 1.5 px `borderStrong` ring. Rest: `#B9B0B7` dash. Letters 11 semibold `#6B6B80`.

### Background (`RunSmartBackground`, `RunSmartDesignSystem.swift:52-142`)
One linear gradient, top to bottom: `#FCE8EF` at 0%, `#FFF7F0` from 34%. Drop the
per-tab radial glows.

### Sheets and menus
Sheet card radius 22, white, 1.5 px `rgba(179,36,90,0.7)` border when it is the active
item, shadow `0 12 40 rgba(23,23,38,0.35)` over a Night scrim.

## 6. States (from `AuStates*.dc.html`)

| State | Look |
|---|---|
| Loading | Skeleton blocks, radius 12, gradient `#F1E7EB` / `#F8F0F3` / `#F1E7EB`. Tab bar stays. |
| Empty | 64 pt disc `#F4ECEF` with a berry glyph, title 21 heavy, body 15, primary button, tertiary button |
| Error | Same layout as empty. Copy says data is safe; "Try again" primary, "Just run" tertiary |
| Offline | Night `#171726` banner, radius 14, white 13 pt text, under the header; saved content stays visible with "Saved at HH:MM" |
| Partial | Normal screen; the missing part shows a one-line note in `#5C5C72` |
| Focus ring | `0 0 0 3px rgba(255,247,240,0.9)` halo around chips on colored fills |

## 7. Exceptions to check in step 1

- Share posters and route images (`Features/Sharing/*`, `ShareRunView.swift`) are
  exported pictures, not screens. Keep them dark until the founder picks a look.
- Maps (`RunSmartMapViews.swift`, `LiveRunMapPage.swift`) keep the system map style; only
  overlays change.
- Live Activity extension (`RunSmartRunLiveActivityExtension`) follows the system, out of
  scope for step 1.
