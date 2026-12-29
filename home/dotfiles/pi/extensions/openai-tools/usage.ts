// Read-only endpoint used by openai/codex's backend-client.
export const USAGE_URL = "https://chatgpt.com/backend-api/wham/usage";
export const USAGE_DASHBOARD = "https://chatgpt.com/codex/settings/usage";

type ObjectValue = Record<string, unknown>;

class UsageError extends Error {
  override name = "UsageError";
}

export function asObject(value: unknown): ObjectValue | undefined {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? (value as ObjectValue)
    : undefined;
}

function finiteNumber(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value);
}

function displayText(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;
  // Intentionally strip terminal control characters from server-supplied text.
  // eslint-disable-next-line no-control-regex
  return value.replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").slice(0, 160);
}

export function accountIdFromToken(token: string): string | undefined {
  try {
    const claims = asObject(
      JSON.parse(
        Buffer.from(token.split(".")[1] ?? "", "base64url").toString("utf8"),
      ),
    );
    const auth = asObject(claims?.["https://api.openai.com/auth"]);
    return typeof auth?.chatgpt_account_id === "string"
      ? auth.chatgpt_account_id
      : undefined;
  } catch {
    return undefined;
  }
}

export function isOfficialCodexUrl(value: string | undefined): boolean {
  if (!value) return true;
  try {
    const url = new URL(value);
    return (
      url.origin === "https://chatgpt.com" && !url.username && !url.password
    );
  } catch {
    return false;
  }
}

function windowLabel(seconds: unknown, fallback: string): string {
  if (!finiteNumber(seconds) || seconds <= 0) return fallback;
  if (seconds === 604800) return "Weekly";
  if (seconds % 86400 === 0) return `${seconds / 86400}-day`;
  if (seconds % 3600 === 0) return `${seconds / 3600}-hour`;
  return `${Math.round(seconds / 60)}-minute`;
}

function formatWindow(
  value: unknown,
  fallback: string,
  now: number,
): string | undefined {
  const window = asObject(value);
  if (!window || !finiteNumber(window.used_percent)) return undefined;
  const remaining =
    Math.round(Math.max(0, Math.min(100, 100 - window.used_percent)) * 10) / 10;
  let reset = finiteNumber(window.reset_at)
    ? window.reset_at * 1000
    : undefined;
  if (reset === undefined && finiteNumber(window.reset_after_seconds)) {
    reset = now + window.reset_after_seconds * 1000;
  }
  const date = reset === undefined ? undefined : new Date(reset);
  const resetText =
    date && Number.isFinite(date.getTime())
      ? `; resets ${date.toLocaleString()}`
      : "";
  return `${windowLabel(window.limit_window_seconds, fallback)}: ${remaining}% left${resetText}`;
}

function formatLimit(value: unknown, now: number): string[] {
  const limit = asObject(value);
  if (!limit) return [];
  const lines = [
    formatWindow(limit.primary_window, "Primary window", now),
    formatWindow(limit.secondary_window, "Secondary window", now),
  ].filter((line): line is string => line !== undefined);
  if (limit.limit_reached === true) lines.push("Usage limit reached.");
  else if (limit.allowed === false)
    lines.push("Usage is currently blocked for this limit.");
  return lines;
}

export function formatUsage(value: unknown, now = Date.now()): string[] {
  const payload = asObject(value);
  if (!payload) throw new UsageError("Unexpected usage response format.");
  const lines: string[] = [];
  const plan = displayText(payload.plan_type);
  if (plan) lines.push(`Codex subscription (${plan})`);
  lines.push(...formatLimit(payload.rate_limit, now));

  if (Array.isArray(payload.additional_rate_limits)) {
    for (const value of payload.additional_rate_limits) {
      const additional = asObject(value);
      if (!additional) continue;
      const details = formatLimit(additional.rate_limit, now);
      if (details.length) {
        lines.push(
          displayText(additional.limit_name) ??
            displayText(additional.metered_feature) ??
            "Additional limit",
        );
        lines.push(...details.map((line) => `  ${line}`));
      }
    }
  }

  const credits = asObject(payload.credits);
  if (credits?.unlimited === true) lines.push("Credits: unlimited");
  else if (
    typeof credits?.balance === "string" ||
    finiteNumber(credits?.balance)
  ) {
    lines.push(`Credits: ${displayText(String(credits.balance))}`);
  } else if (credits?.has_credits === false) lines.push("Credits: none");

  const spendControl = asObject(payload.spend_control);
  if (spendControl?.limit_reached === true)
    lines.push("Workspace spend limit reached.");
  if (!lines.length || (lines.length === 1 && plan)) {
    lines.push(
      "No remaining-usage windows returned; check the usage dashboard.",
    );
  }
  return lines;
}

export async function fetchUsage(
  token: string,
  accountId: string,
  fetcher: typeof fetch = fetch,
): Promise<string[]> {
  const response = await fetcher(USAGE_URL, {
    headers: {
      Authorization: `Bearer ${token}`,
      "ChatGPT-Account-Id": accountId,
      Accept: "application/json",
      "User-Agent": "pi-openai-tools",
    },
    // Never forward credentials through a redirect or hang the command indefinitely.
    redirect: "error",
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) {
    if (response.status === 401)
      throw new UsageError(
        "Codex login expired. Run /login openai-codex, then /usage again.",
      );
    if (response.status === 403)
      throw new UsageError(
        "Codex usage access was denied. Check your account/workspace permissions.",
      );
    if (response.status === 429)
      throw new UsageError(
        "Usage requests are rate-limited. Try again shortly.",
      );
    throw new UsageError(
      `Codex usage request failed (HTTP ${response.status}).`,
    );
  }
  // Do not surface response bodies or credential-bearing transport errors to the user.
  try {
    return formatUsage(await response.json());
  } catch {
    throw new UsageError(
      "Unexpected Codex usage response. Check the usage dashboard.",
    );
  }
}
