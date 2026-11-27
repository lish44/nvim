-- 第 2 层自检（需要网络之外的完整开发环境：go、dotnet、mason 工具）：
--   NVIM_ENV_TIER=2 NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/tier2_spec.lua'
-- 示例项目由 tests/fixtures.sh 生成到 $NVT（默认 /tmp/nvt）。
local NVT = vim.env.NVT or '/tmp/nvt'
local results, failed = {}, 0

local function check(name, ok, detail)
  if not ok then
    failed = failed + 1
  end
  results[#results + 1] = (ok and 'PASS ' or 'FAIL ') .. name .. (ok and '' or ('  -> ' .. tostring(detail)))
  io.stdout:write(results[#results] .. '\n')
end

local function wait(ms, cond)
  return vim.wait(ms, cond, 50)
end

local function feed(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local function client(name)
  return vim.lsp.get_clients({ bufnr = 0, name = name })[1]
end

--- 打开文件并等待 LSP 就绪
local function open(path, server, ms)
  vim.cmd('edit ' .. path)
  local ok = wait(ms or 30000, function()
    local c = client(server)
    return c ~= nil and c.initialized
  end)
  check(server .. ' 已连接（' .. vim.fs.basename(path) .. '）', ok, 'timeout')
  return ok
end

local function goto_text(text)
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for i, l in ipairs(lines) do
    local c = l:find(text, 1, true)
    if c then
      vim.api.nvim_win_set_cursor(0, { i, c - 1 })
      return i
    end
  end
  error('text not found: ' .. text)
end

local function close_pickers()
  for _, p in ipairs(Snacks.picker.get()) do
    p:close()
  end
  wait(200, function()
    return false
  end)
end

--- 等运行窗口里的任务结束，返回终端内容
local function run_output(keys, ms)
  feed(keys)
  local runner = require('plugins.runner')
  local buf
  wait(2000, function()
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.bo[b].buftype == 'terminal' then
        buf = b
        return true
      end
    end
  end)
  if not buf then
    return ''
  end
  local job = vim.b[buf].terminal_job_id
  wait(ms or 60000, function()
    return vim.fn.jobwait({ job }, 0)[1] ~= -1
  end)
  wait(300, function()
    return false
  end)
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  runner.close()
  return text
end

--- 在 file 的 text 行打断点，按 keys 启动调试，检查是否停在该行
local function debug_stops(name, path, text, keys, ms)
  local dap = require('dap')
  vim.cmd('edit ' .. path)
  local line = goto_text(text)
  dap.toggle_breakpoint()
  feed(keys)
  wait(ms, function()
    local s = dap.session()
    return s ~= nil and s.current_frame ~= nil
  end)
  local frame = dap.session() and dap.session().current_frame
  local same_file = frame and frame.source and vim.fs.basename(frame.source.path or '') == vim.fs.basename(path)
  check(name, same_file and frame.line == line, frame and vim.inspect({ frame.line, frame.source }) or 'no stop')
  dap.terminate({ all = true, hierarchy = true })
  wait(10000, function()
    return next(dap.sessions()) == nil
  end)
  dap.clear_breakpoints()
  pcall(function()
    require('dapui').close()
  end)
end

vim.schedule(function()
  -- ── 工具 ──
  local missing = require('plugins.mason').missing()
  check(
    'mason 工具齐全',
    #missing == 0,
    vim.inspect(vim.tbl_map(function(t)
      return t.pkg
    end, missing))
  )
  check('DOTNET_ROOT 已推导', (vim.env.DOTNET_ROOT or '') ~= '', 'empty')
  local blink_lib = vim.api.nvim_get_runtime_file('target/release/libblink_cmp_fuzzy.*', false)[1]
  check('blink.cmp 预编译模糊匹配库已下载', blink_lib ~= nil, 'missing')

  -- ── Go ──
  vim.fn.chdir(NVT .. '/go-sample')
  if open(NVT .. '/go-sample/main.go', 'gopls') then
    local def_line = goto_text('func Add') -- 定义处
    goto_text('Add(1, 2)')
    feed('gd')
    local ok = wait(10000, function()
      return vim.api.nvim_win_get_cursor(0)[1] == def_line
    end)
    check('Go gd 调用处 -> 定义', ok, vim.api.nvim_win_get_cursor(0)[1])

    goto_text('Add(a, b')
    vim.api.nvim_win_set_cursor(0, { def_line, 6 })
    feed('gd')
    ok = wait(10000, function()
      local p = Snacks.picker.get()[1]
      return p ~= nil and p.list and p.list:count() > 0
    end)
    local p = Snacks.picker.get()[1]
    check('Go gd 定义处 -> 引用列表', ok and p.opts.source == 'lsp_references', p and p.opts.source)
    close_pickers()

    -- 保存时格式化
    local before = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { 'func   Ugly( )  {   }' })
    vim.cmd('write')
    local last = vim.api.nvim_buf_get_lines(0, -2, -1, false)[1]
    check('Go 保存时格式化', last == 'func Ugly() {}', last)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, before)
    vim.cmd('silent write')

    -- 补全：插入模式的按键需要真实输入，起一个子 nvim 用 RPC 发键
    local chan = vim.fn.jobstart({ 'nvim', '--embed', '--headless' }, { rpc = true })
    local function req(...)
      return vim.rpcrequest(chan, ...)
    end
    local function lua(code)
      return req('nvim_exec_lua', code, {})
    end
    local function settle(cond, ms)
      return wait(ms or 5000, function()
        return lua('return ' .. cond)
      end)
    end
    req('nvim_command', 'edit ' .. NVT .. '/go-sample/main.go')
    settle(
      "(function() local c = vim.lsp.get_clients({ bufnr = 0, name = 'gopls' })[1] return c ~= nil and c.initialized end)()",
      30000
    )
    req('nvim_command', 'normal! 11G')
    req('nvim_input', 'Ofmt.Pri') -- O 在上方开新行（自动缩进一个 tab；O 未对调）
    local shown = settle("require('blink.cmp').is_menu_visible() and #require('blink.cmp').get_items() > 0", 10000)
    check('blink 打字自动弹出', shown, 'menu not visible')
    check('blink 不预选', lua('return require("blink.cmp").get_selected_item_idx()') == vim.NIL, 'preselected')
    req('nvim_input', '<Tab>')
    settle("vim.api.nvim_get_current_line():find('Print') ~= nil", 3000)
    local line = lua('return vim.api.nvim_get_current_line()')
    check('blink <Tab> 选中并写入', line:match('^%s*fmt%.Print') ~= nil, line)
    req('nvim_input', '<C-e>') -- 取消：恢复成输入的内容
    settle("vim.api.nvim_get_current_line() == '\tfmt.Pri'", 3000)
    check(
      'blink <C-e> 取消选择',
      lua('return vim.api.nvim_get_current_line()') == '\tfmt.Pri',
      lua('return vim.api.nvim_get_current_line()')
    )
    req('nvim_input', 'nt')
    settle("require('blink.cmp').is_menu_visible()", 5000)
    req('nvim_input', '<CR>') -- 没选中：<CR> 是换行
    settle('vim.api.nvim_win_get_cursor(0)[1] == 12', 3000)
    local l11, l12 = unpack(lua('return vim.api.nvim_buf_get_lines(0, 10, 12, false)'))
    check('blink 未选中时 <CR> 换行', l11 == '\tfmt.Print' and vim.trim(l12) == '', vim.inspect({ l11, l12 }))
    req('nvim_input', '<Esc>')
    vim.fn.jobstop(chan)

    -- 运行 / 测试
    local out = run_output('<leader>rr')
    check('Go <leader>rr 运行', out:find('sum 3', 1, true) ~= nil, out)
  end

  vim.cmd('edit ' .. NVT .. '/go-sample/main_test.go')
  goto_text('Add(1, 2) != 3')
  local out = run_output('<leader>tt')
  check(
    'Go <leader>tt 只跑光标处测试',
    out:find('--- PASS: TestAdd ', 1, true) and not out:find('TestAddZero', 1, true),
    out
  )
  out = run_output('<leader>tf')
  check(
    'Go <leader>tf 跑文件里全部测试',
    out:find('TestAdd ', 1, true) and out:find('TestAddZero', 1, true),
    out
  )
  out = run_output('<leader>tl')
  check('Go <leader>tl 重跑上次', out:find('TestAddZero', 1, true) ~= nil, out)

  -- 调试
  debug_stops('Go <leader>dr 调试停在断点', NVT .. '/go-sample/main.go', 'fmt.Println', '<leader>dr', 30000)
  -- F5 无会话时按包调试：Foo 在同包的 foo.go 里，只编译当前文件会报 undefined
  debug_stops('Go <F5> 无会话时按包调试', NVT .. '/go-sample/main.go', 'Foo()', '<F5>', 30000)
  check('Go 调试配置里没有只编译单文件的项', #vim.tbl_filter(function(c)
    return c.program == '${file}'
  end, require('dap').configurations.go) == 0, 'has ${file}')
  debug_stops(
    'Go <leader>dt 调试光标处测试',
    NVT .. '/go-sample/main_test.go',
    'Add(0, 0) != 0',
    '<leader>dt',
    30000
  )

  -- ── C# ──
  vim.fn.chdir(NVT .. '/cs-sample')
  if open(NVT .. '/cs-sample/App.Tests/CalcTests.cs', 'roslyn', 90000) then
    -- roslyn 需要先加载完解决方案
    wait(60000, function()
      local ok, res =
        pcall(vim.lsp.buf_request_sync, 0, 'textDocument/hover', vim.lsp.util.make_position_params(0, 'utf-16'), 2000)
      goto_text('Calc.Add(1')
      vim.api.nvim_win_set_cursor(0, { vim.api.nvim_win_get_cursor(0)[1], vim.api.nvim_win_get_cursor(0)[2] + 5 })
      ok, res = pcall(
        vim.lsp.buf_request_sync,
        0,
        'textDocument/definition',
        vim.lsp.util.make_position_params(0, 'utf-16'),
        3000
      )
      return ok and res and next(res) and next(res[next(res)].result or {}) ~= nil
    end)
    feed('gd')
    local ok = wait(15000, function()
      return vim.api.nvim_buf_get_name(0):match('Program%.cs$') ~= nil
    end)
    check('C# gd 跨项目跳到定义', ok, vim.api.nvim_buf_get_name(0))
    vim.cmd('edit ' .. NVT .. '/cs-sample/App.Tests/CalcTests.cs')

    -- 保存时格式化（csharpier）
    local before = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { 'public   class   Ugly{ }' })
    vim.cmd('write')
    local tail = table.concat(vim.api.nvim_buf_get_lines(0, -3, -1, false), '|')
    check('C# 保存时格式化（csharpier）', tail:find('public class Ugly { }', 1, true) ~= nil, tail)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, before)
    vim.cmd('silent write')
  end

  vim.cmd('edit ' .. NVT .. '/cs-sample/App.Tests/CalcTests.cs')
  goto_text('Assert.Equal(3')
  out = run_output('<leader>tt', 180000)
  check(
    'C# <leader>tt 只跑光标处测试',
    out:find('total: 1, failed: 0') ~= nil or out:find('Passed:%s+1') ~= nil,
    out:sub(-600)
  )
  goto_text('class CalcTests')
  out = run_output('<leader>tf', 180000)
  check(
    'C# <leader>tf 跑类里全部测试',
    out:find('total: 2, failed: 0') ~= nil or out:find('Passed:%s+2') ~= nil,
    out:sub(-600)
  )

  -- 调试
  debug_stops(
    'C# <leader>dr 调试停在断点（netcoredbg）',
    NVT .. '/cs-sample/App/Program.cs',
    'System.Console.WriteLine',
    '<leader>dr',
    90000
  )
  debug_stops(
    'C# <F5> 无会话时调试当前项目',
    NVT .. '/cs-sample/App/Program.cs',
    'var x = Calc',
    '<F5>',
    90000
  )
  debug_stops(
    'C# <leader>dt 调试光标处测试',
    NVT .. '/cs-sample/App.Tests/CalcTests.cs',
    'Assert.Equal(0',
    '<leader>dt',
    120000
  )

  -- <leader>da 列出断点，<C-x> 删除
  do
    local dap = require('dap')
    vim.cmd('edit ' .. NVT .. '/go-sample/main.go')
    goto_text('fmt.Println')
    dap.toggle_breakpoint()
    vim.cmd('edit ' .. NVT .. '/go-sample/foo.go')
    goto_text('fmt.Println')
    dap.toggle_breakpoint('true')
    feed('<leader>da')
    local ok = wait(3000, function()
      local p = Snacks.picker.get()[1]
      return p ~= nil and p.list:count() == 2
    end)
    local p = Snacks.picker.get()[1]
    local first = p and p.list:get(1)
    check(
      '<leader>da 列出全部断点',
      ok and first and first.file:match('foo%.go$') and first.line:find('条件 true', 1, true),
      p and p.list:count()
    )
    if p then
      p:action('remove_breakpoint')
      wait(2000, function()
        return p.list:count() == 1
      end)
      check(
        '断点列表 <C-x> 删除',
        p.list:count() == 1 and #(require('dap.breakpoints').get()[vim.fn.bufnr(NVT .. '/go-sample/foo.go')] or {}) == 0,
        p.list:count()
      )
    end
    close_pickers()
    dap.clear_breakpoints()
  end

  -- ── 其他语言 ──
  open(vim.env.HOME .. '/nvim-env/nvim/lua/core/env.lua', 'lua_ls')
  vim.fn.writefile({ '#!/usr/bin/env bash', 'echo "$1"' }, NVT .. '/misc/a.sh')
  open(NVT .. '/misc/a.sh', 'bashls')
  vim.fn.writefile({ 'syntax = "proto3";', 'package demo;', 'message M { string a = 1; }' }, NVT .. '/misc/a.proto')
  open(NVT .. '/misc/a.proto', 'buf_ls')
  vim.fn.writefile({ '# Title', '', 'See [x](#title)' }, NVT .. '/misc/a.md')
  open(NVT .. '/misc/a.md', 'marksman')

  -- 启动消息中的错误
  local msgs = vim.api.nvim_exec2('messages', { output = true }).output
  check(
    '无报错 / 废弃提示',
    not msgs:match('E%d+:') and not msgs:match('Error') and not msgs:match('deprecated'),
    msgs
  )

  io.stdout:write(string.format('\n%d checks, %d failed\n', #results, failed))
  vim.cmd(failed == 0 and 'qa!' or 'cq!')
end)
