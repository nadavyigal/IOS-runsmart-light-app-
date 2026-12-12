import { assert, assertEquals, assertFalse } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { PHASES, addDaysISO, type PlanWindow, validatePlan, validateWorkoutStructure } from "./structure.ts";

// C8.6 AC2: every AI workout_structure is checked against the C8.3 shape the app parses
// (CoachWorkoutSteps.swift) before anything is saved, and one bad workout rejects the plan.

const step = (fields: Record<string, unknown>) => ({
  distance_meters: null, duration_seconds: null, pace_from_seconds_per_km: null, pace_to_seconds_per_km: null,
  effort: null, recover_kind: null, ...fields,
});
const top = (fields: Record<string, unknown>) => ({ ...step(fields), repeat_count: null, steps: null, ...fields });

const intervals = [
  top({ type: "warmup", duration_seconds: 900, effort: "easy" }),
  top({
    type: "repeat", repeat_count: 6, steps: [
      step({ type: "run", distance_meters: 800, pace_from_seconds_per_km: 230, pace_to_seconds_per_km: 240 }),
      step({ type: "recovery", duration_seconds: 90, recover_kind: "jog" }),
    ],
  }),
  top({ type: "cooldown", duration_seconds: 600 }),
];

Deno.test("a 6 × 800 m session normalizes to the version 1 wire shape", () => {
  const result = validateWorkoutStructure(intervals);
  assert(result.ok);
  assertEquals(result.structure, {
    version: 1,
    source: "ai",
    steps: [
      { type: "warmup", duration_seconds: 900, effort: "easy" },
      {
        type: "repeat", repeat_count: 6, steps: [
          { type: "run", distance_meters: 800, pace_from_seconds_per_km: 230, pace_to_seconds_per_km: 240, pace_seconds_per_km: 235 },
          { type: "recovery", duration_seconds: 90, recover_kind: "jog" },
        ],
      },
      { type: "cooldown", duration_seconds: 600 },
    ],
  });
});

Deno.test("a recovery step without a kind defaults to jog, like the app", () => {
  const result = validateWorkoutStructure([top({ type: "run", duration_seconds: 60 }), top({ type: "recovery", duration_seconds: 60 })]);
  assert(result.ok);
  assertEquals((result.structure.steps as Record<string, unknown>[])[1].recover_kind, "jog");
});

const rejects: [string, unknown][] = [
  ["empty steps", []],
  ["not an array", { steps: [] }],
  ["unknown type", [top({ type: "sprint", distance_meters: 100 })]],
  ["no run step", [top({ type: "warmup", duration_seconds: 600 })]],
  ["distance and time", [top({ type: "run", distance_meters: 800, duration_seconds: 200 })]],
  ["neither distance nor time", [top({ type: "run" })]],
  ["distance under 50 m", [top({ type: "run", distance_meters: 20 })]],
  ["time over 5 h", [top({ type: "run", duration_seconds: 18_001 })]],
  ["fractional meters", [top({ type: "run", distance_meters: 800.5 })]],
  ["half a pace range", [top({ type: "run", distance_meters: 800, pace_from_seconds_per_km: 230 })]],
  ["pace range reversed", [top({ type: "run", distance_meters: 800, pace_from_seconds_per_km: 250, pace_to_seconds_per_km: 240 })]],
  ["unknown effort", [top({ type: "run", distance_meters: 800, effort: "max" })]],
  ["recover kind on a run", [top({ type: "run", distance_meters: 800, recover_kind: "walk" })]],
  ["repeat count 1", [top({ type: "repeat", repeat_count: 1, steps: [step({ type: "run", distance_meters: 400 })] })]],
  ["repeat count 31", [top({ type: "repeat", repeat_count: 31, steps: [step({ type: "run", distance_meters: 400 })] })]],
  ["empty repeat", [top({ type: "repeat", repeat_count: 4, steps: [] })]],
  ["nested repeat", [top({
    type: "repeat", repeat_count: 2,
    steps: [{ type: "repeat", repeat_count: 2, steps: [step({ type: "run", distance_meters: 400 })] }],
  })]],
  ["over 100 steps expanded", [top({
    type: "repeat", repeat_count: 30,
    steps: [step({ type: "run", distance_meters: 400 }), step({ type: "recovery", duration_seconds: 60 }),
      step({ type: "run", distance_meters: 200 }), step({ type: "recovery", duration_seconds: 30 })],
  })]],
];

