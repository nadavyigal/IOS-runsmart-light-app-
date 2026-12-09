import { assert, assertEquals, assertFalse } from "https://deno.land/std@0.224.0/assert/mod.ts";
import type { FlagsRpcClient } from "../_shared/flags.ts";
import { buildPlanDraftRequestBody, planPromptInput } from "./generator.ts";
import { dailyCapFromEnv, DRAFTING_PAUSED_COPY, type DraftHandlerDeps, handlePlanDraft } from "./handler.ts";
import type { DraftInputs } from "./inputs.ts";
import { DraftStoreError, type DraftStore } from "./store.ts";
import type { DraftWorkoutRow } from "./structure.ts";

// C8.6 through the entry point: the kill switch answers with the §3.7 paused copy, the cap
// and one open draft refuse before the model runs, a model failure or an invalid plan saves
// nothing (AC3), and the model only ever sees the D1 inputs. No database, no OpenAI.

const COACH = "cccccccc-0000-4000-8000-00000000000c";
const ATHLETE = "aaaaaaaa-0000-4000-8000-00000000000a";
const body = {
  athleteId: ATHLETE, goal: "10k", raceDate: "2027-03-14", runsPerWeek: 3, level: "beginner",
  startDate: "2026-12-10", notes: "Knee history",
};

function flags(values: Record<string, boolean> | "error"): FlagsRpcClient {
  return {
    rpc: () => Promise.resolve(values === "error"
      ? { data: null, error: { message: "down" } }
      : { data: Object.entries(values).map(([key, enabled]) => ({ key, enabled })), error: null }),
  };
}

class FakeStore implements DraftStore {
  v2 = true;
  used = 0;
  limit = 5;
  open: string | null = null;
  saved: { inputs: DraftInputs; workouts: DraftWorkoutRow[] }[] = [];
  saveError: DraftStoreError | null = null;
  reserveError: DraftStoreError | null = null;
  calls: string[] = [];

  isCoachV2(coach: string, athlete: string) {
    this.calls.push(`gate:${coach}:${athlete}`);
    return Promise.resolve(this.v2);
  }
  quota() {
    this.calls.push("quota");
    return Promise.resolve({ used: this.used, limit: this.limit });
  }
  reserve() {
    this.calls.push("reserve");
    if (this.reserveError) return Promise.reject(this.reserveError);
    this.used += 1;
    return Promise.resolve({ used: this.used, limit: this.limit });
  }
  openDraft() {
    this.calls.push("open");
    return Promise.resolve(this.open);
  }
  save(inputs: DraftInputs, workouts: DraftWorkoutRow[]) {
    this.calls.push("save");
    if (this.saveError) return Promise.reject(this.saveError);
    this.saved.push({ inputs, workouts });
    return Promise.resolve("99999999-0000-4000-8000-000000000099");
  }
}

const plan = {
  workouts: [
    { week: 1, day: 1, type: "easy", distance_km: 4, duration_minutes: 28, pace_seconds_per_km: null, intensity: "easy", phase: "base", notes: "Easy.", steps: null },
    { week: 1, day: 3, type: "intervals", distance_km: 5, duration_minutes: 35, pace_seconds_per_km: null, intensity: "threshold", phase: "base", notes: "Short reps.", steps: [
      { type: "run", distance_meters: 400, duration_seconds: null, pace_from_seconds_per_km: null, pace_to_seconds_per_km: null, effort: "hard", recover_kind: null, repeat_count: null, steps: null },
    ] },
  ],
};

function setup(overrides: Partial<DraftHandlerDeps> = {}, store = new FakeStore()) {
  const logs: Record<string, unknown>[] = [];
  const prompts: DraftInputs[] = [];
  const deps: DraftHandlerDeps = {
    flags: flags({ coach_v2: true, coach_v2_ai: true }),
    authenticate: (jwt) => Promise.resolve(jwt === "good" ? COACH : null),
    store: () => store,
    generate: (inputs) => {
      prompts.push(inputs);
      return Promise.resolve(plan);
    },
    dailyCap: 5,
    today: () => "2026-12-09",
    log: (line) => logs.push(line),
    ...overrides,
  };
  return { deps, store, logs, prompts };
}

