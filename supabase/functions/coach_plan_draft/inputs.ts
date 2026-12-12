// C8.6 D1 inputs (UX spec §C.4). The app checks the same rules inline
// (CoachPlanDraftInputs in IOS RunSmart app/Services/Coach/CoachPlanDraftService.swift);
// the server checks them again because the request body is the client's word.
//
// Only these fields leave the function for the model. No names, no runs, no GPS:
// a body carrying route or location keys is refused, like coach_message does.

type JsonRecord = Record<string, unknown>;

export const GOALS = ["5k", "10k", "half-marathon", "marathon", "general"] as const;
export type DraftGoal = typeof GOALS[number];
export const LEVELS = ["beginner", "intermediate", "advanced"] as const;
export type DraftLevel = typeof LEVELS[number];

export const RUNS_PER_WEEK = [2, 6] as const;
export const MAX_PLAN_WEEKS = 16;
/** "General fitness" has no race date to count back from. */
export const GENERAL_FITNESS_WEEKS = 8;
export const MAX_NOTES_LENGTH = 300;
/** Same placeholders as GroupPlanRules.minWeeksBeforeRace in the app. */
export const MIN_WEEKS: Record<Exclude<DraftGoal, "general">, number> = {
  "5k": 4,
  "10k": 6,
  "half-marathon": 8,
  marathon: 12,
};

export interface DraftInputs {
  athleteId: string;
  goal: DraftGoal;
  raceDate: string | null;
  runsPerWeek: number;
  level: DraftLevel;
  startDate: string;
  notes: string | null;
  weeks: number;
}

export type InputsResult = { ok: true; inputs: DraftInputs } | { ok: false; detail: string };

const FORBIDDEN_KEYS = new Set([
  "latitude", "longitude", "lat", "lng", "lon", "coordinates", "coordinate", "routepoints", "route_points",
  "polyline", "gps", "points", "location", "route",
]);

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;

export function containsForbiddenKeys(value: unknown): boolean {
  if (Array.isArray(value)) return value.some(containsForbiddenKeys);
  if (!value || typeof value !== "object") return false;
  for (const [key, nested] of Object.entries(value as JsonRecord)) {
    if (FORBIDDEN_KEYS.has(key.replace(/[^a-z0-9_]/gi, "").toLowerCase())) return true;
    if (containsForbiddenKeys(nested)) return true;
  }
  return false;
}

function validDate(value: unknown): string | null {
  if (typeof value !== "string" || !ISO_DATE.test(value)) return null;
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value ? null : value;
}

function daysBetween(from: string, to: string): number {
  return Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000);
}

/** Weeks from the start date through race day: ceil((race - start + 1) / 7). */
export function planWeeks(startDate: string, raceDate: string): number {
  return Math.ceil((daysBetween(startDate, raceDate) + 1) / 7);
}

/**
 * Reads the request body into the only inputs the model sees. `today` is the server's UTC
 * date; the start date may be a day either side of it, for the coach's own time zone.
 */
export function sanitizeDraftRequest(body: unknown, today: string): InputsResult {
  if (!body || typeof body !== "object" || Array.isArray(body)) return { ok: false, detail: "body" };
  if (containsForbiddenKeys(body)) return { ok: false, detail: "forbidden_keys" };
  const raw = body as JsonRecord;

  const athleteId = typeof raw.athleteId === "string" && UUID.test(raw.athleteId) ? raw.athleteId.toLowerCase() : null;
  if (!athleteId) return { ok: false, detail: "athleteId" };
  const goal = (GOALS as readonly unknown[]).includes(raw.goal) ? raw.goal as DraftGoal : null;
  if (!goal) return { ok: false, detail: "goal" };
  const level = (LEVELS as readonly unknown[]).includes(raw.level) ? raw.level as DraftLevel : null;
  if (!level) return { ok: false, detail: "level" };
  const runsPerWeek = raw.runsPerWeek;
  if (typeof runsPerWeek !== "number" || !Number.isInteger(runsPerWeek) ||
    runsPerWeek < RUNS_PER_WEEK[0] || runsPerWeek > RUNS_PER_WEEK[1]) {
    return { ok: false, detail: "runsPerWeek" };
  }
  const startDate = validDate(raw.startDate);
  if (!startDate) return { ok: false, detail: "startDate" };
  const offset = daysBetween(today, startDate);
  if (offset < -1 || offset > 120) return { ok: false, detail: "startDate" };

  let notes: string | null = null;
  if (raw.notes != null) {
    if (typeof raw.notes !== "string") return { ok: false, detail: "notes" };
    const trimmed = raw.notes.trim();
    if (trimmed.length > MAX_NOTES_LENGTH) return { ok: false, detail: "notes" };
    notes = trimmed || null;
  }

  let raceDate: string | null = null;
  let weeks = GENERAL_FITNESS_WEEKS;
  if (goal !== "general") {
    raceDate = validDate(raw.raceDate);
    if (!raceDate || raceDate <= startDate) return { ok: false, detail: "raceDate" };
    weeks = planWeeks(startDate, raceDate);
    if (weeks > MAX_PLAN_WEEKS) return { ok: false, detail: "too_long" };
    if (weeks < MIN_WEEKS[goal]) return { ok: false, detail: "too_short" };
  }

  return { ok: true, inputs: { athleteId, goal, raceDate, runsPerWeek, level, startDate, notes, weeks } };
}
