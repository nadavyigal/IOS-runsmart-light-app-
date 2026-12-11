// coach_plan_draft (story C8.6): drafts a plan for ONE athlete and saves it as a private
// draft version. Nothing reaches the athlete until C8.7 publishes it (INV-1, INV-2, INV-4):
// no push, no plan-update queue row, no plans or workouts write, no analytics with content.
//
// POST, bearer JWT of the coach. Body (UX spec §C.4 D1):
//   { athleteId, goal: "5k"|"10k"|"half-marathon"|"marathon"|"general", raceDate?: "yyyy-MM-dd",
//     runsPerWeek: 2..6, level: "beginner"|"intermediate"|"advanced", startDate: "yyyy-MM-dd",
//     notes?: string (at most 300) }
//
// Answers (the app maps `error` to its copy; `message` is set where the copy is the server's):
//   200 { ok: true, versionId, weeks, workouts, quota }
//   200 { ok: false, error: "drafting_paused", message }      coach_v2 or coach_v2_ai off (§3.7)
//   400 { ok: false, error: "invalid_request", detail }
//   401 { ok: false, error: "unauthorized" }
//   403 { ok: false, error: "not_coach" | "v2_unavailable" }
//   409 { ok: false, error: "open_draft_exists", versionId }  one open draft per athlete
//   429 { ok: false, error: "cap_reached", quota }
//   502 { ok: false, error: "draft_failed" }                  the model failed or its plan was invalid
//   503 { ok: false, error: "flags_unavailable" }

import { corsHeaders, isOriginAllowed } from "../_shared/cors.ts";
import { exitIfFlagsOff, type FlagsLogger, type FlagsRpcClient } from "../_shared/flags.ts";
import { sanitizeDraftRequest } from "./inputs.ts";
import type { PlanGenerator } from "./generator.ts";
import { DraftStoreError, type DraftQuota, type DraftStore } from "./store.ts";
import { validatePlan } from "./structure.ts";

export const DRAFTING_PAUSED_COPY = "Drafting is paused. You can build the plan yourself from the calendar.";
export const DEFAULT_DAILY_CAP = 5;

export interface DraftHandlerDeps {
  flags: FlagsRpcClient;
  /** The coach's user id for a JWT, or null when the token is not valid. */
  authenticate(jwt: string): Promise<string | null>;
  /** RPCs that run as the coach whose JWT this is. */
  store(jwt: string): DraftStore;
  /** Null when OPENAI_API_KEY is unset: every draft fails, nothing is saved. */
  generate: PlanGenerator | null;
  /** COACH_AI_DRAFT_DAILY_CAP. The stricter of this and the RPC's limit applies. */
  dailyCap: number;
  today?: () => string;
  log?: FlagsLogger;
}

/** Parses COACH_AI_DRAFT_DAILY_CAP: a whole number from 0, else the default. */
export function dailyCapFromEnv(raw: string | undefined): number {
  const value = Number(raw?.trim());
  return raw?.trim() && Number.isInteger(value) && value >= 0 ? value : DEFAULT_DAILY_CAP;
}

