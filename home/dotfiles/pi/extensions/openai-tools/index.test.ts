import { describe, expect, test } from "bun:test";
import type {
  ExtensionAPI,
  ExtensionContext,
} from "@earendil-works/pi-coding-agent";
import extension, { fastPayload, supportsFast } from "./index";
import {
  accountIdFromToken,
  fetchUsage,
  formatUsage,
  isOfficialCodexUrl,
  USAGE_URL,
} from "./usage";

const codex = { provider: "openai-codex", api: "openai-codex-responses" };
const openai = { provider: "openai", api: "openai-responses" };
const other = { provider: "anthropic", api: "anthropic-messages" };

function harness() {
  const commands = new Map<
    string,
    { handler: (args: string, ctx: ExtensionContext) => Promise<void> }
  >();
  const events = new Map<
    string,
    (event: unknown, ctx: ExtensionContext) => unknown
  >();
  const entries: Array<{ type: string; customType: string; data: unknown }> =
    [];
  const notices: string[] = [];
  const statuses = new Map<string, string | undefined>();
  let model: typeof codex | undefined = codex;
  let authCalls = 0;
  const ctx = {
    get model() {
      return model;
    },
    ui: {
      notify(message: string) {
        notices.push(message);
      },
      setStatus(key: string, value: string | undefined) {
        statuses.set(key, value);
      },
    },
    sessionManager: { getBranch: () => entries },
    modelRegistry: {
      getAll: () => [codex],
      isUsingOAuth: () => false,
      getApiKeyAndHeaders: async () => {
        authCalls++;
        return { ok: false };
      },
    },
  } as unknown as ExtensionContext;
  const api = {
    on(
      name: string,
      handler: (event: unknown, ctx: ExtensionContext) => unknown,
    ) {
      events.set(name, handler);
    },
    registerCommand(
      name: string,
      command: {
        handler: (args: string, ctx: ExtensionContext) => Promise<void>;
      },
    ) {
      commands.set(name, command);
    },
    appendEntry(customType: string, data: unknown) {
      entries.push({ type: "custom", customType, data });
    },
  } as unknown as ExtensionAPI;
  extension(api);
  return {
    entries,
    notices,
    statuses,
    ctx,
    authCalls: () => authCalls,
    model: (next: typeof codex | undefined) => {
      model = next;
    },
    run: (name: string, args = "") => commands.get(name)!.handler(args, ctx),
    emit: (name: string, event: unknown = {}) => events.get(name)!(event, ctx),
  };
}

describe("fast tier", () => {
  test("supports direct OpenAI/Codex, including chat completions, not gateways", () => {
    expect(supportsFast(codex)).toBe(true);
    expect(supportsFast(openai)).toBe(true);
    expect(
      supportsFast({ provider: "openai", api: "openai-completions" }),
    ).toBe(true);
    expect(
      supportsFast({ provider: "openrouter", api: "openai-completions" }),
    ).toBe(false);
    expect(supportsFast(other)).toBe(false);
    expect(supportsFast(undefined)).toBe(false);
  });
  test("sets the tier without mutating other fields or the input", () => {
    const original = {
      model: "gpt-6.1-sol",
      reasoning: { effort: "high" },
      service_tier: "flex",
    };
    expect(fastPayload(original, codex, true)).toEqual({
      ...original,
      service_tier: "fast",
    });
    expect(fastPayload(original, openai, false)).toEqual({
      ...original,
      service_tier: "default",
    });
    expect(original.service_tier).toBe("flex");
    expect(fastPayload(original, other, true)).toBeUndefined();
    expect(fastPayload(null, codex, true)).toBeUndefined();
    expect(fastPayload([], codex, true)).toBeUndefined();
  });
  test("defaults off, toggles, supports explicit state and status", async () => {
    const h = harness();
    h.emit("session_start");
    expect(h.statuses.get("openai-fast")).toBe("fast: off");
    await h.run("fast");
    expect(h.statuses.get("openai-fast")).toBe("fast: on");
    expect(h.notices.at(-1)).toContain("2.5×");
    expect(
      h.emit("before_provider_request", { payload: { model: "gpt-6.1-sol" } }),
    ).toEqual({ model: "gpt-6.1-sol", service_tier: "fast" });
    const count = h.entries.length;
    await h.run("fast", "status");
    expect(h.entries).toHaveLength(count);
    await h.run("fast", "off");
    expect(h.statuses.get("openai-fast")).toBe("fast: off");
    await h.run("fast", "ON");
    expect(h.statuses.get("openai-fast")).toBe("fast: on");
    await h.run("fast", "invalid");
    expect(h.statuses.get("openai-fast")).toBe("fast: on");
  });
  test("restores state after reload/resume, respects the active branch and resets new sessions", async () => {
    const h = harness();
    await h.run("fast", "on");
    h.emit("session_start", { reason: "reload" });
    expect(h.statuses.get("openai-fast")).toBe("fast: on");
    await h.run("fast", "off");
    h.entries.pop();
    h.emit("session_tree");
    expect(h.statuses.get("openai-fast")).toBe("fast: on");
    h.entries.length = 0;
    h.emit("session_start", { reason: "new" });
    expect(h.statuses.get("openai-fast")).toBe("fast: off");
  });
  test("does not alter other providers, and permits switching off while using one", async () => {
    const h = harness();
    await h.run("fast", "on");
    h.model(other);
    h.emit("model_select");
    expect(h.statuses.get("openai-fast")).toBeUndefined();
    expect(
      h.emit("before_provider_request", { payload: { messages: [] } }),
    ).toBeUndefined();
    const count = h.entries.length;
    await h.run("fast", "on");
    expect(h.entries).toHaveLength(count);
    await h.run("fast", "off");
    h.model(codex);
    h.emit("model_select");
    expect(h.statuses.get("openai-fast")).toBe("fast: off");
  });
});

