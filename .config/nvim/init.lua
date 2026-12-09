-- Neovim pessoal
-- Opções, plugins e atalhos gerais aqui; LÖVE e o layout do Pathos em lua/pathos.lua.

vim.g.mapleader = ","
vim.g.maplocalleader = ","

local lazy_path = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"

-- Instala o lazy.nvim automaticamente se ele ainda não existir.
if not vim.uv.fs_stat(lazy_path) then
    vim.fn.system({
        "git",
        "clone",
        "--filter=blob:none",
        "https://github.com/folke/lazy.nvim.git",
        "--branch=stable",
        lazy_path,
    })
end

vim.opt.rtp:prepend(lazy_path)

-- Opções básicas

local opt = vim.opt

opt.number = true
opt.relativenumber = true
opt.expandtab = true
opt.smartindent = true
opt.tabstop = 4
opt.shiftwidth = 4
opt.showmatch = true
opt.ignorecase = true
opt.smartcase = true
opt.cursorline = true
opt.linebreak = true
opt.colorcolumn = "100"
opt.signcolumn = "yes"
opt.background = "dark"
opt.termguicolors = true
opt.clipboard = "unnamedplus"
opt.updatetime = 250
opt.undofile = true
opt.path:append("**")

vim.cmd("syntax enable")
vim.cmd("filetype plugin indent on")

-- Ao iniciar com `nvim .`, usa o diretorio como raiz do projeto sem abrir
-- netrw. O Neo-tree abre automaticamente apenas no Pathos.
vim.api.nvim_create_autocmd("VimEnter", {
    callback = function(args)
        if vim.fn.argc() ~= 1 then
            return
        end

        local startup_path = vim.fn.fnamemodify(vim.fn.argv(0), ":p")

        if vim.fn.isdirectory(startup_path) ~= 1 then
            return
        end

        vim.cmd.cd(vim.fn.fnameescape(startup_path))
        vim.cmd.enew()

        if args.buf ~= vim.api.nvim_get_current_buf() and vim.api.nvim_buf_is_valid(args.buf) then
            vim.api.nvim_buf_delete(args.buf, { force = true })
        end
    end,
})

local pathos = require("pathos")

-- Helpers pequenos

local function map(mode, lhs, rhs, desc, opts)
    opts = opts or {}
    opts.desc = desc

    vim.keymap.set(mode, lhs, rhs, opts)
end

local function notify(message, level)
    vim.notify(message, level or vim.log.levels.WARN)
end

-- Runners de projeto

local hugo_job
local hugo_markers = { "hugo.yaml", "hugo.yml", "hugo.toml", "hugo.json", "config.toml" }

local function run_hugo_preview()
    local root = pathos.project_root(hugo_markers)
    if not root then return notify("Projeto Hugo não encontrado") end
    if vim.fn.executable("hugo") ~= 1 then
        notify("hugo não encontrado no PATH", vim.log.levels.ERROR)
        return
    end

    if hugo_job and vim.fn.jobwait({ hugo_job }, 0)[1] == -1 then
        notify("Preview já está rodando em http://127.0.0.1:1313", vim.log.levels.INFO)
        return
    end

    local current_win = vim.api.nvim_get_current_win()

    vim.cmd("botright 12split")

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(0, buf)
    vim.bo[buf].bufhidden = "hide"
    vim.bo[buf].filetype = "terminal"

    hugo_job = vim.fn.jobstart({
        "hugo",
        "server",
        "--bind",
        "127.0.0.1",
        "--port",
        "1313",
        "--buildDrafts",
        "--disableFastRender",
        "--navigateToChanged",
    }, { term = true, cwd = root })

    vim.api.nvim_set_current_win(current_win)
    notify("Preview rodando em http://127.0.0.1:1313", vim.log.levels.INFO)
end

local function run_project()
    if pathos.project_root(hugo_markers) then
        run_hugo_preview()
    elseif pathos.love_root() then
        pathos.run()
    else
        notify("Nenhum runner conhecido para este projeto")
    end
end

-- Diff do arquivo atual contra o commit anterior

local last_diff_source
local last_diff_cursor

local function current_file()
    local path = vim.api.nvim_buf_get_name(0)

    if path == "" then
        notify("Nenhum arquivo aberto para diff")
        return
    end

    return vim.fn.fnamemodify(path, ":p")
end

