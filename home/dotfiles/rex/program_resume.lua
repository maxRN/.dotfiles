-- Rex preview.25 does not yet ship Pi's built-in trust rule.
rex.set("resume.trust.pi", {
    command = { "pi", "--session", rex.match.uuid },
})

local state_home = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
rex.set("resume.trust.nvim", {
    command = { "nvim", "-S", rex.match.under(state_home .. "/nvim/rex-sessions") },
})
