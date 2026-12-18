-- Shared test doubles, fixtures and assertions for the dependency-free tests.
-- Only synthetic data and temporary files are used.

local M = {}

M.PLAINTEXT = "synthetic secret line\n"
M.PASSWORD = "test-password"
M.OTHER_PASSWORD = "other-password"

-- Exit code of ccrypt when the key does not match.
M.CCRYPT_KEY_MISMATCH = 4

local KEY_ENV = "CCRYPT_TEST_KEY"

local state = {
    test_count = 0,
    failures = 0,
    notifications = {},
    password_queue = {},
    confirm_queue = {},
    confirm_prompts = {},
    temp_paths = {},
}

local original_executable = vim.fn.executable

-- Queue entry that makes the password prompt fail like <C-c> does.
M.INTERRUPT = {}

-- Replace interactive and notification dependencies with test doubles.
-- The plugin calls these Neovim functions directly, so the tests override
-- them on purpose; this is what LuaLS reports as `duplicate-set-field`.
function M.install_test_doubles()
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.inputsecret = function(_)
        local answer = table.remove(state.password_queue, 1)
        if answer == M.INTERRUPT then
            error("Keyboard interrupt")
        end
        return answer or ""
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.confirm = function(prompt)
        table.insert(state.confirm_prompts, prompt)
        -- Default answer 2 ("No") matches the plugin's default choice.
        return table.remove(state.confirm_queue, 1) or 2
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg, level)
        table.insert(state.notifications, { msg = msg, level = level })
    end
end

-- Passwords returned by the next inputsecret() calls, in order.
-- Use M.INTERRUPT as an entry to simulate an interrupted prompt.
function M.queue_passwords(...)
    state.password_queue = { ... }
end

function M.remaining_password_count()
    return #state.password_queue
end

-- Answers returned by the next confirm() calls (1 = Yes, 2 = No).
function M.queue_confirm_answers(...)
    state.confirm_queue = { ... }
end

function M.confirm_prompt_count()
    return #state.confirm_prompts
end

function M.last_notification()
    return state.notifications[#state.notifications] or { msg = "", level = nil }
end

-- Simulate a missing ccrypt binary for the current test.
function M.hide_ccrypt()
    -- Intentional override, see install_test_doubles().
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.executable = function(name)
        if name == "ccrypt" then
            return 0
        end
        return original_executable(name)
    end
end

-- Run ccrypt directly (not via the plugin) to create or check fixtures.
local function ccrypt(args, password, stdin)
    local cmd = { "ccrypt", "-E", KEY_ENV }
    vim.list_extend(cmd, args)
    return vim.system(cmd, {
        env = { [KEY_ENV] = password },
        stdin = stdin or false,
        text = false,
        timeout = 10000,
    }):wait()
end

function M.encrypt_bytes(plaintext, password)
    return ccrypt({ "-e" }, password, plaintext).stdout
end

-- Returns the vim.SystemCompleted result ({ code, stdout, stderr }).
function M.decrypt_bytes(ciphertext, password)
    return ccrypt({ "-d" }, password, ciphertext)
end

-- The Unix crypt(1) cipher is self-inverse, so `ccrypt -u` also creates
-- unix crypt ciphertext from plaintext.
function M.unixcrypt_bytes(plaintext, password)
    return ccrypt({ "-u" }, password, plaintext).stdout
end

function M.read_file(path)
    local handle = assert(io.open(path, "rb"))
    local content = handle:read("*a")
    handle:close()
    return content
end

function M.write_file(path, content)
    local handle = assert(io.open(path, "wb"))
    handle:write(content)
    handle:close()
end

function M.file_exists(path)
    return vim.uv.fs_stat(path) ~= nil
end

-- Temporary path with the given suffix, removed after the current test.
function M.temp_path(suffix)
    local path = vim.fn.tempname() .. (suffix or "")
    table.insert(state.temp_paths, path)
    -- Also register the files ccrypt may create from it.
    table.insert(state.temp_paths, path .. ".cpt")
    table.insert(state.temp_paths, (path:gsub("%.cpt$", "")))
    return path
end

-- Fresh unnamed buffer holding exactly the given bytes in binary mode.
function M.new_binary_buffer(content)
    vim.cmd("enew!")
    local buf = vim.api.nvim_get_current_buf()
    vim.bo[buf].binary = true
    local lines = vim.split(content, "\n", { plain = true })
    local eol = #lines > 1 and lines[#lines] == ""
    if eol then
        table.remove(lines)
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].eol = eol
    vim.bo[buf].fixeol = false
    return buf
end

-- Fresh unnamed text buffer. opts: { fileformat = "unix", eol = true }.
function M.new_text_buffer(lines, opts)
    opts = opts or {}
    vim.cmd("enew!")
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].fileformat = opts.fileformat or "unix"
    vim.bo[buf].eol = opts.eol ~= false
    vim.bo[buf].fixeol = false
    return buf
end

-- Buffer content as bytes, assuming a binary buffer ("\n" separators).
function M.binary_buffer_bytes(buf)
    local content = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    if vim.bo[buf].eol then
        content = content .. "\n"
    end
    return content
end

-- Start a new undo block, as user input would (see :h undo-break).
-- Without it, all changes of a headless script share one undo block.
function M.break_undo_sequence()
    vim.cmd("let &undolevels = &undolevels")
end

function M.buffer_lines(buf)
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

-- Write `content` to a new temporary file and open it in the current window.
-- opts: { binary = false }.
function M.open_file_with(suffix, content, opts)
    opts = opts or {}
    local path = M.temp_path(suffix)
    M.write_file(path, content)
    vim.cmd("edit! " .. (opts.binary and "++bin " or "") .. vim.fn.fnameescape(path))
    return path
end

function M.assert_equal(expected, actual, what)
    if expected ~= actual then
        error(string.format("%s: expected %q, got %q", what, tostring(expected), tostring(actual)), 2)
    end
end

function M.assert_contains(haystack, needle, what)
    if not tostring(haystack):find(needle, 1, true) then
        error(string.format("%s: %q does not contain %q", what, tostring(haystack), needle), 2)
    end
end

function M.assert_error_notification(expected_msg)
    local notification = M.last_notification()
    M.assert_equal(vim.log.levels.ERROR, notification.level, "notification level")
    M.assert_equal("ccrypt-wrapper: " .. expected_msg, notification.msg, "notification message")
end

local function reset_state()
    state.notifications = {}
    state.password_queue = {}
    state.confirm_queue = {}
    state.confirm_prompts = {}
    vim.fn.executable = original_executable
end

local function cleanup()
    -- Leave the test buffers so that later tests start clean.
    vim.cmd("silent! enew!")
    local current = vim.api.nvim_get_current_buf()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if buf ~= current then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end
    end
    for _, path in ipairs(state.temp_paths) do
        os.remove(path)
    end
    state.temp_paths = {}
    vim.fn.executable = original_executable
end

function M.run_test(name, test_fn)
    state.test_count = state.test_count + 1
    reset_state()
    local ok, failure = pcall(test_fn)
    cleanup()
    if ok then
        print("ok   " .. name)
    else
        state.failures = state.failures + 1
        print("FAIL " .. name .. ": " .. tostring(failure))
    end
end

-- Print the summary and return the number of failed tests.
function M.finish()
    print(string.format("%d tests, %d failures", state.test_count, state.failures))
    return state.failures
end

return M
