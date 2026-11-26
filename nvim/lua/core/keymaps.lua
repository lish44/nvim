-- 通用键位（不依赖插件）。i/k 对调见 core/swap.lua，插件键位在各插件模块里。
local env = require('core.env')
local f = require('core.features')
local map = vim.keymap.set
local function o(desc)
  return { silent = true, desc = desc }
end

-- 保存 / 关闭 / 宏
map({ 'n', 'i', 'x' }, '<C-s>', '<Cmd>write<CR>', o('保存'))
map('n', '<F1>', '<Nop>')
map('n', 'q', f.smart_close, o('关闭 buffer（只剩一个时退出）'))
map('n', 'Q', '<Cmd>quit!<CR>', o('强制退出'))
map('n', '<leader>q', 'q', o('录制宏'))
map('n', 'cb', f.buf_delete, o('关闭 buffer'))
map('n', '<leader>x', f.buf_delete, o('关闭 buffer'))

-- 编辑
map('n', 'cc', 'ciw', o('修改单词'))
map('n', 'cd', '$F(lci)', o('修改括号里的参数'))
map('n', '+', '<C-a>', o('数字加'))
map('n', '-', '<C-x>', o('数字减'))
map('n', 'zf', '%', o('跳到匹配括号'))
map('n', 'rr', 'ciw<C-r>0<Esc>', o('用寄存器 0 替换单词'))
map('n', 'R', 'ciw<Esc>"+p', o('用系统剪贴板替换单词'))
map('n', 'tt', f.toggle_word, o('切换反义词'))
map('n', 'W', f.next_alnum_word, o('下一个字母数字单词'))

-- 系统剪贴板（默认隔离）
map('n', '<leader>p', '"+p', o('粘贴系统剪贴板'))
map('x', 'Y', '"+y', o('复制到系统剪贴板'))
map('x', 'p', '"_dP', o('粘贴（不覆盖寄存器）'))

-- buffer / 窗口
map('n', '<Tab>', '<Cmd>bnext<CR>', o('下一个 buffer'))
map('n', '<S-Tab>', '<Cmd>bprevious<CR>', o('上一个 buffer'))
map('n', '<leader>h', '<C-w>h', o('左侧窗口'))
map('n', '<leader>j', '<C-w>j', o('下方窗口'))
map('n', '<leader>i', '<C-w>k', o('上方窗口'))
map('n', '<leader>l', '<C-w>l', o('右侧窗口'))
map('n', '<M-Down>', '<Cmd>resize -2<CR>', o('窗口变矮'))
map('n', '<M-Up>', '<Cmd>resize +2<CR>', o('窗口变高'))
map('n', '<M-Left>', '<Cmd>vertical resize +2<CR>', o('窗口变宽'))
map('n', '<M-Right>', '<Cmd>vertical resize -2<CR>', o('窗口变窄'))

-- 可视模式移动选中行（<C-i> 在终端无法与 Tab 区分时等同于 Tab）
map('x', '<C-j>', ":move '>+1<CR>gv", o('选中行下移'))
map('x', '<C-i>', ":move '<-2<CR>gv", o('选中行上移'))

-- 搜索高亮
map('n', '<Esc>', '<Cmd>nohlsearch<CR><Esc>', o('清除搜索高亮'))

-- 插入模式：jj 退出，emacs 式移动
map('i', 'jj', '<Esc>', o('退出插入'))
map('i', '<C-d>', '<Del>', o('删除'))
map('i', '<C-f>', '<Right>', o('右移'))
map('i', '<C-b>', '<Left>', o('左移'))
map('i', '<C-e>', '<End>', o('行尾'))

-- 原生补全菜单（第 2 层由 blink.cmp 接管）
if not env.has(2) then
  local function pum(key, fallback)
    return function()
      return vim.fn.pumvisible() == 1 and key or fallback
    end
  end
  map('i', '<Tab>', pum('<C-n>', '<Tab>'), { expr = true })
  map('i', '<Down>', pum('<C-n>', '<Down>'), { expr = true })
  map('i', '<Up>', pum('<C-p>', '<Up>'), { expr = true })
end

-- 回车扩选：普通文件中 <CR> 扩大选区（an），<BS> 缩小（kn，即对调后的 in）
-- 无 treesitter 解析器时内置实现会退回 LSP selectionRange；同级节点用 ]n [n
local function normal_file()
  return vim.bo.buftype == ''
end
map('n', '<CR>', function()
  return normal_file() and 'van' or '<CR>'
end, { expr = true, remap = true, desc = '扩大选区' })
map('x', '<CR>', function()
  return normal_file() and 'an' or '<CR>'
end, { expr = true, remap = true, desc = '扩大选区' })
map('x', '<BS>', function()
  return normal_file() and 'kn' or '<BS>'
end, { expr = true, remap = true, desc = '缩小选区' })

-- 撤销树（内置）
map('n', '<leader>u', function()
  vim.cmd.packadd('nvim.undotree')
  require('undotree').open()
end, o('撤销树'))
