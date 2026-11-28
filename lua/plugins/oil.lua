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
            table.insert(items, { index = idx, value = item.value })
        end
    end
    return harpoon, items
end

local function open_oil_with_harpoon()
    local origin_win = vim.api.nvim_get_current_win()
    require("oil").open_float()

    vim.schedule(function()
        local oil_win = vim.api.nvim_get_current_win()
        if not vim.api.nvim_win_is_valid(oil_win) then
            return
        end
        local oil_buf = vim.api.nvim_win_get_buf(oil_win)
        if vim.bo[oil_buf].filetype ~= "oil" then
            return
        end

        local harpoon, items = get_harpoon_items()
        if not harpoon or #items == 0 then
            return
        end

        local oil_cfg = vim.api.nvim_win_get_config(oil_win)
        if not oil_cfg or oil_cfg.relative == "" then
            return
        end

        local oil_pos = vim.api.nvim_win_get_position(oil_win)
        local oil_row = oil_pos[1]
        local oil_w = vim.api.nvim_win_get_width(oil_win)
        local oil_h = vim.api.nvim_win_get_height(oil_win)

        local side_w = math.min(40, math.max(26, math.floor(vim.o.columns * 0.28)))
        local total_w = oil_w + 2 + 1 + side_w + 2
        if total_w > vim.o.columns - 4 then
            oil_w = math.max(30, vim.o.columns - 4 - side_w - 5)
            total_w = oil_w + 2 + 1 + side_w + 2
        end
        local start_col = math.max(1, math.floor((vim.o.columns - total_w) / 2))
        local side_col = start_col + oil_w + 3

        vim.api.nvim_win_set_config(oil_win, {
            relative = "editor",
            row = oil_row,
            col = start_col,
            width = oil_w,
            height = oil_h,
        })

        local h_buf = vim.api.nvim_create_buf(false, true)
        vim.bo[h_buf].bufhidden = "wipe"
        vim.bo[h_buf].buftype = "nofile"
        vim.bo[h_buf].swapfile = false
        vim.bo[h_buf].filetype = "harpoon"

        local h_win = vim.api.nvim_open_win(h_buf, false, {
            relative = "editor",
            row = oil_row,
            col = side_col,
            width = side_w,
            height = oil_h,
            style = "minimal",
            border = "rounded",
            title = " Harpoon ",
            title_pos = "center",
            footer = " <CR>/1-9: Open | dd: Del | <Tab>: Oil ",
            footer_pos = "center",
            zindex = (oil_cfg.zindex or 50),
        })
        vim.wo[h_win].cursorline = true
        vim.wo[h_win].number = false
        vim.wo[h_win].relativenumber = false

        local closing = false
        local function close_both()
            if closing then
                return
            end
            closing = true
            if vim.api.nvim_win_is_valid(h_win) then
                pcall(vim.api.nvim_win_close, h_win, true)
            end
            if vim.api.nvim_win_is_valid(oil_win) then
                pcall(vim.api.nvim_win_close, oil_win, true)
            end
        end

        local function render_harpoon()
            local _, current_items = get_harpoon_items()
            items = current_items
            if #items == 0 then
                if vim.api.nvim_win_is_valid(h_win) then
                    pcall(vim.api.nvim_win_close, h_win, true)
                end
                if vim.api.nvim_win_is_valid(oil_win) then
                    vim.api.nvim_set_current_win(oil_win)
                end
                return
            end

            local lines = {}
            for _, entry in ipairs(items) do
                table.insert(lines, string.format(" %d. %s", entry.index, entry.value))
            end
            vim.bo[h_buf].modifiable = true
            vim.api.nvim_buf_set_lines(h_buf, 0, -1, false, lines)
            vim.bo[h_buf].modifiable = false
        end

        render_harpoon()

        local function select_harpoon(slot_idx)
            close_both()
            if vim.api.nvim_win_is_valid(origin_win) then
                vim.api.nvim_set_current_win(origin_win)
            end
            harpoon:list():select(slot_idx)
        end

        -- Oil <-> Harpoon 포커스 전환 (<Tab>)
        vim.keymap.set("n", "<Tab>", function()
            if vim.api.nvim_win_is_valid(h_win) then
                vim.api.nvim_set_current_win(h_win)
            end
        end, { buffer = oil_buf, silent = true, nowait = true })

        local h_opts = { buffer = h_buf, silent = true, nowait = true }
        vim.keymap.set("n", "<Tab>", function()
            if vim.api.nvim_win_is_valid(oil_win) then
                vim.api.nvim_set_current_win(oil_win)
            end
        end, h_opts)

        vim.keymap.set("n", "<CR>", function()
            local row = vim.api.nvim_win_get_cursor(h_win)[1]
            local entry = items[row]
            if entry then
                select_harpoon(entry.index)
            end
        end, h_opts)

        for n = 1, 9 do
            vim.keymap.set("n", tostring(n), function()
                for _, entry in ipairs(items) do
                    if entry.index == n then
                        select_harpoon(n)
                        return
                    end
                end
            end, h_opts)
        end

        vim.keymap.set("n", "dd", function()
            local row = vim.api.nvim_win_get_cursor(h_win)[1]
            local entry = items[row]
            if entry then
                harpoon:list():remove_at(entry.index)
                render_harpoon()
            end
        end, h_opts)

        vim.keymap.set("n", "q", close_both, h_opts)
        vim.keymap.set("n", "<Esc>", close_both, h_opts)

        vim.api.nvim_create_autocmd("WinClosed", {
            pattern = tostring(oil_win),
            once = true,
            callback = function()
                if not closing and vim.api.nvim_win_is_valid(h_win) then
                    closing = true
                    pcall(vim.api.nvim_win_close, h_win, true)
                end
            end,
        })
    end)
end

return {
    "stevearc/oil.nvim",
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
        default_file_explorer = true,
        float = {
            padding = 2,
            max_width = 90,
            max_height = 30,
            border = "rounded",
            win_options = {
                winblend = 0,
            },
        },
        columns = { "icon" },
        keymaps = {
            ["g?"] = "actions.show_help",
            ["<CR>"] = "actions.select",
            ["<C-v>"] = { "actions.select", opts = { vertical = true } },
            ["<C-x>"] = { "actions.select", opts = { horizontal = true } },
            ["<C-s>"] = false,
            ["<C-h>"] = false,
            ["<C-t>"] = "actions.select_tab",
            ["<C-p>"] = "actions.preview",
            ["<C-c>"] = "actions.close",
            ["q"] = { "actions.close", mode = "n" },
            ["<Esc>"] = { "actions.close", mode = "n" },
            ["<C-l>"] = "actions.refresh",
            ["-"] = "actions.parent",
            ["_"] = "actions.open_cwd",
            ["`"] = "actions.cd",
            ["~"] = "actions.tcd",
            ["g."] = "actions.toggle_hidden",
        },
        view_options = {
            show_hidden = true,
        },
    },
    keys = {
        { "<leader>e", open_oil_with_harpoon },
    },
}