export async function handlePlanDraft(req: Request, deps: DraftHandlerDeps): Promise<Response> {
  const log = deps.log ?? ((line: Record<string, unknown>) => console.log(JSON.stringify(line)));
  const headers = corsHeaders(req);
  const reply = (status: number, body: Record<string, unknown>) =>
    new Response(JSON.stringify(body), { status, headers: { ...headers, "Content-Type": "application/json" } });

  if (req.method === "OPTIONS") {
    return isOriginAllowed(req) ? new Response("ok", { headers }) : new Response("Forbidden", { status: 403, headers });
  }
  if (req.method !== "POST") return reply(405, { ok: false, error: "method_not_allowed" });
  if (!isOriginAllowed(req)) return reply(403, { ok: false, error: "origin_not_allowed" });

  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!jwt) return reply(401, { ok: false, error: "unauthorized" });
  const coachId = await deps.authenticate(jwt);
  if (!coachId) return reply(401, { ok: false, error: "unauthorized" });

  const skip = await exitIfFlagsOff(deps.flags, ["coach_v2", "coach_v2_ai"], "coach_plan_draft", { headers, log });
  if (skip) {
    if (skip.status !== 200) return reply(skip.status, { ok: false, error: "flags_unavailable" });
    const body = await skip.json();
    return reply(200, { ...body, ok: false, error: "drafting_paused", message: DRAFTING_PAUSED_COPY });
  }

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return reply(400, { ok: false, error: "invalid_request", detail: "json" });
  }
  const today = (deps.today ?? (() => new Date().toISOString().slice(0, 10)))();
  const parsed = sanitizeDraftRequest(body, today);
  if (!parsed.ok) return reply(400, { ok: false, error: "invalid_request", detail: parsed.detail });
  const inputs = parsed.inputs;
  const store = deps.store(jwt);

  try {
    if (!(await store.isCoachV2(coachId, inputs.athleteId))) return reply(403, { ok: false, error: "v2_unavailable" });

    const rpcQuota = await store.quota();
    const soft: DraftQuota = { used: rpcQuota.used, limit: Math.min(rpcQuota.limit, deps.dailyCap) };
    if (soft.used >= soft.limit) return reply(429, { ok: false, error: "cap_reached", quota: quotaBody(soft) });

    const open = await store.openDraft(inputs.athleteId);
    if (open) return reply(409, { ok: false, error: "open_draft_exists", versionId: open });

    if (!deps.generate) {
      log({ event: "coach_plan_draft_failed", reason: "missing_openai_api_key" });
      return reply(502, { ok: false, error: "draft_failed" });
    }

    // Count the attempt before the model runs. Not released on failure.
    const reserved = await store.reserve();
    const quota: DraftQuota = { used: reserved.used, limit: Math.min(reserved.limit, deps.dailyCap) };

    const startedAt = Date.now();
    let plan: unknown;
    try {
      plan = await deps.generate(inputs);
    } catch (error) {
      log({ event: "coach_plan_draft_failed", reason: "generator", detail: describe(error) });
      return reply(502, { ok: false, error: "draft_failed" });
    }
    const checked = validatePlan(plan, {
      startDate: inputs.startDate, weeks: inputs.weeks, runsPerWeek: inputs.runsPerWeek, raceDate: inputs.raceDate,
    });
    if (!checked.ok) {
      // Never the plan itself: only why it was rejected.
      log({ event: "coach_plan_draft_failed", reason: "invalid_plan", detail: checked.reason });
      return reply(502, { ok: false, error: "draft_failed" });
    }

    const versionId = await store.save(inputs, checked.workouts);
    log({
      event: "coach_plan_draft_saved", weeks: inputs.weeks, workouts: checked.workouts.length,
      droppedAfterRace: checked.droppedAfterRace, latencyMs: Date.now() - startedAt,
    });
    return reply(200, {
      ok: true, versionId, weeks: inputs.weeks, workouts: checked.workouts.length, quota: quotaBody(quota),
    });
  } catch (error) {
    if (error instanceof DraftStoreError) {
      switch (error.code) {
        case "cap_reached":
          return reply(429, { ok: false, error: "cap_reached" });
        case "open_draft_exists":
          return reply(409, { ok: false, error: "open_draft_exists" });
        case "not_coach":
          return reply(403, { ok: false, error: "not_coach" });
        case "link_inactive":
        case "v2_unavailable":
          return reply(403, { ok: false, error: "v2_unavailable" });
      }
    }
    log({ event: "coach_plan_draft_failed", reason: "store", detail: describe(error) });
    return reply(502, { ok: false, error: "draft_failed" });
  }
}

function quotaBody(quota: DraftQuota): Record<string, number> {
  return { used: quota.used, limit: quota.limit, remaining: Math.max(0, quota.limit - quota.used) };
}

function describe(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}
