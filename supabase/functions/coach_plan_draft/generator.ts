// C8.6: asks the model for a multi-week plan for one athlete.
//
// Reuses coach_message's model selection (OPENAI_MODEL_PLAN tier), strict JSON output
// and refusal / truncation checks. The model sees only the D1 inputs: never the
// athlete's name, the coach's name, runs, routes or health data. The output is
// validated by structure.ts before anything is saved.

import { logModelUsage, reasoningParam, selectCoachModel, type CoachModelSelection } from "../coach_message/openai_model.ts";
import { responseFailureReason, strictJsonText } from "../coach_message/response_format.ts";
import { hasMedicalSignal } from "../coach_message/safety.ts";
import type { DraftInputs } from "./inputs.ts";
import { EFFORTS, INTENSITIES, PHASES, RECOVER_KINDS, STEP_TYPES, WORKOUT_TYPES } from "./structure.ts";

type JsonRecord = Record<string, unknown>;

export const PLAN_DRAFT_TIMEOUT_MS = 90_000;
// Up to 16 weeks × 6 runs. Reasoning tokens count against the cap.
export const PLAN_DRAFT_MAX_OUTPUT_TOKENS = 16_000;

const nullableInt = { type: ["integer", "null"] };
const nullableEnum = (values: readonly string[]) => ({ type: ["string", "null"], enum: [...values, null] });

const STEP_FIELDS: JsonRecord = {
  distance_meters: nullableInt,
  duration_seconds: nullableInt,
  pace_from_seconds_per_km: nullableInt,
  pace_to_seconds_per_km: nullableInt,
  effort: nullableEnum(EFFORTS),
  recover_kind: nullableEnum(RECOVER_KINDS),
};

const INNER_STEP: JsonRecord = {
  type: "object",
  additionalProperties: false,
  required: ["type", ...Object.keys(STEP_FIELDS)],
  properties: { type: { type: "string", enum: [...STEP_TYPES] }, ...STEP_FIELDS },
};

const TOP_STEP: JsonRecord = {
  type: "object",
  additionalProperties: false,
  required: ["type", ...Object.keys(STEP_FIELDS), "repeat_count", "steps"],
  properties: {
    type: { type: "string", enum: [...STEP_TYPES, "repeat"] },
    ...STEP_FIELDS,
    repeat_count: nullableInt,
    steps: { type: ["array", "null"], items: INNER_STEP },
  },
};

export const PLAN_DRAFT_SCHEMA: JsonRecord = {
  type: "object",
  additionalProperties: false,
  required: ["workouts"],
  properties: {
    workouts: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: [
          "week", "day", "type", "distance_km", "duration_minutes", "pace_seconds_per_km",
          "intensity", "phase", "notes", "steps",
        ],
        properties: {
          week: { type: "integer" },
          day: { type: "integer" },
          type: { type: "string", enum: WORKOUT_TYPES.filter((type) => type !== "rest") },
          distance_km: { type: "number" },
          duration_minutes: nullableInt,
          pace_seconds_per_km: nullableInt,
          intensity: nullableEnum(INTENSITIES),
          phase: nullableEnum(PHASES),
          notes: { type: "string" },
          steps: { type: ["array", "null"], items: TOP_STEP },
        },
      },
    },
  },
};

