-- Tests for :EncryptFile and :DecryptFile (files on disk). Run via tests/run.lua.

local h = require("helpers")

local function buffer_exists_for(path)
    return vim.fn.bufnr(path) ~= -1
end

-- :EncryptFile

h.run_test("EncryptFile encrypts file in place to <file>.cpt and opens it", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    local plaintext_buf = vim.api.nvim_get_current_buf()
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("EncryptFile")

    local encrypted_path = path .. ".cpt"
    h.assert_equal(false, h.file_exists(path), "plaintext file exists")
    h.assert_equal(h.PLAINTEXT, h.decrypt_bytes(h.read_file(encrypted_path), h.PASSWORD).stdout, "decrypted file")
    h.assert_equal(encrypted_path, vim.api.nvim_buf_get_name(0), "current buffer name")
    h.assert_equal(true, vim.bo.binary, "encrypted buffer binary mode")
    h.assert_equal(false, vim.api.nvim_buf_is_valid(plaintext_buf), "plaintext buffer still valid")
    h.assert_contains(h.last_notification().msg, "Encrypted successfully", "notification message")
end)

h.run_test("EncryptFile writes unsaved changes before encrypting", function()
    local path = h.open_file_with(".txt", "saved\n")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("EncryptFile")

    h.assert_equal("unsaved\n", h.decrypt_bytes(h.read_file(path .. ".cpt"), h.PASSWORD).stdout, "decrypted file")
end)

h.run_test("EncryptFile overwrites existing .cpt target after confirmation", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    h.write_file(path .. ".cpt", "old target")
    h.queue_passwords(h.PASSWORD, h.PASSWORD)
    h.queue_confirm_answers(1)

    vim.cmd("EncryptFile")

    h.assert_equal(1, h.confirm_prompt_count(), "confirm prompts")
    h.assert_equal(false, h.file_exists(path), "plaintext file exists")
    h.assert_equal(h.PLAINTEXT, h.decrypt_bytes(h.read_file(path .. ".cpt"), h.PASSWORD).stdout, "decrypted file")
end)

h.run_test("EncryptFile keeps files when overwrite is declined", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    h.write_file(path .. ".cpt", "old target")
    h.queue_passwords(h.PASSWORD, h.PASSWORD)
    h.queue_confirm_answers(2)

    vim.cmd("EncryptFile")

    h.assert_equal(h.PLAINTEXT, h.read_file(path), "plaintext file")
    h.assert_equal("old target", h.read_file(path .. ".cpt"), "existing target file")
    h.assert_equal(path, vim.api.nvim_buf_get_name(0), "current buffer name")
    h.assert_equal(vim.log.levels.INFO, h.last_notification().level, "notification level")
    h.assert_equal("ccrypt-wrapper: Encryption cancelled by user.", h.last_notification().msg, "notification")
end)

h.run_test("EncryptFile aborts when passwords do not match", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    h.queue_passwords(h.PASSWORD, "different")

    vim.cmd("EncryptFile")

    h.assert_equal(h.PLAINTEXT, h.read_file(path), "plaintext file")
    h.assert_equal(false, h.file_exists(path .. ".cpt"), "encrypted file exists")
    h.assert_error_notification("Encryption aborted: Passwords do not match.")
end)

h.run_test("EncryptFile aborts when no password is given", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    h.queue_passwords("")

    vim.cmd("EncryptFile")

    h.assert_equal(false, h.file_exists(path .. ".cpt"), "encrypted file exists")
    h.assert_error_notification("Encryption aborted: No password provided.")
end)

