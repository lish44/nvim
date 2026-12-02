-- 插件加载器：按层收集插件模块，维护本机锁文件与仓库总锁文件，然后用 vim.pack 安装和加载。
--
-- 插件模块（lua/plugins/<name>.lua）格式：
--   return {
--     tier = 1,                      -- 从第几层开始启用
--     lang = 'cs',                   -- 可选：只在选了这种语言时启用
--     specs = { 'https://github.com/owner/repo', { src = ..., version = ..., lang = 'go' } },
--                                    -- spec 里的 lang：只在选了这种语言时安装
--     on_change = function(ev) end,  -- 可选：PackChanged 时调用（install / update）
--     setup = function() end,        -- 可选：插件加入 runtimepath 后调用
--   }
local env = require('core.env')

local M = {}

-- 加载顺序即列表顺序
M.modules = {
  'colorscheme',
  'icons',
  'snacks',
  'ui',
  'editor',
  'treesitter',
  'whichkey',
  -- 第 2 层
  'mason',
  'completion',
  'lsp',
  'format',
  'outline',
  'git',
  'dap',
  'runner',
  -- 第 3 层
  'pi',
  'lazygit',
  'markdown',
  'unity',
}

--- 模块里当前语言选择下要用的 spec（去掉 lang 字段再交给 vim.pack）
local function active_specs(mod)
  local out = {}
  for _, spec in ipairs(env.filter(mod.specs or {})) do
    if type(spec) == 'table' and spec.lang then
      spec = vim.deepcopy(spec)
      spec.lang = nil
    end
    out[#out + 1] = spec
  end
  return out
end

local function spec_name(spec)
  local src = type(spec) == 'table' and spec.src or spec
  return (type(spec) == 'table' and spec.name) or src:gsub('%.git$', ''):match('[^/]+$')
end

local function read_json(path)
  local f = io.open(path, 'r')
  if not f then
    return nil
  end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(vim.json.decode, text)
  if ok and type(data) == 'table' and type(data.plugins) == 'table' then
    return data
  end
  return nil
end

local function write_json(path, data)
  local f = assert(io.open(path, 'w'))
  f:write(vim.json.encode(data, { indent = '  ', sort_keys = true }) .. '\n')
  f:close()
end

M.master_lock = function()
  return env.config_root .. '/pack-lock.json'
end
M.local_lock = function()
  return vim.fs.joinpath(vim.fn.stdpath('config'), 'nvim-pack-lock.json')
end

--- 用总锁文件里当前层插件的版本覆盖本机锁文件（总锁文件为准：git pull 之后本机锁文件跟着变）。
--- 已装插件的实际版本不在这里改，由 :EnvSync 切换。必须在第一次调用 vim.pack 之前执行。
local function seed_local_lock(names)
  local master = read_json(M.master_lock())
  if not master then
    return
  end
  local lock = read_json(M.local_lock()) or { plugins = {} }
  local changed = false
  for _, name in ipairs(names) do
    if master.plugins[name] ~= nil and not vim.deep_equal(lock.plugins[name], master.plugins[name]) then
      lock.plugins[name] = master.plugins[name]
      changed = true
    end
  end
  if changed then
    vim.fn.mkdir(vim.fn.stdpath('config'), 'p')
    write_json(M.local_lock(), lock)
  end
end

--- 把本机锁文件里的插件版本合并回总锁文件（只更新本机有的项，其他层的条目保持不变）。
function M.merge_back()
  local lock = read_json(M.local_lock())
  if not lock then
    return
  end
  local master = read_json(M.master_lock()) or { plugins = {} }
  local changed = false
  for name, data in pairs(lock.plugins) do
    if not vim.deep_equal(master.plugins[name], data) then
      master.plugins[name] = data
      changed = true
    end
  end
  if changed then
    write_json(M.master_lock(), master)
  end
end

-- vim.pack 在 PackChanged 之后才写本机锁文件，所以延迟合并；退出前如果还没合并就立即合并
local merge_timer, merge_pending
local function do_merge()
  merge_pending = false
  M.merge_back()
end
local function schedule_merge_back()
  merge_pending = true
  merge_timer = merge_timer or vim.uv.new_timer()
  merge_timer:stop()
  merge_timer:start(500, 0, vim.schedule_wrap(do_merge))
end
vim.api.nvim_create_autocmd('VimLeavePre', {
  callback = function()
    if merge_pending then
      do_merge()
    end
  end,
})

M.names = {} -- 当前层的插件名

--- 已装插件里实际版本和总锁文件不同的（git pull 之后需要同步的）
function M.stale()
  local master = read_json(M.master_lock()) or { plugins = {} }
  local out = {}
  for _, p in ipairs(vim.pack.get(M.names, { info = false })) do
    local want = master.plugins[p.spec.name]
    -- vim.pack.get 的 rev 来自锁文件，实际版本要问 git
    local head = vim.system({ 'git', '-C', p.path, 'rev-parse', 'HEAD' }, { text = true }):wait()
    if want and want.rev and vim.trim(head.stdout or '') ~= want.rev then
      out[#out + 1] = p.spec.name
    end
  end
  return out
end

--- 磁盘上有、但当前层不用的插件（降级或从模块里删掉之后留下的）
function M.extras()
  local mine = {}
  for _, n in ipairs(M.names) do
    mine[n] = true
  end
  local out = {}
  for _, p in ipairs(vim.pack.get(nil, { info = false })) do
    if not mine[p.spec.name] then
      out[#out + 1] = p.spec.name
    end
  end
  return out
end

--- 把已装插件切换到总锁文件的版本。force = true 时不弹确认（安装脚本用）
function M.sync(force)
  local stale = M.stale()
  if #stale > 0 then
    vim.pack.update(stale, { target = 'lockfile', force = force })
  end
  return stale
end

function M.setup()
  local enabled, specs, names = {}, {}, M.names
  for _, modname in ipairs(M.modules) do
    local ok, mod = pcall(require, 'plugins.' .. modname)
    if not ok then
      vim.notify('nvim-env: 加载 plugins.' .. modname .. ' 失败\n' .. mod, vim.log.levels.ERROR)
    elseif env.has(mod.tier or 1) and (mod.lang == nil or env.lang(mod.lang)) then
      enabled[#enabled + 1] = mod
      mod.active_specs = active_specs(mod)
      for _, spec in ipairs(mod.active_specs) do
        specs[#specs + 1] = spec
        names[#names + 1] = spec_name(spec)
      end
    end
  end

  vim.api.nvim_create_autocmd('PackChanged', {
    group = vim.api.nvim_create_augroup('nvim_env_pack', { clear = true }),
    callback = function(ev)
      for _, mod in ipairs(enabled) do
        if mod.on_change then
          for _, spec in ipairs(mod.active_specs) do
            if spec_name(spec) == ev.data.spec.name then
              pcall(mod.on_change, ev)
            end
          end
        end
      end
      if ev.data.kind ~= 'delete' then
        schedule_merge_back()
      end
    end,
  })

  seed_local_lock(names)
  vim.pack.add(specs, { confirm = false })

  for _, mod in ipairs(enabled) do
    if mod.setup then
      local ok, err = pcall(mod.setup)
      if not ok then
        vim.notify('nvim-env: 插件配置出错\n' .. err, vim.log.levels.ERROR)
      end
    end
  end
end

return M
