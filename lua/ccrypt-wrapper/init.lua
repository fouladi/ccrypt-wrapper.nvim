local M = {}

-- Name of the environment variable used to hand the key to ccrypt (`ccrypt -E`).
-- This keeps the password off the command line (visible in `ps`) and off disk.
local KEY_ENV = "CCRYPT_WRAPPER_KEY"
-- Second key for keychange mode (`ccrypt -x -F`), passed the same way.
local NEW_KEY_ENV = "CCRYPT_WRAPPER_NEW_KEY"

local function notify(msg, level)
    vim.notify("ccrypt-wrapper: " .. msg, level or vim.log.levels.INFO)
end

local function err(msg)
    notify(msg, vim.log.levels.ERROR)
end

local function check_requirements()
    if vim.fn.has("nvim-0.10") == 0 then
        err("Neovim 0.10 or newer is required.")
        return false
    end
    if vim.fn.executable("ccrypt") == 0 then
        err("ccrypt is not installed.")
        return false
    end
    return true
end

-- Prompt for a password. Returns nil if aborted (empty input, <Esc> or <C-c>).
local function ask_password(prompt)
    local ok, password = pcall(vim.fn.inputsecret, prompt)
    if not ok or password == nil or password == "" then
        return nil
    end
    return password
end

-- Prompt for a password twice. Returns nil if aborted or the entries differ.
-- label: used in the prompts (e.g. "encryption password").
-- action: used in the error messages (e.g. "Encryption").
local function ask_new_password(label, action)
    local password = ask_password("Enter " .. label .. ": ")
    if not password then
        err(action .. " aborted: No password provided.")
        return nil
    end
    local repeated = ask_password("Repeat " .. label .. ": ")
    if password ~= repeated then
        err(action .. " aborted: Passwords do not match.")
        return nil
    end
    return password
end

-- Prompt for the current password and the new password (twice).
-- Returns current_password, new_password, or nil if aborted.
local function ask_keychange_passwords()
    local current_password = ask_password("Enter current password: ")
    if not current_password then
        err("Key change aborted: No password provided.")
        return nil
    end
    local new_password = ask_new_password("new password", "Key change")
    if not new_password then
        return nil
    end
    if new_password == current_password then
        err("Key change aborted: New password is identical to the current password.")
        return nil
    end
    return current_password, new_password
end

-- Run ccrypt with the key passed via environment variable.
-- new_password is only used in keychange mode (`-x`) and is passed via `-F`.
-- Returns the vim.SystemCompleted result ({ code, stdout, stderr }).
local function run_ccrypt(args, password, stdin, new_password)
    -- Options must come before any "--" in args.
    local cmd = { "ccrypt", "-E", KEY_ENV }
    local env = { [KEY_ENV] = password }
    if new_password then
        vim.list_extend(cmd, { "-F", NEW_KEY_ENV })
        env[NEW_KEY_ENV] = new_password
    end
    vim.list_extend(cmd, args)
    return vim.system(cmd, {
        env = env,
        stdin = stdin or false,
        text = false,
    }):wait()
end

local function ccrypt_error(result)
    local msg = vim.trim(result.stderr or "")
    if msg == "" then
        msg = "exit code " .. tostring(result.code)
    end
    return msg
end

-- Return the buffer content as the bytes that would be written to disk.
local function get_buffer_bytes(buf)
    local bo = vim.bo[buf]
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    if #lines == 1 and lines[1] == "" then
        return ""
    end

    local sep = "\n"
    if not bo.binary then
        sep = ({ unix = "\n", dos = "\r\n", mac = "\r" })[bo.fileformat] or "\n"
    end

    local data = table.concat(lines, sep)
    -- Only 'eol' reflects the original bytes; 'fixeol' would append a byte
    -- that is not part of the file and corrupt ciphertext.
    if bo.eol then
        data = data .. sep
    end

    -- Undo the encoding conversion done when the file was read (e.g. latin1).
    local fenc = bo.fileencoding
    if not bo.binary and fenc ~= "" and fenc ~= "utf-8" then
        data = vim.iconv(data, "utf-8", fenc) or data
    end
    return data
end

-- Replace the buffer content with raw bytes.
-- binary = true is used for ciphertext so that writing the buffer reproduces
-- the exact bytes (no fileformat/encoding conversion, no added newline).
local function set_buffer_bytes(buf, data, binary, clear_undo)
    local bo = vim.bo[buf]
    local lines = vim.split(data, "\n", { plain = true })
    local eol = false
    if #lines > 1 and lines[#lines] == "" then
        table.remove(lines)
        eol = true
    end

    local ff = "unix"
    if not binary and #lines > 0 then
        local all_crlf = true
        for _, line in ipairs(lines) do
            if line:sub(-1) ~= "\r" then
                all_crlf = false
                break
            end
        end
        if all_crlf then
            ff = "dos"
            for i, line in ipairs(lines) do
                lines[i] = line:sub(1, -2)
            end
        end
    end

    local undolevels = bo.undolevels
    if clear_undo then
        -- Drop undo history so the plaintext cannot be recovered with `u`
        -- (or end up in an 'undofile').
        bo.undolevels = -1
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    if clear_undo then
        bo.undolevels = undolevels
    end

    bo.binary = binary
    bo.fileencoding = ""
    bo.eol = eol
    if binary then
        bo.fixeol = false
    else
        bo.fileformat = ff
    end
