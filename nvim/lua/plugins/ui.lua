-- 标签栏和状态栏（mini.tabline / mini.statusline）
local env = require('core.env')

return {
  tier = 1,
  specs = {}, -- 来自 mini.nvim（plugins/icons.lua）
  setup = function()
    require('mini.tabline').setup({ show_icons = env.icons })
    require('mini.statusline').setup({ use_icons = env.icons })
  end,
}
