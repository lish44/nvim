-- i/k 全局语义对调：i 向上，k 插入 / inner。详见 DESIGN.md 第 3 节。
local map = vim.keymap.set
local opts = { silent = true }
local nowait = { silent = true, nowait = true }

-- 普通模式
map('n', 'i', 'k', opts)
map('n', 'k', 'i', opts)
map('n', 'I', '4k', opts)
map('n', 'K', 'I', opts)
map('n', 'J', '4j', opts)
map({ 'n', 'x' }, 'H', '^', opts)
map({ 'n', 'x' }, 'L', '$', opts)
map('n', 'gk', 'gi', { silent = true, desc = '回到上次插入处插入' })
map('n', '<C-w>i', '<C-w>k', { silent = true, desc = '上方窗口' })
map('n', '<C-w>I', '<C-w>K', { silent = true, desc = '窗口移到最上' })

-- 可视模式
map('x', 'i', 'k', nowait)
map('x', 'k', 'i', opts) -- inner 前缀：vkw、vk(
map('x', 'I', '4k', nowait)
map('x', 'K', 'I', nowait) -- 块插入
map('x', 'J', '4j', nowait)

-- 操作符等待模式
map('o', 'i', 'k', nowait) -- di：删除当前行和上一行
map('o', 'k', 'i', opts) -- inner 前缀：dkw、ck(、yk"

--- 把以映射实现的 inner 文本对象（i?，如 treesitter 的 in）复制为 k?，并删除原来的 i?。
--- 内置文本对象（iw、i( 等）由上面的 k -> i 处理，不需要这一步。
local function relocate_inner_textobjects()
  for _, mode in ipairs({ 'x', 'o' }) do
    for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
      local rest = m.lhs:match('^i(.+)$')
      if rest then
        map(mode, 'k' .. rest, m.callback or m.rhs or '', {
          expr = m.expr == 1,
          remap = m.noremap ~= 1,
          silent = m.silent == 1,
          nowait = m.nowait == 1,
          desc = m.desc,
        })
        pcall(vim.keymap.del, mode, m.lhs)
      end
    end
  end
end

vim.api.nvim_create_autocmd('VimEnter', {
  group = vim.api.nvim_create_augroup('nvim_env_swap', { clear = true }),
  once = true,
  callback = relocate_inner_textobjects,
})