end

-- Encrypt the content of the current buffer in place.
M.encrypt_buffer = function()
    if not check_requirements() then
        return
    end
    local buf = vim.api.nvim_get_current_buf()
    if not vim.bo[buf].modifiable then
        err("Encryption aborted: Buffer is not modifiable.")
        return
    end

    local data = get_buffer_bytes(buf)
    if data == "" then
        err("Encryption aborted: Buffer is empty.")
        return
    end

    local password = ask_new_password("encryption password", "Encryption")
    if not password then
        return
    end

    local result = run_ccrypt({ "-e" }, password, data)
    if result.code ~= 0 or not result.stdout or result.stdout == "" then
        err("Encryption failed: " .. ccrypt_error(result))
        return
    end

    set_buffer_bytes(buf, result.stdout, true, true)
    notify("Buffer encrypted. Write it to save the encrypted content.")
end

-- Decrypt the content of the current buffer in place with the given ccrypt
-- mode. action: used in the error messages (e.g. "Decryption").
-- The undo history is kept so the ciphertext can be restored with `u`.
local function decrypt_buffer_with_mode(mode, action, success_msg)
    if not check_requirements() then
        return
    end
    local buf = vim.api.nvim_get_current_buf()
    if not vim.bo[buf].modifiable then
        err(action .. " aborted: Buffer is not modifiable.")
        return
    end

    local data = get_buffer_bytes(buf)
    if data == "" then
        err(action .. " aborted: Buffer is empty.")
        return
    end

    local password = ask_password("Enter decryption password: ")
    if not password then
        err(action .. " aborted: No password provided.")
        return
    end

    local result = run_ccrypt({ mode }, password, data)
    if result.code ~= 0 then
        err(action .. " failed: " .. ccrypt_error(result))
        return
    end

    set_buffer_bytes(buf, result.stdout or "", false, false)
    notify(success_msg)
end

-- Decrypt the content of the current buffer in place.
M.decrypt_buffer = function()
    decrypt_buffer_with_mode("-d", "Decryption", "Buffer decrypted.")
end

-- Decrypt buffer content encrypted with the old Unix crypt(1) tool in place
-- (`ccrypt --unixcrypt`). That format has no key check, so a wrong password
-- yields garbage instead of an error; the user can restore it with `u`.
M.unixcrypt_buffer = function()
    decrypt_buffer_with_mode(
        "-u",
        "Unix crypt decryption",
        "Buffer decrypted (unix crypt). The password cannot be verified: if the text is garbled, undo with u."
    )
end

-- Change the key of the encrypted content of the current buffer in place.
M.keychange_buffer = function()
    if not check_requirements() then
        return
    end
    local buf = vim.api.nvim_get_current_buf()
    if not vim.bo[buf].modifiable then
        err("Key change aborted: Buffer is not modifiable.")
        return
    end

    local data = get_buffer_bytes(buf)
    if data == "" then
        err("Key change aborted: Buffer is empty.")
        return
    end

    local current_password, new_password = ask_keychange_passwords()
    if not current_password then
        return
    end

    local result = run_ccrypt({ "-x" }, current_password, data, new_password)
    if result.code ~= 0 or not result.stdout or result.stdout == "" then
        err("Key change failed: " .. ccrypt_error(result))
        return
    end

    set_buffer_bytes(buf, result.stdout, true, false)
    notify("Key changed. Write the buffer to save the re-encrypted content.")
end

-- Open `path` in the current window and wipe the previous buffer, so that no
-- stale copy (e.g. the plaintext after encrypting) stays in memory.
local function replace_buffer(old_buf, path, binary)
    vim.cmd("edit " .. (binary and "++bin " or "") .. vim.fn.fnameescape(path))
    if vim.api.nvim_buf_is_valid(old_buf) and old_buf ~= vim.api.nvim_get_current_buf() then
        pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
    end
end

local function confirm_overwrite(path)
    if vim.uv.fs_stat(path) == nil then
        return true
    end
    return vim.fn.confirm("File '" .. path .. "' already exists. Overwrite?", "&Yes\n&No", 2) == 1
end

