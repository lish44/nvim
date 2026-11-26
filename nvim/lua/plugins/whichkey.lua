-- which-key：只在普通模式和可视模式的 <leader> 下提示。
-- 关闭操作符 / 文本对象提示：它们按原生 i/a 语义显示，与 i/k 对调不符。
local env = require('core.env')

return {
  tier = 1,
  specs = { { src = 'https://github.com/folke/which-key.nvim', version = vim.version.range('*') } },
  setup = function()
    local wk = require('which-key')
    wk.setup({
      triggers = {
        { '<auto>', mode = 'n' },
        { '<leader>', mode = 'x' },
      },
      plugins = {
        presets = { operators = false, motions = false, text_objects = false },
      },
      icons = { mappings = env.icons },
    })

    local groups = {
      { '<leader>f', group = '查找' },
      { '<leader>m', group = '标记' },
    }
    if env.has(2) then
      vim.list_extend(groups, {
        { '<leader>g', group = 'git' },
        { '<leader>c', group = '代码' },
        { '<leader>r', group = '运行' },
        { '<leader>t', group = '测试' },
        { '<leader>d', group = '调试' },
      })
    end
    if env.has(3) then
      groups[#groups + 1] = { '<leader>a', group = 'pi', mode = { 'n', 'x' } }
    end
    wk.add(groups)
  end,
}
