local show_dotfiles = true

-- 창 높이 / 위치 조절용 상수 (원하는 값으로 자유롭게 변경 가능)
local MINI_FILES_MAX_HEIGHT = 25 -- mini.files 창 최대 높이(줄 수). nil 로 두면 제한 없음
local HARPOON_MAX_HEIGHT = 8 -- Harpoon 패널 최대 높이(줄 수)
local HARPOON_BOTTOM_GAP = 2 -- 하단 상태바/커맨드라인에서 띄울 여백 줄 수

local function filter_show()
    return true
end

local function filter_hide(fs_entry)
    return not vim.startswith(fs_entry.name, ".")
end

local function normalize_path_to_tcd(raw_path)
    if not raw_path or raw_path == "" then
        return nil
    end
    local path = raw_path:gsub("^oil://", ""):gsub("^minifiles://%d+/", "")
    path = vim.fs.normalize(path)
    if #path > 1 then
        path = path:gsub("/+$", "")
    end

    local cwd = vim.fs.normalize(vim.fn.getcwd(0))
    if #cwd > 1 then
        cwd = cwd:gsub("/+$", "")
    end

    local prefix = cwd == "/" and "/" or (cwd .. "/")
    if path:sub(1, #prefix) == prefix then
        return path:sub(#prefix + 1)
    elseif path == cwd then
        return "."
    end
    return path
end

local function get_harpoon_items()
    local ok, harpoon = pcall(require, "harpoon")
    if not ok then
        return nil, {}
    end
    local list = harpoon:list()
    if not list then
        return harpoon, {}
    end
    local items = {}
    for idx = 1, list:length() do
        local item = list:get(idx)
        if item and item.value and item.value ~= "" then
            table.insert(items, {
                index = idx,
                value = item.value,
                display = normalize_path_to_tcd(item.value) or item.value,
            })
        end
    end
    return harpoon, items
end

-- Harpoon 우측 사이드 패널 상태 (mini.files와 함께 열리고 닫힘)
local harpoon_panel = {
    win = nil,
    buf = nil,
    last_mf_win = nil,
    items = {},
}

local function close_harpoon_panel()
    if harpoon_panel.win and vim.api.nvim_win_is_valid(harpoon_panel.win) then
        pcall(vim.api.nvim_win_close, harpoon_panel.win, true)
    end
    harpoon_panel.win = nil
    harpoon_panel.buf = nil
    harpoon_panel.items = {}
end

local function compute_harpoon_geometry(state, item_count)
    local min_col = math.huge
    local max_right = 0
    local max_bottom = 0
    local found = false

    for _, w in ipairs(state.windows or {}) do
        local win_id = w.win_id
        if win_id and vim.api.nvim_win_is_valid(win_id) then
            local cfg = vim.api.nvim_win_get_config(win_id)
            local r = type(cfg.row) == "table" and cfg.row[false] or tonumber(cfg.row) or 1
            local c = type(cfg.col) == "table" and cfg.col[false] or tonumber(cfg.col) or 0
            local width = cfg.width or vim.api.nvim_win_get_width(win_id)
            local height = cfg.height or vim.api.nvim_win_get_height(win_id)
            -- 테두리(상하좌우 각 1칸)를 포함한 외곽 경계 계산
            min_col = math.min(min_col, c)
            max_right = math.max(max_right, c + width + 2)
            max_bottom = math.max(max_bottom, r + height + 2)
            found = true
        end
    end

    if not found then
        min_col = 0
        max_right = 56
        max_bottom = 1
    end

    -- 항상 좌측 하단(커맨드라인/상태바에서 HARPOON_BOTTOM_GAP 만큼 위)에 고정 배치
    -- mini.files가 아래로 길어져 공간이 줄어들면 Harpoon 패널 높이를 자동으로 축소
    local bottom_limit = vim.o.lines - vim.o.cmdheight - HARPOON_BOTTOM_GAP
    local desired_h = math.min(HARPOON_MAX_HEIGHT, math.max(1, item_count))
    local available_inner = bottom_limit - max_bottom - 2 -- 상하 테두리 2줄 제외

    if available_inner < 1 then
        return nil -- mini.files가 하단까지 완전히 채운 경우 겹치지 않도록 숨김
    end

    local h_height = math.min(desired_h, available_inner)
    local row = math.max(max_bottom, bottom_limit - (h_height + 2))
    local col = math.max(0, min_col)
    local width = math.max(46, max_right - min_col - 2)
    width = math.min(width, math.max(24, vim.o.columns - col - 2))

    return {
        row = row,
        col = col,
        width = width,
        height = h_height,
    }
end

local function open_or_update_harpoon_panel()
    local ok_mf, MiniFiles = pcall(require, "mini.files")
    if not ok_mf then
        return
    end
    local state = MiniFiles.get_explorer_state()
    if not state then
        close_harpoon_panel()
        return
    end

    local harpoon, items = get_harpoon_items()
    harpoon_panel.items = items
    if not harpoon or #items == 0 then
        close_harpoon_panel()
        return
    end

    local geom = compute_harpoon_geometry(state, #items)
    if not geom then
        close_harpoon_panel()
        return
    end

    if not harpoon_panel.buf or not vim.api.nvim_buf_is_valid(harpoon_panel.buf) then
        harpoon_panel.buf = vim.api.nvim_create_buf(false, true)
        vim.bo[harpoon_panel.buf].bufhidden = "wipe"
        vim.bo[harpoon_panel.buf].buftype = "nofile"
        vim.bo[harpoon_panel.buf].swapfile = false
        vim.bo[harpoon_panel.buf].filetype = "harpoon"

        local function select_harpoon(slot_idx)
            local target_win = state.target_window
            MiniFiles.close()
            if target_win and vim.api.nvim_win_is_valid(target_win) then
                vim.api.nvim_set_current_win(target_win)
            end
            harpoon:list():select(slot_idx)
        end

        local h_opts = { buffer = harpoon_panel.buf, silent = true, nowait = true }
        vim.keymap.set("n", "<Tab>", function()
            if harpoon_panel.last_mf_win and vim.api.nvim_win_is_valid(harpoon_panel.last_mf_win) then
                vim.api.nvim_set_current_win(harpoon_panel.last_mf_win)
            end
        end, h_opts)

        vim.keymap.set("n", "<CR>", function()
            if not harpoon_panel.win or not vim.api.nvim_win_is_valid(harpoon_panel.win) then
                return
            end
            local row = vim.api.nvim_win_get_cursor(harpoon_panel.win)[1]
            local entry = harpoon_panel.items[row]
            if entry then
                select_harpoon(entry.index)
            end
        end, h_opts)

        for n = 1, 9 do
            vim.keymap.set("n", tostring(n), function()
                for _, entry in ipairs(harpoon_panel.items) do
                    if entry.index == n then
                        select_harpoon(n)
                        return
                    end
                end
            end, h_opts)
        end

        vim.keymap.set("n", "dd", function()
            if not harpoon_panel.win or not vim.api.nvim_win_is_valid(harpoon_panel.win) then
                return
            end
            local row = vim.api.nvim_win_get_cursor(harpoon_panel.win)[1]
            local entry = harpoon_panel.items[row]
            if entry then
                harpoon:list():remove_at(entry.index)
                open_or_update_harpoon_panel()
                if not harpoon_panel.win and harpoon_panel.last_mf_win and vim.api.nvim_win_is_valid(harpoon_panel.last_mf_win) then
                    vim.api.nvim_set_current_win(harpoon_panel.last_mf_win)
                end
            end
        end, h_opts)

        vim.keymap.set("n", "q", function()
            MiniFiles.close()
        end, h_opts)
        vim.keymap.set("n", "<Esc>", function()
            MiniFiles.close()
        end, h_opts)
    end

    if not harpoon_panel.win or not vim.api.nvim_win_is_valid(harpoon_panel.win) then
        harpoon_panel.win = vim.api.nvim_open_win(harpoon_panel.buf, false, {
            relative = "editor",
            row = geom.row,
            col = geom.col,
            width = geom.width,
            height = geom.height,
            style = "minimal",
            border = "rounded",
            title = " Harpoon ",
            title_pos = "center",
            footer = " <CR>/1-9: Open | dd: Del | <Tab>: Files ",
            footer_pos = "center",
            zindex = 55,
        })
        vim.wo[harpoon_panel.win].cursorline = true
        vim.wo[harpoon_panel.win].number = false
        vim.wo[harpoon_panel.win].relativenumber = false
    else
        pcall(vim.api.nvim_win_set_config, harpoon_panel.win, {
            relative = "editor",
            row = geom.row,
            col = geom.col,
            width = geom.width,
            height = geom.height,
        })
    end

    local lines = {}
    for _, entry in ipairs(items) do
        table.insert(lines, string.format(" %d. %s", entry.index, entry.display))
    end
    vim.bo[harpoon_panel.buf].modifiable = true
    vim.api.nvim_buf_set_lines(harpoon_panel.buf, 0, -1, false, lines)
    vim.bo[harpoon_panel.buf].modifiable = false
end

local function toggle_mini_files()
    local MiniFiles = require("mini.files")
    if MiniFiles.close() then
        return
    end

    local buf_name = vim.api.nvim_buf_get_name(0)
    local cwd = vim.fs.normalize(vim.fn.getcwd(0))
    if buf_name ~= "" and vim.fn.filereadable(buf_name) == 1 then
        MiniFiles.open(buf_name, true)
        MiniFiles.reveal_cwd()
    else
        MiniFiles.open(cwd, false)
    end
end

return {
    "echasnovski/mini.files",
    version = false,
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
        content = {
            filter = filter_show,
        },
        mappings = {
            close = "q",
            go_in = "l",
            go_in_plus = "<CR>",
            go_out = "h",
            go_out_plus = "H",
            mark_goto = "'",
            mark_set = "m",
            reset = "<BS>",
            reveal_cwd = "@",
            show_help = "g?",
            synchronize = "=",
            trim_left = "<",
            trim_right = ">",
        },
        options = {
            permanent_delete = false,
            use_as_default_explorer = true,
        },
        windows = {
            max_number = 4, -- 최대 3 depth 컬럼 + 프리뷰 컬럼 동시 표시
            preview = true,
            width_focus = 36,
            width_nofocus = 22,
            width_preview = 45,
        },
    },
    config = function(_, opts)
        local MiniFiles = require("mini.files")
        MiniFiles.setup(opts)

        local group = vim.api.nvim_create_augroup("MiniFilesCustom", { clear = true })

        local function map_split(buf_id, lhs, direction)
            local rhs = function()
                local cur_entry = MiniFiles.get_fs_entry()
                if not cur_entry or cur_entry.fs_type ~= "file" then
                    return
                end
                local state = MiniFiles.get_explorer_state()
                local cur_target = state and state.target_window
                if not cur_target or not vim.api.nvim_win_is_valid(cur_target) then
                    return
                end
                local new_target = vim.api.nvim_win_call(cur_target, function()
                    vim.cmd(direction)
                    return vim.api.nvim_get_current_win()
                end)
                MiniFiles.set_target_window(new_target)
                MiniFiles.go_in({ close_on_file = true })
            end
            vim.keymap.set("n", lhs, rhs, { buffer = buf_id, silent = true, desc = "Split: " .. direction })
        end

        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "MiniFilesBufferCreate",
            callback = function(args)
                local buf_id = args.data.buf_id

                -- g. : 숨김 파일 표시 토글
                vim.keymap.set("n", "g.", function()
                    show_dotfiles = not show_dotfiles
                    local new_filter = show_dotfiles and filter_show or filter_hide
                    MiniFiles.refresh({ content = { filter = new_filter } })
                end, { buffer = buf_id, silent = true, desc = "Toggle hidden files" })

                -- 분할 / 탭 열기
                map_split(buf_id, "<C-v>", "belowright vsplit")
                map_split(buf_id, "<C-x>", "belowright split")
                map_split(buf_id, "<C-t>", "tabnew")

                -- <Tab> : mini.files -> Harpoon 사이드 패널 포커스 전환
                vim.keymap.set("n", "<Tab>", function()
                    if harpoon_panel.win and vim.api.nvim_win_is_valid(harpoon_panel.win) then
                        harpoon_panel.last_mf_win = vim.api.nvim_get_current_win()
                        vim.api.nvim_set_current_win(harpoon_panel.win)
                    end
                end, { buffer = buf_id, silent = true, nowait = true, desc = "Focus Harpoon Panel" })
            end,
        })

        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "MiniFilesWindowUpdate",
            callback = function(args)
                local win_id = args.data.win_id
                if not win_id or not vim.api.nvim_win_is_valid(win_id) then
                    return
                end
                if MINI_FILES_MAX_HEIGHT then
                    local cfg = vim.api.nvim_win_get_config(win_id)
                    if cfg.height and cfg.height > MINI_FILES_MAX_HEIGHT then
                        cfg.height = MINI_FILES_MAX_HEIGHT
                        pcall(vim.api.nvim_win_set_config, win_id, cfg)
                    end
                end
                vim.schedule(function()
                    open_or_update_harpoon_panel()
                end)
            end,
        })

        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "MiniFilesExplorerOpen",
            callback = function()
                vim.schedule(function()
                    harpoon_panel.last_mf_win = vim.api.nvim_get_current_win()
                    open_or_update_harpoon_panel()
                end)
            end,
        })

        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "MiniFilesExplorerClose",
            callback = function()
                close_harpoon_panel()
            end,
        })

        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "HarpoonListChanged",
            callback = function()
                open_or_update_harpoon_panel()
            end,
        })
    end,
    keys = {
        {
            "<leader>e",
            toggle_mini_files,
            desc = "Explorer: mini.files 토글",
        },
    },
}
