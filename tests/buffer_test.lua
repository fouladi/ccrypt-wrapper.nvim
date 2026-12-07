-- Tests for :Encrypt and :Decrypt (buffer content). Run via tests/run.lua.

local h = require("helpers")

-- :Encrypt

h.run_test("Encrypt replaces buffer with ciphertext of its content", function()
    local buf = h.new_text_buffer({ "first line", "second line" })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("Encrypt")

    local result = h.decrypt_bytes(h.binary_buffer_bytes(buf), h.PASSWORD)
    h.assert_equal(0, result.code, "ccrypt exit code")
    h.assert_equal("first line\nsecond line\n", result.stdout, "decrypted content")
    h.assert_equal(true, vim.bo[buf].binary, "buffer binary mode")
    h.assert_equal(false, vim.bo[buf].fixeol, "buffer fixeol")
end)

h.run_test("Encrypt clears undo history so plaintext cannot be restored", function()
    local buf = h.new_text_buffer({ "plaintext" })
    h.break_undo_sequence()
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("Encrypt")
    local ciphertext = h.binary_buffer_bytes(buf)
    vim.cmd("silent! undo")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content after undo")
end)

h.run_test("Encrypt keeps CRLF line endings of dos buffers", function()
    local buf = h.new_text_buffer({ "line one", "line two" }, { fileformat = "dos" })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("Encrypt")

    local decrypted = h.decrypt_bytes(h.binary_buffer_bytes(buf), h.PASSWORD).stdout
    h.assert_equal("line one\r\nline two\r\n", decrypted, "decrypted content")
end)

h.run_test("Encrypt keeps a missing final newline", function()
    local buf = h.new_text_buffer({ "no newline at end" }, { eol = false })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("Encrypt")

    local decrypted = h.decrypt_bytes(h.binary_buffer_bytes(buf), h.PASSWORD).stdout
    h.assert_equal("no newline at end", decrypted, "decrypted content")
end)

h.run_test("Encrypt aborts when passwords do not match", function()
    local buf = h.new_text_buffer({ "plaintext" })
    h.queue_passwords(h.PASSWORD, "different")

    vim.cmd("Encrypt")

    h.assert_equal("plaintext", h.buffer_lines(buf)[1], "buffer content")
    h.assert_equal(false, vim.bo[buf].binary, "buffer binary mode")
    h.assert_error_notification("Encryption aborted: Passwords do not match.")
end)

h.run_test("Encrypt aborts when no password is given", function()
    local buf = h.new_text_buffer({ "plaintext" })
    h.queue_passwords("")

    vim.cmd("Encrypt")

    h.assert_equal("plaintext", h.buffer_lines(buf)[1], "buffer content")
    h.assert_error_notification("Encryption aborted: No password provided.")
end)

h.run_test("Encrypt aborts when password prompt is interrupted", function()
    local buf = h.new_text_buffer({ "plaintext" })
    h.queue_passwords(h.INTERRUPT)

    local ok, failure = pcall(function()
        vim.cmd("Encrypt")
    end)

    h.assert_equal(true, ok, "command completed without error: " .. tostring(failure))
    h.assert_equal("plaintext", h.buffer_lines(buf)[1], "buffer content")
    h.assert_error_notification("Encryption aborted: No password provided.")
end)

h.run_test("Encrypt aborts on empty buffer without prompting", function()
    h.new_text_buffer({ "" })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("Encrypt")

    h.assert_error_notification("Encryption aborted: Buffer is empty.")
    h.assert_equal(2, h.remaining_password_count(), "remaining queued passwords")
end)

h.run_test("Encrypt aborts on non-modifiable buffer", function()
    local buf = h.new_text_buffer({ "plaintext" })
    vim.bo[buf].modifiable = false
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("Encrypt")

    h.assert_error_notification("Encryption aborted: Buffer is not modifiable.")
    h.assert_equal(2, h.remaining_password_count(), "remaining queued passwords")
end)