for (const [name, steps] of rejects) {
  Deno.test(`rejects: ${name}`, () => {
    assertFalse(validateWorkoutStructure(steps).ok);
  });
}

const window: PlanWindow = { startDate: "2026-12-14", weeks: 2, runsPerWeek: 3, raceDate: null };
const workout = (fields: Record<string, unknown>) => ({
  week: 1, day: 1, type: "easy", distance_km: 5, duration_minutes: 30, pace_seconds_per_km: null,
  intensity: "easy", phase: "base", notes: "Easy and relaxed.", steps: null, ...fields,
});

Deno.test("week and day become dates from the start, sorted", () => {
  const result = validatePlan({
    workouts: [workout({ week: 2, day: 3 }), workout({ week: 1, day: 1 }), workout({ week: 1, day: 4, type: "intervals", steps: intervals })],
  }, window);
  assert(result.ok);
  assertEquals(result.workouts.map((w) => w.scheduled_date), ["2026-12-14", "2026-12-17", "2026-12-23"]);
  assertEquals(result.workouts[1].workout_structure?.version, 1);
  assertEquals(result.workouts[0].workout_structure, null);
});

Deno.test("one invalid structure rejects the whole plan (no partial rows)", () => {
  const bad = [top({ type: "warmup", duration_seconds: 600 })];
  const result = validatePlan({ workouts: [workout({}), workout({ day: 3, type: "tempo", steps: bad })] }, window);
  assertFalse(result.ok);
});

const planRejects: [string, Record<string, unknown>[], typeof window][] = [
  ["two runs on one day", [workout({}), workout({})], window],
  ["week past the plan", [workout({ week: 3 })], window],
  ["day 8", [workout({ day: 8 })], window],
  ["a rest row", [workout({ type: "rest" })], window],
  ["unknown type", [workout({ type: "swim" })], window],
  ["distance over 200 km", [workout({ distance_km: 250 })], window],
  ["unknown intensity", [workout({ intensity: "max" })], window],
  ["more runs than runs per week", [1, 2, 3, 4].map((day) => workout({ day })), window],
  ["only runs after race day", [workout({ week: 2, day: 2 })], { ...window, raceDate: "2026-12-21" }],
  ["no workouts", [], window],
];

Deno.test("a run after race day is dropped, the rest of the plan is kept", () => {
  const result = validatePlan({
    workouts: [
      workout({ week: 2, day: 1, type: "race-pace" }),
      workout({ week: 1, day: 1 }),
      workout({ week: 2, day: 2 }),
    ],
  }, { ...window, raceDate: "2026-12-21" });
  assert(result.ok);
  assertEquals(result.workouts.map((w) => w.scheduled_date), ["2026-12-14", "2026-12-21"]);
  assertEquals(result.droppedAfterRace, 1);
});

for (const [name, workouts, planWindow] of planRejects) {
  Deno.test(`plan rejects: ${name}`, () => {
    assertFalse(validatePlan({ workouts }, planWindow).ok);
  });
}

Deno.test("a run in a week past race week is dropped, even when it is malformed", () => {
  const result = validatePlan({
    workouts: [workout({}), workout({ week: 3, type: "swim" })],
  }, { ...window, raceDate: "2026-12-21" });
  assert(result.ok);
  assertEquals(result.workouts.map((w) => w.scheduled_date), ["2026-12-14"]);
  assertEquals(result.droppedAfterRace, 1);
});

Deno.test("every phase the model may use is saved as one the database accepts", () => {
  // coach_save_ai_plan_draft and the training_phase check constraints (M7).
  const accepted = ["base", "build", "peak", "taper"];
  for (const phase of PHASES) {
    const result = validatePlan({ workouts: [workout({ phase })] }, window);
    assert(result.ok);
    assert(accepted.includes(result.workouts[0].training_phase!), `${phase} would be refused`);
  }
});

Deno.test("addDaysISO crosses months and years in UTC", () => {
  assertEquals(addDaysISO("2026-12-28", 7), "2027-01-04");
  assertEquals(addDaysISO("2028-02-28", 1), "2028-02-29");
});
