local metro = require("phone_metro")
local terminal = "com.superlogical.terminal"
local launcher = os.getenv("HOME") .. "/.config/rex/android_view.py"

local function phone_command(...)
    local result, err = rex.exec({ "python3", launcher, ... }, { timeout = 15 })
    if not result then error(err, 0) end
    if not result.ok then error(result.stderr ~= "" and result.stderr or "The Android command failed.", 0) end
    return assert(rex.json.decode(result.stdout))
end

rex.action {
    name = "android_device",
    title = "Open Android device",
    description = "Open Android in a right-hand pane and load a Metro bundle from this Rex session.",
    run = function(ctx)
        local session, anchor = ctx.session_id, ctx.block_id
        if not session or not anchor then error("Run this action from a Rex pane.", 0) end
        local list = assert(rex.session.list_blocks { session_id = session })
        local invoking
        for _, block in ipairs(list.blocks) do
            if block.block_id == anchor then invoking = block end
        end
        if not invoking or not invoking.window_id then error("The invoking pane is no longer available.", 0) end

        local targets = phone_command("targets")
        local target = targets[1]
        if not target then error("Connect an authorized Android device or configure an Android emulator.", 0) end
        if #targets > 1 then
            local selected = rex.ui.pick { title = "Open Android device", items = targets }
            if not selected then return { cancelled = true } end
            for _, candidate in ipairs(targets) do
                if candidate.id == selected then target = candidate end
            end
        end

        local server, cancelled = metro.choose(session, list.blocks, invoking.host_id)
        if cancelled then return { cancelled = true } end
        local bundle = server and assert(rex.json.encode(phone_command("bundle", server.origin)))
        local label = "Android · " .. target.label
        for _, block in ipairs(list.blocks) do
            if block.host_id == invoking.host_id and block.label == label and block.placement == "placed" then
                local process = rex.block.call(terminal, "process", { session_id = session, block_id = block.block_id })
                if process and process.child and not process.last_exit then
                    local focused, focus_error = rex.session.focus_block { session_id = session, block_id = block.block_id }
                    if not focused then error(focus_error, 0) end
                    local opened = bundle and phone_command("open", target.id, bundle)
                    return { block_id = block.block_id, device = target.title, reused = true,
                        metro_port = server and server.port,
                        bundle = opened and opened.status or "No Metro server in this Rex session." }
                end
            end
        end

        local view = assert(rex.session.view { session_id = session })
        local root
        for _, window in ipairs(view.windows) do
            if window.window_id == invoking.window_id then root = window.layers[1].layout end
        end
        local tab_anchor = root and (root.split and root.split.split_id or root.block_id)
        local left = root
        while left and left.split do left = left.split.after end
        local command = { "python3", launcher, target.id, session, left and left.block_id or anchor }
        if bundle then command[#command + 1] = bundle end
        local pane, split_error = rex.session.new_split {
            session_id = session,
            anchor_id = tab_anchor or anchor,
            direction = "horizontal",
            side = "after",
            ratio = 0.70,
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
        return { block_id = pane.block_ids[1], device = target.title, reused = false,
            metro_port = server and server.port,
            bundle = bundle and "Opening when Android is ready." or "No Metro server in this Rex session." }
    end,
}
