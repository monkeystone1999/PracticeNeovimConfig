local M = {}

local state = {
    buf = nil,
    win = nil,
    job_id = nil,
}

local function get_win_config()
    local width = math.floor(vim.o.columns * 0.85)
    local height = math.floor((vim.o.lines - vim.o.cmdheight) * 0.85)
    local row = math.floor(((vim.o.lines - vim.o.cmdheight) - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)

    return {
        relative = "editor",
        row = row,
        col = col,
        width = math.max(width, 60),
        height = math.max(height, 15),
        style = "minimal",
        border = "rounded",
        title = " Podman TUI ",
        title_pos = "center",
        zindex = 60,
    }
end

local function close_win()
    if state.win and vim.api.nvim_win_is_valid(state.win) then
        vim.api.nvim_win_close(state.win, true)
    end
    state.win = nil
end

local function cleanup_buf()
    close_win()
    if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
        pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
    end
    state.buf = nil
    state.job_id = nil
end

local function is_alive()
    if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
        return false
    end
    if not state.job_id or state.job_id <= 0 then
        return false
    end
    return vim.fn.jobwait({ state.job_id }, 0)[1] == -1
end

function M.toggle()
    -- 이미 열려 있으면 닫기(숨기기)
    if state.win and vim.api.nvim_win_is_valid(state.win) then
        close_win()
        return
    end

    if vim.fn.executable("podman-tui") ~= 1 then
        vim.notify(
            "podman-tui 실행 파일을 PATH에서 찾을 수 없습니다.\n설치 경로가 PATH에 포함되어 있는지 확인해 주세요.",
            vim.log.levels.ERROR,
            { title = "Podman TUI" }
        )
        return
    end

    local need_new = not is_alive()
    if need_new then
        cleanup_buf()
        state.buf = vim.api.nvim_create_buf(false, true)
        vim.bo[state.buf].bufhidden = "hide"
    end

    state.win = vim.api.nvim_open_win(state.buf, true, get_win_config())

    if need_new then
        state.job_id = vim.fn.jobstart({ "podman-tui" }, {
            term = true,
            cwd = vim.fs.normalize(vim.fn.getcwd(0)),
            on_exit = function()
                vim.schedule(cleanup_buf)
            end,
        })
    end

    vim.cmd("startinsert")
end

function M.setup()
    vim.api.nvim_create_user_command("PodmanTui", M.toggle, {
        desc = "Toggle Podman TUI floating window",
    })

    vim.keymap.set("n", "<leader>lp", M.toggle, {
        silent = true,
        desc = "Podman TUI 열기/토글",
    })

    vim.api.nvim_create_autocmd("VimResized", {
        group = vim.api.nvim_create_augroup("PodmanTuiResize", { clear = true }),
        callback = function()
            if state.win and vim.api.nvim_win_is_valid(state.win) then
                vim.api.nvim_win_set_config(state.win, get_win_config())
            end
        end,
    })
end

return M
