-- Tests for :Keychange and :KeychangeFile. Run via tests/run.lua.

local h = require("helpers")

local OLD_PASSWORD = h.PASSWORD
local NEW_PASSWORD = h.OTHER_PASSWORD

-- :Keychange (buffer)

h.run_test("Keychange re-encrypts buffer so only the new password decrypts it", function()
    local buf = h.new_binary_buffer(h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD))
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("Keychange")

    local result_bytes = h.binary_buffer_bytes(buf)
    h.assert_equal(h.PLAINTEXT, h.decrypt_bytes(result_bytes, NEW_PASSWORD).stdout, "decrypted with new password")
    h.assert_equal(
        h.CCRYPT_KEY_MISMATCH,
        h.decrypt_bytes(result_bytes, OLD_PASSWORD).code,
        "exit code with old password"
    )
    h.assert_equal(true, vim.bo[buf].binary, "buffer binary mode")
end)

h.run_test("Keychange with wrong current password leaves buffer unchanged", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords("wrong-password", NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("Keychange")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_equal(vim.log.levels.ERROR, h.last_notification().level, "notification level")
    h.assert_contains(h.last_notification().msg, "Key change failed", "notification message")
end)

h.run_test("Keychange aborts when new passwords do not match", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, "different")

    vim.cmd("Keychange")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Key change aborted: Passwords do not match.")
end)

h.run_test("Keychange aborts when new password equals current password", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords(OLD_PASSWORD, OLD_PASSWORD, OLD_PASSWORD)

    vim.cmd("Keychange")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Key change aborted: New password is identical to the current password.")
end)

h.run_test("Keychange aborts when no current password is given", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords("")

    vim.cmd("Keychange")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Key change aborted: No password provided.")
end)

h.run_test("Keychange aborts when no new password is given", function()
    local ciphertext = h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD)
    local buf = h.new_binary_buffer(ciphertext)
    h.queue_passwords(OLD_PASSWORD, "")

    vim.cmd("Keychange")

    h.assert_equal(ciphertext, h.binary_buffer_bytes(buf), "buffer content")
    h.assert_error_notification("Key change aborted: No password provided.")
end)

h.run_test("Keychange aborts on empty buffer without prompting", function()
    h.new_binary_buffer("")
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("Keychange")

    h.assert_error_notification("Key change aborted: Buffer is empty.")
    h.assert_equal(3, h.remaining_password_count(), "remaining queued passwords")
end)

h.run_test("Keychange aborts on non-modifiable buffer", function()
    local buf = h.new_binary_buffer(h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD))
    vim.bo[buf].modifiable = false
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("Keychange")

    h.assert_error_notification("Key change aborted: Buffer is not modifiable.")
    h.assert_equal(3, h.remaining_password_count(), "remaining queued passwords")
end)

-- :KeychangeFile

h.run_test("KeychangeFile re-encrypts file on disk and reloads it", function()
    local path = h.open_file_with(".cpt", h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD), { binary = true })
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("KeychangeFile")

    local file_bytes = h.read_file(path)
    h.assert_equal(h.PLAINTEXT, h.decrypt_bytes(file_bytes, NEW_PASSWORD).stdout, "decrypted with new password")
    h.assert_equal(h.CCRYPT_KEY_MISMATCH, h.decrypt_bytes(file_bytes, OLD_PASSWORD).code, "exit code with old password")
    h.assert_equal(path, vim.api.nvim_buf_get_name(0), "current buffer name")
    h.assert_equal(file_bytes, h.binary_buffer_bytes(0), "reloaded buffer content")
end)

h.run_test("KeychangeFile with wrong current password leaves file unchanged", function()
    local path = h.open_file_with(".cpt", h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD), { binary = true })
    local original_bytes = h.read_file(path)
    h.queue_passwords("wrong-password", NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("KeychangeFile")

    h.assert_equal(original_bytes, h.read_file(path), "file content")
    h.assert_contains(h.last_notification().msg, "Key change failed", "notification message")
end)

h.run_test("KeychangeFile rejects files without .cpt extension", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("KeychangeFile")

    h.assert_equal(h.PLAINTEXT, h.read_file(path), "file content")
    h.assert_error_notification("Key change aborted: File is not a .cpt encrypted file.")
end)

h.run_test("KeychangeFile rejects buffers with unsaved changes", function()
    local path = h.open_file_with(".cpt", h.encrypt_bytes(h.PLAINTEXT, OLD_PASSWORD), { binary = true })
    local original_bytes = h.read_file(path)
    vim.api.nvim_buf_set_lines(0, 0, 0, false, { "edit" })
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("KeychangeFile")

    h.assert_equal(original_bytes, h.read_file(path), "file content")
    h.assert_contains(h.last_notification().msg, "unsaved changes", "notification message")
end)

h.run_test("KeychangeFile rejects a .cpt buffer that does not exist on disk", function()
    local path = h.temp_path(".cpt")
    vim.cmd("edit! " .. vim.fn.fnameescape(path))
    h.queue_passwords(OLD_PASSWORD, NEW_PASSWORD, NEW_PASSWORD)

    vim.cmd("KeychangeFile")

    h.assert_error_notification("Key change aborted: File '" .. path .. "' does not exist.")
    h.assert_equal(3, h.remaining_password_count(), "remaining queued passwords")
end)
