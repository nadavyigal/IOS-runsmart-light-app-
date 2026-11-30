// Training metrics the iOS app may attach to a run_debrief request
// (spec: web specs/runsmart-training-analytics.md, section 8). Only known keys,
// bounded numbers and short fixed phrases pass; anything else is dropped.
// The app sends them only when health-data consent allows it.

type JsonRecord = Record<string, unknown>;

const NUMBER_FIELDS: Record<string, [number, number]> = {
  runLoad: [0, 1000],
  effortRatio: [0, 2],
  hillAdjustedPaceMinPerKm: [2, 20],
  recentLoad: [0, 1000],
  base: [0, 1000],
};

const LOAD_METHODS = new Set(["pace", "heart_rate", "rpe"]);
const LOAD_TRENDS = new Set(["lower than usual", "about usual", "higher than usual", "much higher than usual"]);
const BEST_EFFORT_PATTERN = /^fastest (1|5|10) km in 90 days$/;

export function sanitizeDebriefMetrics(raw: unknown): JsonRecord | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const input = raw as JsonRecord;
  const out: JsonRecord = {};

  for (const [key, [min, max]] of Object.entries(NUMBER_FIELDS)) {
    const value = input[key];
    if (typeof value === "number" && Number.isFinite(value) && value >= min && value <= max) {
      out[key] = Math.round(value * 100) / 100;
    }
  }
  if (typeof input.loadMethod === "string" && LOAD_METHODS.has(input.loadMethod)) out.loadMethod = input.loadMethod;
  if (typeof input.loadTrend === "string" && LOAD_TRENDS.has(input.loadTrend)) out.loadTrend = input.loadTrend;
  if (typeof input.bestEffort === "string" && BEST_EFFORT_PATTERN.test(input.bestEffort)) out.bestEffort = input.bestEffort;

  return Object.keys(out).length > 0 ? out : null;
}
