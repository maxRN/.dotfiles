local function address(url)
    assert(not url:find("%c") and (url == "rex:home" or url:match("^https?://[^/%s]+")), "Expected rex:home or an HTTP(S) URL")
    return url
end

rex.block_type {
    name = "dev.maxrn.browser.pane",
    title = "Browser",
    options = { url = "string" },
    create = function(block)
        block.state.url = block.state.url or address(block.options.url)
    end,
    methods = {
        inspect = function(block)
            return block.state
        end,
        navigate = {
            args = { url = "string" },
            run = function(block, args)
                block.state.url = address(args.url)
                block.state.host = nil
                block.state.machine = nil
                return block.state
            end
        },
        remote = {
            args = { url = "string", host = "string", machine = "string" },
            run = function(block, args)
                block.state.url = address(args.url)
                block.state.host = args.host
                block.state.machine = args.machine
                return block.state
            end
        }
    },
    draw = function(block, canvas)
        canvas:print(1, 1, "Rex Browser")
        canvas:print(1, 3, block.state.url)
    end
}
