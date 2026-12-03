return {
    -- 1. 화면 내 임의 위치 2~3타 순간이동 및 Treesitter 구문 점프/선택
    {
        "folke/flash.nvim",
        event = "VeryLazy",
        ---@type Flash.Config
        opts = {
            modes = {
                search = {
                    enabled = true,
                },
            },
        },
        keys = {
            {
                "S",
                mode = { "n", "x", "o" },
                function()
                    require("flash").treesitter()
                end,
                desc = "Flash: Treesitter 구문 노드 선택",
            },
            {
                "r",
                mode = "o",
                function()
                    require("flash").remote()
                end,
                desc = "Flash: 원격(Remote) 조작 후 원래 커서 복귀",
            },
            {
                "R",
                mode = { "o", "x" },
                function()
                    require("flash").treesitter_search()
                end,
                desc = "Flash: 텍스트 검색 + Treesitter 범위 선택",
            },
            {
                "<c-s>",
                mode = { "c" },
                function()
                    require("flash").toggle()
                end,
                desc = "Flash: 일반 검색(/) 중 라벨 점프 토글",
            },
        },
    },

    -- 2. 자주 오가는 핵심 파일(.h / .cpp 등) 핀 고정 및 즉시 전환 (Harpoon 2)
    -- (<leader>a 는 text_obj.lua 의 매개변수 스왑이므로 충돌 없는 <leader>h* 사용, 파일 선택은 <leader>e 사이드 패널 활용)
    {
        "ThePrimeagen/harpoon",
        branch = "harpoon2",
        dependencies = {
            "nvim-lua/plenary.nvim",
        },
        opts = {
            settings = {
                save_on_toggle = true,
                sync_on_ui_close = true,
                -- 자체 탭 워크스페이스(tcd) 경로별로 핀 목록이 독립 관리되도록 연동
                key = function()
                    return vim.fn.getcwd(0)
                end,
            },
        },
        config = function(_, opts)
            require("harpoon"):setup(opts)
        end,
        keys = {
            {
                "<leader>ha",
                function()
                    local harpoon = require("harpoon")
                    local ft = vim.bo.filetype

                    local raw_path = nil
                    local row, col = 1, 0

                    if ft == "minifiles" then
                        local ok_mf, mf = pcall(require, "mini.files")
                        if ok_mf then
                            local entry = mf.get_fs_entry()
                            if entry and entry.path then
                                raw_path = entry.path
                            end
                        end
                    else
                        raw_path = vim.api.nvim_buf_get_name(0)
                        local cursor = vim.api.nvim_win_get_cursor(0)
                        row, col = cursor[1], cursor[2]
                    end

                    if not raw_path or raw_path == "" then
                        vim.notify("Harpoon에 추가할 유효한 파일 경로가 없습니다.", vim.log.levels.WARN, { title = "Harpoon" })
                        return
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
                    local rel_path
                    if path:sub(1, #prefix) == prefix then
                        rel_path = path:sub(#prefix + 1)
                    elseif path == cwd then
                        rel_path = "."
                    else
                        rel_path = path
                    end

                    harpoon:list():add({
                        value = rel_path,
                        context = {
                            row = row,
                            col = col,
                        },
                    })
                    vim.api.nvim_exec_autocmds("User", { pattern = "HarpoonListChanged" })
                    vim.notify("Harpoon에 고정: " .. rel_path, vim.log.levels.INFO, { title = "Harpoon" })
                end,
                desc = "Harpoon: 현재 파일 추가",
            },
            {
                "<leader>hh",
                function()
                    local harpoon = require("harpoon")
                    harpoon.ui:toggle_quick_menu(harpoon:list(), {
                        border = "rounded",
                        title_pos = "center",
                    })
                end,
                desc = "Harpoon: 고정 파일 목록 토글",
            },
            {
                "<leader>hp",
                function()
                    require("harpoon"):list():prev()
                end,
                desc = "Harpoon: 이전 고정 파일",
            },
            {
                "<leader>hn",
                function()
                    require("harpoon"):list():next()
                end,
                desc = "Harpoon: 다음 고정 파일",
            },
        },
    },
}