local function git_root(path)
    local dir = vim.fn.fnamemodify(path, ":h")
    local result = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })

    if vim.v.shell_error ~= 0 or not result[1] or result[1] == "" then
        notify("Arquivo atual não está em um repositório git")
        return
    end

    return result[1]
end

local function has_revision(repo_root, revision)
    vim.fn.systemlist({ "git", "-C", repo_root, "rev-parse", "--verify", revision })

    if vim.v.shell_error ~= 0 then
        notify("Este repositório ainda não tem " .. revision)
        return false
    end

    return true
end

local function close_diffview_file_panel()
    vim.schedule(function()
        local ok, lib = pcall(require, "diffview.lib")
        if not ok then
            return
        end

        local view = lib.get_current_view()
        if not view or not view.panel or not view.panel:is_open() then
            return
        end

        view.panel:close()

        if view.cur_layout then
            local win = view.cur_layout:get_main_win()
            if win and win.id and vim.api.nvim_win_is_valid(win.id) then
                vim.api.nvim_set_current_win(win.id)
            end
        end
    end)
end

local function restore_last_diff_source()
    if not last_diff_source or vim.fn.filereadable(last_diff_source) ~= 1 then
        return
    end

    vim.cmd("edit " .. vim.fn.fnameescape(last_diff_source))

    if last_diff_cursor then
        pcall(vim.api.nvim_win_set_cursor, 0, last_diff_cursor)
    end
end

local function diff_current_file_with_previous_commit(depth)
    depth = tonumber(depth) or vim.v.count1
    if depth < 1 then
        depth = 1
    end

    local path = current_file()
    if not path then
        return
    end

    local repo_root = git_root(path)
    local revision = "HEAD~" .. depth

    if not repo_root or not has_revision(repo_root, revision) then
        return
    end

    local file = vim.fs.relpath(repo_root, path) or path
    local command = string.format(
        "DiffviewOpen -C%s %s..HEAD -- %s",
        vim.fn.fnameescape(repo_root),
        revision,
        vim.fn.fnameescape(file)
    )

    last_diff_source = path
    last_diff_cursor = vim.api.nvim_win_get_cursor(0)

    vim.cmd(command)
    close_diffview_file_panel()
end

local function close_diffview_and_restore_file()
    pcall(vim.cmd, "DiffviewClose")
    vim.schedule(restore_last_diff_source)
end

-- Plugins

