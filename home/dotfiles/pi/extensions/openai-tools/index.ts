import type {
  ExtensionAPI,
  ExtensionContext,
} from "@earendil-works/pi-coding-agent";
import {
  accountIdFromToken,
  asObject,
  fetchUsage,
  isOfficialCodexUrl,
  USAGE_DASHBOARD,
} from "./usage";

const FAST_STATE = "openai-tools:fast";

type ModelIdentity = { provider: string; api: string };

export function supportsFast(model: ModelIdentity | undefined): boolean {
  return (
    !!model &&
    (model.provider === "openai" || model.provider === "openai-codex") &&
    [
      "openai-responses",
      "openai-codex-responses",
      "openai-completions",
    ].includes(model.api)
  );
}

export function fastPayload(
  payload: unknown,
  model: ModelIdentity | undefined,
  enabled: boolean,
): unknown {
  const body = asObject(payload);
  if (!body || !supportsFast(model)) return undefined;
  return { ...body, service_tier: enabled ? "fast" : "default" };
}

export default function (pi: ExtensionAPI) {
  let fast = false;

  function updateStatus(ctx: ExtensionContext) {
    ctx.ui.setStatus(
      "openai-fast",
      supportsFast(ctx.model) ? `fast: ${fast ? "on" : "off"}` : undefined,
    );
  }

  function restore(ctx: ExtensionContext) {
    fast = false;
    for (const entry of ctx.sessionManager.getBranch()) {
      if (entry.type === "custom" && entry.customType === FAST_STATE) {
        const data = asObject(entry.data);
        if (typeof data?.enabled === "boolean") fast = data.enabled;
      }
    }
    updateStatus(ctx);
  }

  pi.on("session_start", (_event, ctx) => restore(ctx));
  pi.on("session_tree", (_event, ctx) => restore(ctx));
  pi.on("model_select", (_event, ctx) => updateStatus(ctx));
  pi.on("before_provider_request", (event, ctx) =>
    fastPayload(event.payload, ctx.model, fast),
  );

  pi.registerCommand("fast", {
    description:
      "Toggle OpenAI Fast mode; /fast [on|off|status] (higher usage/cost)",
    getArgumentCompletions: (prefix) =>
      ["on", "off", "status"]
        .filter((value) => value.startsWith(prefix))
        .map((value) => ({ value, label: value })),
    handler: async (args, ctx) => {
      const action = args.trim().toLowerCase();
      if (!["", "on", "off", "status"].includes(action)) {
        ctx.ui.notify("Usage: /fast [on|off|status]", "warning");
        return;
      }
      if (action === "status") {
        ctx.ui.notify(
          `Fast mode: ${fast ? "on" : "off"}${supportsFast(ctx.model) ? "" : " (inactive for this provider)"}.`,
          "info",
        );
        return;
      }
      if (!supportsFast(ctx.model) && action !== "off") {
        ctx.ui.notify(
          "Select a direct OpenAI or OpenAI Codex model first. Fast mode is not applied to other providers.",
          "warning",
        );
        return;
      }
      fast = action === "on" ? true : action === "off" ? false : !fast;
      pi.appendEntry(FAST_STATE, { enabled: fast });
      updateStatus(ctx);
      ctx.ui.notify(
        fast
          ? "Fast mode ON for OpenAI requests. Included Codex allowance is consumed at 2.5×; credits at 2×. API-key pricing varies by model. Availability depends on your plan/model."
          : "Fast mode OFF: OpenAI requests use the standard tier.",
        fast ? "warning" : "info",
      );
    },
  });

  pi.registerCommand("usage", {
    description:
      "Show remaining ChatGPT/Codex subscription limits and reset times",
    handler: async (args, ctx) => {
      if (args.trim()) {
        ctx.ui.notify("Usage: /usage", "warning");
        return;
      }
      // The subscription belongs to the Codex login, even if another model is selected.
      const codexModel =
        ctx.model?.provider === "openai-codex"
          ? ctx.model
          : ctx.modelRegistry
              .getAll()
              .find((model) => model.provider === "openai-codex");
      if (!codexModel || !ctx.modelRegistry.isUsingOAuth(codexModel)) {
        ctx.ui.notify(
          `Subscription usage requires /login openai-codex. For API-key usage: https://platform.openai.com/usage\n/session shows this session's tokens, not your remaining quota.`,
          "warning",
        );
        return;
      }
      ctx.ui.notify("Checking Codex subscription usage…", "info");
      const auth = await ctx.modelRegistry.getApiKeyAndHeaders(codexModel);
      if (!auth.ok || !auth.apiKey) {
        ctx.ui.notify(
          "Could not resolve your Codex login. Run /login openai-codex, then /usage again.",
          "error",
        );
        return;
      }
      if (!isOfficialCodexUrl(auth.baseUrl ?? codexModel.baseUrl)) {
        ctx.ui.notify(
          "/usage supports the official ChatGPT Codex endpoint only; no credentials were sent.",
          "warning",
        );
        return;
      }
      const accountId = accountIdFromToken(auth.apiKey);
      if (!accountId) {
        ctx.ui.notify(
          "No ChatGPT account ID found in the Codex login. Run /login openai-codex again.",
          "error",
        );
        return;
      }
      try {
        const lines = await fetchUsage(auth.apiKey, accountId);
        ctx.ui.notify(
          [...lines, "Shared account allowance, not session token usage."].join(
            "\n",
          ),
          "info",
        );
      } catch (error) {
        // fetchUsage reports sanitized errors; never include credentials or raw HTTP bodies.
        const message =
          error instanceof Error && error.name === "UsageError"
            ? error.message
            : "Could not reach Codex usage (network error or timeout). Try again shortly.";
        ctx.ui.notify(`${message}\n${USAGE_DASHBOARD}`, "error");
      }
    },
  });
}
