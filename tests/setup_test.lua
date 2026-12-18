-- Tests for setup() and the requirement checks. Run via tests/run.lua.

local h = require("helpers")

local COMMANDS = { "Encrypt", "Decrypt", "EncryptFile", "DecryptFile", "Keychange", "KeychangeFile", "Unixcrypt" }

h.run_test("setup defines all user commands", function()
    local defined = vim.api.nvim_get_commands({})

    for _, name in ipairs(COMMANDS) do
        h.assert_equal(true, defined[name] ~= nil, "command :" .. name .. " defined")
    end
end)

h.run_test("setup can be called twice without error", function()
    local ok, failure = pcall(require("ccrypt-wrapper").setup, {})

    h.assert_equal(true, ok, "second setup call: " .. tostring(failure))
end)

for _, name in ipairs(COMMANDS) do
    h.run_test(name .. " reports missing ccrypt without prompting", function()
        h.new_text_buffer({ "content" })
        h.hide_ccrypt()
        h.queue_passwords(h.PASSWORD, h.PASSWORD, h.PASSWORD)

        vim.cmd(name)

        h.assert_error_notification("ccrypt is not installed.")
        h.assert_equal(3, h.remaining_password_count(), "remaining queued passwords")
        h.assert_equal("content", h.buffer_lines(0)[1], "buffer content")
    end)
end
