vim.pack.add({ "https://github.com/dmtrKovalenko/fff" })

-- PackChanged won't fire if only the native library was removed.
local download = require("fff.download")
if vim.fn.filereadable(download.get_binary_path()) == 0 then
    download.download_or_build_binary()
end

vim.keymap.set("n", "<leader>rg", function()
    require("fff").live_grep()
end, { desc = "fff: live grep" })
