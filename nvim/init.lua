-- nvim-env 入口。由本机引导文件（~/.config/nvim/init.lua）设置 vim.g.nvim_env 后调用。
if vim.fn.has('nvim-0.12') == 0 then
  vim.api.nvim_echo({ { 'nvim-env 需要 Neovim 0.12 或更高版本', 'ErrorMsg' } }, true, {})
  return
end

vim.loader.enable()

-- 把仓库里的 nvim/ 目录加入 runtimepath（lua/、ftplugin/、after/ 等）
local config_root = vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, 'S').source:sub(2)))
vim.opt.rtp:prepend(config_root)
vim.opt.rtp:append(config_root .. '/after')
require('core.env').init(config_root)

vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

require('core.options')
require('core.pack').setup()
require('core.keymaps')
require('core.swap')
require('core.autocmds')
require('core.commands')
