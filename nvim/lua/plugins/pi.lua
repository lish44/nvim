-- pi 集成：通过 pi 扩展（仓库 pi/）在私有目录里开的 Unix socket 和 pi 通信。
--   <leader>aa  发送对话框（可视模式附带选中的代码）：<CR> 发送，<C-e> 只填入 pi 输入框，<Esc> 取消
--   <leader>af  把当前文件路径（可视模式带行号范围）填入 pi 输入框
--   <leader>ad  带上当前文件的诊断打开发送对话框（可视模式只带选中行的）
--   <leader>as  选择要通信的 pi 会话
-- 自动选择工作目录和当前 nvim 一致的 pi；同一 tmux 窗口里的优先。没有定时器。
local M = { tier = 3, specs = {} }

local uv = vim.uv

--- socket 目录（与 pi/index.ts 的 socketDir 一致）
function M.dir()
  local d = vim.env.PI_NVIM_DIR
  if d and d ~= '' then
    return d
  end
  return vim.fs.joinpath(uv.os_homedir(), '.cache', 'pi-nvim')
end

--- 真实路径（macOS 的 /tmp 是 /private/tmp 的软链接，两边写法可能不同）
local function real(p)
  return uv.fs_realpath(p) or p
end

-- 手动选过的会话：工作目录 -> pid。只记手动选择；自动匹配每次重新算（之后在本项目开了更合适的 pi 会被选中）
local chosen = {}
local function cwd_key()
  return real(vim.fn.getcwd())
end

local function alive(pid)
  local ok, err = uv.kill(pid, 0)
  return ok == 0 or (err ~= nil and err:find('EPERM') ~= nil)
end

