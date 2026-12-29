import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function rexSessionStart(pi: ExtensionAPI) {
  let context = "";

  pi.on("session_start", async (_event, ctx) => {
    context = "";
    try {
      const { code, stdout } = await pi.exec(
        "rex",
        ["--autostart=false", "__internal", "session-start", "--agent", "pi"],
        { cwd: ctx.cwd, timeout: 5000, maxBuffer: 64 * 1024 },
      );
      if (code === 0) context = stdout.trim();
    } catch {
      // Rex is optional; a missing CLI must not prevent Pi from starting.
    }
  });

  pi.on("before_agent_start", ({ systemPromptOptions }) => {
    if (!context) return;

    systemPromptOptions.sections.rex_terminal_context = [
      "Before any automatic Rex session rename, check the current `.label` with `rex --autostart=false session inspect --json`.",
      "If the label starts with a ticket key such as ZCMA-350, preserve the entire label. If you cannot verify the label, skip the automatic rename.",
      "This exception takes precedence over the session naming instructions below and in the Rex skill. An explicit user request to rename the session still applies.",
      "",
      context,
    ].join("\n");
  });
}
