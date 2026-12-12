// C8.6: validates the AI's workouts before anything is saved.
//
// `workout_structure` follows the C8.3 shape that the app parses in
// IOS RunSmart app/Services/Coach/CoachWorkoutSteps.swift (version 1):
//
//   {"version":1,"source":"ai","steps":[
//     {"type":"warmup","duration_seconds":600,"effort":"easy"},
//     {"type":"repeat","repeat_count":6,"steps":[
//        {"type":"run","distance_meters":800,"pace_from_seconds_per_km":230,"pace_to_seconds_per_km":240},
//        {"type":"recovery","recover_kind":"jog","duration_seconds":90}]},
//     {"type":"cooldown","duration_seconds":600}]}
//
// The bounds are the app's (CoachStepAmount, CoachRepeat, the 100-step cap), so every
// saved structure opens in the C8.3 editor. The server's coach_workout_structure_ok
// (object, at most 16 KB, 1 to 100 object steps) is a looser subset of these checks.
// Workout fields mirror coach_workout_fields_check.

type JsonRecord = Record<string, unknown>;

export const STRUCTURE_VERSION = 1;
export const MAX_STRUCTURE_BYTES = 16_384;
export const MAX_EXPANDED_STEPS = 100;
export const METERS_RANGE = [50, 50_000] as const;
export const SECONDS_RANGE = [10, 18_000] as const;
export const REPEAT_RANGE = [2, 30] as const;
export const MAX_REPEAT_INNER = 20;

export const STEP_TYPES = ["warmup", "run", "recovery", "cooldown"] as const;
export const EFFORTS = ["easy", "steady", "hard"] as const;
export const RECOVER_KINDS = ["jog", "walk", "stand"] as const;

export const WORKOUT_TYPES = [
  "easy", "tempo", "intervals", "long", "time-trial", "hill", "rest", "race-pace", "recovery", "fartlek",
] as const;
export const INTENSITIES = ["easy", "moderate", "threshold", "vo2max", "anaerobic"] as const;
export const MAX_NOTES = 2000;

export type StructureResult = { ok: true; structure: JsonRecord } | { ok: false; reason: string };

