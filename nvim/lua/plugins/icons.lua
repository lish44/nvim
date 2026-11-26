-- mini.nvim（图标、标签栏、状态栏、自动括号都来自它）。
-- 图标关闭时（引导文件 icons = false）切换成 ASCII，不依赖 Nerd Font。
local env = require('core.env')

return {
  tier = 1,
  specs = { { src = 'https://github.com/nvim-mini/mini.nvim', version = 'stable' } },
  setup = function()
    require('mini.icons').setup({ style = env.icons and 'glyph' or 'ascii' })
    MiniIcons.mock_nvim_web_devicons()
  end,
}
