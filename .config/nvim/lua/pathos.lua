local M = {}

-- A raiz do arquivo tem prioridade sobre o diretório em que o editor foi aberto.
local function project_root(markers)
    local file = vim.api.nvim_buf_get_name(0)
    if vim.bo.buftype == "" and file ~= "" then
        return vim.fs.root(file, markers)
    end
    return vim.fs.root(vim.fn.getcwd(), markers)
end

function M.love_root()
    local root = project_root({ "conf.lua", "main.lua" })
    if not root then return end
    local main = root .. "/main.lua"
    if vim.fn.filereadable(main) ~= 1 then return end
    if vim.uv.fs_stat(root .. "/conf.lua") then return root end
    -- LÖVE também aceita jogos sem conf.lua.
    for _, line in ipairs(vim.fn.readfile(main)) do
        if line:match("%f[%w]love%.") then return root end
    end
end

M.project_root = project_root

-- No Pathos, a arvore abre ao lado da edicao; F2 pode fecha-la por aba.
local pathos_root = vim.fn.expand("~/Documentos/gamedev/pathos")
local pathos_tree_pending = false

local function in_pathos()
    local cwd = vim.uv.fs_realpath(vim.fn.getcwd()) or vim.fn.getcwd()
    return cwd == pathos_root or cwd:sub(1, #pathos_root + 1) == pathos_root .. "/"
end

local function keep_pathos_tree(action)
    if not in_pathos() or vim.t.pathos_tree_hidden or vim.v.exiting ~= vim.NIL then
        return
    end

    -- Diffview tem seu proprio layout em outra aba.
    local diffview = package.loaded["diffview.lib"]
    if diffview and diffview.get_current_view() then
        return
    end

    local tree_win, edit_win
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.api.nvim_win_get_config(win).relative == "" then
            local buf = vim.api.nvim_win_get_buf(win)
            if vim.bo[buf].filetype == "neo-tree" then
                tree_win = win
            elseif vim.bo[buf].buftype == "" then
                edit_win = win
            end
        end
    end

    if not edit_win then
        vim.cmd("botright vnew")
    end

    if tree_win then
        vim.api.nvim_win_set_width(tree_win, 28)
        if action == "focus" then
            vim.api.nvim_set_current_win(tree_win)
        end
    else
        require("neo-tree.command").execute({
            action = action or "show",
            source = "filesystem",
            position = "left",
            dir = pathos_root,
        })
    end
end

vim.api.nvim_create_autocmd({ "VimEnter", "DirChanged", "TabEnter", "WinClosed" }, {
    group = vim.api.nvim_create_augroup("PathosTreeLayout", { clear = true }),
    callback = function()
        if pathos_tree_pending or not in_pathos() then
            return
        end
        pathos_tree_pending = true
        vim.schedule(function()
            pathos_tree_pending = false
            keep_pathos_tree()
        end)
    end,
})

function M.toggle_tree()
    if in_pathos() then
        local tree_open = false
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "neo-tree" then
                tree_open = true
                break
            end
        end

        -- O autocmd de layout respeita o fechamento manual nesta aba.
        vim.t.pathos_tree_hidden = tree_open
        if tree_open then
            require("neo-tree.command").execute({
                action = "close",
                source = "filesystem",
                position = "left",
            })
        else
            keep_pathos_tree("focus")
        end
    else
        vim.cmd("Neotree toggle")
    end
end

local function validate(root)
    vim.cmd.wall()
    local files = {}
    if root then
        for name, kind in vim.fs.dir(root, {
            depth = math.huge,
            skip = function(dir) return dir ~= "build" and dir ~= ".git" end,
        }) do
            if kind == "file" and vim.endswith(name, ".lua") then
                table.insert(files, root .. "/" .. name)
            end
        end
    elseif vim.bo.filetype == "lua" and vim.api.nvim_buf_get_name(0) ~= "" then
        files = { vim.api.nvim_buf_get_name(0) }
    else
        vim.notify("Abra um arquivo Lua para validar", vim.log.levels.WARN)
        return false
    end

    local result = vim.system(vim.list_extend({ "luac", "-p" }, files), { text = true }):wait()
    if result.code ~= 0 then
        vim.fn.setqflist({}, "r", {
            title = "Sintaxe Lua",
            lines = vim.split(result.stderr, "\n", { trimempty = true }),
            efm = "%*[^:]: %f:%l: %m",
        })
        vim.cmd.copen()
        return false
    end

    local errors = {}
    if root == pathos_root then
        for _, file in ipairs(files) do
            for line_number, line in ipairs(vim.fn.readfile(file)) do
                for module in line:gmatch("require%s*%(%s*['\"]([^'\"]+)['\"]") do
                    if module == "global" or module:match("^src%.") then
                        local module_path = root .. "/" .. module:gsub("%.", "/")
                        if not vim.uv.fs_stat(module_path .. ".lua")
                            and not vim.uv.fs_stat(module_path .. "/init.lua") then
                            table.insert(errors, {
                                filename = file,
                                lnum = line_number,
                                col = line:find(module, 1, true),
                                text = "module '" .. module .. "' not found",
                            })
                        end
                    end
                end
            end
        end
    end
    vim.fn.setqflist({}, "r", { title = "Módulos Lua", items = errors })
    if #errors > 0 then vim.cmd.copen() end
    return #errors == 0
end

function M.parse()
    if validate(M.love_root()) then
        vim.cmd.cclose()
        vim.notify("Lua OK")
    end
end

local function adapter_dir()
    local patterns = {
        "~/.config/.vscode-insiders/extensions/tomblind.local-lua-debugger-vscode-*",
        "~/.vscode/extensions/tomblind.local-lua-debugger-vscode-*",
        "~/.config/Code/User/globalStorage/tomblind.local-lua-debugger-vscode",
    }
    for _, pattern in ipairs(patterns) do
        local dirs = vim.fn.glob(pattern, false, true)
        table.sort(dirs, function(a, b)
            return vim.version.gt(vim.version.parse(a:match("vscode%-([%d.]+)") or "0.0.0"),
                vim.version.parse(b:match("vscode%-([%d.]+)") or "0.0.0"))
        end)
        for _, dir in ipairs(dirs) do
            if vim.uv.fs_stat(dir .. "/extension/debugAdapter.js") then return dir end
        end
    end
end

function M.run(debug_mode)
    local root = M.love_root()
    if not root then return vim.notify("Projeto LÖVE não encontrado", vim.log.levels.WARN) end
    if not validate(root) then return end
    local args, env = { "love", "." }, nil
    if debug_mode then
        local dir = adapter_dir()
        if not dir then return vim.notify("Depurador Lua local não encontrado", vim.log.levels.ERROR) end
        args[3] = "debug"
        env = { LUA_PATH = dir .. "/debugger/?.lua;" .. (vim.env.LUA_PATH or ";") }
    end
    vim.cmd("botright 12new")
    vim.fn.jobstart(args, { term = true, cwd = root, env = env })
    vim.cmd.startinsert()
end

function M.setup_debug()
    local function map(mode, lhs, action, desc)
        vim.keymap.set(mode, lhs, action, { desc = desc })
    end
    local dap = require("dap")
    local dapui = require("dapui")

    dapui.setup({
        layouts = {
            {
                position = "left",
                size = 48,
                elements = {
                    { id = "repl", size = 1.0 },
                },
            },
        },
        controls = { enabled = false },
    })

    local function repl_win()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
            local buf = vim.api.nvim_win_get_buf(win)
            local name = vim.api.nvim_buf_get_name(buf)

            if vim.bo[buf].filetype == "dap-repl" or name:match("DAP REPL") then
                return win
            end
        end
    end

    local function focus_repl()
        dapui.open()

        local win = repl_win()
        if win then
            vim.api.nvim_set_current_win(win)
            vim.cmd("startinsert")
        end
    end

    local function close_debug()
        dapui.close()

        local win = repl_win()
        if win then
            pcall(vim.api.nvim_win_close, win, true)
        end
    end

    local function delete_debug_buffers()
        pcall(dap.repl.close)

        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            local name = vim.api.nvim_buf_get_name(buf)

            if name:match("%[dap%-repl") or vim.bo[buf].filetype == "dap-repl" then
                pcall(vim.api.nvim_buf_delete, buf, { force = true })
            end
        end
    end

    local extension_path = adapter_dir()
    if extension_path then
        dap.adapters["lua-local"] = {
            type = "executable",
            command = "node",
            args = { extension_path .. "/extension/debugAdapter.js" },
        }

        dap.configurations.lua = {
            {
                name = "Debug LOVE",
                type = "lua-local",
                request = "launch",
                extensionPath = extension_path,
                cwd = M.love_root,
                program = { command = "love" },
                args = { ".", "debug" },
                scriptRoots = { M.love_root },
                scriptFiles = { function() return M.love_root() .. "/**/*.lua" end },
                stopOnEntry = false,
            },
        }
    end

    dap.listeners.after.event_initialized["dapui_config"] = dapui.open
    dap.listeners.before.event_terminated["dapui_config"] = close_debug
    dap.listeners.before.event_exited["dapui_config"] = close_debug

    map("n", "<F4>", function()
        dap.terminate()
        close_debug()
        delete_debug_buffers()
    end, "Terminate debug session")

    map("n", "<F6>", function()
        if extension_path then
            local root = M.love_root()
            if not root or not validate(root) then return end
            dap.terminate()
            close_debug()
            delete_debug_buffers()
            dap.run(dap.configurations.lua[1])
        else
            M.run(true)
        end
    end, "Debug LOVE")

    local debug_maps = {
        ["<F8>"] = focus_repl,
        ["<F9>"] = dap.toggle_breakpoint,
        ["<F10>"] = dap.step_over,
        ["<F11>"] = dap.step_into,
        ["<F12>"] = dap.step_out,
        ["<leader>dc"] = dap.continue,
        ["<leader>dr"] = focus_repl,
        ["<leader>du"] = dapui.toggle,
    }

    for lhs, rhs in pairs(debug_maps) do
        map("n", lhs, rhs, "Debug")
    end
end

return M
