-- Minimal init for tests: put the repo on runtimepath.
local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)