h.run_test("EncryptFile rejects files that already have a .cpt extension", function()
    h.open_file_with(".cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("EncryptFile")

    h.assert_error_notification("Encryption aborted: File already has a .cpt extension.")
    h.assert_equal(2, h.remaining_password_count(), "remaining queued passwords")
end)

h.run_test("EncryptFile rejects unnamed buffers", function()
    h.new_text_buffer({ "plaintext" })
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("EncryptFile")

    h.assert_error_notification("Encryption aborted: Buffer has no name.")
end)

h.run_test("EncryptFile rejects special buffers", function()
    h.new_text_buffer({ "plaintext" })
    vim.bo.buftype = "nofile"
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("EncryptFile")

    h.assert_error_notification("Encryption aborted: Buffer is not a regular file.")
end)

h.run_test("EncryptFile rejects empty files", function()
    local path = h.open_file_with(".txt", "")
    h.queue_passwords(h.PASSWORD, h.PASSWORD)

    vim.cmd("EncryptFile")

    h.assert_equal(false, h.file_exists(path .. ".cpt"), "encrypted file exists")
    h.assert_error_notification("Encryption aborted: File is empty.")
end)

-- :DecryptFile

h.run_test("DecryptFile decrypts file in place and opens the plaintext", function()
    local encrypted_path = h.open_file_with(".txt.cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    local encrypted_buf = vim.api.nvim_get_current_buf()
    local decrypted_path = encrypted_path:gsub("%.cpt$", "")
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(false, h.file_exists(encrypted_path), "encrypted file exists")
    h.assert_equal(h.PLAINTEXT, h.read_file(decrypted_path), "decrypted file")
    h.assert_equal(decrypted_path, vim.api.nvim_buf_get_name(0), "current buffer name")
    h.assert_equal(h.PLAINTEXT:sub(1, -2), h.buffer_lines(0)[1], "buffer content")
    h.assert_equal(false, vim.api.nvim_buf_is_valid(encrypted_buf), "encrypted buffer still valid")
    h.assert_equal(false, buffer_exists_for(encrypted_path), "buffer for encrypted path")
end)

h.run_test("EncryptFile followed by DecryptFile restores the original file", function()
    local original_content = "alpha\n\n  indented\numlaut äöü\n"
    local path = h.open_file_with(".txt", original_content)
    h.queue_passwords(h.PASSWORD, h.PASSWORD)
    vim.cmd("EncryptFile")
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(original_content, h.read_file(path), "restored file")
    h.assert_equal(false, h.file_exists(path .. ".cpt"), "encrypted file exists")
end)

h.run_test("DecryptFile with wrong password leaves file unchanged", function()
    local encrypted_path = h.open_file_with(".txt.cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    local original_bytes = h.read_file(encrypted_path)
    h.queue_passwords(h.OTHER_PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(original_bytes, h.read_file(encrypted_path), "encrypted file")
    h.assert_equal(false, h.file_exists((encrypted_path:gsub("%.cpt$", ""))), "decrypted file exists")
    h.assert_equal(encrypted_path, vim.api.nvim_buf_get_name(0), "current buffer name")
    h.assert_contains(h.last_notification().msg, "Decryption failed", "notification message")
end)

h.run_test("DecryptFile overwrites existing target after confirmation", function()
    local encrypted_path = h.open_file_with(".txt.cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    local decrypted_path = encrypted_path:gsub("%.cpt$", "")
    h.write_file(decrypted_path, "old target")
    h.queue_confirm_answers(1)
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(1, h.confirm_prompt_count(), "confirm prompts")
    h.assert_equal(h.PLAINTEXT, h.read_file(decrypted_path), "decrypted file")
end)

h.run_test("DecryptFile keeps files when overwrite is declined", function()
    local encrypted_path = h.open_file_with(".txt.cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    local original_bytes = h.read_file(encrypted_path)
    local decrypted_path = encrypted_path:gsub("%.cpt$", "")
    h.write_file(decrypted_path, "old target")
    h.queue_confirm_answers(2)
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(original_bytes, h.read_file(encrypted_path), "encrypted file")
    h.assert_equal("old target", h.read_file(decrypted_path), "existing target file")
    h.assert_equal(1, h.remaining_password_count(), "remaining queued passwords")
    h.assert_equal("ccrypt-wrapper: Decryption cancelled by user.", h.last_notification().msg, "notification")
end)

h.run_test("DecryptFile aborts when no password is given", function()
    local encrypted_path = h.open_file_with(".txt.cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    local original_bytes = h.read_file(encrypted_path)
    h.queue_passwords("")

    vim.cmd("DecryptFile")

    h.assert_equal(original_bytes, h.read_file(encrypted_path), "encrypted file")
    h.assert_error_notification("Decryption aborted: No password provided.")
end)

h.run_test("DecryptFile rejects files without .cpt extension", function()
    local path = h.open_file_with(".txt", h.PLAINTEXT)
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(h.PLAINTEXT, h.read_file(path), "file content")
    h.assert_error_notification("Decryption aborted: File is not a .cpt encrypted file.")
end)

h.run_test("DecryptFile rejects buffers with unsaved changes", function()
    local encrypted_path = h.open_file_with(".txt.cpt", h.encrypt_bytes(h.PLAINTEXT, h.PASSWORD), { binary = true })
    local original_bytes = h.read_file(encrypted_path)
    vim.api.nvim_buf_set_lines(0, 0, 0, false, { "edit" })
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_equal(original_bytes, h.read_file(encrypted_path), "encrypted file")
    h.assert_contains(h.last_notification().msg, "unsaved changes", "notification message")
    h.assert_equal(1, h.remaining_password_count(), "remaining queued passwords")
end)

h.run_test("DecryptFile rejects a .cpt buffer that does not exist on disk", function()
    local path = h.temp_path(".cpt")
    vim.cmd("edit! " .. vim.fn.fnameescape(path))
    h.queue_passwords(h.PASSWORD)

    vim.cmd("DecryptFile")

    h.assert_error_notification("Decryption aborted: File '" .. path .. "' does not exist.")
end)
