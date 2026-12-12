// C8.6: the database calls coach_plan_draft makes. M7 owns the SQL; the names and
// parameters below are the contract this function assumes:
//
//   link_is_v2(p_coach, p_athlete)            existing; service role (the v2 gate)
//   coach_ai_draft_quota()                    caller's attempts today: used / limit / remaining
//   coach_reserve_ai_draft_attempt()          spend one attempt before the model runs
//   coach_get_open_draft(p_athlete)           the open draft's version id, or nothing
//   coach_save_ai_plan_draft(p_athlete, p_inputs, p_workouts)
//                                             one transaction: inserts one coach_plan_versions
//                                             row (status 'draft', origin 'ai') and its workouts,
//                                             re-checks the gate and one open draft per athlete;
//                                             returns the version id. Does not re-count the cap.
//                                             Never writes plans or workouts (INV-2).
//
// The coach RPCs run with the coach's JWT so auth.uid() is the coach, like every other
// coach write. Only link_is_v2 uses the service role (it is not granted to clients).

import type { DraftInputs } from "./inputs.ts";
import type { DraftWorkoutRow } from "./structure.ts";

export const DRAFT_RPC = {
  linkIsV2: "link_is_v2",
  quota: "coach_ai_draft_quota",
  reserve: "coach_reserve_ai_draft_attempt",
  openDraft: "coach_get_open_draft",
  save: "coach_save_ai_plan_draft",
} as const;

export interface DraftQuota {
  used: number;
  limit: number;
}

/** A refusal the RPC raised, by its exception message. */
export class DraftStoreError extends Error {
  constructor(readonly code: "cap_reached" | "open_draft_exists" | "not_coach" | "link_inactive" | "v2_unavailable" | "failed", message?: string) {
    super(message ?? code);
  }
}

export interface DraftStore {
  isCoachV2(coachId: string, athleteId: string): Promise<boolean>;
  quota(): Promise<DraftQuota>;
  /** Spend one attempt. Counts even when generation later fails. */
  reserve(): Promise<DraftQuota>;
  openDraft(athleteId: string): Promise<string | null>;
  save(inputs: DraftInputs, workouts: DraftWorkoutRow[]): Promise<string>;
}

/** The slice of a supabase-js client the store uses. */
export interface RpcClient {
  rpc(fn: string, params?: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

const KNOWN_CODES = ["cap_reached", "open_draft_exists", "not_coach", "link_inactive", "v2_unavailable"] as const;

function storeError(error: unknown): DraftStoreError {
  const message = error && typeof error === "object" && "message" in error
    ? String((error as { message: unknown }).message)
    : String(error);
  const code = KNOWN_CODES.find((known) => message.includes(known));
  return new DraftStoreError(code ?? "failed", message);
}

function firstRow(data: unknown): Record<string, unknown> | null {
  const row = Array.isArray(data) ? data[0] : data;
  return row && typeof row === "object" ? row as Record<string, unknown> : null;
}

function versionId(data: unknown): string | null {
  if (typeof data === "string" && data) return data;
  const row = firstRow(data);
  const id = row?.version_id ?? row?.id;
  return typeof id === "string" && id ? id : null;
}

/** Reads `{used, limit}` (or `{used, limit, remaining}`, as a row or a json object). */
export function parseQuota(data: unknown): DraftQuota | null {
  const row = firstRow(data);
  if (!row) return null;
  const used = Number(row.used);
  const limit = Number(row.limit ?? row.daily_limit);
  if (!Number.isFinite(used) || !Number.isFinite(limit)) return null;
  return { used: Math.max(0, Math.trunc(used)), limit: Math.max(0, Math.trunc(limit)) };
}

export function supabaseDraftStore(user: RpcClient, admin: RpcClient): DraftStore {
  return {
    async isCoachV2(coachId, athleteId) {
      const { data, error } = await admin.rpc(DRAFT_RPC.linkIsV2, { p_coach: coachId, p_athlete: athleteId });
      if (error) throw storeError(error);
      return data === true;
    },
    async quota() {
      const { data, error } = await user.rpc(DRAFT_RPC.quota);
      if (error) throw storeError(error);
      const quota = parseQuota(data);
      if (!quota) throw new DraftStoreError("failed", "quota: unexpected shape");
      return quota;
    },
    async reserve() {
      const { data, error } = await user.rpc(DRAFT_RPC.reserve);
      if (error) throw storeError(error);
      const quota = parseQuota(data);
      if (!quota) throw new DraftStoreError("failed", "reserve: unexpected shape");
      return quota;
    },
    async openDraft(athleteId) {
      const { data, error } = await user.rpc(DRAFT_RPC.openDraft, { p_athlete: athleteId });
      if (error) throw storeError(error);
      return versionId(data);
    },
    async save(inputs, workouts) {
      const { data, error } = await user.rpc(DRAFT_RPC.save, {
        p_athlete: inputs.athleteId,
        p_inputs: {
          goal: inputs.goal,
          race_date: inputs.raceDate,
          runs_per_week: inputs.runsPerWeek,
          level: inputs.level,
          start_date: inputs.startDate,
          weeks: inputs.weeks,
          notes: inputs.notes,
        },
        p_workouts: workouts,
      });
      if (error) throw storeError(error);
      const id = versionId(data);
      if (!id) throw new DraftStoreError("failed", "save: no version id");
      return id;
    },
  };
}
