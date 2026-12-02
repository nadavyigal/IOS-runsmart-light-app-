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
const LOAD_TRENDS = new Set([
  "lower than usual",
  "about usual",
  "higher than usual",
  "much higher than usual",
]);
const BEST_EFFORT_PATTERN = /^fastest (1|5|10) km in 90 days$/;

export function sanitizeDebriefMetrics(raw: unknown): JsonRecord | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const input = raw as JsonRecord;
  const out: JsonRecord = {};

  for (const [key, [min, max]] of Object.entries(NUMBER_FIELDS)) {
    const value = input[key];
    if (
      typeof value === "number" && Number.isFinite(value) && value >= min &&
      value <= max
    ) {
      out[key] = Math.round(value * 100) / 100;
    }
  }
  if (
    typeof input.loadMethod === "string" && LOAD_METHODS.has(input.loadMethod)
  ) out.loadMethod = input.loadMethod;
  if (typeof input.loadTrend === "string" && LOAD_TRENDS.has(input.loadTrend)) {
    out.loadTrend = input.loadTrend;
  }
  if (
    typeof input.bestEffort === "string" &&
    BEST_EFFORT_PATTERN.test(input.bestEffort)
  ) out.bestEffort = input.bestEffort;

  return Object.keys(out).length > 0 ? out : null;
}

// Server-side consent gate for the cloud prompt. The client flag that keeps
// metrics on device is not proof of consent, so the server decides on its own.
//
// "granted" needs a consent record the server can read. No such record exists
// yet (whether health data may go to the cloud is open decision D10), so every
// request resolves to "unknown" and metrics are dropped. When D10 lands, the
// resolver reads the stored opt-in; the gate below stays the same.
export type CloudMetricsConsent = "granted" | "denied" | "unknown";

/** Ignores anything the client claims about consent; the server has no opt-in record yet. */
export function resolveCloudMetricsConsent(
  _requestBody: unknown,
): CloudMetricsConsent {
  return "unknown";
}

/** Sanitized metrics only when consent is verified as granted; otherwise null (no metrics in the prompt). */
export function debriefMetricsForCloud(
  raw: unknown,
  consent: CloudMetricsConsent,
): JsonRecord | null {
  if (consent !== "granted") return null;
  return sanitizeDebriefMetrics(raw);
}
