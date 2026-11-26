local o = vim.opt

-- 界面
o.number = true
o.relativenumber = true
o.signcolumn = 'yes'
o.cursorline = false
o.wrap = false
o.scrolloff = 2
o.showmode = false -- 模式显示在状态栏
o.showtabline = 2
o.laststatus = 3 -- 全局状态栏
o.cmdheight = 1
o.pumheight = 10
o.termguicolors = true
o.mouse = 'a'
o.splitbelow = true
o.splitright = true
o.shortmess:append('c')
o.fillchars = { eob = ' ' }

-- 编辑
o.tabstop = 4
o.softtabstop = 4
o.shiftwidth = 4
o.smartindent = true
o.fileformat = 'unix'
o.fileencodings = 'utf-8,gbk'
o.completeopt = { 'menuone', 'noselect' }

-- 搜索
o.ignorecase = true

-- 文件
o.autoread = true -- 外部修改（pi）后自动重新加载，见 core/autocmds.lua
o.backup = false
o.swapfile = false
o.undofile = true -- 持久撤销

-- 剪贴板保持隔离：用 x 模式 Y、<leader>p、R 与系统剪贴板交互
o.clipboard = ''

-- 响应
o.updatetime = 100
o.timeoutlen = 300