require("lazy").setup({
    "koryschneider/vim-trim",

    {
        "ellisonleao/gruvbox.nvim",
        priority = 1000,
        config = function()
            require("gruvbox").setup({
                -- Mais claro e vivo, mas ainda amadeirado: barro, ambar,
                -- folhas e musgo no lugar de vermelho, azul e magenta.
                contrast = "soft",
                palette_overrides = {
                    dark0_hard = "#2e2821",
                    dark0 = "#342d24",
                    dark0_soft = "#3a3328",
                    dark1 = "#453c30",
                    dark2 = "#53483a",
                    dark3 = "#635646",
                    dark4 = "#756653",
                    bright_red = "#f28c38",
                    neutral_red = "#d8752e",
                    faded_red = "#a75d2a",
                    bright_green = "#bdca58",
                    neutral_green = "#96a542",
                    faded_green = "#727d35",
                    bright_yellow = "#edbd4f",
                    neutral_yellow = "#c99738",
                    faded_yellow = "#99732f",
                    bright_blue = "#afbd55",
                    neutral_blue = "#899944",
                    faded_blue = "#687538",
                    bright_purple = "#d2a442",
                    neutral_purple = "#aa8234",
                    faded_purple = "#80642f",
                    bright_aqua = "#a9bc52",
                    neutral_aqua = "#829743",
                    faded_aqua = "#637439",
                    bright_orange = "#ff9f3f",
                    neutral_orange = "#dc792d",
                    faded_orange = "#a85d29",
                },
                overrides = {
                    ["@keyword.lua"] = { fg = "#f28c38", bold = true },
                    ["@keyword.function.lua"] = { fg = "#ff9f3f", bold = true },
                    ["@keyword.return.lua"] = { fg = "#ffb347", bold = true },
                    ["@function.lua"] = { fg = "#c8d45b", bold = true },
                    ["@function.call.lua"] = { fg = "#b8c653", bold = true },
                    ["@function.builtin.lua"] = { fg = "#ffc15a" },
                    ["@variable.parameter.lua"] = { fg = "#bdca58", italic = true },
                    ["@variable.member.lua"] = { fg = "#96a542" },
                    ["@type.lua"] = { fg = "#edbd4f" },
                    ["@constructor.lua"] = { fg = "#d2a442" },
                    ["@constant.lua"] = { fg = "#ffae42" },
                    ["@number.lua"] = { fg = "#e9a23b" },
                    ["@boolean.lua"] = { fg = "#ff8c32" },
                    ["@operator.lua"] = { fg = "#e0832f" },
                    ["@string.lua"] = { fg = "#a9b94f", italic = true },
                },
            })
            vim.cmd.colorscheme("gruvbox")
        end,
    },

    {
        "nvim-treesitter/nvim-treesitter",
        lazy = false,
        build = ":TSUpdate",
        config = function()
            local treesitter = require("nvim-treesitter")
            local languages = {
                "lua",
                "vim",
                "c",
                "python",
                "vimdoc",
                "json",
                "yaml",
                "markdown",
                "markdown_inline",
                "html",
                "css",
                "scss",
                "javascript",
            }

            treesitter.install(languages)

            vim.api.nvim_create_autocmd("FileType", {
                pattern = languages,
                callback = function(args)
                    if pcall(vim.treesitter.start, args.buf) then
                        vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
                    end
                end,
            })
        end,
    },

    {
        "nvim-neo-tree/neo-tree.nvim",
        branch = "v3.x",
        dependencies = {
            "nvim-lua/plenary.nvim",
            "nvim-tree/nvim-web-devicons",
            "MunifTanjim/nui.nvim",
        },
        config = function()
            require("neo-tree").setup({
                filesystem = {
                    hijack_netrw_behavior = "disabled",
                    follow_current_file = { enabled = true },
                    filtered_items = {
                        visible = true,
                        hide_dotfiles = false,
                        hide_gitignored = false,
                    },
                },
                window = { width = 28 },
            })
        end,
    },

    {
        "nvim-telescope/telescope.nvim",
        dependencies = { "nvim-lua/plenary.nvim" },
        config = function()
            local builtin = require("telescope.builtin")

            require("telescope").setup({
                defaults = {
                    layout_strategy = "horizontal",
                    layout_config = {
                        prompt_position = "top",
                        width = 0.90,
                        height = 0.85,
                    },
                    sorting_strategy = "ascending",
                    file_ignore_patterns = { "%.git/" },
                },
                pickers = {
                    find_files = { hidden = true },
                },
            })

            map("n", "<leader>f", builtin.find_files, "Buscar arquivo")
            map("n", "<leader>g", builtin.live_grep, "Buscar texto")
            map("n", "<leader>b", builtin.buffers, "Buscar buffer")
            map("n", "<leader>k", builtin.keymaps, "Buscar atalhos")
        end,
    },

    {
        "sindrets/diffview.nvim",
        dependencies = {
            "nvim-lua/plenary.nvim",
            "nvim-tree/nvim-web-devicons",
        },
        cmd = {
            "DiffviewOpen",
            "DiffviewClose",
            "DiffviewFileHistory",
            "DiffviewFocusFiles",
            "DiffviewRefresh",
            "DiffviewToggleFiles",
        },
    },

    {
        "neovim/nvim-lspconfig",
        dependencies = { "LuaCATS/love2d" },
        config = function()
            vim.lsp.config("lua_ls", {
                root_markers = { { ".luarc.json", ".luarc.jsonc" }, "conf.lua", { "lazy-lock.json", ".git" } },
                settings = { Lua = { telemetry = { enable = false }, runtime = { version = "Lua 5.1" } } },
                before_init = function(_, config)
                    local root = config.root_dir
                    if not root or vim.uv.fs_stat(root .. "/.luarc.json")
                        or vim.uv.fs_stat(root .. "/.luarc.jsonc") then return end
                    local options
                    if vim.uv.fs_stat(root .. "/conf.lua") and vim.uv.fs_stat(root .. "/main.lua") then
                        options = {
                            runtime = { version = "LuaJIT", path = { "?.lua", "?/init.lua", "src/?.lua", "src/?/init.lua" } },
                            diagnostics = { globals = { "love", "arg" } },
                            workspace = { library = { vim.fn.stdpath("data") .. "/lazy/love2d/library" } },
                        }
                    elseif root == vim.fn.stdpath("config") then
                        options = {
                            runtime = { version = "LuaJIT" },
                            workspace = { library = { vim.env.VIMRUNTIME } },
                        }
                    else
                        return
                    end
                    config.settings.Lua = vim.tbl_deep_extend("force", config.settings.Lua, options)
                end,
            })

            -- C/C++: usa clangd para diagnostics, hover, go-to-definition e
            -- highlight semantico. Em projetos Makefile, `compile_commands.json`
            -- pode ser gerado com `bear -- make` para o clangd enxergar flags.
            vim.lsp.config("clangd", {
                cmd = { "clangd" },
                capabilities = vim.lsp.protocol.make_client_capabilities(),
                root_markers = { "compile_commands.json", "compile_flags.txt", "Makefile", ".git" },
            })

            -- No primeiro arquivo os ftplugins precisam estar no runtimepath.
            vim.schedule(function()
                vim.lsp.enable({ "lua_ls", "clangd" })
            end)

            map("n", "gd", vim.lsp.buf.definition, "Go to definition")
            map("n", "gr", vim.lsp.buf.references, "References")
            map("n", "K", vim.lsp.buf.hover, "Hover")
            map("n", "<leader>rn", vim.lsp.buf.rename, "Rename symbol")
            map("n", "<leader>ca", vim.lsp.buf.code_action, "Code action")
            map("n", "<leader>q", vim.diagnostic.setloclist, "Diagnostics list")
        end,
    },

    {
        "mfussenegger/nvim-dap",
        dependencies = {
            "rcarriga/nvim-dap-ui",
            "nvim-neotest/nvim-nio",
        },
        config = pathos.setup_debug,
    },
})

