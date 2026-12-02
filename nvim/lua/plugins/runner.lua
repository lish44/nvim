-- 运行 / 测试：Go 和 C# 共用一套键，按当前文件类型分派。
--   <leader>rr 运行  <leader>rs 停止  <leader>rb 构建
--   <leader>tt 光标处的测试  <leader>tf 当前文件的测试  <leader>tc 覆盖率  <leader>tl 重跑上次
-- 输出在底部的终端窗口里，窗口里按 q 停止并关闭。
-- 没选的语言（vim.g.nvim_env.langs）按这些键时提示去安装。
local env = require('core.env')

local M = { tier = 2, specs = {} }

-- ── 终端窗口 ───────────────────────────────────────────────────────────────

local term = { buf = nil, win = nil, job = nil }

function M.stop()
  if term.job then
    pcall(vim.fn.jobstop, term.job)
    term.job = nil
  end
end

function M.close()
  M.stop()
  if term.win and vim.api.nvim_win_is_valid(term.win) then
    pcall(vim.api.nvim_win_close, term.win, true)
  end
  if term.buf and vim.api.nvim_buf_is_valid(term.buf) then
    pcall(vim.api.nvim_buf_delete, term.buf, { force = true })
  end
  term = {}
end

--- 在底部终端里运行命令（会先关掉上一次的）
---@param cmd string[]
---@param cwd string
function M.run_cmd(cmd, cwd)
  M.close()
  local src_win = vim.api.nvim_get_current_win()
  vim.cmd('botright 12new')
  term.win = vim.api.nvim_get_current_win()
  term.buf = vim.api.nvim_get_current_buf()
  vim.bo[term.buf].buflisted = false
  local label = table.concat(cmd, ' ')
  term.job = vim.fn.jobstart(cmd, {
    term = true,
    cwd = cwd,
    on_exit = function(_, code)
      term.job = nil
      vim.schedule(function()
        local level = code == 0 and vim.log.levels.INFO or vim.log.levels.WARN
        vim.notify(('%s\n退出码 %d'):format(label, code), level, { title = '运行' })
      end)
    end,
  })
  for _, mode in ipairs({ 'n', 't' }) do
    vim.keymap.set(mode, 'q', M.close, { buffer = term.buf, nowait = true, desc = '停止并关闭' })
  end
  vim.cmd('normal! G')
  vim.api.nvim_set_current_win(src_win)
end

-- ── 工具 ──────────────────────────────────────────────────────────────────

local function file()
  return vim.api.nvim_buf_get_name(0)
end

--- 光标所在的、类型属于 types 的最近祖先节点
local function enclosing(types)
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if parser then
    parser:parse() -- 确保语法树是最新的（刚打开或刚修改时可能还没解析）
  end
  local ok, node = pcall(vim.treesitter.get_node)
  if not ok then
    return nil
  end
  while node do
    if types[node:type()] then
      return node
    end
    node = node:parent()
  end
end

local function node_name(node)
  local n = node and node:field('name')[1]
  return n and vim.treesitter.get_node_text(n, 0) or nil
end

