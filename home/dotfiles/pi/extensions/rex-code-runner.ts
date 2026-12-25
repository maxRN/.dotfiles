import { randomUUID } from "node:crypto";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { getCapabilities, stripTerminalSequences } from "@earendil-works/pi-tui";

const modes = ["float", "right", "below", "left", "above", "tab"] as const;
type Mode = (typeof modes)[number];
type Snippet = { shell: string; code: string; mode: Mode };
type Target = { session_id: string; window_id: string; block_id: string };
// Pi 1.11 drops custom schemes from Markdown. Intercept this reserved URL
// in fullscreen before browser dispatch; only an opaque action ID goes in it.
const actionPrefix = "https://pi-rex-run.invalid/#";
const shells: Record<string, string> = { shell: "sh", sh: "sh", bash: "bash", zsh: "zsh", fish: "fish" };
const isMode = (value: string): value is Mode => modes.some((mode) => mode === value);
const outputCommand = /(?:^|&&|\|\||;)\s*(?:[\w]+=[^\s]+\s+)*(?:(?:bun|npm|pnpm|yarn|cargo|go|make)\s+(?:run\s+)?(?:test(?::[\w-]+)?|typecheck|lint|check|build|watch|dev|start|serve)\b|(?:pytest|jest|vitest|tsc|tail\s+-f)\b)/m;