function post(payload: unknown = body, jwt = "good"): Request {
  return new Request("https://example.test/coach_plan_draft", {
    method: "POST",
    headers: { Authorization: `Bearer ${jwt}`, "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
}

Deno.test("a draft is validated and saved once, with the quota after it", async () => {
  const { deps, store } = setup();
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 200);
  const json = await response.json();
  assertEquals(json, {
    ok: true, versionId: "99999999-0000-4000-8000-000000000099", weeks: 14, workouts: 2,
    quota: { used: 1, limit: 5, remaining: 4 },
  });
  assertEquals(store.saved.length, 1);
  assertEquals(store.saved[0].workouts[1].workout_structure?.source, "ai");
  assertEquals(store.calls, [`gate:${COACH}:${ATHLETE}`, "quota", "open", "reserve", "save"]);
});

for (const off of [{ coach_v2: false, coach_v2_ai: true }, { coach_v2: true, coach_v2_ai: false }]) {
  Deno.test(`kill switch ${JSON.stringify(off)} answers with the paused copy and touches nothing`, async () => {
    const { deps, store, prompts, logs } = setup({ flags: flags(off) });
    const response = await handlePlanDraft(post(), deps);
    assertEquals(response.status, 200);
    const json = await response.json();
    assertEquals(json.ok, false);
    assertEquals(json.error, "drafting_paused");
    assertEquals(json.message, DRAFTING_PAUSED_COPY);
    assertEquals(json.reason, "skipped_kill_switch");
    assertEquals(store.calls, []);
    assertEquals(prompts, []);
    assert(logs.some((line) => line.event === "skipped_kill_switch"));
  });
}

Deno.test("unreadable flags answer 503 and draft nothing", async () => {
  const { deps, store } = setup({ flags: flags("error") });
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 503);
  assertEquals((await response.json()).error, "flags_unavailable");
  assertEquals(store.calls, []);
});

Deno.test("a missing or bad token is refused before the flags are read", async () => {
  let flagReads = 0;
  const counting: FlagsRpcClient = { rpc: () => { flagReads++; return Promise.resolve({ data: [], error: null }); } };
  const { deps } = setup({ flags: counting });
  assertEquals((await handlePlanDraft(post(body, "bad"), deps)).status, 401);
  const noAuth = new Request("https://example.test/coach_plan_draft", { method: "POST", body: "{}" });
  assertEquals((await handlePlanDraft(noAuth, deps)).status, 401);
  assertEquals(flagReads, 0);
});

Deno.test("GPS or location keys in the body are refused (sanitization)", async () => {
  const { deps, store, prompts } = setup();
  const response = await handlePlanDraft(post({ ...body, recentRuns: [{ polyline: "abc" }] }), deps);
  assertEquals(response.status, 400);
  assertEquals((await response.json()).detail, "forbidden_keys");
  assertEquals(store.calls, []);
  assertEquals(prompts, []);
});

Deno.test("an over-16-week plan is refused server-side", async () => {
  const { deps } = setup();
  const response = await handlePlanDraft(post({ ...body, raceDate: "2027-08-01" }), deps);
  assertEquals(response.status, 400);
  assertEquals((await response.json()).detail, "too_long");
});

Deno.test("not a v2 link: refused before quota or the model", async () => {
  const store = new FakeStore();
  store.v2 = false;
  const { deps, prompts } = setup({}, store);
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 403);
  assertEquals(store.calls, [`gate:${COACH}:${ATHLETE}`]);
  assertEquals(prompts, []);
});

Deno.test("the cap: the stricter of env and RPC applies, and the model never runs", async () => {
  const store = new FakeStore();
  store.used = 3;
  store.limit = 10;
  const { deps, prompts } = setup({ dailyCap: 3 }, store);
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 429);
  assertEquals(await response.json(), { ok: false, error: "cap_reached", quota: { used: 3, limit: 3, remaining: 0 } });
  assertEquals(prompts, []);
});

