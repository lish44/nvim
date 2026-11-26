-- 本机环境：仓库位置、层级、图标开关。来自引导文件设置的 vim.g.nvim_env。
local M = {
  config_root = '', -- 仓库里的 nvim/ 目录
  tier = 1,
  icons = true,
}

function M.init(config_root)
  local g = vim.g.nvim_env or {}
  M.config_root = config_root
  -- NVIM_ENV_TIER 环境变量可临时覆盖层级（测试和安装脚本用）
  M.tier = tonumber(vim.env.NVIM_ENV_TIER) or tonumber(g.tier) or 1
  if M.tier < 1 or M.tier > 3 then
    vim.notify(
      'nvim-env: tier 必须是 1、2 或 3，当前为 ' .. tostring(g.tier) .. '，按 1 处理',
      vim.log.levels.WARN
    )
    M.tier = 1
  end
  M.icons = g.icons ~= false
end

--- 当前层级是否包含第 n 层
function M.has(n)
  return M.tier >= n
end

return M