--- 所有运行中的 pi 会话（顺便清理已退出进程留下的文件）
function M.sessions()
  local out = {}
  local dir = M.dir()
  for name, kind in vim.fs.dir(dir) do
    if kind == 'file' and name:match('^%d+%.json$') then
      local path = vim.fs.joinpath(dir, name)
      local ok, meta = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
      end)
      if ok and type(meta) == 'table' and meta.pid then
        if alive(meta.pid) and uv.fs_stat(meta.socket or '') then
          out[#out + 1] = meta
        elseif not alive(meta.pid) then
          os.remove(path)
          os.remove(vim.fs.joinpath(dir, meta.pid .. '.sock'))
        end
      end
    end
  end
  return out
end

-- ── tmux ─────────────────────────────────────────────────────────────────

local function tmux(args)
  if not vim.env.TMUX then
    return nil
  end
  local res = vim.system(vim.list_extend({ 'tmux' }, args), { text = true }):wait()
  return res.code == 0 and vim.trim(res.stdout or '') or nil
end

local function window_of(pane)
  return pane and tmux({ 'display-message', '-p', '-t', pane, '#{window_id}' })
end

--- 切换到 pi 所在的 tmux 面板。nvim 或 pi 不在 tmux 里时做不到，返回 false。
local function focus(s)
  if not (s.tmuxPane and s.tmuxPane ~= vim.NIL and vim.env.TMUX) then
    return false
  end
  -- pi 在另一个 tmux 会话里时先把当前客户端切过去
  local theirs = tmux({ 'display-message', '-p', '-t', s.tmuxPane, '#{session_id}' })
  local mine = vim.env.TMUX_PANE and tmux({ 'display-message', '-p', '-t', vim.env.TMUX_PANE, '#{session_id}' })
  if theirs and theirs ~= '' and theirs ~= mine then
    tmux({ 'switch-client', '-t', theirs })
  end
  tmux({ 'select-window', '-t', s.tmuxPane })
  return tmux({ 'select-pane', '-t', s.tmuxPane }) ~= nil
end
M.focus = focus

-- ── 选择会话 ─────────────────────────────────────────────────────────────

local function score(s, cwd, my_window)
  local sc = 0
  cwd = real(cwd)
  local s_cwd = real(s.cwd)
  s = setmetatable({ cwd = s_cwd }, { __index = s })
  if s.cwd == cwd then
    sc = 3
  elseif vim.startswith(cwd, s.cwd .. '/') then
    sc = 2
  elseif vim.startswith(s.cwd, cwd .. '/') then
    sc = 1
  end
  if sc > 0 and my_window and window_of(s.tmuxPane) == my_window then
    sc = sc + 0.5
  end
  return sc
end

local function label(s)
  local parts = { vim.fn.fnamemodify(s.cwd, ':~') }
  if s.name and s.name ~= vim.NIL then
    parts[#parts + 1] = '「' .. s.name .. '」'
  end
  if s.tmuxPane and s.tmuxPane ~= vim.NIL then
    parts[#parts + 1] = 'tmux ' .. s.tmuxPane
  end
  parts[#parts + 1] = 'pid ' .. s.pid
  return table.concat(parts, '  ')
end

--- 让用户从 list 里选一个会话
function M.pick(list, cb)
  list = list or M.sessions()
  if #list == 0 then
    vim.notify(
      '没有运行中的 pi（pi 需要加载 nvim-env 的 pi 扩展）',
      vim.log.levels.WARN,
      { title = 'pi' }
    )
    return
  end
  vim.ui.select(list, {
    prompt = '选择 pi 会话',
    format_item = function(s)
      return (s.pid == chosen[cwd_key()] and '● ' or '  ') .. label(s)
    end,
  }, function(s)
    if s then
      chosen[cwd_key()] = s.pid
      if cb then
        cb(s)
      else
        vim.notify('已选择 pi：' .. label(s), vim.log.levels.INFO, { title = 'pi' })
      end
    end
  end)
end

--- 找到要通信的会话：当前工作目录下手动选过的 > 工作目录匹配的唯一最佳项 > 让用户选
function M.resolve(cb)
  local list = M.sessions()
  local key = cwd_key()
  for _, s in ipairs(list) do
    if s.pid == chosen[key] then
      return cb(s)
    end
  end
  chosen[key] = nil
  if #list == 0 then
    return M.pick(list)
  end
  local cwd = vim.fn.getcwd()
  local my_window = vim.env.TMUX_PANE and window_of(vim.env.TMUX_PANE)
  local best, best_score, ties = nil, 0, 0
  for _, s in ipairs(list) do
    local sc = score(s, cwd, my_window)
    if sc > best_score then
      best, best_score, ties = s, sc, 1
    elseif sc == best_score and sc > 0 then
      ties = ties + 1
    end
  end
  if best and ties == 1 then
    return cb(best)
  end
  M.pick(list, cb)
end

-- ── 通信 ─────────────────────────────────────────────────────────────────

--- 发一个请求，cb(err, response) 在主循环里调用
function M.request(s, msg, cb)
  local pipe = uv.new_pipe(false)
  local timer = uv.new_timer()
  local buf, done = '', false
  local function finish(err, res)
    if done then
      return
    end
    done = true
    timer:stop()
    timer:close()
    if not pipe:is_closing() then
      pipe:close()
    end
    vim.schedule(function()
      cb(err, res)
    end)
  end
  timer:start(3000, 0, function()
    finish('pi 没有响应')
  end)
  pipe:connect(s.socket, function(err)
    if err then
      return finish(err)
    end
    pipe:read_start(function(rerr, data)
      if rerr then
        return finish(rerr)
      end
      if not data then
        return finish('连接被 pi 关闭')
      end
      buf = buf .. data
      local nl = buf:find('\n', 1, true)
      if nl then
        local ok, res = pcall(vim.json.decode, buf:sub(1, nl - 1))
        finish(nil, ok and res or { ok = false, error = '无法解析 pi 的回复' })
      end
    end)
    pipe:write(vim.json.encode(msg) .. '\n')
  end)
end

--- 发给 pi。kind = 'send'（发送）或 'fill'（只填入输入框，并切到 pi 面板）。
--- text 可以是字符串，或 function(session) -> string（文件路径要相对 pi 的工作目录）
function M.deliver(kind, text)
  M.resolve(function(s)
    if type(text) == 'function' then
      text = text(s)
    end
    M.request(s, { type = kind, text = text }, function(err, res)
      if err or not (res and res.ok) then
        if chosen[cwd_key()] == s.pid then
          chosen[cwd_key()] = nil
        end
        vim.notify(
          '发给 pi 失败：' .. tostring(err or (res and res.error)),
          vim.log.levels.ERROR,
          { title = 'pi' }
        )
        return
      end
      if kind == 'fill' then
        if not focus(s) then
          vim.notify(
            '已填入 pi 输入框（不在同一个 tmux 里，无法自动切换）：' .. label(s),
            vim.log.levels.INFO,
            { title = 'pi' }
          )
        end
      else
        local msg = res.queued and '已排队（pi 正忙，结束后处理）' or '已发送'
        vim.notify(msg .. '：' .. label(s), vim.log.levels.INFO, { title = 'pi' })
      end
    end)
  end)
end

-- ── 上下文 ───────────────────────────────────────────────────────────────

--- 文件相对 base 目录的路径；不在 base 下时用绝对路径
local function relpath(file, base)
  file, base = real(file), real(base)
  return vim.fs.relpath(base, file) or file
end

local function buf_file(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' or vim.bo[buf].buftype ~= '' then
    vim.notify('当前 buffer 没有文件', vim.log.levels.WARN, { title = 'pi' })
    return nil
  end
  return vim.fs.normalize(name)
end

--- 可视模式的行范围（会退出可视模式），否则 nil
local function visual_range()
  local mode = vim.fn.mode()
  if not mode:match('^[vV\22]') then
    return nil
  end
  local a, b = vim.fn.line('v'), vim.fn.line('.')
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'nx', false)
  return math.min(a, b), math.max(a, b)
end

local function ref(path, l1, l2)
  if not l1 then
    return '@' .. path
  end
  return l1 == l2 and ('@%s:%d'):format(path, l1) or ('@%s:%d-%d'):format(path, l1, l2)
end

local function code_block(buf, l1, l2)
  local lines = vim.api.nvim_buf_get_lines(buf, l1 - 1, l2, false)
  local lang = vim.bo[buf].filetype
  return '```' .. lang .. '\n' .. table.concat(lines, '\n') .. '\n```'
end

local function diagnostics(buf, l1, l2)
  local S = vim.diagnostic.severity
  local items = {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    local line = d.lnum + 1
    if not l1 or (line >= l1 and line <= l2) then
      local code = vim.trim(vim.api.nvim_buf_get_lines(buf, d.lnum, d.lnum + 1, false)[1] or '')
      items[#items + 1] = ('- %d:%d %s %s%s\n  `%s`'):format(
        line,
        d.col + 1,
        S[d.severity] or '?',
        d.message:gsub('\n', ' '),
        d.source and (' (' .. d.source .. ')') or '',
        code
      )
    end
  end
  return items
end

-- ── 发送对话框 ───────────────────────────────────────────────────────────

--- 打开输入框。context 会接在输入内容后面一起发出。
function M.dialog(opts)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.b[buf].completion = false -- 不弹补全（<CR> / <C-e> 归对话框用）
  pcall(vim.treesitter.start, buf, 'markdown')
  local width = math.min(90, vim.o.columns - 6)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = 4,
    row = math.floor((vim.o.lines - 6) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = 'minimal',
    border = 'rounded',
    title = ' 发给 pi' .. (opts.title and ('（' .. opts.title .. '）') or '') .. ' ',
    title_pos = 'center',
    footer = ' <CR> 发送  <C-e> 只填入  <Esc> 取消 ',
    footer_pos = 'center',
  })
  vim.wo[win].wrap = true
  if opts.default then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { opts.default })
  end

  local function close()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
    vim.cmd('stopinsert')
  end
  local function submit(kind)
    local prompt = vim.trim(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n'))
    close()
    local parts = {}
    if prompt ~= '' then
      parts[#parts + 1] = prompt
    end
    if kind == 'send' and prompt == '' then
      vim.notify('内容为空，没有发送', vim.log.levels.WARN, { title = 'pi' })
      return
    end
    M.deliver(kind, function(s)
      local ctx = opts.context and opts.context(s)
      if ctx and ctx ~= '' then
        parts[#parts + 1] = ctx
      end
      return table.concat(parts, '\n\n')
    end)
  end

  local function map(modes, lhs, fn, desc)
    vim.keymap.set(modes, lhs, fn, { buffer = buf, nowait = true, desc = desc })
  end
  map({ 'n', 'i' }, '<CR>', function()
    submit('send')
  end, '发送')
  map({ 'n', 'i' }, '<C-e>', function()
    submit('fill')
  end, '只填入 pi 输入框')
  map({ 'n', 'i' }, '<Esc>', close, '取消')
  map('n', 'q', close, '取消')
  -- 换行：Alacritty 的 Shift+Enter 发的是 <M-CR>
  map('i', '<M-CR>', '<CR>', '换行')
  map('i', '<S-CR>', '<CR>', '换行')
  vim.cmd('startinsert!')
  return buf, win
end

function M.ask()
  local src = vim.api.nvim_get_current_buf()
  local l1, l2 = visual_range()
  local name = vim.api.nvim_buf_get_name(src)
  local file = (name ~= '' and vim.bo[src].buftype == '') and vim.fs.normalize(name) or nil
  if not file then
    return M.dialog({})
  end
  local code = l1 and code_block(src, l1, l2)
  M.dialog({
    title = ref(relpath(file, vim.fn.getcwd()), l1, l2):sub(2),
    context = function(s)
      local r = ref(relpath(file, s.cwd), l1, l2)
      return code and (r .. '\n' .. code) or r
    end,
  })
end

function M.send_file()
  local l1, l2 = visual_range()
  local file = buf_file(0)
  if file then
    M.deliver('fill', function(s)
      return ref(relpath(file, s.cwd), l1, l2)
    end)
  end
end

function M.send_diagnostics()
  local src = vim.api.nvim_get_current_buf()
  local l1, l2 = visual_range()
  local file = buf_file(src)
  if not file then
    return
  end
  local items = diagnostics(src, l1, l2)
  if #items == 0 then
    vim.notify(
      l1 and '选中范围内没有诊断' or '当前文件没有诊断',
      vim.log.levels.INFO,
      { title = 'pi' }
    )
    return
  end
  M.dialog({
    title = ('%d 条诊断'):format(#items),
    default = '修复这些诊断问题：',
    context = function(s)
      return ref(relpath(file, s.cwd)) .. ' 的诊断：\n' .. table.concat(items, '\n')
    end,
  })
end

function M.setup()
  local function map(lhs, fn, desc)
    vim.keymap.set({ 'n', 'x' }, lhs, fn, { desc = desc })
  end
  map('<leader>aa', M.ask, 'pi：发送对话框')
  map('<leader>af', M.send_file, 'pi：填入文件路径')
  map('<leader>ad', M.send_diagnostics, 'pi：发送诊断')
  vim.keymap.set('n', '<leader>as', function()
    M.pick()
  end, { desc = 'pi：选择会话' })
end

return M