export function decorateShellBlocks(markdown: string, button: (snippet: Snippet) => string) {
  const lines = markdown.split(/\r?\n/);
  const result: string[] = [];
  let fence: { marker: string; info: string; start: number } | undefined;
  for (const [index, line] of lines.entries()) {
    result.push(line);
    const match = /^ {0,3}(`{3,}|~{3,})(.*)$/.exec(line);
    if (!match) continue;
    const [, marker, info] = match;
    if (!fence) {
      if (marker[0] !== "`" || !info.includes("`")) fence = { marker, info, start: index + 1 };
      continue;
    }
    if (marker[0] !== fence.marker[0] || marker.length < fence.marker.length || info.trim()) continue;
    const [language, ...hints] = fence.info.trim().toLowerCase().split(/\s+/);
    const shell = Object.hasOwn(shells, language) ? shells[language] : undefined;
    const code = lines.slice(fence.start, index).join("\n");
    const hint = hints.find((word) => word.startsWith("rex="))?.slice(4);
    fence = undefined;
    if (!shell || hint === "off" || !code.trim() || code.length > 16_384 || /[\x00-\x08\x0b-\x1f\x7f]/.test(code)) continue;
    const mode = hint && isMode(hint) ? hint : outputCommand.test(code) ? "below" : "float";
    const label = button({ shell, code, mode });
    if (label) result.push("", label, "");
  }
  return result.join("\n");
}

export default function rexCodeRunner(pi: ExtensionAPI) {
  const actions = new Map<string, Snippet>();
  const urls = new Map<string, string>();
  let target: Target | undefined;
  let clickable = false;
  let busy = false;
  let restoreClick: (() => void) | undefined;

  async function launch(ctx: ExtensionContext, snippet: Snippet, mode = snippet.mode) {
    if (!target || busy) return;
    busy = true;
    try {
      const { session_id, window_id, block_id } = target;
      const command = [snippet.shell, "-c", snippet.code];
      const args = mode === "float"
        ? ["api", "call", "session.new_layer", JSON.stringify({
          session_id, window_id, bounds: [0.12, 0.18, 0.76, 0.56], focus: true,
          layout: { block: { flavor: "com.superlogical.terminal.shell", label: "Pi command",
            options: { cwd: ctx.cwd, command, exit: { on_completion: false } } } },
        })]
        : ["run", "-s", session_id,
          ...(mode === "tab" ? [] : ["-w", window_id, "-b", block_id, `--split=${mode}`, "--ratio=35"]),
          "-c", ctx.cwd, "--label", "Pi command", "--keep-open", "--", ...command];
      const { code, stderr } = await pi.exec("rex", ["--autostart=false", ...args], { timeout: 8000 });
      if (code !== 0) throw new Error(stripTerminalSequences(stderr).trim() || `Rex exited with ${code}`);
    } catch (error) {
      ctx.ui.notify(`Could not open Rex pane: ${error instanceof Error ? error.message : String(error)}`, "error");
    } finally {
      busy = false;
    }
  }

  pi.on("session_start", async (_event, ctx) => {
    if (ctx.mode !== "tui" || !process.env.REX_BLOCK) return;
    try {
      const { code, stdout } = await pi.exec("rex", ["--autostart=false", "whoami", "--json"], { timeout: 4000 });
      if (code !== 0) return;
      const here = JSON.parse(stdout) as Partial<Target>;
      if (here.block_id !== process.env.REX_BLOCK || !here.session_id || !here.window_id) return;
      target = here as Target;
    } catch {
      return;
    }
    ctx.ui.setWidget("rex-code-runner", (tui) => {
      // Pi 1.7 exposes Markdown transforms, but not a public hyperlink callback.
      // Hook only this fullscreen instance; forward all ordinary links unchanged.
      const screen = tui as unknown as { openUrl?: (url: string) => void };
      const original = screen.openUrl;
      if (typeof original === "function") {
        const open = (url: string) => {
          if (!url.startsWith(actionPrefix)) return original.call(screen, url);
          const snippet = actions.get(url);
          if (snippet) void launch(ctx, snippet);
        };
        screen.openUrl = open;
        clickable = true;
        restoreClick = () => { if (screen.openUrl === open) screen.openUrl = original; };
      }
      return { render: () => [], invalidate() {} };
    });
  });

  pi.on("session_shutdown", () => {
    restoreClick?.();
    restoreClick = undefined;
    clickable = false;
    target = undefined;
    actions.clear();
    urls.clear();
  });

  pi.on("before_agent_start", ({ systemPromptOptions }) => {
    if (!target) return;
    systemPromptOptions.sections.rex_code_runner = [
      "When giving the user a shell command to run, use a fenced shell block (bash, sh, zsh, fish, or shell).",
      "Optionally add rex=float, rex=right, rex=below, rex=left, rex=above, or rex=tab after the language to choose where its Run button opens. Choose based on the task: e.g. float for quick commands, a split for ongoing output, a tab if it needs room. These are suggestions, not rules.",
      "Use rex=off for illustrative or non-runnable shell blocks. Never put secrets in a runnable block. The user, not the model, activates the button.",
    ].join("\n");
  });

  pi.registerMarkdownTransformer((text, { isStreaming }) => {
    if (!target || isStreaming) return text;
    return decorateShellBlocks(text, (snippet) => {
      const key = JSON.stringify(snippet);
      let url = urls.get(key);
      if (!url) {
        url = `${actionPrefix}${randomUUID()}`;
        urls.set(key, url);
        actions.set(url, snippet);
      }
      return clickable && getCapabilities().hyperlinks ? `[▶ Run in Rex · ${snippet.mode}](${url})` : "";
    });
  }, { messageTypes: ["assistant"] });

  pi.registerCommand("rex-run", {
    description: "Choose a shell block to run in Rex (optional: float, right, below, left, above, tab)",
    handler: async (args, ctx) => {
      const mode = args.trim();
      if (mode && !isMode(mode)) return ctx.ui.notify(`Choose one of: ${modes.join(", ")}`, "warning");
      if (!target || !actions.size) return ctx.ui.notify("No runnable shell blocks in this Rex conversation yet.", "info");
      const items = [...actions.values()].reverse().slice(0, 25);
      const labels = items.map((item, index) => `${index + 1}. [${mode || item.mode}] ${item.code.trim().split("\n")[0].slice(0, 96)}`);
      const choice = await ctx.ui.select("Run a shell block in Rex", labels);
      const snippet = choice ? items[labels.indexOf(choice)] : undefined;
      if (snippet) await launch(ctx, snippet, mode && isMode(mode) ? mode : snippet.mode);
    },
  });
}
