-- 本机环境：仓库位置、层级、图标开关、语言。来自引导文件设置的 vim.g.nvim_env。
local M = {
  config_root = '', -- 仓库里的 nvim/ 目录
  tier = 1,
  icons = true,
  langs = {}, -- 选中的语言：{ go = true, ... }（第 2 层起才有意义）
}

-- 可选的语言（顺序即显示顺序）
M.all_langs = { 'go', 'lua', 'markdown', 'proto', 'bash', 'cs' }
M.lang_label = { go = 'Go', lua = 'Lua', markdown = 'Markdown', proto = 'Proto', bash = 'Bash', cs = 'C#' }

-- 文件类型 -> 语言
local ft_lang = {
  go = 'go',
  gomod = 'go',
  gowork = 'go',
  gotmpl = 'go',
  lua = 'lua',
  markdown = 'markdown',
  proto = 'proto',
  sh = 'bash',
  bash = 'bash',
  cs = 'cs',
}

--- 解析语言列表：'go,lua' / { 'go', 'lua' } / 'all'。返回 { go = true, ... }
local function parse_langs(v)
  local out = {}
  if v == nil or v == 'all' then
    for _, l in ipairs(M.all_langs) do
      out[l] = true
    end
    return out
  end
  local list = type(v) == 'table' and v or vim.split(tostring(v), '[,%s]+', { trimempty = true })
  for _, l in ipairs(list) do
    if M.lang_label[l] then
      out[l] = true
    end
  end
  return out
end

function M.init(config_root)
  local g = vim.g.nvim_env or {}
  M.config_root = config_root
  -- NVIM_ENV_TIER / NVIM_ENV_LANGS 环境变量可临时覆盖（测试和安装脚本用）
  M.tier = tonumber(vim.env.NVIM_ENV_TIER) or tonumber(g.tier) or 1
  if M.tier < 1 or M.tier > 3 then
    vim.notify(
      'nvim-env: tier 必须是 1、2 或 3，当前为 ' .. tostring(g.tier) .. '，按 1 处理',
      vim.log.levels.WARN
    )
    M.tier = 1
  end
  M.icons = g.icons ~= false
  local env_langs = vim.env.NVIM_ENV_LANGS
  M.langs = parse_langs((env_langs and env_langs ~= '') and env_langs or g.langs)
end

--- 当前层级是否包含第 n 层
function M.has(n)
  return M.tier >= n
end

--- 是否选了语言 l（'go' / 'cs' ...）
function M.lang(l)
  return M.langs[l] == true
end

--- 文件类型对应的语言（不属于可选语言时返回 nil）
function M.lang_of(ft)
  return ft_lang[ft]
end

--- 按语言过滤列表：带 lang 字段且该语言没选的项去掉（顺序不变，nil 项也去掉）
function M.filter(list)
  local out = {}
  for i = 1, table.maxn(list) do
    local item = list[i]
    if item ~= nil and (type(item) ~= 'table' or item.lang == nil or M.lang(item.lang)) then
      out[#out + 1] = item
    end
  end
  return out
end

--- 文件类型所属的语言没选时提示并返回 false
function M.need_lang(ft)
  local l = ft_lang[ft or vim.bo.filetype]
  if l and not M.lang(l) then
    vim.notify(
      ('没有安装 %s 支持，运行 install.sh --langs 添加'):format(M.lang_label[l]),
      vim.log.levels.WARN,
      { title = 'nvim-env' }
    )
    return false
  end
  return true
end

return M
