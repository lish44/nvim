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
  if env.has(2) then
    local on, off = {}, {}
    for _, l in ipairs(env.all_langs) do
      table.insert(env.lang(l) and on or off, env.lang_label[l])
    end
    lines[#lines + 1] = '  语言：' .. (#on > 0 and table.concat(on, '、') or '无')
    if #off > 0 then
      lines[#lines + 1] = '  未选：' .. table.concat(off, '、') .. '（install.sh --langs 修改）'
    end
  end
  vim.notify(table.concat(lines, '\n'), vim.log.levels.INFO)
end, { desc = '显示 nvim-env 信息' })

vim.api.nvim_create_user_command('EnvUpdate', function()
  vim.pack.update()
end, { desc = '更新插件（确认后写回仓库总锁文件）' })

vim.api.nvim_create_user_command('EnvSync', function(opts)
  local pack = require('core.pack')
  local stale = pack.sync(opts.bang)
  if #stale == 0 then
    vim.notify('插件已经是仓库锁文件里的版本', vim.log.levels.INFO)
  end
  local extras = pack.extras()
  if #extras > 0 then
    vim.ui.select({ '删除', '保留' }, {
      prompt = '当前层不用的插件：' .. table.concat(extras, ', '),
    }, function(choice)
      if choice == '删除' then
        vim.pack.del(extras)
      end
    end)
  end
end, { bang = true, desc = '按仓库锁文件同步插件版本（git pull 之后用；! 不弹确认）' })
