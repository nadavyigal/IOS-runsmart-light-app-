import { assert, assertEquals, assertFalse } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { containsForbiddenKeys, planWeeks, sanitizeDraftRequest } from "./inputs.ts";

// C8.6 D1 inputs, checked again on the server: the 16-week cap, the per-distance
// minimums, and nothing but the D1 fields (no GPS, no names) reaches the model.

const TODAY = "2026-12-09";
const ATHLETE = "aaaaaaaa-0000-4000-8000-00000000000a";
const valid = {
  athleteId: ATHLETE, goal: "10k", raceDate: "2027-03-14", runsPerWeek: 3, level: "beginner",
  startDate: "2026-12-10", notes: "  knee history, prefers mornings  ",
};

Deno.test("a valid request keeps only the D1 fields, trimmed", () => {
  const result = sanitizeDraftRequest({ ...valid, athleteName: "Yoni", extra: 1 }, TODAY);
  assert(result.ok);
  assertEquals(result.inputs, {
    athleteId: ATHLETE, goal: "10k", raceDate: "2027-03-14", runsPerWeek: 3, level: "beginner",
    startDate: "2026-12-10", notes: "knee history, prefers mornings", weeks: 14,
  });
});

Deno.test("general fitness needs no race date and runs 8 weeks", () => {
  const result = sanitizeDraftRequest({ ...valid, goal: "general", raceDate: null }, TODAY);
  assert(result.ok);
  assertEquals(result.inputs.raceDate, null);
  assertEquals(result.inputs.weeks, 8);
});

Deno.test("weeks cover the start date through race day", () => {
  assertEquals(planWeeks("2026-12-14", "2026-12-20"), 1);
  assertEquals(planWeeks("2026-12-14", "2026-12-21"), 2);
  assertEquals(planWeeks("2026-12-14", "2027-04-04"), 16);
  assertEquals(planWeeks("2026-12-14", "2027-04-05"), 17);
});

const refusals: [string, Record<string, unknown>, string][] = [
  ["over 16 weeks", { raceDate: "2027-06-01" }, "too_long"],
  ["10K under 6 weeks", { raceDate: "2027-01-10" }, "too_short"],
  ["marathon under 12 weeks", { goal: "marathon", raceDate: "2027-02-20" }, "too_short"],
  ["race before the start", { raceDate: "2026-12-09" }, "raceDate"],
  ["race date missing for a race goal", { raceDate: null }, "raceDate"],
  ["not a real date", { raceDate: "2027-02-30" }, "raceDate"],
  ["start date in the past", { startDate: "2026-12-01" }, "startDate"],
  ["runs per week 7", { runsPerWeek: 7 }, "runsPerWeek"],
  ["runs per week 1", { runsPerWeek: 1 }, "runsPerWeek"],
  ["unknown goal", { goal: "ultra" }, "goal"],
  ["unknown level", { level: "elite" }, "level"],
  ["bad athlete id", { athleteId: "yoni" }, "athleteId"],
  ["notes over 300 characters", { notes: "x".repeat(301) }, "notes"],
  ["GPS in the body", { route: { lat: 32.1, lng: 34.8 } }, "forbidden_keys"],
  ["coordinates nested deep", { meta: [{ coordinates: [1, 2] }] }, "forbidden_keys"],
];

for (const [name, change, detail] of refusals) {
  Deno.test(`refuses: ${name}`, () => {
    const result = sanitizeDraftRequest({ ...valid, ...change }, TODAY);
    assertFalse(result.ok);
    if (!result.ok) assertEquals(result.detail, detail);
  });
}

Deno.test("forbidden keys match however they are spelled", () => {
  assert(containsForbiddenKeys({ Route_Points: [] }));
  assert(containsForbiddenKeys({ "lat-itude": 1 }));
  assertFalse(containsForbiddenKeys({ goal: "10k", notes: "my route is hilly" }));
});
