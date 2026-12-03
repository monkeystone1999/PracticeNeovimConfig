local M = {}

local uv = vim.uv or vim.loop

local float_term = {
    buf = nil,
    win = nil,
    job_id = nil,
    cwd = nil,
    timer = nil,
}

local function read_first_line(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local line = f:read("*l")
    f:close()
    return line
end

local function get_proc_comm(pid)
    local comm = read_first_line("/proc/" .. pid .. "/comm")
    if comm and comm ~= "" then
        return comm
    end
    return nil
end

local function get_deepest_child_pid(pid, depth)
    depth = depth or 0
    if depth >= 5 then
        return pid
    end
    local children_str = read_first_line("/proc/" .. pid .. "/task/" .. pid .. "/children")
    if not children_str or children_str == "" then
        return pid
    end
    local last_child = nil
    for child in children_str:gmatch("%d+") do
        last_child = tonumber(child)
    end
    if last_child and last_child ~= pid then
        return get_deepest_child_pid(last_child, depth + 1)
    end
    return pid
end

--- 터미널 job_id 에서 현재 실행 중인 포그라운드 프로세스 이름과 실행 중 여부(is_busy)를 반환
---@param job_id integer|nil
---@return string|nil proc_name
---@return boolean is_busy
function M.get_running_process(job_id)
    if not job_id or job_id <= 0 then
        return nil, false
    end
    local ok, shell_pid = pcall(vim.fn.jobpid, job_id)
    if not ok or not shell_pid or shell_pid <= 0 then
        return nil, false
    end

    local stat = read_first_line("/proc/" .. shell_pid .. "/stat")
    if stat then
        -- /proc/<pid>/stat: pid (comm) state ppid pgrp session tty_nr tpgid ...
        local after_comm = stat:match("%) (.+)$")
        if after_comm then
            local fields = {}
            for tok in after_comm:gmatch("%S+") do
                fields[#fields + 1] = tok
            end
            local tpgid = tonumber(fields[6])
            if tpgid and tpgid > 0 and tpgid ~= shell_pid then
                local target_pid = get_deepest_child_pid(tpgid)
                local name = get_proc_comm(target_pid) or get_proc_comm(tpgid)
                if name then
                    return name, true
                end
            end
        end

        local child_pid = get_deepest_child_pid(shell_pid)
        if child_pid ~= shell_pid then
            local name = get_proc_comm(child_pid)
            if name then
                return name, true
            end
        end

        local shell_name = get_proc_comm(shell_pid)
        if shell_name then
            return shell_name, false
        end
    end

    local shell = vim.fn.fnamemodify(vim.o.shell or "sh", ":t")
    return shell, false
end

local function stop_title_timer()
    if float_term.timer then
        pcall(function()
            float_term.timer:stop()
            float_term.timer:close()
        end)
        float_term.timer = nil
    end
end

local function build_title(target_dir, job_id)
    local proc_name = M.get_running_process(job_id)
    local dir_part = ""
    if target_dir and target_dir ~= "" then
        dir_part = " (" .. vim.fn.fnamemodify(target_dir, ":~") .. ")"
    end
    if proc_name and proc_name ~= "" then
        return " Terminal [" .. proc_name .. "]" .. dir_part .. " "
    end
    return " Terminal" .. dir_part .. " "
end

local function get_float_term_config(target_dir, job_id)
    local width = math.floor(vim.o.columns * 0.8)
    local height = math.floor((vim.o.lines - vim.o.cmdheight) * 0.8)
    local row = math.floor(((vim.o.lines - vim.o.cmdheight) - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)

    return {
        relative = "editor",
        row = row,
        col = col,
        width = math.max(width, 40),
        height = math.max(height, 10),
        style = "minimal",
        border = "rounded",
        title = build_title(target_dir, job_id),
        title_pos = "center",
        footer = " <Esc>/q: Hide | X: Kill | <C-\\><C-n>: Normal ",
        footer_pos = "center",
        zindex = 60,
    }
end

local function resolve_term_dir(use_root)
    if use_root then
        return vim.fn.has("win32") == 1 and "C:/" or "/"
    end
    return vim.fs.normalize(vim.fn.getcwd(0))
end

local function build_cd_cmd(target_dir)
    local shell = (vim.o.shell or ""):lower()
    if shell:find("pwsh") or shell:find("powershell") then
        return string.format("Set-Location -LiteralPath '%s'; Clear-Host\r\n", target_dir:gsub("'", "''"))
    elseif shell:find("cmd") then
        return string.format('cd /d "%s" && cls\r\n', target_dir)
    end
    return string.format("cd %s && clear\n", vim.fn.shellescape(target_dir))
end

function M.is_alive()
    if not float_term.buf or not vim.api.nvim_buf_is_valid(float_term.buf) then
        return false
    end
    if vim.bo[float_term.buf].buftype ~= "terminal" then
        return false
    end
    if not float_term.job_id or float_term.job_id <= 0 then
        return false
    end
    return vim.fn.jobwait({ float_term.job_id }, 0)[1] == -1
end

function M.is_float_buf(bufnr)
    return float_term.buf ~= nil and float_term.buf == bufnr
end

function M.get_cwd()
    return float_term.cwd
end

function M.close_window()
    stop_title_timer()
    if float_term.win and vim.api.nvim_win_is_valid(float_term.win) then
        pcall(vim.api.nvim_win_close, float_term.win, true)
    end
    float_term.win = nil
end

function M.kill()
    M.close_window()
    local job_id = float_term.job_id
    local buf = float_term.buf
    float_term.job_id = nil
    float_term.buf = nil
    float_term.cwd = nil

    if job_id and job_id > 0 then
        pcall(vim.fn.jobstop, job_id)
    end
    if buf and vim.api.nvim_buf_is_valid(buf) then
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
end

local function start_title_timer()
    stop_title_timer()
    local timer = uv.new_timer()
    if not timer then
        return
    end
    float_term.timer = timer
    timer:start(
        1000,
        1000,
        vim.schedule_wrap(function()
            if not float_term.win or not vim.api.nvim_win_is_valid(float_term.win) then
                stop_title_timer()
                return
            end
            if not M.is_alive() then
                stop_title_timer()
                return
            end
            pcall(vim.api.nvim_win_set_config, float_term.win, {
                title = build_title(float_term.cwd, float_term.job_id),
                title_pos = "center",
            })
        end)
    )
end

local function bind_term_keymaps(buf)
    local opts = { buffer = buf, silent = true, nowait = true }

    -- 터미널 모드(t) 및 노멀 모드(n)에서 <Esc>를 누르면 창 숨김(토글)
    vim.keymap.set({ "t", "n" }, "<Esc>", function()
        M.close_window()
    end, opts)

    -- 노멀 모드(n)에서 q 를 누르면 창 숨김(토글)
    vim.keymap.set("n", "q", function()
        M.close_window()
    end, opts)

    -- 노멀 모드(n)에서 X 를 누르면 터미널 프로세스 즉시 종료 및 버퍼 정리
    vim.keymap.set("n", "X", function()
        M.kill()
    end, opts)
end

function M.open_existing()
    if not M.is_alive() then
        M.toggle(false)
        return
    end
    if float_term.win and vim.api.nvim_win_is_valid(float_term.win) then
        vim.api.nvim_set_current_win(float_term.win)
        vim.cmd("startinsert")
        return
    end
    float_term.win = vim.api.nvim_open_win(
        float_term.buf,
        true,
        get_float_term_config(float_term.cwd, float_term.job_id)
    )
    start_title_timer()
    vim.cmd("startinsert")
end

--- use_root:
---   false (<leader>tt) : 현재 Neovim pwd(vim.fn.getcwd(0)) 기준 플로팅 터미널 토글
---   true  (<leader>tT) : 파일시스템 루트(/) 기준 플로팅 터미널 토글
function M.toggle(use_root)
    if float_term.win and vim.api.nvim_win_is_valid(float_term.win) then
        M.close_window()
        return
    end

    local target_dir = resolve_term_dir(use_root)
    local need_new_term = not M.is_alive()

    if need_new_term then
        if float_term.buf and vim.api.nvim_buf_is_valid(float_term.buf) then
            pcall(vim.api.nvim_buf_delete, float_term.buf, { force = true })
        end
        -- listed = true 로 생성하여 <leader>fb (Telescope buffers) 목록에 표시되도록 설정
        float_term.buf = vim.api.nvim_create_buf(true, false)
        vim.bo[float_term.buf].bufhidden = "hide"
        float_term.job_id = nil
        float_term.cwd = target_dir
    end

    local open_dir = need_new_term and target_dir or float_term.cwd
    float_term.win = vim.api.nvim_open_win(
        float_term.buf,
        true,
        get_float_term_config(open_dir, float_term.job_id)
    )

    local cd_cmd = build_cd_cmd(target_dir)
    if need_new_term then
        local term_buf = float_term.buf
        float_term.job_id = vim.fn.jobstart({ vim.o.shell }, {
            term = true,
            cwd = target_dir,
            env = { PWD = target_dir },
            on_exit = function()
                vim.schedule(function()
                    if float_term.buf == term_buf then
                        M.close_window()
                        float_term.job_id = nil
                        float_term.buf = nil
                        float_term.cwd = nil
                    end
                    if vim.api.nvim_buf_is_valid(term_buf) then
                        pcall(vim.api.nvim_buf_delete, term_buf, { force = true })
                    end
                end)
            end,
        })
        -- jobstart 이후에도 buflisted 유지 보장
        if vim.api.nvim_buf_is_valid(term_buf) then
            vim.bo[term_buf].buflisted = true
        end
        bind_term_keymaps(term_buf)

        local job_id = float_term.job_id
        vim.defer_fn(function()
            if job_id and job_id > 0 and vim.fn.jobwait({ job_id }, 0)[1] == -1 then
                pcall(vim.fn.chansend, job_id, cd_cmd)
                if float_term.win and vim.api.nvim_win_is_valid(float_term.win) then
                    pcall(vim.api.nvim_win_set_config, float_term.win, {
                        title = build_title(float_term.cwd, float_term.job_id),
                        title_pos = "center",
                    })
                end
            end
        end, 80)
    else
        -- 실행 중인 포그라운드 프로세스가 없고 경로가 바뀐 경우에만 cd 전송
        local _, is_busy = M.get_running_process(float_term.job_id)
        if not is_busy and target_dir ~= float_term.cwd then
            float_term.cwd = target_dir
            pcall(vim.fn.chansend, float_term.job_id, cd_cmd)
            if float_term.win and vim.api.nvim_win_is_valid(float_term.win) then
                pcall(vim.api.nvim_win_set_config, float_term.win, {
                    title = build_title(float_term.cwd, float_term.job_id),
                    title_pos = "center",
                })
            end
        end
    end

    start_title_timer()
    vim.cmd("startinsert")
end

function M.setup()
    -- 창 크기 변경 시 열려 있는 플로팅 터미널 크기 자동 갱신
    vim.api.nvim_create_autocmd("VimResized", {
        group = vim.api.nvim_create_augroup("FloatTermResize", { clear = true }),
        callback = function()
            if float_term.win and vim.api.nvim_win_is_valid(float_term.win) then
                vim.api.nvim_win_set_config(
                    float_term.win,
                    get_float_term_config(float_term.cwd, float_term.job_id)
                )
            end
        end,
    })

    -- <leader>tT : 루트(/) 디렉터리에서 플로팅 터미널 토글
    vim.keymap.set({ "n", "t" }, "<leader>tT", function()
        M.toggle(true)
    end, { silent = true, desc = "Floating Terminal (Root)" })

    -- <leader>tt : 현재 pwd 기준 플로팅 터미널 토글
    vim.keymap.set({ "n", "t" }, "<leader>tt", function()
        M.toggle(false)
    end, { silent = true, desc = "Floating Terminal (CWD)" })
end

return M
