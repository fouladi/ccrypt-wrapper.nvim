-- Test runner. Run from the repository root:
--   nvim --headless -u NONE -l tests/run.lua                         (all tests)
--   nvim --headless -u NONE -l tests/run.lua tests/buffer_test.lua   (one file)
-- Requires `ccrypt` in PATH.

local repo_root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(repo_root)
package.path = repo_root .. "/tests/?.lua;" .. package.path

local helpers = require("helpers")
helpers.install_test_doubles()
require("ccrypt-wrapper").setup({})

local test_files = arg and #arg > 0 and arg or vim.fn.glob(repo_root .. "/tests/*_test.lua", false, true)
table.sort(test_files)
for _, test_file in ipairs(test_files) do
    print("# " .. vim.fn.fnamemodify(test_file, ":t"))
    dofile(test_file)
end

os.exit(helpers.finish() == 0 and 0 or 1)
