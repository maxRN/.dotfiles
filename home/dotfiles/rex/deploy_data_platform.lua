local home = os.getenv("HOME")
local local_repo = home .. "/work/zcontrol-data-platform"
local remote_repo = "/home/ec2-user/projects/zcontrol-data-platform"
local rex_cli = home .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"

local function pick(options)
    local choice, reason, detail = rex.ui.pick(options)
    if not choice and reason and reason ~= "cancelled" then
        error(options.title .. ": " .. (detail or reason), 0)
    end
    return choice
end

local function command(argv, description, timeout)
    local result, err = rex.exec(argv, { timeout = timeout })
    if not result then error(description .. ": " .. err, 0) end
    if not result.ok then
        local detail = result.stderr:match("^%s*(.-)%s*$")
        error(description .. ": " .. (result.timed_out and "timed out" or
            (detail ~= "" and detail or "command failed")), 0)
    end
    return result.stdout
end

local function remote_server(environment)
    for _, label in ipairs(rex.servers()) do
        if label == environment then return rex.server(label) end
    end

    -- CLI-invoked config actions don't advertise remote connections. Let Rex
    -- resolve the saved host and open a connection for the same API calls.
    return {
        call = function(method, args)
            local output = command({
                rex_cli, "--autostart=false", "--timeout=8s", "-S", environment,
                "api", "call", method, assert(rex.json.encode(args)),
            }, method .. " on " .. environment, 10)
            return rex.json.decode(output)
        end,
    }
end

local function git_refs()
    local items, names = {}, {}
    local function add(id, name, subtitle, icon)
        if #items == 2000 then return end -- Rex picker limit
        items[#items + 1] = { id = id, title = name, subtitle = subtitle, icon = icon }
        names[id] = name
    end

    local tags = command({ "git", "-C", local_repo, "tag", "--sort=-version:refname" }, "List data-platform tags", 5)
    for tag in tags:gmatch("[^\n]+") do
        add("refs/tags/" .. tag, tag, "Tag", "tag")
    end

    local branches = command({
        "git", "-C", local_repo, "for-each-ref", "--sort=refname",
        "--format=%(refname)%09%(symref)", "refs/heads", "refs/remotes",
    }, "List data-platform branches", 5)
    for line in branches:gmatch("[^\n]+") do
        local id = line:match("^([^\t]+)\t$") -- Skip symbolic refs such as origin/HEAD.
        if id then
            local name = id:match("^refs/heads/(.+)$")
            if name then
                add(id, name, "Local branch", "branch")
            else
                add(id, assert(id:match("^refs/remotes/(.+)$")), "Remote-tracking branch", "branch")
            end
        end
    end
    return items, names
end

local function app_label(ctx)
    if not ctx.client_id then return end
    local clients = assert(rex.call("client.list"))
    for _, client in ipairs(clients.clients or {}) do
        if client.client_id == ctx.client_id and client.info and client.info.kind == "app" then
            return client.info.label
        end
    end
end

rex.action {
    name = "deploy_data_platform",
    title = "Deploy Data Platform…",
    category = "Zepta",
    description = "Pick an environment and Git tag or branch, then open a remote session that prints the selection without deploying.",
    run = function(ctx)
        local environment = pick {
            title = "Choose deployment environment",
            items = {
                { id = "uat", icon = "server" },
                { id = "validation", icon = "server" },
            },
        }
        if not environment then return end

        local items, names = git_refs()
        if #items == 0 then error("No Git tags or branches found in " .. local_repo, 0) end
        local choice = pick {
            title = "Choose a Git tag or branch for " .. environment,
            placeholder = "Filter tags and branches",
            items = items,
        }
        if not choice then return end
        local ref = names[choice]

        local remote = remote_server(environment)
        local label = "deploy " .. ref
        local created = assert(remote.call("session.create", {
            label = label,
            initial_windows = {{
                layout = rex.layout.block {
                    flavor = "com.superlogical.terminal.shell",
                    options = {
                        cwd = remote_repo,
                        initial_input = "echo '" .. ref:gsub("'", "'\\''") .. "'\r",
                        exit = { on_completion = false },
                    },
                },
            }},
        }))

        -- Client IDs differ per host; look up the invoking app by label on the target host.
        local client = app_label(ctx)
        if client then
            local resolved = assert(remote.call("target.resolve", {
                kinds = { "client" }, queries = { client },
            })).results[1]
            local context = "Created " .. label .. " on " .. environment .. " but could not open it in the app: "
            if resolved.status ~= "resolved" then error(context .. resolved.reason, 0) end
            local opened, err = remote.call("client.perform", {
                client_id = resolved.target.client_id,
                action = "session.select",
                args = { session_id = created.session_id },
                timeout_ms = 5000,
            })
            if not opened then error(context .. err, 0) end
        end
        return { session_id = created.session_id, environment = environment, ref = choice }
    end,
}
