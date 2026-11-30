-- 第 3 层自检：pi 集成（真实 pi 进程 + 拦截消息的测试扩展，不调用模型）、Markdown、lazygit、Unity。
--   tests/fixtures.sh
--   NVIM_ENV_TIER=3 NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/tier3_spec.lua'
-- 需要 tmux（pi 在一个独立的 tmux 会话里运行，测试结束后关闭）。
local NVT = vim.env.NVT or '/tmp/nvt'
local REPO = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')))
local PI_DIR = NVT .. '/pi-sock'
local CAPTURE = NVT .. '/pi-capture.jsonl'
local TMUX_SESSION = 'nvim-env-pitest'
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

local function sh(args)
  return vim.system(args, { text = true }):wait()
end

local function pane_text()
  return sh({ 'tmux', 'capture-pane', '-p', '-J', '-t', TMUX_SESSION }).stdout or ''
end

local function captured()
  if not vim.uv.fs_stat(CAPTURE) then
    return {}
  end
  return vim.tbl_map(vim.json.decode, vim.fn.readfile(CAPTURE))
end

-- 子 nvim：插入模式的按键需要真实输入
local child
local function start_child()
  child = vim.fn.jobstart({ 'nvim', '--embed', '--headless' }, { rpc = true, env = { PI_NVIM_DIR = PI_DIR } })
  vim.rpcrequest(child, 'nvim_exec_lua', 'return 1', {})
end
local function lua(code, ...)
  return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... })
end
local function cmd(c)
  return vim.rpcrequest(child, 'nvim_command', c)
end
local function input(keys)
  return vim.rpcrequest(child, 'nvim_input', keys)
end
local function settle(cond, ms)
  return wait(ms or 5000, function()
    return lua('return ' .. cond)
  end)
end

local function clear_pi_editor()
  -- 测试扩展里 F12 清空输入框（Ctrl+C 连按两次会退出 pi）
  sh({ 'tmux', 'send-keys', '-t', TMUX_SESSION, 'F12' })
  wait(3000, function()
    local t = pane_text()
    return not t:find('@main.go', 1, true) and not t:find('only fill', 1, true)
  end)
end

