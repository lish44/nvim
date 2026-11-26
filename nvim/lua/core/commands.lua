-- nvim-env 管理命令
local env = require('core.env')

vim.api.nvim_create_user_command('EnvInfo', function()
  local lines = {
    'nvim-env',
    '  仓库：' .. env.config_root,
    '  层级：' .. env.tier,
    '  图标：' .. (env.icons and '开' or '关'),
    '  本机锁文件：' .. require('core.pack').local_lock(),
  }
  vim.notify(table.concat(lines, '\n'), vim.log.levels.INFO)
end, { desc = '显示 nvim-env 信息' })

vim.api.nvim_create_user_command('EnvUpdate', function()
  vim.pack.update()
end, { desc = '更新插件（确认后写回仓库总锁文件）' })
