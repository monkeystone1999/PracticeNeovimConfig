return {
    "nvim-telescope/telescope.nvim",
    dependencies = {
        "nvim-lua/plenary.nvim", -- 필수 의존성 플러그인
        {
            "nvim-telescope/telescope-fzf-native.nvim",
            build = "make",
        },
    },
    opts = {
        defaults = {
            path_display = { "smart" },
            mappings = {
                i = {
                    ["<C-j>"] = "move_selection_next",     -- Ctrl+j 로 아래 이동
                    ["<C-k>"] = "move_selection_previous", -- Ctrl+k 로 위 이동
                    ["<C-c>"] = "close",                   -- Ctrl+c 로 창 닫기
                },
                n = {
                    ["q"] = "close",                       -- 노멀 모드에서 q 로 창 닫기
                },
            },
        },
    },
    config = function(_, opts)
        local telescope = require("telescope")
        local builtin = require("telescope.builtin")

        -- 💡 Telescope 단축키 설정 (<leader>f 계열)
        local actions = require("telescope.actions")
        local action_state = require("telescope.actions.state")
        local make_entry = require("telescope.make_entry")
        local float_term = require("custom.float_terminal")

        local function open_buffers_picker()
            local buf_opts = {}
            local orig_maker = make_entry.gen_from_buffer(buf_opts)

            buf_opts.entry_maker = function(buf_entry)
                local entry = orig_maker(buf_entry)
                if not entry then
                    return nil
                end

                local bufnr = entry.bufnr
                if bufnr and vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].buftype == "terminal" then
                    local job_id = vim.bo[bufnr].channel
                    local proc_name = float_term.get_running_process(job_id) or "terminal"
                    local is_float = float_term.is_float_buf(bufnr)
                    local label
                    if is_float then
                        local cwd = float_term.get_cwd()
                        local dir_str = cwd and vim.fn.fnamemodify(cwd, ":~") or ""
                        label = string.format(
                            "[FloatTerm]  %s%s",
                            proc_name,
                            dir_str ~= "" and (" (" .. dir_str .. ")") or ""
                        )
                    else
                        label = string.format("[Terminal]  %s", proc_name)
                    end

                    entry.ordinal = string.format("%d %s terminal", bufnr, label)
                    entry.display = function()
                        return string.format("%4d %s %s", bufnr, entry.indicator or "  ", label)
                    end
                end

                return entry
            end

            buf_opts.attach_mappings = function(prompt_bufnr, map)
                -- 플로팅 터미널 버퍼 선택 시 플로팅 창으로 토글 오픈
                actions.select_default:replace(function()
                    local selection = action_state.get_selected_entry()
                    if selection and selection.bufnr and float_term.is_float_buf(selection.bufnr) then
                        actions.close(prompt_bufnr)
                        float_term.open_existing()
                        return
                    end
                    actions.select_default(prompt_bufnr)
                end)

                -- <C-d> / d 로 버퍼 삭제 (터미널 버퍼는 실행 중인 job까지 강제 종료)
                local function delete_selected_buffer()
                    local current_picker = action_state.get_current_picker(prompt_bufnr)
                    current_picker:delete_selection(function(selection)
                        if not selection or not selection.bufnr then
                            return false
                        end
                        local bufnr = selection.bufnr
                        if not vim.api.nvim_buf_is_valid(bufnr) then
                            return true
                        end
                        if float_term.is_float_buf(bufnr) then
                            float_term.kill()
                            return true
                        end
                        if vim.bo[bufnr].buftype == "terminal" then
                            local job_id = vim.bo[bufnr].channel
                            if job_id and job_id > 0 then
                                pcall(vim.fn.jobstop, job_id)
                            end
                            return pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
                        end
                        return pcall(vim.api.nvim_buf_delete, bufnr, { force = false })
                    end)
                end

                map("i", "<C-d>", delete_selected_buffer)
                map("n", "d", delete_selected_buffer)
                return true
            end

            builtin.buffers(buf_opts)
        end

        vim.keymap.set("n", "<leader>ff", builtin.find_files)
        vim.keymap.set("n", "<leader>fg", builtin.live_grep)
        vim.keymap.set("n", "<leader>fb", open_buffers_picker)
        vim.keymap.set("n", "<leader>fh", builtin.help_tags)
        vim.keymap.set("n", "<leader>fr", builtin.oldfiles)
        vim.keymap.set("n", "<leader>fc", builtin.commands)
        vim.keymap.set("n", "<leader>:", builtin.commands)
        vim.keymap.set("n", "<leader>fs", builtin.lsp_document_symbols)
        vim.keymap.set("n", "<leader>fS", builtin.lsp_workspace_symbols)

        -- UI 및 동작 기본 설정 (ui-select 등 외부 확장의 opts 병합 지원)
        telescope.setup(opts)

        -- C 네이티브 퍼지 정렬 확장 로드 (미빌드 환경에서도 에러가 나지 않도록 pcall 보호)
        pcall(telescope.load_extension, "fzf")
    end,
}