export const PLAN_DRAFT_INSTRUCTIONS = `You draft a running training plan that a human coach will review and edit before their athlete sees it.

Return JSON only, matching the schema.
- One entry per run. Rest days have no entry. "week" is 1..weeks, "day" is 1..7 counted from the plan's start date (day 1 = start date).
- Exactly runsPerWeek runs per week, except a taper or race week may have fewer. Never two runs on one day. Never schedule after raceDate.
- When raceDate is set, put the race itself on race day with type "race-pace" and the goal distance.
- Progress weekly volume by at most about 10%, with an easier week every 3 to 4 weeks, and taper before a race. Label phases base, build, peak, taper or race.
- Pick distances and paces for the level: beginners mostly easy running and run-walk; advanced may have two quality sessions a week.
- "steps" is null for easy, long and recovery runs. For intervals, tempo, hill, fartlek and race-pace sessions, give steps:
  - warmup, run, recovery and cooldown steps, each with exactly one of distance_meters (50..50000) or duration_seconds (10..18000).
  - a "repeat" (repeat_count 2..30) holds 1..20 inner steps and is never nested.
  - pace ranges are seconds per km with pace_from <= pace_to, or use an effort word (easy, steady, hard) instead.
  - recover_kind (jog, walk, stand) only on recovery steps.
  - at least one run step, and no more than 100 steps once repeats are expanded.
- "notes" is one short sentence for the athlete, under 160 characters, in English. No medical advice.`;

const CAUTION = `\n- The coach's notes mention pain, injury or another health concern: keep the plan conservative (more easy running, fewer quality sessions, smaller weekly increases).`;

/** What the model is told. Only the D1 inputs, never ids or names. */
export function planPromptInput(inputs: DraftInputs): JsonRecord {
  return {
    goal: inputs.goal,
    raceDate: inputs.raceDate,
    startDate: inputs.startDate,
    weeks: inputs.weeks,
    runsPerWeek: inputs.runsPerWeek,
    level: inputs.level,
    coachNotes: inputs.notes,
  };
}

export function buildPlanDraftRequestBody(inputs: DraftInputs, selection: CoachModelSelection): JsonRecord {
  const caution = inputs.notes && hasMedicalSignal(inputs.notes) ? CAUTION : "";
  return {
    model: selection.model,
    ...reasoningParam(selection),
    instructions: PLAN_DRAFT_INSTRUCTIONS + caution,
    input: [{
      role: "user",
      content: [{ type: "input_text", text: `Plan inputs:\n${JSON.stringify(planPromptInput(inputs))}` }],
    }],
    text: strictJsonText("coach_plan_draft", PLAN_DRAFT_SCHEMA),
    max_output_tokens: PLAN_DRAFT_MAX_OUTPUT_TOKENS,
  };
}

export type PlanGenerator = (inputs: DraftInputs) => Promise<unknown>;

/** Calls the Responses API. Throws on any failure; the handler saves nothing then. */
export function openAIPlanGenerator(
  apiKey: string,
  fetcher: typeof fetch = fetch,
  selection: CoachModelSelection = selectCoachModel("PLAN"),
): PlanGenerator {
  return async (inputs) => {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), PLAN_DRAFT_TIMEOUT_MS);
    const startedAt = Date.now();
    try {
      const response = await fetcher("https://api.openai.com/v1/responses", {
        method: "POST",
        signal: controller.signal,
        headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
        body: JSON.stringify(buildPlanDraftRequestBody(inputs, selection)),
      });
      if (!response.ok) throw new Error(`OpenAI ${response.status}`);
      const json = await response.json();
      logModelUsage("coach_plan_draft", selection, json, Date.now() - startedAt);
      const failure = responseFailureReason(json);
      if (failure) throw new Error(`coach_plan_draft: ${failure}`);
      const text = extractResponseText(json);
      if (!text) throw new Error("coach_plan_draft: empty text");
      return JSON.parse(text);
    } finally {
      clearTimeout(timeout);
    }
  };
}

function extractResponseText(json: JsonRecord): string {
  if (typeof json.output_text === "string") return json.output_text.trim();
  const parts: string[] = [];
  for (const item of Array.isArray(json.output) ? json.output : []) {
    const content = item && typeof item === "object" ? (item as JsonRecord).content : null;
    for (const part of Array.isArray(content) ? content : []) {
      const text = part && typeof part === "object" ? (part as JsonRecord).text : null;
      if (typeof text === "string") parts.push(text);
    }
  }
  return parts.join("\n").trim();
}
