---@diagnostic disable: undefined-global

rex.bind("ctrl+a>c", "client.tab.new")
rex.bind("ctrl+a>n", "client.tab.next")
rex.bind("ctrl+a>p", "client.tab.previous")
-- % and " on a US layout
rex.bind("ctrl+a>shift+5", "pane.split", { direction = "right" })
rex.bind("ctrl+a>shift+'", "pane.split", { direction = "down" })
rex.bind("ctrl+a>z", "pane.zoom")
rex.bind("ctrl+a>x", "pane.close")
rex.bind("ctrl+a>shift+l", "session.previous")
rex.bind("ctrl+a>r", "client.config.reload")

-- Press Ctrl+A twice to send one to the terminal
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })


for i = 1, 9 do
    rex.bind("ctrl+a>" .. i, "client.tab.goto", { index = i })
end
rex.bind("ctrl+a>j", "pane.focus.down")
rex.bind("ctrl+a>k", "pane.focus.up")
rex.bind("ctrl+a>h", "pane.focus.left")
rex.bind("ctrl+a>l", "pane.focus.right")

local home = os.getenv("HOME")
local host = assert(rex.exec({ "/bin/hostname", "-s" })).stdout:match("^%S+")
assert(host == "shredder" or host == "ohnezahn", "Unknown Rex host: " .. tostring(host))
local projects = require(host)

rex.action {
    name        = "sessionizerrex",
    title       = "Open Sessionizer",
    description = "Pick a project in a floating pane and switch to its session.",
    run         = function(ctx)
        local items = {}
        for i, project in ipairs(projects) do
            items[i] = {
                id = home .. "/" .. project.path,
                title = project.title,
                subtitle = "~/" .. project.path,
                icon = "folder"
            }
        end
        local dir = rex.ui.pick {
            title = "Open project",
            placeholder = "Filter projects",
            items = items }
        if dir == nil then return end

        local entry = nil
        for _, value in ipairs(items) do
            if value.id == dir then
                entry = value
            end
        end
        if entry == nil then return end

        local sessions_resp = rex.call("session.list")
        for _, value in ipairs(sessions_resp.sessions) do
            if value.label == entry.title then
                rex.client.queue("session.select", { session_id = value.session_id })
                return
            end
        end

        local new_session = rex.call("session.create", {
            label = entry.title,
            initial_windows = {
                {
                    layout = {
                        block = {
                            flavor = "com.superlogical.terminal.shell",
                            options = {
                                cwd = entry.id
                            }

                        }
                    }
                }
            }
        })
        rex.client.queue("session.select", { session_id = new_session.session_id })
    end
}

rex.bind("ctrl+a>f", "sessionizerrex")

require("maestro")
require("slim_iphone")
require("android_device")
require("program_resume")

rex.plugin {
    name = "browser",
    command = {
        "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex",
        "__internal", "lua-plugin",
        "--root=" .. home .. "/.config/rex",
        "--file=" .. home .. "/.config/rex/browser.lua",
        "--endpoint=unix://" .. home .. "/Library/Application%20Support/rex/server.sock"
    }
}