function isRecord(value: unknown): value is JsonRecord {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function isInt(value: unknown): value is number {
  return typeof value === "number" && Number.isInteger(value);
}

function inRange(value: number, [min, max]: readonly [number, number]): boolean {
  return value >= min && value <= max;
}

/** One non-repeat step, normalized to the wire keys. Nulls from the strict schema are dropped. */
function normalizeStep(raw: unknown, where: string): JsonRecord | string {
  if (!isRecord(raw)) return `${where}: not an object`;
  const type = raw.type;
  if (typeof type !== "string" || !(STEP_TYPES as readonly string[]).includes(type)) return `${where}: type`;
  const step: JsonRecord = { type };

  const meters = raw.distance_meters ?? null;
  const seconds = raw.duration_seconds ?? null;
  if ((meters === null) === (seconds === null)) return `${where}: needs exactly one of distance or time`;
  if (meters !== null) {
    if (!isInt(meters) || !inRange(meters, METERS_RANGE)) return `${where}: distance_meters`;
    step.distance_meters = meters;
  } else {
    if (!isInt(seconds) || !inRange(seconds as number, SECONDS_RANGE)) return `${where}: duration_seconds`;
    step.duration_seconds = seconds;
  }

  const paceFrom = raw.pace_from_seconds_per_km ?? null;
  const paceTo = raw.pace_to_seconds_per_km ?? null;
  if ((paceFrom === null) !== (paceTo === null)) return `${where}: pace needs both ends`;
  if (paceFrom !== null) {
    if (!isInt(paceFrom) || !isInt(paceTo) || paceFrom < 120 || (paceTo as number) > 1200 || paceFrom > (paceTo as number)) {
      return `${where}: pace`;
    }
    step.pace_from_seconds_per_km = paceFrom;
    step.pace_to_seconds_per_km = paceTo;
    step.pace_seconds_per_km = Math.round((paceFrom + (paceTo as number)) / 2);
  }

  const effort = raw.effort ?? null;
  if (effort !== null) {
    if (typeof effort !== "string" || !(EFFORTS as readonly string[]).includes(effort)) return `${where}: effort`;
    step.effort = effort;
  }

  const recover = raw.recover_kind ?? null;
  if (type === "recovery") {
    if (recover !== null && (typeof recover !== "string" || !(RECOVER_KINDS as readonly string[]).includes(recover))) {
      return `${where}: recover_kind`;
    }
    step.recover_kind = recover ?? "jog";
  } else if (recover !== null) {
    return `${where}: recover_kind on a non-recovery step`;
  }
  return step;
}

/**
 * Validates and normalizes the steps the model returned for one workout. Returns the
 * `workout_structure` object to save, or why it was rejected.
 */
export function validateWorkoutStructure(rawSteps: unknown): StructureResult {
  if (!Array.isArray(rawSteps) || rawSteps.length === 0) return { ok: false, reason: "steps: empty" };
  const steps: JsonRecord[] = [];
  let expanded = 0;
  let hasRun = false;

  for (const [index, raw] of rawSteps.entries()) {
    const where = `steps[${index}]`;
    if (isRecord(raw) && raw.type === "repeat") {
      const count = raw.repeat_count;
      if (!isInt(count) || !inRange(count, REPEAT_RANGE)) return { ok: false, reason: `${where}: repeat_count` };
      const inner = raw.steps;
      if (!Array.isArray(inner) || inner.length === 0 || inner.length > MAX_REPEAT_INNER) {
        return { ok: false, reason: `${where}: repeat steps` };
      }
      const innerSteps: JsonRecord[] = [];
      for (const [innerIndex, innerRaw] of inner.entries()) {
        if (isRecord(innerRaw) && innerRaw.type === "repeat") return { ok: false, reason: `${where}: nested repeat` };
        const step = normalizeStep(innerRaw, `${where}.steps[${innerIndex}]`);
        if (typeof step === "string") return { ok: false, reason: step };
        if (step.type === "run") hasRun = true;
        innerSteps.push(step);
      }
      expanded += count * innerSteps.length;
      steps.push({ type: "repeat", repeat_count: count, steps: innerSteps });
    } else {
      const step = normalizeStep(raw, where);
      if (typeof step === "string") return { ok: false, reason: step };
      if (step.type === "run") hasRun = true;
      expanded += 1;
      steps.push(step);
    }
  }

  if (!hasRun) return { ok: false, reason: "steps: no run step" };
  if (expanded > MAX_EXPANDED_STEPS) return { ok: false, reason: "steps: over 100 expanded" };
  const structure: JsonRecord = { version: STRUCTURE_VERSION, source: "ai", steps };
  if (new TextEncoder().encode(JSON.stringify(structure)).length > MAX_STRUCTURE_BYTES) {
    return { ok: false, reason: "steps: over 16 KB" };
  }
  return { ok: true, structure };
}

/** What coach_save_ai_plan_draft receives for one workout. */
export interface DraftWorkoutRow {
  scheduled_date: string;
  week: number;
  type: string;
  distance: number;
  duration: number | null;
  pace: number | null;
  intensity: string | null;
  notes: string | null;
  training_phase: string | null;
  workout_structure: JsonRecord | null;
}

export interface PlanWindow {
  startDate: string;
  weeks: number;
  runsPerWeek: number;
  raceDate: string | null;
}

export type PlanResult =
  | { ok: true; workouts: DraftWorkoutRow[]; droppedAfterRace: number }
  | { ok: false; reason: string };

export const PHASES = ["base", "build", "peak", "taper", "race"] as const;

/** `yyyy-MM-dd` plus `days`, in UTC so no zone shifts the date. */
export function addDaysISO(iso: string, days: number): string {
  const date = new Date(`${iso}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

/**
 * Validates the whole plan. Any bad workout rejects the plan: a draft is saved whole or
 * not at all (C8.6 AC3, no partial rows). The one exception: runs dated after race day are
 * dropped. The model tends to fill out the race week, and the coach reviews the draft anyway.
 */
export function validatePlan(raw: unknown, window: PlanWindow): PlanResult {
  if (!isRecord(raw) || !Array.isArray(raw.workouts)) return { ok: false, reason: "workouts: missing" };
  const rows: DraftWorkoutRow[] = [];
  const dates = new Set<string>();
  const perWeek = new Map<number, number>();
  let droppedAfterRace = 0;

  for (const [index, item] of raw.workouts.entries()) {
    const where = `workouts[${index}]`;
    if (!isRecord(item)) return { ok: false, reason: `${where}: not an object` };
    const { week, day } = item;
    if (!isInt(week) || week < 1) return { ok: false, reason: `${where}: week` };
    if (!isInt(day) || day < 1 || day > 7) return { ok: false, reason: `${where}: day` };
    // Race day is always in the last week, so any later week is after the race too.
    const pastLastWeek = week > window.weeks;
    const offset = (week - 1) * 7 + (day - 1);
    if (window.raceDate && (pastLastWeek || addDaysISO(window.startDate, offset) > window.raceDate)) {
      droppedAfterRace += 1;
      continue;
    }
    if (pastLastWeek) return { ok: false, reason: `${where}: week` };
    const date = addDaysISO(window.startDate, offset);
    if (dates.has(date)) return { ok: false, reason: `${where}: two workouts on ${date}` };
    dates.add(date);

    const type = item.type;
    if (typeof type !== "string" || !(WORKOUT_TYPES as readonly string[]).includes(type) || type === "rest") {
      return { ok: false, reason: `${where}: type` };
    }
    const distance = item.distance_km;
    if (typeof distance !== "number" || !Number.isFinite(distance) || distance < 0 || distance > 200) {
      return { ok: false, reason: `${where}: distance_km` };
    }
    const duration = item.duration_minutes ?? null;
    if (duration !== null && (!isInt(duration) || duration < 0 || duration > 1440)) {
      return { ok: false, reason: `${where}: duration_minutes` };
    }
    const pace = item.pace_seconds_per_km ?? null;
    if (pace !== null && (!isInt(pace) || pace < 0 || pace > 3600)) return { ok: false, reason: `${where}: pace` };
    const intensity = item.intensity ?? null;
    if (intensity !== null && (typeof intensity !== "string" || !(INTENSITIES as readonly string[]).includes(intensity))) {
      return { ok: false, reason: `${where}: intensity` };
    }
    const phase = item.phase ?? null;
    if (phase !== null && (typeof phase !== "string" || !(PHASES as readonly string[]).includes(phase))) {
      return { ok: false, reason: `${where}: phase` };
    }
    const notes = typeof item.notes === "string" ? item.notes.trim().slice(0, MAX_NOTES) : null;

    let structure: JsonRecord | null = null;
    if (item.steps != null) {
      const checked = validateWorkoutStructure(item.steps);
      if (!checked.ok) return { ok: false, reason: `${where}.${checked.reason}` };
      structure = checked.structure;
    }

    perWeek.set(week, (perWeek.get(week) ?? 0) + 1);
    rows.push({
      scheduled_date: date,
      week,
      type,
      distance: Math.round(distance * 100) / 100,
      duration,
      pace,
      intensity,
      notes: notes || null,
      // The database has no "race" phase, so race day is saved as part of the taper.
      training_phase: phase === "race" ? "taper" : phase,
      workout_structure: structure,
    });
  }

  if (rows.length === 0) return { ok: false, reason: "workouts: empty" };
  for (const [week, count] of perWeek) {
    if (count > window.runsPerWeek) return { ok: false, reason: `week ${week}: more than ${window.runsPerWeek} runs` };
  }
  rows.sort((a, b) => a.scheduled_date.localeCompare(b.scheduled_date));
  return { ok: true, workouts: rows, droppedAfterRace };
}
