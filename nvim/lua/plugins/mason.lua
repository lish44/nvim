-- mason：安装语言服务、格式化工具和调试器到 stdpath('data')/mason。
-- 已经在 PATH 里的工具直接用，不重复安装（比如用 go install 装过的 gopls）。
local env = require('core.env')

local M = {
  tier = 2,
  specs = { { src = 'https://github.com/mason-org/mason.nvim', version = vim.version.range('*') } },
}

local is_mac_arm = vim.uv.os_uname().sysname == 'Darwin' and vim.uv.os_uname().machine == 'arm64'

--- Linux 的 glibc 版本（如 '2.35'），其他系统返回 nil
local function glibc()
  if vim.uv.os_uname().sysname ~= 'Linux' then
    return nil
  end
  local r = vim.system({ 'getconf', 'GNU_LIBC_VERSION' }, { text = true }):wait()
  return r.code == 0 and r.stdout:match('glibc%s+([%d.]+)') or nil
end

--- netcoredbg 3.2 起的 Linux 版需要 glibc 2.38（Ubuntu 24.04 起）；更旧的系统固定用 3.1.3
local function netcoredbg_version()
  local g = glibc()
  if g and vim.version.lt(g, '2.38') then
    return '3.1.3-1062'
  end
end

-- 全部工具：可执行文件名、mason 包名、所属语言
-- version：必须装这个版本（装了别的版本也算缺少，会重装）
M.all_tools = {
  { exe = 'gopls', pkg = 'gopls', lang = 'go' },
  { exe = 'goimports', pkg = 'goimports', lang = 'go' },
  { exe = 'gofumpt', pkg = 'gofumpt', lang = 'go' },
  { exe = 'dlv', pkg = 'delve', lang = 'go' },
  { exe = 'lua-language-server', pkg = 'lua-language-server', lang = 'lua' },
  { exe = 'stylua', pkg = 'stylua', lang = 'lua' },
  { exe = 'bash-language-server', pkg = 'bash-language-server', lang = 'bash' },
  { exe = 'buf', pkg = 'buf', lang = 'proto' },
  { exe = 'marksman', pkg = 'marksman', lang = 'markdown' },
  { exe = 'roslyn-language-server', pkg = 'roslyn-language-server', lang = 'cs' },
  { exe = 'csharpier', pkg = 'csharpier', lang = 'cs' },
    -- macOS arm64 没有官方 netcoredbg，由 netcoredbg-macOS-arm64.nvim 提供（见 plugins/dap.lua）
  not is_mac_arm and { exe = 'netcoredbg', pkg = 'netcoredbg', lang = 'cs', version = netcoredbg_version() } or nil,
}
-- 当前选中的语言要用的工具
M.tools = env.filter(M.all_tools)

--- 返回缺少的工具（不在 PATH 里，mason 也没装）
function M.missing()
  local registry = require('mason-registry')
  local out = {}
  for _, t in ipairs(M.tools) do
    if t.version then
      local ok, pkg = pcall(registry.get_package, t.pkg)
      if not ok or pkg:get_installed_version() ~= t.version then
        out[#out + 1] = t
      end
    elseif vim.fn.executable(t.exe) == 0 and not registry.is_installed(t.pkg) then
      out[#out + 1] = t
    end
  end
  return out
end

--- mason 装了、但当前语言选择不再需要的工具（只看 all_tools 里的，用户自己装的其他包不管）
function M.extras()
  local registry = require('mason-registry')
  local want = {}
  for _, t in ipairs(M.tools) do
    want[t.pkg] = true
  end
  local out = {}
  for _, t in pairs(M.all_tools) do
    if not want[t.pkg] and registry.is_installed(t.pkg) then
      out[#out + 1] = t.pkg
    end
  end
  return out
end

--- 卸载 mason 包。done(failed_names) 在全部结束后调用。
function M.remove(names, done)
  local registry = require('mason-registry')
  local remaining, failed = #names, {}
  if remaining == 0 then
    return done({})
  end
  for _, name in ipairs(names) do
    local ok, err = pcall(function()
      registry.get_package(name):uninstall({}, function(success)
        if not success then
          failed[#failed + 1] = name
        end
        remaining = remaining - 1
        if remaining == 0 then
          done(failed)
        end
      end)
    end)
    if not ok then
      failed[#failed + 1] = name .. '（' .. tostring(err) .. '）'
      remaining = remaining - 1
      if remaining == 0 then
        done(failed)
      end
    end
  end
end

--- 异步安装缺少的工具。done(failed_names) 在全部结束后调用。
function M.ensure(done)
  done = done or function() end
  local registry = require('mason-registry')
  registry.refresh(vim.schedule_wrap(function()
    local todo = M.missing()
    if #todo == 0 then
      return done({})
    end
    local names = vim.tbl_map(function(t)
      return t.pkg
    end, todo)
    vim.notify('正在后台安装：' .. table.concat(names, ', '), vim.log.levels.INFO, { title = 'mason' })
    local remaining, failed = #todo, {}
    for _, t in ipairs(todo) do
      local ok, pkg = pcall(registry.get_package, t.pkg)
      local function finish(success, err)
        if not success then
          failed[#failed + 1] = t.pkg
          vim.notify(('%s 安装失败：%s'):format(t.pkg, tostring(err)), vim.log.levels.WARN, { title = 'mason' })
        end
        remaining = remaining - 1
        if remaining == 0 then
          if #failed == 0 then
            vim.notify('工具安装完成，重新打开文件后生效', vim.log.levels.INFO, { title = 'mason' })
          end
          done(failed)
        end
      end
      if not ok then
        finish(false, '注册表里没有这个包')
      elseif pkg:is_installing() then
        -- 另一处已经在装：等它结束
        local done_once = false
        local function once(success)
          if not done_once then
            done_once = true
            vim.schedule(function()
              finish(success, success or '安装失败')
            end)
          end
        end
        pkg:once('install:success', function()
          once(true)
        end)
        pkg:once('install:failed', function()
          once(false)
        end)
      else
        pkg:install({ version = t.version }, vim.schedule_wrap(finish))
      end
    end
  end))
end

--- .NET 装在非默认位置（如 ~/.dotnet）时，csharpier / roslyn 这类 dotnet 工具需要 DOTNET_ROOT 才能启动。
--- 没设置时从 dotnet 可执行文件的真实路径推出来。
local function ensure_dotnet_root()
  if vim.env.DOTNET_ROOT and vim.env.DOTNET_ROOT ~= '' then
    return
  end
  local exe = vim.fn.exepath('dotnet')
  if exe ~= '' then
    local real = vim.uv.fs_realpath(exe)
    if real then
      vim.env.DOTNET_ROOT = vim.fs.dirname(real)
    end
  end
end

function M.setup()
  ensure_dotnet_root()
  require('mason').setup({
    ui = {
      border = 'rounded',
      icons = { package_installed = '✓', package_pending = '→', package_uninstalled = '✗' },
    },
  })
  vim.api.nvim_create_user_command('EnvTools', function()
    M.ensure()
  end, { desc = '安装缺少的语言服务 / 格式化 / 调试工具' })
  -- 启动后在后台补装缺少的工具（无界面模式由调用方自己决定，比如安装脚本）
  if #vim.api.nvim_list_uis() > 0 then
    vim.defer_fn(function()
      M.ensure()
    end, 1000)
  end
end

return M