--- 当前 buffer 里所有类型属于 types 的节点的名字
local function all_names(types, pred)
  local parser = vim.treesitter.get_parser(0)
  if not parser then
    return {}
  end
  local out = {}
  local function walk(node)
    if types[node:type()] then
      local name = node_name(node)
      if name and (not pred or pred(name, node)) then
        out[#out + 1] = name
      end
    end
    for child in node:iter_children() do
      walk(child)
    end
  end
  walk(parser:parse()[1]:root())
  return out
end

-- ── Go ────────────────────────────────────────────────────────────────────

local go = {}

local function go_is_test(name)
  return name:match('^Test') or name:match('^Benchmark') or name:match('^Example') or name:match('^Fuzz')
end

function go.run()
  M.run_cmd({ 'go', 'run', '.' }, vim.fs.dirname(file()))
end

function go.build()
  M.run_cmd({ 'go', 'build', './...' }, vim.fs.root(0, 'go.mod') or vim.fn.getcwd())
end

local function go_test(names)
  local cmd = { 'go', 'test', '-v', '-count=1' }
  if names and #names > 0 then
    vim.list_extend(cmd, { '-run', '^(' .. table.concat(names, '|') .. ')$' })
  end
  cmd[#cmd + 1] = '.'
  return cmd, vim.fs.dirname(file())
end

function go.test_nearest()
  local name = node_name(enclosing({ function_declaration = true }))
  if not name or not go_is_test(name) then
    vim.notify('光标不在测试函数里，改为运行当前包的测试', vim.log.levels.INFO)
    return go_test()
  end
  return go_test({ name })
end

function go.test_file()
  local names = all_names({ function_declaration = true }, go_is_test)
  if #names == 0 then
    vim.notify('当前文件没有测试函数', vim.log.levels.WARN)
    return nil
  end
  return go_test(names)
end

function go.coverage()
  return { 'go', 'test', '-cover', '-count=1', '.' }, vim.fs.dirname(file())
end

function go.debug_project()
  local dir = vim.fs.dirname(file())
  require('dap').run({
    type = 'go',
    name = 'Debug Package',
    request = 'launch',
    program = dir,
    cwd = dir,
    dlvCwd = dir, -- delve 在这个目录里执行 go build（默认是 nvim 的工作目录，可能不在模块内）
    outputMode = 'remote',
  })
end

function go.debug_test()
  require('dap-go').debug_test()
end

-- ── C# ────────────────────────────────────────────────────────────────────

local cs = {}

--- 离当前文件最近的 .csproj
function M.cs_project()
  local found = vim.fs.find(function(name)
    return name:match('%.csproj$') ~= nil
  end, { upward = true, path = vim.fs.dirname(file()), type = 'file', limit = 1 })
  return found[1]
end

local function need_project()
  local proj = M.cs_project()
  if not proj then
    vim.notify('找不到 .csproj', vim.log.levels.WARN)
  end
  return proj
end

function cs.run()
  local proj = need_project()
  if proj then
    M.run_cmd({ 'dotnet', 'run', '--project', proj }, vim.fs.dirname(proj))
  end
end

function cs.build()
  local root = vim.fs.root(0, function(name)
    return name:match('%.slnx?$') ~= nil
  end)
  local proj = M.cs_project()
  M.run_cmd({ 'dotnet', 'build' }, root or (proj and vim.fs.dirname(proj)) or vim.fn.getcwd())
end

local cs_types = { class_declaration = true, record_declaration = true, struct_declaration = true }
local cs_ns = { namespace_declaration = true, file_scoped_namespace_declaration = true }

--- 完整的类名（命名空间.外层类.类）
local function cs_class_path(node)
  local parts = {}
  while node do
    if cs_types[node:type()] or cs_ns[node:type()] then
      table.insert(parts, 1, node_name(node))
    end
    node = node:parent()
  end
  -- 文件级命名空间不是祖先节点，单独找
  if #parts > 0 then
    for _, ns in ipairs(all_names({ file_scoped_namespace_declaration = true })) do
      table.insert(parts, 1, ns)
    end
  end
  return table.concat(parts, '.')
end

local function cs_test(filter)
  local proj = need_project()
  if not proj then
    return nil
  end
  local cmd = { 'dotnet', 'test', proj }
  if filter then
    vim.list_extend(cmd, { '--filter', 'FullyQualifiedName~' .. filter })
  end
  return cmd, vim.fs.dirname(proj)
end

function cs.test_nearest()
  local method = enclosing({ method_declaration = true })
  if not method then
    vim.notify('光标不在测试方法里，改为运行当前项目的测试', vim.log.levels.INFO)
    return cs_test()
  end
  return cs_test(cs_class_path(method:parent()) .. '.' .. node_name(method))
end

function cs.test_file()
  local cls = enclosing(cs_types)
  if not cls then
    -- 光标不在类里：取文件里的第一个类
    local parser = vim.treesitter.get_parser(0, 'c_sharp', { error = false })
    local q = vim.treesitter.query.parse('c_sharp', '(class_declaration) @c')
    for _, n in parser and q:iter_captures(parser:parse()[1]:root(), 0) or function() end do
      cls = n
      break
    end
  end
  return cs_test(cls and cs_class_path(cls) or nil)
end

function cs.coverage()
  local cmd, cwd = cs_test()
  if cmd then
    cmd[#cmd + 1] = '--collect:XPlat Code Coverage'
  end
  return cmd, cwd
end

--- 同步构建当前项目并返回 dll 路径（给 dap 的 program 用）
function M.cs_build_for_debug()
  local proj = need_project()
  if not proj then
    return nil
  end
  vim.notify('正在构建 ' .. vim.fs.basename(proj) .. ' ...', vim.log.levels.INFO)
  local res = vim.system({ 'dotnet', 'build', proj, '-c', 'Debug', '-getProperty:TargetPath' }, { text = true }):wait()
  if res.code ~= 0 then
    vim.notify('构建失败\n' .. (res.stdout or '') .. (res.stderr or ''), vim.log.levels.ERROR)
    return nil
  end
  local dll = vim.trim(res.stdout or '')
  if dll == '' or not vim.uv.fs_stat(dll) then
    vim.notify('找不到构建产物：' .. dll, vim.log.levels.ERROR)
    return nil
  end
  return dll
end

function cs.debug_project()
  -- Unity 项目：附加到 Unity 编辑器（第 3 层）
  local ok, unity = pcall(require, 'plugins.unity')
  if ok and unity.root(0) then
    if require('core.env').has(3) then
      return unity.attach()
    end
    vim.notify('Unity 调试在第 3 层', vim.log.levels.WARN)
    return
  end
  require('dap').run(require('dap').configurations.cs[1])
end

function cs.debug_test()
  -- 让 roslyn 启动测试进程并请求附加调试器（roslyn.nvim 会用 dap 的 coreclr 适配器附加）
  local client = vim.lsp.get_clients({ bufnr = 0, name = 'roslyn' })[1]
  if not client then
    vim.notify('roslyn 还没启动', vim.log.levels.WARN)
    return
  end
  local node = enclosing({ method_declaration = true }) or enclosing(cs_types)
  if not node then
    vim.notify('光标不在测试方法或测试类里', vim.log.levels.WARN)
    return
  end
  local sr, sc, er, ec = node:range()
  require('roslyn.testing').run(client, {
    textDocument = vim.lsp.util.make_text_document_params(0),
    range = { start = { line = sr, character = sc }, ['end'] = { line = er, character = ec } },
    attachDebugger = true,
  })
end

-- ── 分派 ──────────────────────────────────────────────────────────────────

local langs = {}
if env.lang('go') then
  langs.go = go
end
if env.lang('cs') then
  langs.cs = cs
end
-- 选了对应语言时这些文件类型有运行 / 测试 / 调试功能（markdown 预览在第 3 层）
local would_support = { go = true, cs = true, markdown = env.has(3) }

--- 其他模块注册文件类型（如 markdown 的 <leader>rr 预览）。impl 里缺的操作会提示不支持。
function M.register(ft, impl)
  langs[ft] = impl
end

local function lang(fn_name)
  local l = langs[vim.bo.filetype]
  if not l and would_support[vim.bo.filetype] and not env.need_lang() then
    return nil
  end
  if not (l and l[fn_name]) then
    vim.notify('当前文件类型不支持这个操作：' .. vim.bo.filetype, vim.log.levels.WARN)
    return nil
  end
  return l
end

local last_test -- { cmd, cwd }

local function test_with(fn_name)
  return function()
    local l = lang(fn_name)
    if not l then
      return
    end
    local cmd, cwd = l[fn_name]()
    if cmd then
      last_test = { cmd, cwd }
      M.run_cmd(cmd, cwd)
    end
  end
end

local function call(fn_name)
  return function()
    local l = lang(fn_name)
    if l then
      l[fn_name]()
    end
  end
end

M.debug_project = call('debug_project')
M.debug_test = call('debug_test')

function M.setup()
  local function map(lhs, rhs, desc)
    vim.keymap.set('n', lhs, rhs, { silent = true, desc = desc })
  end
  map('<leader>rr', call('run'), '运行')
  map('<leader>rs', function()
    local l = langs[vim.bo.filetype]
    if l and l.stop then
      l.stop()
    else
      M.close()
    end
  end, '停止运行')
  map('<leader>rb', call('build'), '构建')
  map('<leader>tt', test_with('test_nearest'), '光标处的测试')
  map('<leader>tf', test_with('test_file'), '当前文件的测试')
  map('<leader>tc', test_with('coverage'), '覆盖率')
  map('<leader>tl', function()
    if last_test then
      M.run_cmd(last_test[1], last_test[2])
    else
      vim.notify('还没有运行过测试', vim.log.levels.INFO)
    end
  end, '重跑上次的测试')
end

return M
