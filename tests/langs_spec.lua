-- 语言选择自检：只选 Go 和 Lua 时，其他语言的插件、LSP、格式化、调试都不启用，按相关键时提示。
--   NVIM_ENV_TIER=3 NVIM_ENV_LANGS=go,lua NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/langs_spec.lua'
local results, failed = {}, 0

local function check(name, ok, detail)
  if not ok then
    failed = failed + 1
  end
  results[#results + 1] = (ok and 'PASS ' or 'FAIL ') .. name .. (ok and '' or ('  -> ' .. tostring(detail)))
  io.stdout:write(results[#results] .. '\n')
end

local function feed(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- 记录通知（snacks 的通知模块第一次使用时会替换 vim.notify，所以每次按键前重新挂上）
local notes = {}
local function hook()
  notes = {}
  vim.notify = function(msg)
    notes[#notes + 1] = tostring(msg)
  end
end
local function last_note()
  return notes[#notes] or ''
end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
local function file(name, lines)
  local p = dir .. '/' .. name
  vim.fn.writefile(lines, p)
  return p
end

vim.schedule(function()
  local ok, err = xpcall(function()
    local env = require('core.env')
    check(
      'NVIM_ENV_LANGS 生效',
      env.lang('go') and env.lang('lua') and not env.lang('cs') and not env.lang('bash'),
      vim.inspect(env.langs)
    )

    -- 插件
    local names = {}
    for _, n in ipairs(require('core.pack').names) do
      names[n] = true
    end
    check('Go 的插件已加载（nvim-dap-go）', names['nvim-dap-go'], vim.inspect(names))
    check(
      '没选的语言的插件不加载（roslyn / netcoredbg / render-markdown / unity）',
      not names['roslyn.nvim']
        and not names['netcoredbg-macOS-arm64.nvim']
        and not names['render-markdown.nvim']
        and not names['nvim-dap-unity'],
      vim.inspect(vim.tbl_keys(names))
    )

    -- LSP
    local en = {}
    for _, s in ipairs({ 'gopls', 'lua_ls', 'bashls', 'buf_ls', 'marksman', 'roslyn' }) do
      en[s] = vim.lsp.is_enabled(s)
    end
    check(
      '只启用 gopls 和 lua_ls',
      en.gopls and en.lua_ls and not en.bashls and not en.buf_ls and not en.marksman and not en.roslyn,
      vim.inspect(en)
    )

    -- mason
    local pkgs = vim.tbl_map(function(t)
      return t.pkg
    end, require('plugins.mason').tools)
    check(
      'mason 只管 Go 和 Lua 的工具',
      vim.deep_equal(pkgs, { 'gopls', 'goimports', 'gofumpt', 'delve', 'lua-language-server', 'stylua' }),
      vim.inspect(pkgs)
    )

    -- conform
    local fts = require('conform').formatters_by_ft
    check(
      '格式化只配置 go 和 lua',
      fts.go and fts.lua and not fts.cs and not fts.proto,
      vim.inspect(vim.tbl_keys(fts))
    )

    -- dap
    local dap = require('dap')
    check(
      '调试配置只有 Go',
      dap.configurations.go ~= nil and dap.configurations.cs == nil,
      vim.inspect(vim.tbl_keys(dap.configurations))
    )

    -- 没选的语言：按键提示
    local messy = { 'class  A{ void  M( ){ } }' }
    vim.cmd('edit ' .. file('a.cs', messy))
    for _, k in ipairs({ '<leader>rr', '<leader>tt', '<leader>dr', '<leader>dt', '<F5>', '<leader>cf' }) do
      hook()
      feed(k)
      check(
        'C# 文件里 ' .. k .. ' 提示没有安装',
        last_note():find('没有安装 C# 支持', 1, true) ~= nil,
        vim.inspect(notes)
      )
    end
    hook()
    vim.cmd('write')
    check(
      '保存 C# 文件时不格式化、不报错',
      vim.deep_equal(vim.fn.readfile(dir .. '/a.cs'), messy) and #notes == 0,
      vim.inspect({ vim.fn.readfile(dir .. '/a.cs'), notes })
    )

    vim.cmd('edit ' .. file('a.md', { '# t' }))
    hook()
    feed('<leader>rr')
    check(
      'Markdown 文件里 <leader>rr 提示没有安装（第 3 层预览）',
      last_note():find('没有安装 Markdown 支持', 1, true) ~= nil,
      vim.inspect(notes)
    )

    vim.cmd('edit ' .. file('a.sh', { 'echo hi' }))
    hook()
    feed('<leader>rr')
    check(
      'Bash 文件里 <leader>rr 仍提示不支持（本来就没有运行功能）',
      last_note():find('不支持', 1, true) ~= nil,
      vim.inspect(notes)
    )
    hook()
    feed('<leader>cf')
    check(
      'Bash 文件里 <leader>cf 提示没有安装',
      last_note():find('没有安装 Bash 支持', 1, true) ~= nil,
      vim.inspect(notes)
    )

    -- 选了的语言不提示
    vim.cmd('edit ' .. file('a.lua', { 'local  x = 1' }))
    hook()
    feed('<leader>cf')
    vim.wait(5000, function()
      return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'local x = 1'
    end)
    check(
      'Lua 文件 <leader>cf 正常格式化',
      vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'local x = 1',
      vim.inspect({ vim.api.nvim_buf_get_lines(0, 0, 1, false), notes })
    )

    -- :EnvInfo
    hook()
    vim.cmd('EnvInfo')
    check(
      ':EnvInfo 列出已选和未选的语言',
      last_note():find('语言：Go、Lua', 1, true)
        and last_note():find('未选：Markdown、Proto、Bash、C#', 1, true),
      last_note()
    )

    local msgs = vim.api.nvim_exec2('messages', { output = true }).output
    check('无报错 / 废弃提示', not msgs:match('E%d+:') and not msgs:match('deprecated'), msgs)
  end, debug.traceback)
  if not ok then
    check('测试脚本异常', false, err)
  end
  io.stdout:write(string.format('\n%d checks, %d failed\n', #results, failed))
  vim.cmd(failed == 0 and 'qa!' or 'cq!')
end)