-- :Decrypt

h.run_test("Decrypt replaces ciphertext with plaintext", function()
    local buf = h.new_binary_buffer(h.encrypt_bytes("first line\nsecond line\n", h.PASSWORD))
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_equal(vim.inspect({ "first line", "second line" }), vim.inspect(h.buffer_lines(buf)), "buffer lines")
    h.assert_equal(false, vim.bo[buf].binary, "buffer binary mode")
    h.assert_equal(true, vim.bo[buf].eol, "buffer eol")
    h.assert_equal("unix", vim.bo[buf].fileformat, "buffer fileformat")
end)

h.run_test("Decrypt detects CRLF plaintext as dos fileformat", function()
    local buf = h.new_binary_buffer(h.encrypt_bytes("line one\r\nline two\r\n", h.PASSWORD))
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_equal(vim.inspect({ "line one", "line two" }), vim.inspect(h.buffer_lines(buf)), "buffer lines")
    h.assert_equal("dos", vim.bo[buf].fileformat, "buffer fileformat")
end)

h.run_test("Decrypt keeps a missing final newline", function()
    local buf = h.new_binary_buffer(h.encrypt_bytes("no newline at end", h.PASSWORD))
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_equal("no newline at end", h.buffer_lines(buf)[1], "buffer content")
    h.assert_equal(false, vim.bo[buf].eol, "buffer eol")
end)

h.run_test("Decrypt works on a .cpt file opened in text mode", function()
    -- Ciphertext is random, so repeat to cover many byte patterns
    -- (CR, NUL, invalid UTF-8) in a text-mode buffer.
    for attempt = 1, 30 do
        h.open_file_with(".cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD))
        h.queue_passwords(h.PASSWORD)

        vim.cmd("Decrypt")

        h.assert_equal(h.PLAINTEXT:sub(1, -2), h.buffer_lines(0)[1], "buffer content in attempt " .. attempt)
        h.assert_equal(1, #h.buffer_lines(0), "buffer line count in attempt " .. attempt)
    end
end)

h.run_test("Encrypt followed by Decrypt restores the original content", function()
    local original_lines = { "alpha", "", "  indented", "umlaut äöü" }
    local buf = h.new_text_buffer(original_lines)
    h.queue_passwords(h.PASSWORD, h.PASSWORD)
    vim.cmd("Encrypt")
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_equal(vim.inspect(original_lines), vim.inspect(h.buffer_lines(buf)), "buffer lines")
end)

h.run_test("Decrypt with wrong password leaves buffer unchanged", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords(h.OTHER_PASSWORD)

    vim.cmd("Decrypt")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_contains(h.last_notification().msg, "Decryption failed", "notification message")
    h.assert_equal(vim.log.levels.ERROR, h.last_notification().level, "notification level")
end)

h.run_test("Decrypt of plaintext content fails and leaves buffer unchanged", function()
    local buf = h.new_text_buffer({ "not encrypted" })
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_equal("not encrypted", h.buffer_lines(buf)[1], "buffer content")
    h.assert_contains(h.last_notification().msg, "Decryption failed", "notification message")
end)

h.run_test("Decrypt aborts when no password is given", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords("")

    vim.cmd("Decrypt")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Decryption aborted: No password provided.")
end)

h.run_test("Decrypt aborts on empty buffer without prompting", function()
    h.new_text_buffer({ "" })
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_error_notification("Decryption aborted: Buffer is empty.")
    h.assert_equal(1, h.remaining_password_count(), "remaining queued passwords")
end)

h.run_test("Decrypt aborts on non-modifiable buffer", function()
    local buf = h.new_binary_buffer(h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD))
    vim.bo[buf].modifiable = false
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Decrypt")

    h.assert_error_notification("Decryption aborted: Buffer is not modifiable.")
    h.assert_equal(1, h.remaining_password_count(), "remaining queued passwords")
end)
