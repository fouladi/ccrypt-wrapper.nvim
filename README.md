# ccrypt-wrapper.nvim

A Neovim plugin to encrypt and decrypt buffers with `ccrypt`.

![alt text](doc/images/ccrypt-wrapper.gif)

*ccrypt* is like *AES* and is based on the *Rijndael* cypher, and uses a
256-bit block size:

* Project page: [ccrypt](https://ccrypt.sourceforge.net)

# Prerequisites

* Neovim 0.10 or newer.
* *ccrypt* must be installed and in your path.

The password is passed to `ccrypt` through an environment variable
(`ccrypt -E`), so it never appears on a command line or in a temporary file.

# Installation

Install the plugin with your package manager:

[lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
    "fouladi/ccrypt-wrapper.nvim",
    config = function()
        require("ccrypt-wrapper").setup({})
    end,
}
```

Optionally, load the plugin only when one of its commands is first used.
`opts = {}` calls `setup({})` automatically. Keep the `cmd` list in sync
with the plugin's commands:

```lua
{
    "fouladi/ccrypt-wrapper.nvim",
    cmd = { "Encrypt", "Decrypt", "EncryptFile", "DecryptFile", "Keychange", "KeychangeFile", "Unixcrypt" },
    opts = {},
}
```

# Usage

After setup, the following commands will be automatically applied.

### Commands:

The commands `:Encrypt` and `:Decrypt` are defined to call `ccrypt` for
encrypting and decrypting the buffer.

The commands `:EncryptFile` and `:DecryptFile` call `ccrypt` to encrypt
and decrypting whole file.

The commands `:Keychange` and `:KeychangeFile` call `ccrypt --keychange`
to change the password of encrypted buffer content or of a whole `.cpt`
file, without the plaintext appearing in the buffer.

The command `:Unixcrypt` calls `ccrypt --unixcrypt` to decrypt buffer
content that was encrypted with the old Unix `crypt(1)` tool.

#### Encrypt

Encrypts the buffer content in place using `ccrypt` with a password
(asked twice). The buffer is switched to `binary` mode so that `:w` writes
the exact ciphertext; the result can also be decrypted with
`ccrypt -d` on the command line. The undo history is cleared so the
plaintext cannot be restored with `u`.

#### Decrypt

Decrypts the buffer content in place using `ccrypt` with a password.
This also works for a `.cpt` file opened normally with `:e`.

#### EncryptFile

Encrypts the currently open buffer file using `ccrypt`.

1. Checks that the buffer is a named, non-`.cpt` file.
2. Prompts the user to enter and confirm an encryption password.
3. Writes the buffer to disk if it has unsaved changes.
4. Checks that the file is not empty.
5. Prompts for confirmation if the target file (`<file>.cpt`) already exists.
6. Uses `ccrypt` to encrypt the file in place, which renames it to
   `<file>.cpt` (no unencrypted copy is left behind).
7. Opens the encrypted file and wipes the plaintext buffer from memory.

#### DecryptFile

Decrypts the currently open `.cpt` file using `ccrypt`.

1. Validates that the current file has a `.cpt` extension and that the
   buffer has no unsaved changes (the file on disk is decrypted, not the
   buffer).
2. Prompts for confirmation if the decrypted file already exists.
3. Prompts the user to enter the decryption password.
4. Uses `ccrypt` to decrypt the file in place (removing `.cpt`).
5. Opens the decrypted file and wipes the encrypted buffer.

#### Keychange

Changes the password of the encrypted buffer content in place using
`ccrypt --keychange`.

1. Prompts for the current password, then for the new password (asked
   twice). The new password must differ from the current one.
2. Re-encrypts the buffer content with the new password. If the current
   password is wrong, the buffer stays unchanged.
3. Switches the buffer to `binary` mode. Write the buffer with `:w` to save
   the re-encrypted content.

Both passwords are passed to `ccrypt` through environment variables
(`ccrypt -E` and `ccrypt -F`).

#### KeychangeFile

Changes the password of the currently open `.cpt` file on disk using
`ccrypt --keychange`.

1. Validates that the current file has a `.cpt` extension, exists, and
   that the buffer has no unsaved changes (the file on disk is
   re-encrypted, not the buffer).
2. Prompts for the current password, then for the new password (asked
   twice). The new password must differ from the current one.
3. Uses `ccrypt` to re-encrypt the file in place. If the current password
   is wrong, the file stays unchanged.
4. Reloads the re-encrypted file in `binary` mode.

#### Unixcrypt

Decrypts buffer content encrypted with the old Unix `crypt(1)` tool in
place using `ccrypt --unixcrypt`. The `crypt(1)` cipher is insecure and
broken; this command exists only to recover old files. `ccrypt` cannot
encrypt in this format, so there is no matching encrypt command.

1. Prompts the user to enter the decryption password.
2. Replaces the buffer content with the decrypted text.
3. Write the buffer with `:w` to save the plaintext.

The `crypt(1)` format cannot detect a wrong password. A wrong password
does not produce an error; the buffer then contains garbled text. The undo
history is kept, so `u` restores the encrypted content.

Open the encrypted file in binary mode (`:e ++bin <file>`) so that Neovim
does not change any bytes when reading it.

### ccrypt

If you have not installed `ccrypt`, you will receive this error message
when you call up the above functions:

```
ccrypt-wrapper: ccrypt is not installed.
```

# Tests

The tests cover all commands, need `ccrypt` in your path and run headless
from the repository root. They use no extra test framework; password
prompts and confirmations are replaced by test doubles.

```sh
# all tests
nvim --headless -u NONE -l tests/run.lua
# a single test file
nvim --headless -u NONE -l tests/run.lua tests/buffer_test.lua
```

| File                        | Covers                                |
| --------------------------- | ------------------------------------- |
| `tests/buffer_test.lua`     | `:Encrypt`, `:Decrypt`                |
| `tests/file_test.lua`       | `:EncryptFile`, `:DecryptFile`        |
| `tests/keychange_test.lua`  | `:Keychange`, `:KeychangeFile`        |
| `tests/unixcrypt_test.lua`  | `:Unixcrypt`                          |
| `tests/setup_test.lua`      | `setup()`, missing `ccrypt`           |
| `tests/helpers.lua`         | Shared test doubles and fixtures      |

# Formatting

Lua code is formatted with [StyLua](https://github.com/JohnnyMorganz/StyLua)
using the settings in `.stylua.toml`:

```sh
stylua lua tests          # format
stylua --check lua tests  # check only
```
