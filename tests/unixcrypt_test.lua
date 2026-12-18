-- Tests for :Unixcrypt. Run via tests/run.lua.

local h = require("helpers")

h.run_test("Unixcrypt decrypts unix crypt buffer content", function()
    local buf = h.new_binary_buffer(h.unixcrypt_bytes(h.PLAINTEXT, h.PASSWORD))
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Unixcrypt")

    h.assert_equal(vim.trim(h.PLAINTEXT), h.buffer_lines(buf)[1], "decrypted line")
    h.assert_equal(1, #h.buffer_lines(buf), "line count")
    h.assert_equal(false, vim.bo[buf].binary, "buffer binary mode")
    h.assert_equal(vim.log.levels.INFO, h.last_notification().level, "notification level")
end)

h.run_test("Unixcrypt decrypts a unix crypt file opened in binary mode", function()
    h.open_file_with(".crypt", h.unixcrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Unixcrypt")

    h.assert_equal(vim.trim(h.PLAINTEXT), h.buffer_lines(0)[1], "decrypted line")
    h.assert_equal(true, vim.bo.modified, "buffer modified")
end)

h.run_test("Unixcrypt with wrong password can be undone", function()
    local ciphertext = h.unixcrypt_bytes(h.PLAINTEXT, h.PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.break_undo_sequence()
    h.queue_passwords("wrong-password")

    vim.cmd("Unixcrypt")
    local garbled_lines = h.buffer_lines(buf)
    vim.cmd("silent undo")

    h.assert_equal(false, garbled_lines[1] == vim.trim(h.PLAINTEXT), "content garbled with wrong password")
    h.assert_contains(h.last_notification().msg, "cannot be verified", "notification message")
    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content after undo")
end)

h.run_test("Unixcrypt aborts when no password is given", function()
    local ciphertext = h.unixcrypt_bytes(h.PLAINTEXT, h.PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords("")

    vim.cmd("Unixcrypt")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Unix crypt decryption aborted: No password provided.")
end)

h.run_test("Unixcrypt aborts when the password prompt is interrupted", function()
    local ciphertext = h.unixcrypt_bytes(h.PLAINTEXT, h.PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords(h.INTERRUPT)

    vim.cmd("Unixcrypt")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Unix crypt decryption aborted: No password provided.")
end)

h.run_test("Unixcrypt aborts on empty buffer without prompting", function()
    h.new_binary_buffer("")
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Unixcrypt")

    h.assert_error_notification("Unix crypt decryption aborted: Buffer is empty.")
    h.assert_equal(1, h.remaining_password_count(), "remaining queued passwords")
end)

h.run_test("Unixcrypt aborts on non-modifiable buffer", function()
    local buf = h.new_binary_buffer(h.unixcrypt_bytes(h.PLAINTEXT, h.PASSWORD))
    vim.bo[buf].modifiable = false
    h.queue_passwords(h.PASSWORD)

    vim.cmd("Unixcrypt")

    h.assert_error_notification("Unix crypt decryption aborted: Buffer is not modifiable.")
    h.assert_equal(1, h.remaining_password_count(), "remaining queued passwords")
end)
