-- Unity 调试：nvim-dap-unity（底层是 VS Code 的 Unity 扩展 vstuc，需要 dotnet、curl、unzip）。
-- Unity 项目（有 ProjectSettings 目录）里 F5 / <leader>dr 直接附加到运行中的 Unity 编辑器。
-- vstuc 约 30MB，只在第一次打开 Unity 项目的 C# 文件时在后台下载；也可以手动 :NvimDapUnityInstall。
local M = {
  tier = 3,
  lang = 'cs',
  specs = { { src = 'https://github.com/ownself/nvim-dap-unity', version = vim.version.range('*') } },
}

M.config_name = 'Attach to Unity'

--- buf 所在的 Unity 项目根目录
function M.root(buf)
  local root = vim.fs.root(buf or 0, 'ProjectSettings')
  if root and vim.uv.fs_stat(vim.fs.joinpath(root, 'ProjectSettings', 'ProjectVersion.txt')) then
    return root
  end
end

function M.installed()
  return require('nvim-dap-unity').status().installed == true
end

local installing = false
local function install()
  if installing then
    return
  end
  installing = true
  vim.notify('正在下载 Unity 调试适配器（vstuc）……', vim.log.levels.INFO, { title = 'Unity' })
  require('nvim-dap-unity').install_async()
end

--- 附加到 Unity 编辑器
function M.attach()
  local dap = require('dap')
  for _, c in ipairs(dap.configurations.cs or {}) do
    if c.name == M.config_name then
      return dap.run(c)
    end
  end
  vim.notify(
    'Unity 调试适配器还没装好（:NvimDapUnityStatus 查看）',
    vim.log.levels.WARN,
    { title = 'Unity' }
  )
  install()
end

function M.setup()
  -- 必须在 plugins/dap.lua 设置完 dap.configurations.cs 之后调用（加载顺序保证），否则配置会被覆盖
  require('nvim-dap-unity').setup({ auto_install_on_start = false })
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('nvim_env_unity', { clear = true }),
    pattern = 'cs',
    callback = function(ev)
      if #vim.api.nvim_list_uis() > 0 and M.root(ev.buf) and not M.installed() then
        install()
      end
    end,
  })
end

return M