Deno.test("an open draft answers 409 with its id (Open it / Start over)", async () => {
  const store = new FakeStore();
  store.open = "77777777-0000-4000-8000-000000000077";
  const { deps, prompts } = setup({}, store);
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 409);
  assertEquals((await response.json()).versionId, store.open);
  assertEquals(prompts, []);
});

Deno.test("a model failure saves nothing but still spends the attempt", async () => {
  const { deps, store, logs } = setup({ generate: () => Promise.reject(new Error("timeout")) });
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 502);
  assertEquals((await response.json()).error, "draft_failed");
  assert(store.calls.includes("reserve"));
  assertFalse(store.calls.includes("save"));
  assertEquals(store.used, 1);
  assert(logs.some((line) => line.reason === "generator"));
});

Deno.test("an invalid plan saves nothing and logs only the reason, never the plan", async () => {
  const bad = { workouts: [{ ...plan.workouts[0] }, { ...plan.workouts[0] }] };
  const { deps, store, logs } = setup({ generate: () => Promise.resolve(bad) });
  const response = await handlePlanDraft(post(), deps);
  assertEquals(response.status, 502);
  assert(store.calls.includes("reserve"));
  assertFalse(store.calls.includes("save"));
  assertEquals(store.used, 1);
  const line = logs.find((entry) => entry.reason === "invalid_plan");
  assert(line);
  assertFalse(JSON.stringify(line).includes("Easy."));
});

Deno.test("no OpenAI key: draft_failed, nothing reserved or saved", async () => {
  const { deps, store } = setup({ generate: null });
  assertEquals((await handlePlanDraft(post(), deps)).status, 502);
  assertFalse(store.calls.includes("reserve"));
  assertFalse(store.calls.includes("save"));
});

Deno.test("RPC refusals at reserve or save map to their answers", async () => {
  for (const [code, status] of [["cap_reached", 429], ["open_draft_exists", 409], ["link_inactive", 403], ["failed", 502]] as const) {
    const store = new FakeStore();
    store.saveError = new DraftStoreError(code);
    const { deps } = setup({}, store);
    assertEquals((await handlePlanDraft(post(), deps)).status, status, code);
  }
  const reserved = new FakeStore();
  reserved.reserveError = new DraftStoreError("cap_reached");
  const { deps } = setup({}, reserved);
  assertEquals((await handlePlanDraft(post(), deps)).status, 429);
  assertFalse(reserved.calls.includes("save"));
});

Deno.test("the model sees the D1 inputs only: no ids, names or notes beyond 300 characters", () => {
  const inputs: DraftInputs = {
    athleteId: ATHLETE, goal: "10k", raceDate: "2027-03-14", runsPerWeek: 3, level: "beginner",
    startDate: "2026-12-10", notes: "Knee pain last month", weeks: 14,
  };
  const prompt = planPromptInput(inputs);
  assertEquals(Object.keys(prompt).sort(), ["coachNotes", "goal", "level", "raceDate", "runsPerWeek", "startDate", "weeks"]);
  const request = JSON.stringify(buildPlanDraftRequestBody(inputs, { tier: "PLAN", model: "gpt-4.1-mini" }));
  assertFalse(request.includes(ATHLETE));
  assert(request.includes("conservative"), "a health word in the notes asks for a conservative plan");
  assert(request.includes('"strict":true'));
});

Deno.test("COACH_AI_DRAFT_DAILY_CAP parses whole numbers, else 5", () => {
  assertEquals(dailyCapFromEnv(undefined), 5);
  assertEquals(dailyCapFromEnv(""), 5);
  assertEquals(dailyCapFromEnv("abc"), 5);
  assertEquals(dailyCapFromEnv("-1"), 5);
  assertEquals(dailyCapFromEnv("2.5"), 5);
  assertEquals(dailyCapFromEnv("0"), 0);
  assertEquals(dailyCapFromEnv(" 8 "), 8);
});
