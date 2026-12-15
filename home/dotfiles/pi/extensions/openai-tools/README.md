# OpenAI tools for Pi

Personal extension, auto-discovered from `~/.pi/agent/extensions/openai-tools/index.ts`.
Run `/reload` after installation or changes.

## Commands

- `/usage`: fetch remaining Codex subscription percentages, reset times (local timezone), additional model limits, and credits. Uses Pi's existing `/login openai-codex` OAuth login, including Pi's token refresh. Works even when another model is selected. API-key accounts receive a link to the API usage dashboard instead; `/session` is not subscription quota.
- `/fast`: toggle Fast mode for direct `openai` and `openai-codex` models.
- `/fast on`, `/fast off`, `/fast status`: explicitly enable, disable, or inspect it.

Fast mode defaults **off** for a new session. Its setting is stored as non-model-facing session metadata and restored on reload/resume/fork/tree navigation. The footer indicates `fast: on` or `fast: off` for supported providers. It preserves reasoning effort and other request fields; on sends `service_tier: "fast"`, off sends `service_tier: "default"`. Other providers, including OpenRouter and Azure, are left untouched. Only eligible models/plans support Fast mode; an unsupported model can reject the request. Turn it off or switch models in that case.

Fast mode consumes included Codex allowances at 2.5× the standard rate; purchased credits at 2×. API-key pricing varies by model. Pi's estimated session cost is not an authoritative subscription usage meter.

## Security and limitations

`/usage` makes one read-only HTTPS GET to the same `/backend-api/wham/usage` endpoint used by Codex. Credentials come from Pi's public model registry API; this extension does not read/write credential files, log tokens, or add usage information to the model context. Redirects and custom Codex origins are rejected. Requests time out after 15 seconds. HTTP bodies and credential-bearing transport errors are not shown.

This backend endpoint is not a stable public API and may change. If unavailable, use https://chatgpt.com/codex/settings/usage. No requests are made in the background. `/fast` does not consume tokens until a subsequent model request.

## Tests

```sh
bun test ~/.pi/agent/extensions/openai-tools/index.test.ts
```

References:

- https://developers.openai.com/codex/speed/
- https://developers.openai.com/api/docs/guides/priority-processing
- https://github.com/openai/codex/blob/main/codex-rs/backend-client/src/client/rate_limit_resets.rs
- https://github.com/earendil-works/pi/blob/main/packages/coding-agent/examples/extensions/provider-payload.ts