vim.schedule(function()
  local ok, err = xpcall(function()
    -- ── 启动 pi ──
    vim.fn.mkdir(PI_DIR, 'p')
    for name in vim.fs.dir(PI_DIR) do
      os.remove(PI_DIR .. '/' .. name)
    end
    os.remove(CAPTURE)
    sh({ 'tmux', 'kill-session', '-t', TMUX_SESSION })
    local pi_cmd = table.concat({
      'PI_NVIM_DIR=' .. PI_DIR,
      'PI_NVIM_CAPTURE=' .. CAPTURE,
      'pi -ne -e ' .. REPO .. '/pi -e ' .. REPO .. '/tests/pi_capture.ts',
      '--no-session --offline -nc -ns -np --no-mcp',
    }, ' ')
    sh({ 'tmux', 'new-session', '-d', '-s', TMUX_SESSION, '-x', '160', '-y', '50', '-c', NVT .. '/go-sample', pi_cmd })
    local pi = require('plugins.pi')
    vim.env.PI_NVIM_DIR = PI_DIR
    local up = wait(20000, function()
      return #pi.sessions() == 1
    end)
    check('pi 扩展启动并登记会话', up, vim.inspect(pi.sessions()))
    if not up then
      return
    end
    local s = pi.sessions()[1]
    local mode = vim.uv.fs_stat(PI_DIR).mode % 512
    local sock_mode = vim.uv.fs_stat(s.socket).mode % 512
    check('socket 目录 0700、socket 0600', mode == 448 and sock_mode == 384, ('%o %o'):format(mode, sock_mode))

    -- ── 会话选择 ──
    vim.fn.chdir(NVT .. '/go-sample')
    -- 假会话：pid 是当前 nvim（存活），工作目录是上层目录 → 分数较低，不应被选中
    local fake = PI_DIR .. '/' .. vim.fn.getpid() .. '.json'
    vim.fn.writefile({ vim.json.encode({ pid = vim.fn.getpid(), cwd = NVT, socket = s.socket }) }, fake)
    -- 已退出进程留下的文件应被清理
    local stale = PI_DIR .. '/999999.json'
    vim.fn.writefile({ vim.json.encode({ pid = 999999, cwd = NVT, socket = '/nonexistent' }) }, stale)
    local chosen
    pi.resolve(function(x)
      chosen = x
    end)
    check('按工作目录自动选中 pi', chosen and chosen.pid == s.pid, chosen and chosen.cwd)
    check('清理已退出进程的登记文件', vim.uv.fs_stat(stale) == nil, 'stale file kept')
    os.remove(fake)

    -- 多项目：用存活的 sleep 进程充当假 pi（socket 借用真 pi 的，只测选择逻辑）
    local fakes = {}
    local function fake_pi(cwd)
      local proc = vim.system({ 'sleep', '120' })
      local path = PI_DIR .. '/' .. proc.pid .. '.json'
      vim.fn.writefile({ vim.json.encode({ pid = proc.pid, cwd = cwd, socket = s.socket }) }, path)
      fakes[#fakes + 1] = { proc = proc, path = path }
      return proc.pid
    end
    local function resolve_pid()
      local got
      pi.resolve(function(x)
        got = x.pid
      end)
      return got
    end
    local orig_select = vim.ui.select
    local picks = 0
    vim.ui.select = function(items, opts, on_choice)
      picks = picks + 1
      for _, it in ipairs(items) do
        if it.cwd:find('cs%-sample') then
          return on_choice(it)
        end
      end
      on_choice(nil)
    end
    local cs1 = fake_pi(NVT .. '/cs-sample')
    vim.fn.chdir(NVT .. '/cs-sample')
    check('多项目：按工作目录选对应项目的 pi', resolve_pid() == cs1 and picks == 0, picks)
    vim.fn.chdir(NVT .. '/go-sample')
    check('多项目：切回另一个项目后选回那里的 pi', resolve_pid() == s.pid and picks == 0, picks)
    local cs2 = fake_pi(NVT .. '/cs-sample')
    vim.fn.chdir(NVT .. '/cs-sample')
    local first = resolve_pid()
    check('同项目两个 pi：弹出选择', picks == 1 and (first == cs1 or first == cs2), picks)
    check('同项目两个 pi：记住选择不再弹出', resolve_pid() == first and picks == 1, picks)
    vim.fn.chdir(NVT .. '/go-sample')
    check('记住的选择不影响别的项目', resolve_pid() == s.pid and picks == 1, picks)
    vim.ui.select = orig_select
    for _, f in ipairs(fakes) do
      f.proc:kill(9)
      os.remove(f.path)
    end

    local pong
    pi.request(s, { type = 'ping' }, function(e, r)
      pong = { e, r }
    end)
    wait(3000, function()
      return pong ~= nil
    end)
    check('ping', pong and pong[2] and pong[2].ok and pong[2].idle == true, vim.inspect(pong))

    -- ── nvim 侧按键 ──
    start_child()
    cmd('cd ' .. NVT .. '/go-sample')
    cmd('edit ' .. NVT .. '/go-sample/main.go')

    input('<Space>af')
    local filled = wait(5000, function()
      return pane_text():find('@main.go', 1, true) ~= nil
    end)
    check('<leader>af 填入文件路径（相对 pi 工作目录）', filled, pane_text():sub(-800))
    clear_pi_editor()

    cmd('normal! 5G')
    input('Vjj<Space>af')
    filled = wait(5000, function()
      return pane_text():find('@main.go:5-7', 1, true) ~= nil
    end)
    check('可视模式 <leader>af 带行号范围', filled, pane_text():sub(-800))
    clear_pi_editor()

    -- 对话框：可视选中 + 发送
    cmd('normal! 5G')
    input('Vjj<Space>aa')
    local opened = settle("vim.api.nvim_win_get_config(0).relative == 'editor' and vim.fn.mode() == 'i'", 3000)
    check('<leader>aa 打开对话框并进入插入模式', opened, lua('return vim.fn.mode()'))
    input('explain this<CR>')
    local got = wait(5000, function()
      return #captured() == 1
    end)
    local msg = captured()[1]
    check(
      '对话框 <CR> 发送：提示 + 位置 + 代码',
      got
        and msg.text:find('^explain this') ~= nil
        and msg.text:find('@main.go:5-7', 1, true) ~= nil
        and msg.text:find('```go\nfunc Add', 1, true) ~= nil,
      msg and msg.text
    )
    check('对话框发送后关闭', settle("vim.api.nvim_win_get_config(0).relative == ''", 2000), 'still open')

    -- 对话框：<C-e> 只填入
    input('<Space>aa')
    settle("vim.fn.mode() == 'i'", 3000)
    input('only fill<C-e>')
    filled = wait(5000, function()
      local t = pane_text()
      return t:find('only fill', 1, true) ~= nil and t:find('@main.go', 1, true) ~= nil
    end)
    check('对话框 <C-e> 只填入不发送', filled and #captured() == 1, pane_text():sub(-800))
    clear_pi_editor()

    -- 对话框：<Esc> 取消
    input('<Space>aa')
    settle("vim.fn.mode() == 'i'", 3000)
    input('cancelled<Esc>')
    settle("vim.api.nvim_win_get_config(0).relative == ''", 2000)
    wait(500, function()
      return false
    end)
    check('对话框 <Esc> 取消', #captured() == 1 and not pane_text():find('cancelled', 1, true), #captured())

    -- 诊断
    lua([[
      local ns = vim.api.nvim_create_namespace('pitest')
      vim.diagnostic.set(ns, 0, { { lnum = 10, col = 1, severity = vim.diagnostic.severity.ERROR, message = 'undefined: Bar', source = 'compiler' } })
    ]])
    input('<Space>ad')
    settle("vim.fn.mode() == 'i'", 3000)
    check(
      '<leader>ad 对话框预填提示',
      lua('return vim.api.nvim_get_current_line()') == '修复这些诊断问题：',
      lua('return vim.api.nvim_get_current_line()')
    )
    input('<CR>')
    got = wait(5000, function()
      return #captured() == 2
    end)
    msg = captured()[2]
    check(
      '<leader>ad 发送诊断',
      got
        and msg.text:find('11:2 ERROR undefined: Bar (compiler)', 1, true) ~= nil
        and msg.text:find('@main.go', 1, true) ~= nil,
      msg and msg.text
    )

    -- ── <C-e> 跨 tmux 会话切到 pi（独立 tmux 服务器 + 用 script 挂一个客户端）──
    local T = { 'tmux', '-L', 'nvim-env-focustest' }
    local function t(args)
      return vim.trim(sh(vim.list_extend(vim.list_slice(T), args)).stdout or '')
    end
    t({ 'kill-server' })
    t({ 'new-session', '-d', '-s', 'A', '-x', '100', '-y', '30' })
    t({ 'new-session', '-d', '-s', 'B', '-x', '100', '-y', '30' })
    t({ 'split-window', '-t', 'B' })
    local pi_pane = t({ 'display-message', '-p', '-t', 'B:0.0', '#{pane_id}' })
    local nv_pane = t({ 'display-message', '-p', '-t', 'A', '#{pane_id}' })
    local sock = t({ 'display-message', '-p', '#{socket_path}' })
    local holder = vim.system({
      'sh',
      '-c',
      'sleep 15 | script -q /dev/null env -u TMUX TERM=xterm-256color tmux -L nvim-env-focustest attach -t A',
    })
    local attached = wait(5000, function()
      return t({ 'list-clients', '-F', '#{client_session}' }) == 'A'
    end)
    local saved = { vim.env.TMUX, vim.env.TMUX_PANE }
    vim.env.TMUX, vim.env.TMUX_PANE = sock .. ',0,0', nv_pane
    pi.focus({ tmuxPane = pi_pane })
    vim.env.TMUX, vim.env.TMUX_PANE = saved[1], saved[2]
    local client = t({ 'list-clients', '-F', '#{client_session}' })
    local active = t({ 'display-message', '-p', '-t', 'B', '#{pane_id}' })
    check(
      '<C-e> 跨 tmux 会话切到 pi 的面板',
      attached and client == 'B' and active == pi_pane,
      client .. ' ' .. active
    )
    t({ 'kill-server' })
    holder:kill(9)

    -- ── Markdown ──
    vim.fn.writefile({ '# Title', '', '- one' }, NVT .. '/misc/notes.md')
    cmd('edit ' .. NVT .. '/misc/notes.md')
    cmd('normal! G')
    input('A<CR>two<Esc>')
    settle("vim.fn.mode() == 'n'", 2000)
    local l4 = lua('return vim.api.nvim_buf_get_lines(0, 3, 4, false)[1]')
    check('bullets：列表回车自动续写', l4 == '- two', l4)
    input('<Esc>o<C-u>,1hello<Esc>') -- bullets 让 o 续写列表，<C-u> 删掉自动加的 "- "
    settle("vim.fn.mode() == 'n'", 2000)
    local lines = lua('return vim.api.nvim_buf_get_lines(0, 4, 6, false)')
    check(',1 一级标题片段', lines[1] == '# hello' and lines[2] == '<++>', vim.inspect(lines))
    check(
      'render-markdown 已渲染',
      lua([[
        for name, id in pairs(vim.api.nvim_get_namespaces()) do
          if name:match('render%-markdown') and #vim.api.nvim_buf_get_extmarks(0, id, 0, -1, {}) > 0 then return true end
        end
        return false
      ]]),
      'no extmarks'
    )
    cmd('bwipeout!')
    cmd('edit ' .. NVT .. '/go-sample/main.go')
    check(',b 片段只在 markdown 里', lua("return vim.fn.maparg(',b', 'i') == ''"), 'mapped in go buffer')

    -- ── lazygit ──
    cmd('cd ' .. NVT .. '/go-sample')
    input('<C-g>')
    local lg = settle(
      "vim.bo.buftype == 'terminal' and vim.api.nvim_win_get_config(0).relative == 'editor' and vim.fn.jobwait({ vim.b.terminal_job_id }, 0)[1] == -1",
      5000
    )
    check('<C-g> 浮动窗口打开 lazygit', lg, lua('return vim.bo.buftype'))
    lua('vim.fn.jobstop(vim.b.terminal_job_id)')
    vim.fn.jobstop(child)

    -- ── Unity ──
    local unity = require('plugins.unity')
    vim.fn.mkdir(NVT .. '/unity-sample/ProjectSettings', 'p')
    vim.fn.mkdir(NVT .. '/unity-sample/Assets/Scripts', 'p')
    vim.fn.writefile({ 'm_EditorVersion: 6000.0.0f1' }, NVT .. '/unity-sample/ProjectSettings/ProjectVersion.txt')
    vim.fn.writefile({ 'public class Foo {}' }, NVT .. '/unity-sample/Assets/Scripts/Foo.cs')
    vim.cmd('edit ' .. NVT .. '/unity-sample/Assets/Scripts/Foo.cs')
    check(
      '识别 Unity 项目',
      unity.root(0) == vim.uv.fs_realpath(NVT .. '/unity-sample') or unity.root(0) == NVT .. '/unity-sample',
      unity.root(0)
    )
    local attached = false
    local orig = unity.attach
    unity.attach = function()
      attached = true
    end
    require('plugins.runner').debug_project()
    unity.attach = orig
    check('Unity 项目里 <leader>dr / F5 附加到 Unity', attached, 'not dispatched')
    vim.cmd('bwipeout!')

    local msgs = vim.api.nvim_exec2('messages', { output = true }).output
    check('无报错 / 废弃提示', not msgs:match('E%d+:') and not msgs:match('deprecated'), msgs)
  end, debug.traceback)
  if not ok then
    check('测试脚本异常', false, err)
  end
  if child then
    pcall(vim.fn.jobstop, child)
  end
  sh({ 'tmux', 'kill-session', '-t', TMUX_SESSION })
  wait(1000, function()
    return #require('plugins.pi').sessions() == 0
  end)
  check('pi 退出后清理 socket 和登记文件', #vim.fn.readdir(PI_DIR) == 0, vim.inspect(vim.fn.readdir(PI_DIR)))
  io.stdout:write(string.format('\n%d checks, %d failed\n', #results, failed))
  vim.cmd(failed == 0 and 'qa!' or 'cq!')
end)