describe("usage parsing and credential safety", () => {
  test("extracts only the account ID and tolerates malformed tokens", () => {
    const claims = {
      "https://api.openai.com/auth": { chatgpt_account_id: "account-123" },
    };
    const token = `header.${Buffer.from(JSON.stringify(claims)).toString("base64url")}.signature`;
    expect(accountIdFromToken(token)).toBe("account-123");
    expect(accountIdFromToken("invalid")).toBeUndefined();
    expect(accountIdFromToken("header.e30.signature")).toBeUndefined();
  });
  test("rejects custom origins, HTTP, lookalike hosts, and embedded credentials", () => {
    expect(isOfficialCodexUrl(undefined)).toBe(true);
    expect(isOfficialCodexUrl("https://chatgpt.com/backend-api")).toBe(true);
    for (const url of [
      "https://chatgpt.com.evil.test",
      "http://chatgpt.com",
      "https://user:pass@chatgpt.com",
      "not a url",
    ]) {
      expect(isOfficialCodexUrl(url)).toBe(false);
    }
  });
  test("shows remaining percentages, reset times, additional windows, and credit units", () => {
    const lines = formatUsage(
      {
        plan_type: "plus",
        rate_limit: {
          primary_window: {
            used_percent: 15,
            limit_window_seconds: 18000,
            reset_at: 1800000000,
          },
          secondary_window: {
            used_percent: 75,
            limit_window_seconds: 604800,
            reset_after_seconds: 3600,
          },
        },
        additional_rate_limits: [
          {
            limit_name: "Model-specific",
            rate_limit: { primary_window: { used_percent: 20 } },
          },
        ],
        credits: { has_credits: true, balance: "12.50" },
      },
      1700000000000,
    );
    expect(lines.join("\n")).toContain("5-hour: 85% left; resets");
    expect(lines.join("\n")).toContain("Weekly: 25% left; resets");
    expect(lines).toContain("Model-specific");
    expect(lines).toContain("  Primary window: 80% left");
    expect(lines).toContain("Credits: 12.50");
    expect(lines.join("\n")).not.toContain("$");
  });
  test("missing or invalid windows never imply a full allowance", () => {
    expect(
      formatUsage({
        plan_type: "pro",
        rate_limit: { primary_window: { used_percent: "25" } },
      }).join("\n"),
    ).toContain("No remaining-usage windows");
    expect(
      formatUsage({
        rate_limit: { primary_window: { used_percent: NaN } },
      }).join("\n"),
    ).not.toContain("100% left");
    expect(() => formatUsage(null)).toThrow();
    expect(() => formatUsage([])).toThrow();
  });
  test("handles exhausted limits, clamps percentages, and sanitizes remote labels", () => {
    const lines = formatUsage({
      plan_type: "plus\u001b[31m",
      rate_limit: {
        limit_reached: true,
        primary_window: { used_percent: 110 },
        secondary_window: { used_percent: -5 },
      },
      credits: { unlimited: true },
    });
    expect(lines).toContain("Primary window: 0% left");
    expect(lines).toContain("Secondary window: 100% left");
    expect(lines).toContain("Usage limit reached.");
    expect(lines).toContain("Credits: unlimited");
    expect(lines.join("\n")).not.toContain("\u001b");
  });
  test("makes only a read-only request to the official endpoint with timeout and no redirects", async () => {
    const fetcher = (async (
      url: string | URL | Request,
      init?: RequestInit,
    ) => {
      expect(url).toBe(USAGE_URL);
      expect(init?.method).toBeUndefined();
      expect(init?.redirect).toBe("error");
      expect(init?.signal).toBeInstanceOf(AbortSignal);
      expect(new Headers(init?.headers).get("Authorization")).toBe(
        "Bearer secret",
      );
      expect(new Headers(init?.headers).get("ChatGPT-Account-Id")).toBe(
        "account-123",
      );
      return Response.json({
        rate_limit: { primary_window: { used_percent: 10 } },
      });
    }) as typeof fetch;
    expect(await fetchUsage("secret", "account-123", fetcher)).toContain(
      "Primary window: 90% left",
    );
  });
  test.each([401, 403, 429, 500])(
    "sanitizes HTTP %i without echoing the response body",
    async (status) => {
      const fetcher = (async () =>
        new Response("sensitive raw response", { status })) as typeof fetch;
      try {
        await fetchUsage("secret", "account", fetcher);
        throw new Error("Expected request failure");
      } catch (error) {
        expect(error).toBeInstanceOf(Error);
        expect((error as Error).name).toBe("UsageError");
        expect((error as Error).message).not.toContain("sensitive");
        expect((error as Error).message).not.toContain("secret");
      }
    },
  );
  test("sanitizes malformed successful responses", async () => {
    const fetcher = (async () => new Response("invalid JSON")) as typeof fetch;
    await expect(fetchUsage("secret", "account", fetcher)).rejects.toThrow(
      "Unexpected Codex usage response",
    );
  });
  test("API-key users get guidance without making any credential request", async () => {
    const h = harness();
    await h.run("usage");
    expect(h.authCalls()).toBe(0);
    expect(h.notices.at(-1)).toContain("/login openai-codex");
    await h.run("usage", "unexpected");
    expect(h.notices.at(-1)).toBe("Usage: /usage");
  });
});
