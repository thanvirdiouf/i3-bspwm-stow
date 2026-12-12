-- Avoid duplicate presses from release events on older Kitty/Alacritty.
vim.api.nvim_create_autocmd({ "UIEnter", "VimResume" }, {
  group = vim.api.nvim_create_augroup("terminal_keyboard_workaround", { clear = true }),
  callback = vim.schedule_wrap(function() vim.api.nvim_ui_send("\27[=2;3u") end),
})
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = "https://github.com/folke/lazy.nvim.git"
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({ { "Failed to clone lazy.nvim:\n", "ErrorMsg" }, { out, "WarningMsg" }, { "\nPress any key to exit..." } }, true, {})
    vim.fn.getchar()
    os.exit(1)
  end
end
vim.opt.rtp:prepend(lazypath)
vim.g.lazyvim_rocks_enabled = false
vim.g.python3_host_prog = vim.fn.expand("~/.local/share/nvim/venv/bin/python")
local spec = {
  { "LazyVim/LazyVim", import = "lazyvim.plugins" },
  { "folke/snacks.nvim", opts = { picker = { sources = { files = { cmd = "fdfind" }, explorer = { cmd = "fdfind" } } } } },
  { "nvim-treesitter/nvim-treesitter", opts = function(_, opts)
    opts.ensure_installed = opts.ensure_installed or {}
    vim.list_extend(opts.ensure_installed, { "vimdoc", "vim", "lua" })
  end },
}
if #vim.fn.globpath(vim.fn.stdpath("config"), "lua/plugins/**/*.lua") > 0 then
  table.insert(spec, { import = "plugins" })
end
require("lazy").setup({
  spec = spec,
  defaults = { lazy = false, version = false },
  install = { colorscheme = { "tokyonight", "habamax" } },
  checker = { enabled = true, notify = false },
  performance = { rtp = { disabled_plugins = { "gzip", "tarPlugin", "tohtml", "tutor", "zipPlugin" } } },
})
