local terminal = "com.superlogical.terminal"
local launcher = os.getenv("HOME") .. "/.config/rex/slim_iphone.py"

local function metro_servers(session, blocks, host)
    local listeners = {}
    for _, block in ipairs(blocks) do
        if block.host_id == host and block.creator_name == terminal and block.placement == "placed" then
            local report = rex.block.call(terminal, "ports", { session_id = session, block_id = block.block_id })
            if report then
                local directories = {}
                for _, process in ipairs(report.processes) do
                    directories[process.pid] = process.cwd
                end
                for _, listener in ipairs(report.ports) do
                    if listener.protocol == "tcp" then
                        listeners[#listeners + 1] = {
                            port = listener.port,
                            address = listener.address,
                            directory = directories[listener.pid] or block.label,
                        }
                    end
                end
            end
        end
    end
    local result, err = rex.exec({ "python3", launcher, "metro", assert(rex.json.encode(listeners)) },
        { timeout = 12 })
    if not result then error(err, 0) end
    if not result.ok then error(result.stderr, 0) end
    return assert(rex.json.decode(result.stdout))
end

local function choose(session, blocks, host)
    local servers = metro_servers(session, blocks, host)
    local server = servers[1]
    if #servers > 1 then
        local items = {}
        for _, candidate in ipairs(servers) do
            items[#items + 1] = { id = candidate.origin, title = "Metro on port " .. candidate.port,
                subtitle = candidate.directory }
        end
        local selected = rex.ui.pick { title = "Open a Metro bundle", items = items }
        if not selected then return nil, true end
        for _, candidate in ipairs(servers) do
            if candidate.origin == selected then server = candidate end
        end
    end
    return server
end

return { choose = choose }
