-- 安装脚本调用的无界面步骤：
--   nvim --headless --cmd 'let g:nvim_env_provision = 1' -c 'lua require("core.provision").run("sync,parsers,tools")'
-- 步骤：
--   sync    已装插件切换到总锁文件的版本（启动时 vim.pack.add 已经装好缺少的插件）
--   extras  列出当前层和语言选择不用的插件（每行 "EXTRA 名字"）和 mason 工具（每行 "MASON 名字"）
--   prune   删除上面这些
--   parsers 编译缺少的 treesitter 解析器（需要 tree-sitter CLI 和 C 编译器）
--   tools   用 mason 安装缺少的语言服务 / 格式化 / 调试工具（第 2 层起）
--   status  只检查，不修改：插件、解析器、mason 工具是否齐全
-- 每行输出 "OK ..." / "WARN ..." / "FAIL ..."；有 FAIL 时退出码为 1。
local env = require('core.env')
local pack = require('core.pack')

local M = {}

local failed = false
local function out(kind, msg)
  if kind == 'FAIL' then
    failed = true
  end
  io.stdout:write('\n' .. kind .. ' ' .. msg .. '\n')
  io.stdout:flush()
end

local steps = {}

--- 当前层的插件里没装上的（网络问题导致 clone 失败等）
local function missing_plugins()
  local have = {}
  for _, p in ipairs(vim.pack.get(nil, { info = false })) do
    if vim.uv.fs_stat(p.path) then
      have[p.spec.name] = true
    end
  end
  return vim.tbl_filter(function(n)
    return not have[n]
  end, pack.names)
end

local function missing_parsers()
  local have = {}
  for _, p in ipairs(require('nvim-treesitter').get_installed()) do
    have[p] = true
  end
  return vim.tbl_filter(function(p)
    return not have[p]
  end, require('plugins.treesitter').parsers)
end

--- 缺少、且 nvim 也没有自带的解析器（这些语言没有 treesitter 高亮）
local function unavailable(list)
  return vim.tbl_filter(function(p)
    return #vim.api.nvim_get_runtime_file('parser/' .. p .. '.so', false) == 0
  end, list)
end

function steps.sync()
  local lost = missing_plugins()
  if #lost > 0 then
    return out('FAIL', '插件没有装上：' .. table.concat(lost, ', ') .. '（检查网络后重新运行）')
  end
  local stale = pack.sync(true)
  out('OK', #stale == 0 and '插件版本与锁文件一致' or ('已同步插件：' .. table.concat(stale, ', ')))
  local left = pack.stale()
  if #left > 0 then
    out('FAIL', '插件同步失败：' .. table.concat(left, ', '))
  end
end

--- mason 里装着、但语言选择不再需要的工具（第 1 层整个 mason 目录由安装脚本删除）
local function mason_extras()
  if not env.has(2) then
    return {}
  end
  return require('plugins.mason').extras()
end

function steps.extras()
  for _, name in ipairs(pack.extras()) do
    io.stdout:write('\nEXTRA ' .. name .. '\n')
  end
  for _, name in ipairs(mason_extras()) do
    io.stdout:write('\nMASON ' .. name .. '\n')
  end
end

function steps.prune()
  local extras = pack.extras()
  if #extras > 0 then
    vim.pack.del(extras, { force = true })
    out('OK', '已删除插件：' .. table.concat(extras, ', '))
  end
  local mx = mason_extras()
  if #mx > 0 then
    local result
    require('plugins.mason').remove(mx, function(failed_pkgs)
      result = failed_pkgs
    end)
    if not vim.wait(5 * 60 * 1000, function()
      return result ~= nil
    end, 200) then
      return out('FAIL', '删除 mason 工具超时')
    end
    if #result > 0 then
      out('FAIL', '删除 mason 工具失败：' .. table.concat(result, ', '))
    else
      out('OK', '已删除 mason 工具：' .. table.concat(mx, ', '))
    end
  end
end

function steps.parsers()
  local tsmod = require('plugins.treesitter')
  local ts = require('nvim-treesitter')
  local missing = missing_parsers
  local todo = missing()
  if #todo == 0 then
    return out('OK', 'treesitter 解析器已齐全')
  end
  if not tsmod.can_build() then
    local none = unavailable(todo)
    if #none == 0 then
      return out('OK', 'treesitter：使用 nvim 自带的解析器')
    end
    return out(
      'WARN',
      '缺少 tree-sitter CLI 或 C 编译器，这些语言没有 treesitter 解析器：' .. table.concat(none, ', ')
    )
  end
  ts.install(todo):wait(15 * 60 * 1000)
  local left = missing()
  if #left > 0 then
    out('FAIL', 'treesitter 解析器编译失败：' .. table.concat(left, ', '))
  else
    out('OK', '已编译 treesitter 解析器：' .. table.concat(todo, ', '))
  end
end

function steps.tools()
  if not env.has(2) then
    return
  end
  local mason = require('plugins.mason')
  local result
  mason.ensure(function(failed_pkgs)
    result = failed_pkgs
  end)
  local ok = vim.wait(30 * 60 * 1000, function()
    return result ~= nil
  end, 200)
  if not ok then
    return out('FAIL', 'mason 安装超时')
  end
  if #result > 0 then
    out('FAIL', 'mason 安装失败：' .. table.concat(result, ', '))
  else
    out('OK', '语言服务 / 格式化 / 调试工具已齐全')
  end
end

function steps.status()
  local lost = missing_plugins()
  if #lost > 0 then
    out('FAIL', '插件没有装上：' .. table.concat(lost, ', '))
  else
    out('OK', ('插件：%d 个'):format(#pack.names))
  end
  local stale = pack.stale()
  if #stale > 0 then
    out('WARN', '插件版本和仓库锁文件不同（运行 :EnvSync）：' .. table.concat(stale, ', '))
  end
  local extras = pack.extras()
  if #extras > 0 then
    out('WARN', '当前层不用的插件（:EnvSync 可删除）：' .. table.concat(extras, ', '))
  end
  local mx = mason_extras()
  if #mx > 0 then
    out('WARN', '没选的语言的 mason 工具（重新运行 install.sh 可删除）：' .. table.concat(mx, ', '))
  end
  local mp = unavailable(missing_parsers())
  if #mp > 0 then
    out('WARN', '缺少 treesitter 解析器：' .. table.concat(mp, ', '))
  else
    out('OK', 'treesitter 解析器齐全')
  end
  if env.has(2) then
    local miss = vim.tbl_map(function(t)
      return t.pkg
    end, require('plugins.mason').missing())
    if #miss > 0 then
      out('WARN', '缺少工具（运行 :EnvTools）：' .. table.concat(miss, ', '))
    else
      out('OK', '语言服务 / 格式化 / 调试工具齐全')
    end
  end
end

function M.run(list)
  -- mason / nvim-treesitter 的提示走 vim.notify，无界面时打到标准输出
  vim.notify = function(msg, level)
    if level and level >= vim.log.levels.WARN then
      out('WARN', tostring(msg):gsub('\n', ' '))
    end
  end
  for name in tostring(list):gmatch('[^,%s]+') do
    local step = steps[name]
    if not step then
      out('FAIL', '未知步骤：' .. name)
    else
      local ok, err = pcall(step)
      if not ok then
        out('FAIL', name .. '：' .. tostring(err))
      end
    end
  end
  vim.cmd(failed and 'cquit 1' or 'qall!')
end

return M
