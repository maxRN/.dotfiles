local metro = require("phone_metro")
local terminal = "com.superlogical.terminal"
local left_ratio = 0.70
local launcher = os.getenv("HOME") .. "/.config/rex/slim_iphone.py"

local function phone_command(...)
    local result, err = rex.exec({ "python3", launcher, ... }, { timeout = 12 })
    if not result then error(err, 0) end
    if not result.ok then error(result.stderr ~= "" and result.stderr or "The phone command failed.", 0) end
    return assert(rex.json.decode(result.stdout))
end

local function rightmost(node)
    while node.split do node = node.split.after end
    return node.block_id
end

local function left_of_phone(node, phone)
    local split = node and node.split
    if not split then return nil end
    if split.direction == "horizontal" and split.after.block_id == phone then
        return rightmost(split.before)
    end
    return left_of_phone(split.before, phone) or left_of_phone(split.after, phone)
end

local function window_layers(session, id)
    local view, view_error = rex.session.view { session_id = session }
    if not view then error(view_error, 0) end
    for _, window in ipairs(view.windows) do
        if window.window_id == id then return window.layers end
    end
    error("The Rex tab is no longer available.", 0)
end

local function restore_phone_width(session, block)
    for _, layer in ipairs(window_layers(session, block.window_id)) do
        local left = left_of_phone(layer.layout, block.block_id)
        if left then
            local resized, resize_error = rex.session.resize_pane {
                session_id = session,
                direction = "horizontal",
                before_block_id = left,
                after_block_id = block.block_id,
                ratio = left_ratio,
            }
            if not resized then error(resize_error, 0) end
            return
        end
    end
end

local label = "Slim iPhone 17 · Browser"

local function open_browser(ctx)
    local session, anchor = ctx.session_id, ctx.block_id
    if not session or not anchor then
        error("Run this action from a Rex pane.", 0)
    end
    local response, list_error = rex.session.list_blocks { session_id = session }
    if not response then error(list_error, 0) end
    local invoking
    for _, block in ipairs(response.blocks) do
        if block.block_id == anchor then invoking = block end
    end
    if not invoking or not invoking.window_id then
        error("The invoking pane is no longer in this Rex tab.", 0)
    end
    local server, cancelled = metro.choose(session, response.blocks, invoking.host_id)
    if cancelled then return { cancelled = true } end

    local bundle = server and phone_command("bundle", server.origin)
    for _, block in ipairs(response.blocks) do
        if block.host_id == invoking.host_id and block.label == label and block.placement == "placed" then
            local process = rex.block.call(terminal, "process", {
                session_id = session,
                block_id = block.block_id,
            })
            if process and process.child and not process.last_exit then
                restore_phone_width(session, block)
                local opened
                if bundle then
                    local request = assert(rex.json.encode(bundle))
                    opened = phone_command("open", request)
                    if opened.needs_install then
                        local job, install_error = rex.exec.start({ "python3", launcher, "install", request },
                            { detach = true, timeout = 200 })
                        if not job then error(install_error, 0) end
                        opened.status = "Installing the cached development client. Log: " .. opened.log
                    end
                end
                local focused, focus_error = rex.session.focus_block {
                    session_id = session,
                    block_id = block.block_id,
                }
                if not focused then error(focus_error, 0) end
                return { block_id = block.block_id, reused = true, metro_port = server and server.port,
                    bundle = opened and opened.status or "No Metro server in this Rex session." }
            end
        end
    end

    local root = window_layers(session, invoking.window_id)[1].layout
    local tab_anchor = root and (root.split and root.split.split_id or root.block_id)
    local left = root and rightmost(root) or anchor
    local command = { "python3", launcher, "browser", session, left, tostring(left_ratio) }
    if bundle then command[#command + 1] = assert(rex.json.encode(bundle)) end
    local pane, split_error = rex.session.new_split {
        session_id = session,
        anchor_id = tab_anchor or anchor,
        direction = "horizontal",
        side = "after",
        ratio = left_ratio,
        focus = true,
        layout = rex.layout.block {
            flavor = terminal .. ".shell",
            label = label,
            options = {
                size = { columns = 40, rows = 24 },
                exit = { on_completion = false },
                command = command,
            },
        },
    }
    if not pane then error(split_error, 0) end
    return { block_id = pane.block_ids[1], reused = false, metro_port = server and server.port,
        bundle = bundle and "Opening when the phone is ready." or "No Metro server in this Rex session." }
end

rex.action {
    name = "slim_iphone",
    title = "Open Slim iPhone 17",
    description = "Open the interactive Serve Sim preview and load a Metro bundle from this Rex session.",
    run = open_browser,
}

rex.action {
    name = "slim_iphone_browser",
    title = "Open Slim iPhone 17 in Terminal Browser",
    description = "Open the interactive Serve Sim preview and load a Metro bundle from this Rex session.",
    run = open_browser,
}
