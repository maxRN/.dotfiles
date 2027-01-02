local home = os.getenv("HOME")
local rex_cli = home .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
local server = home .. "/.local/share/rexr-review/web/server.ts"
local browser = "/opt/homebrew/bin/terminal-browser"

local function trim(text)
    return (text or ""):match("^%s*(.-)%s*$")
end

local function checked(argv, opts, label)
    local result, err = rex.exec(argv, opts)
    if not result then error(label .. ": " .. err, 0) end
    if not result.ok then
        local detail = trim(result.stderr)
        error(label .. ": " .. (detail ~= "" and detail or "command failed"), 0)
    end
    return trim(result.stdout)
end

rex.action {
    name = "open_pr_review",
    title = "Open Current PR Diff",
    category = "Personal",
    description = "Open the current branch's GitHub PR in the review browser to the right.",
    keywords = "github pull request diff review",
    run = function(ctx)
        if not ctx.block_id or not ctx.session_id then error("Focus a repository terminal pane first.", 0) end
        local process, process_err = rex.call("block.method", { session_id = ctx.session_id, block_id = ctx.block_id, method = "process", args = {} })
        local cwd = process and process.foreground and process.foreground.cwd
        if not cwd then error("Could not find the focused terminal's working directory: " .. (process_err or "cwd unavailable"), 0) end
        local root = checked({ "/usr/bin/git", "rev-parse", "--show-toplevel" }, { cwd = cwd, timeout = 3 }, "Not a Git repository")
        local branch = checked({ "/usr/bin/git", "branch", "--show-current" }, { cwd = root, timeout = 3 }, "Find current branch")
        if branch == "" then error("This checkout has no current branch (detached HEAD).", 0) end
        local result, err = rex.exec({ home .. "/.local/libexec/rex/gh", "pr", "view", "--json", "number,url" }, { cwd = root, timeout = 7 })
        if not result then error("Look up GitHub PR: " .. err, 0) end
        if not result.ok then
            local detail = trim(result.stderr)
            if detail:find("no pull requests found for branch", 1, true) then
                error("No GitHub PR found for " .. branch .. ".", 0)
            end
            error("Look up GitHub PR: " .. (detail ~= "" and detail or "command failed"), 0)
        end
        local pr = rex.json.decode(result.stdout)
        if not pr or type(pr.number) ~= "number" or type(pr.url) ~= "string" or not pr.url:match("^https://github%.com/[%w_.%-]+/[%w_.%-]+/pull/%d+$") then
            error("GitHub did not return a github.com pull request.", 0)
        end
        checked({ "/bin/test", "-f", server }, { timeout = 2 }, "Review server not installed at " .. server)
        local ready = checked({ "/usr/bin/mktemp", "/tmp/rex-pr-review.XXXXXXXX" }, { timeout = 2 }, "Prepare review startup")
        local block
        local ok, response = pcall(function()
            local started, start_err = rex.call("session.new_block", {
                session_id = ctx.session_id,
                flavor = "com.superlogical.terminal.shell",
                label = "Review PR #" .. pr.number,
                options = {
                    cwd = root,
                    interactive = true,
                    command = { "env", "PORT=0", "REVIEW_AUTO_STOP=1", "REVIEW_REX_SCOPE=" .. ctx.block_id,
                        "REVIEW_READY_FILE=" .. ready, "bun", server, "pr", pr.url },
                    exit = { on_completion = true, quick_exit_threshold_ms = 0 },
                },
            })
            if not started or not started.block_id then error("Start hidden review server: " .. (start_err or "missing block ID"), 0) end
            block = started.block_id
            local url = checked({ "/bin/sh", "-c", 'for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22; do if [ -s "$1" ]; then /bin/cat "$1"; exit; fi; /bin/sleep 0.4; done; printf "the hidden review server did not become ready\n" >&2; exit 1', "wait-review", ready }, { timeout = 10 }, "Review server did not start")
            if not url:match("^http://127%.0%.0%.1:%d+/$") then error("Review server returned an invalid URL.", 0) end
            local opened = checked({ browser, "open", url, "--split", "right", "--size", "0.60", "--no-merge" }, {
                cwd = root,
                env = {
                    REX_BLOCK = ctx.block_id,
                    REX_SESSION = ctx.session_id,
                    PATH = rex_cli:match("^(.*)/[^/]+$") .. ":/opt/homebrew/bin:/usr/bin:/bin",
                },
                timeout = 6,
            }, "Open Terminal Browser")
            return { pr = pr.number, url = url, browser = opened }
        end)
        os.remove(ready)
        if not ok then
            if block then rex.call("block.close", { session_id = ctx.session_id, block_id = block }) end
            error(response, 0)
        end
        return response
    end,
}
