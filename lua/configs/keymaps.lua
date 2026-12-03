-- ==========================================================================
-- Floating Terminal (<leader>tt / <leader>tT)
-- ==========================================================================
require("custom.float_terminal").setup()

-- ==========================================================================
-- 읽기 전용 / 보조 유틸리티 창에서 q 및 <Esc> 로 즉시 닫기
-- ==========================================================================
vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("CloseWithQAndEsc", { clear = true }),
    pattern = {
        "help",
        "qf",
        "ClangdAST",
        "ClangdTypeHierarchy",
        "notify",
        "lspinfo",
        "checkhealth",
        "man",
    },
    callback = function(ev)
        local opts = { buffer = ev.buf, silent = true, nowait = true }
        vim.keymap.set("n", "q", "<cmd>close<cr>", opts)
        vim.keymap.set("n", "<Esc>", "<cmd>close<cr>", opts)
    end,
})

-- ==========================================================================
-- 창 크기 조절 (<C-=> / <C-+> 확대, <C--> 축소)
-- ==========================================================================
local function find_parent_layout(node, target_win, parent_type)
    local kind = node[1]
    if kind == "leaf" then
        if node[2] == target_win then
            return parent_type
        end
        return nil
    end
    for _, child in ipairs(node[2]) do
        local found = find_parent_layout(child, target_win, kind)
        if found then
            return found
        end
    end
    return nil
end

local function resize_current_window(delta)
    local win = vim.api.nvim_get_current_win()
    -- 플로팅 창은 제외
    if vim.api.nvim_win_get_config(win).relative ~= "" then
        return
    end

    local layout_type = find_parent_layout(vim.fn.winlayout(), win, nil)
    if not layout_type then
        return
    end

    if layout_type == "row" then
        -- 좌우(수직) 분할: 너비 조절
        local step = delta * 4
        local sign = step > 0 and "+" or ""
        pcall(vim.cmd, "vertical resize " .. sign .. step)
    elseif layout_type == "col" then
        -- 상하(수평) 분할: 높이 조절
        local step = delta * 2
        local sign = step > 0 and "+" or ""
        pcall(vim.cmd, "resize " .. sign .. step)
    end
end

vim.keymap.set({ "n", "t" }, "<C-=>", function()
    resize_current_window(1)
end, { silent = true, desc = "Window: 크기 확대" })

vim.keymap.set({ "n", "t" }, "<C-+>", function()
    resize_current_window(1)
end, { silent = true, desc = "Window: 크기 확대" })

vim.keymap.set({ "n", "t" }, "<C-->", function()
    resize_current_window(-1)
end, { silent = true, desc = "Window: 크기 축소" })

-- 분할 터미널(비-플로팅)에서 <Esc> 로 Normal 모드 전환
vim.keymap.set("t", "<Esc>", function()
    if vim.api.nvim_win_get_config(0).relative ~= "" then
        return "<Esc>"
    end
    return "<C-\\><C-n>"
end, { expr = true, silent = true, desc = "Terminal: Normal 모드 전환 (<Esc>)" })
