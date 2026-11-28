local token = vim.env.OSC7577_TOKEN
if not token or not vim.env.REX_BLOCK then
    return
end
vim.env.OSC7577_TOKEN = nil

local uv = vim.uv
local session_dir = vim.fn.stdpath("state") .. "/rex-sessions"
local session_file

local function report(path)
    -- The editor server writes the report, but Rex owns the parent TUI.
    local argv = vim.tbl_map(vim.base64.encode, { "nvim", "-S", path })
    local body = ("pid=%d:time=%d:argv=%s"):format(uv.os_getppid(), os.time(), table.concat(argv, ","))
    io.stderr:write("\27]7577;", body, ":mac=", vim.fn.sha256(body .. ":" .. token), "\27\\")
    io.stderr:flush()
end

local function save()
    if #vim.api.nvim_list_uis() == 0 then
        return
    end
    if not session_file then
        vim.fn.mkdir(session_dir, "p", 448) -- 0700
        local dir, err = uv.fs_mkdtemp(session_dir .. "/session-XXXXXX")
        assert(dir, err)
        session_file = assert(uv.fs_realpath(dir)) .. "/Session.vim"
    end

    -- Keep the last good snapshot if Rex stops us mid-write. Don't restart terminal jobs.
    local temp = session_file .. ".tmp"
    local options, current_session = vim.o.sessionoptions, vim.v.this_session
    vim.opt.sessionoptions:remove("terminal")
    local ok, err = pcall(vim.api.nvim_cmd, {
        cmd = "mksession", bang = true, args = { temp }, mods = { noautocmd = true },
    }, {})
    vim.o.sessionoptions, vim.v.this_session = options, current_session
    assert(ok, err)
    assert(uv.fs_rename(temp, session_file))
    report(session_file)
end

vim.api.nvim_create_user_command("RexSaveSession", save, { desc = "Save this Neovim session for Rex now" })

local pending, leaving = false, false
local function schedule_save()
    if pending or leaving then
        return
    end
    pending = true
    vim.defer_fn(function()
        pending = false
        if not leaving then
            local ok, err = pcall(save)
            if not ok then
                vim.notify_once("Rex session autosave failed: " .. tostring(err), vim.log.levels.WARN)
            end
        end
    end, 1000)
end

vim.api.nvim_create_autocmd({
    "VimEnter", "BufEnter", "BufFilePost", "BufDelete", "DirChanged",
    "WinEnter", "WinClosed", "WinResized", "WinScrolled", "TabEnter", "TabClosed",
    "CursorMoved", "CursorMovedI",
}, { callback = schedule_save })
vim.api.nvim_create_autocmd("VimLeavePre", { callback = function() leaving = true end })

vim.api.nvim_create_autocmd("SessionLoadPost", {
    callback = function()
        if #vim.api.nvim_list_uis() == 0 then
            return
        end
        local path = uv.fs_realpath(vim.v.this_session)
        local root = uv.fs_realpath(session_dir)
        if not path or not root or not vim.startswith(path, root .. "/") then
            return
        end
        session_file = path
        report(path)
    end,
})