-- Atalhos globais

local function show_personal_help()
    local help_path = vim.fn.stdpath("config") .. "/pathos.atalhos"
    if vim.fn.filereadable(help_path) ~= 1 then
        notify("Ajuda de atalhos não encontrada: " .. help_path, vim.log.levels.ERROR)
        return
    end
    local lines = vim.fn.readfile(help_path)

    local width = 64
    local height = math.min(#lines, math.max(12, vim.o.lines - 6))
    local row = math.floor((vim.o.lines - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)
    local buf = vim.api.nvim_create_buf(false, true)

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = "help"

    local win = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        width = width,
        height = height,
        row = row,
        col = col,
        style = "minimal",
        border = "rounded",
        title = " Atalhos ",
        title_pos = "center",
    })

    vim.wo[win].cursorline = true
    vim.wo[win].wrap = false

    local function close_help()
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
    end

    map("n", "q", close_help, "Fechar ajuda", { buffer = buf, nowait = true })
    map("n", "<Esc>", close_help, "Fechar ajuda", { buffer = buf, nowait = true })
end

map("n", "<F2>", pathos.toggle_tree, "Abrir/fechar árvore de arquivos")
map("n", "<F5>", run_project, "Run project")
map("n", "<leader>?", show_personal_help, "Mostrar meus atalhos")
map("n", "<leader>r", run_project, "Run project")
map("n", "<leader>c", close_diffview_and_restore_file, "Close Diffview and restore file")
map("n", "<leader>d", function() pathos.run(true) end, "Run LOVE debug fallback")
map("n", "<leader>v", diff_current_file_with_previous_commit, "Diff file against previous commit")
map("n", "<leader>Hv", function()
    last_diff_source = current_file()
    last_diff_cursor = vim.api.nvim_win_get_cursor(0)
    vim.cmd("DiffviewOpen HEAD")
end, "Diff working tree against HEAD")
-- Aceita ,2v e ,23v usando a mesma contagem nativa de 2,v e 23,v.
for digit = 0, 9 do
    map("n", "<leader>" .. digit, digit .. "<leader>", "Contagem para diff", { remap = true })
end
map("n", "<leader>p", pathos.parse, "Parse Lua files")
map("n", "<leader>h", ":nohlsearch<CR>", "Clear search highlight")
map("n", "<leader>x", function()
    pcall(vim.cmd, "cclose")
    pcall(vim.cmd, "lclose")
end, "Fechar quickfix/location list")

-- Comandos manuais

local commands = {
    HugoPreview = run_hugo_preview,
    LoveDebug = function() pathos.run(true) end,
    LoveRun = function() pathos.run() end,
    LuaParse = pathos.parse,
    ProjectRun = run_project,
}

for name, fn in pairs(commands) do
    vim.api.nvim_create_user_command(name, fn, {})
end

vim.api.nvim_create_user_command("DiffHeadFile", function(args)
    diff_current_file_with_previous_commit(args.args)
end, { nargs = "?" })