-- Encrypt the file of the current buffer to `<file>.cpt` and open it.
M.encrypt_file = function()
    if not check_requirements() then
        return
    end
    local buf = vim.api.nvim_get_current_buf()
    if vim.bo[buf].buftype ~= "" then
        err("Encryption aborted: Buffer is not a regular file.")
        return
    end

    local original_path = vim.api.nvim_buf_get_name(buf)
    if original_path == "" then
        err("Encryption aborted: Buffer has no name.")
        return
    end
    if original_path:match("%.cpt$") then
        err("Encryption aborted: File already has a .cpt extension.")
        return
    end

    local password = ask_new_password("encryption password", "Encryption")
    if not password then
        return
    end

    -- Make sure the file on disk matches the buffer.
    vim.cmd("silent update")

    local stat = vim.uv.fs_stat(original_path)
    if not stat or stat.type ~= "file" then
        err("Encryption aborted: Cannot read file '" .. original_path .. "'.")
        return
    end
    if stat.size == 0 then
        err("Encryption aborted: File is empty.")
        return
    end

    local encrypted_path = original_path .. ".cpt"
    if not confirm_overwrite(encrypted_path) then
        notify("Encryption cancelled by user.")
        return
    end

    -- ccrypt overwrites the file in place and renames it to <file>.cpt,
    -- so no unencrypted copy is left behind. -f: we already confirmed.
    local result = run_ccrypt({ "-e", "-f", "--", original_path }, password)
    if result.code ~= 0 or vim.uv.fs_stat(encrypted_path) == nil then
        err("Encryption failed: " .. ccrypt_error(result))
        return
    end

    replace_buffer(buf, encrypted_path, true)
    notify("Encrypted successfully to: " .. encrypted_path)
end

-- Decrypt the current `.cpt` file on disk and open the decrypted file.
M.decrypt_file = function()
    if not check_requirements() then
        return
    end
    local buf = vim.api.nvim_get_current_buf()
    local encrypted_path = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].buftype ~= "" or not encrypted_path:match("%.cpt$") then
        err("Decryption aborted: File is not a .cpt encrypted file.")
        return
    end
    if vim.bo[buf].modified then
        -- Writing a text-mode buffer of ciphertext could corrupt the file.
        err("Decryption aborted: Buffer has unsaved changes. Save it or reload it with :e! first.")
        return
    end
    if vim.uv.fs_stat(encrypted_path) == nil then
        err("Decryption aborted: File '" .. encrypted_path .. "' does not exist.")
        return
    end

    local decrypted_path = encrypted_path:gsub("%.cpt$", "")
    if not confirm_overwrite(decrypted_path) then
        notify("Decryption cancelled by user.")
        return
    end

    local password = ask_password("Enter decryption password: ")
    if not password then
        err("Decryption aborted: No password provided.")
        return
    end

    -- ccrypt decrypts in place and removes the .cpt extension.
    local result = run_ccrypt({ "-d", "-f", "--", encrypted_path }, password)
    if result.code ~= 0 or vim.uv.fs_stat(decrypted_path) == nil then
        err("Decryption failed: " .. ccrypt_error(result))
        return
    end

    replace_buffer(buf, decrypted_path, false)
    notify("Decrypted successfully: " .. decrypted_path)
end

-- Change the key of the current `.cpt` file on disk and reload it.
M.keychange_file = function()
    if not check_requirements() then
        return
    end
    local buf = vim.api.nvim_get_current_buf()
    local encrypted_path = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].buftype ~= "" or not encrypted_path:match("%.cpt$") then
        err("Key change aborted: File is not a .cpt encrypted file.")
        return
    end
    if vim.bo[buf].modified then
        -- The file on disk is re-encrypted; unsaved changes would be lost.
        err("Key change aborted: Buffer has unsaved changes. Save it or reload it with :e! first.")
        return
    end
    if vim.uv.fs_stat(encrypted_path) == nil then
        err("Key change aborted: File '" .. encrypted_path .. "' does not exist.")
        return
    end

    local current_password, new_password = ask_keychange_passwords()
    if not current_password then
        return
    end

    -- ccrypt re-encrypts in place; on a wrong key the file stays unchanged.
    local result = run_ccrypt({ "-x", "--", encrypted_path }, current_password, nil, new_password)
    if result.code ~= 0 then
        err("Key change failed: " .. ccrypt_error(result))
        return
    end

    -- Reload the re-encrypted file in binary mode.
    replace_buffer(buf, encrypted_path, true)
    notify("Key changed successfully: " .. encrypted_path)
end

-- Setup function to define the user commands.
M.setup = function(_)
    local cmd = vim.api.nvim_create_user_command
    cmd("Encrypt", M.encrypt_buffer, { desc = "Encrypt the buffer content with ccrypt" })
    cmd("Decrypt", M.decrypt_buffer, { desc = "Decrypt the buffer content with ccrypt" })
    cmd("EncryptFile", M.encrypt_file, { desc = "Encrypt the current file to <file>.cpt with ccrypt" })
    cmd("DecryptFile", M.decrypt_file, { desc = "Decrypt the current .cpt file with ccrypt" })
    cmd("Keychange", M.keychange_buffer, { desc = "Change the key of the encrypted buffer content with ccrypt" })
    cmd("KeychangeFile", M.keychange_file, { desc = "Change the key of the current .cpt file with ccrypt" })
    cmd("Unixcrypt", M.unixcrypt_buffer, { desc = "Decrypt old Unix crypt(1) buffer content with ccrypt" })
end

return M
