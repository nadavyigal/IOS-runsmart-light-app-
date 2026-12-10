// coach_plan_draft (story C8.6). See handler.ts for the request and answers.
//
// Deploy (Nadav only, after M7 is applied; nothing here deploys itself):
//   npx -y supabase@latest functions deploy coach_plan_draft --project-ref <ref> --use-api --no-verify-jwt
// It validates the coach's JWT itself, like coach_message (supabase/config.toml).
//
// Secrets (names only): SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY (set by
// Supabase), OPENAI_API_KEY and OPENAI_MODEL / OPENAI_MODEL_PLAN / OPENAI_REASONING_EFFORT_PLAN
// (shared with coach_message, scripts/deploy-coach-message.sh), and optionally
// COACH_AI_DRAFT_DAILY_CAP (drafts per coach per day, default 5).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { openAIPlanGenerator } from "./generator.ts";
import { dailyCapFromEnv, handlePlanDraft } from "./handler.ts";
import { type RpcClient, supabaseDraftStore } from "./store.ts";

Deno.serve(async (req) => {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return new Response(JSON.stringify({ ok: false, error: "server_configuration_missing" }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const userClient = (jwt: string) =>
    createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { autoRefreshToken: false, persistSession: false },
    });
  const apiKey = Deno.env.get("OPENAI_API_KEY")?.trim();

  return await handlePlanDraft(req, {
    flags: admin,
    authenticate: async (jwt) => {
      const { data, error } = await userClient(jwt).auth.getUser(jwt);
      return error || !data.user ? null : data.user.id;
    },
    store: (jwt) => supabaseDraftStore(userClient(jwt) as unknown as RpcClient, admin as unknown as RpcClient),
    generate: apiKey ? openAIPlanGenerator(apiKey) : null,
    dailyCap: dailyCapFromEnv(Deno.env.get("COACH_AI_DRAFT_DAILY_CAP")),
  });
});
