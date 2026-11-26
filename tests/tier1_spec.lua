-- 第 1 层自检：NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/tier1_spec.lua'
-- 逐项检查键位语义，结果输出到 stdout，失败时以非零状态退出。
local results, failed = {}, 0

-- -c 命令在 VimEnter 之前执行；推迟到主循环，确保 VimEnter 里的设置已生效
vim.schedule(function()
  local function check(name, ok, detail)
    if not ok then
      failed = failed + 1
    end
    results[#results + 1] = (ok and 'PASS ' or 'FAIL ') .. name .. (ok and '' or ('  -> ' .. tostring(detail)))
  end

  --- 在临时 buffer 中执行按键（remap，模拟用户输入），返回 buffer 内容和光标
  local function run(lines, cursor, keys)
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.bo[buf].buftype = ''
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(0, cursor)
    vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local cur = vim.api.nvim_win_get_cursor(0)
    vim.cmd('stopinsert')
    vim.api.nvim_buf_delete(buf, { force = true })
    return out, cur
  end

  local lines10 = {}
  for n = 1, 10 do
    lines10[n] = 'line' .. n
  end

  -- 移动
  local _, c = run(lines10, { 5, 0 }, 'i')
  check('n i = 上', c[1] == 4, c[1])
  _, c = run(lines10, { 5, 0 }, 'I')
  check('n I = 上 4 行', c[1] == 1, c[1])
  _, c = run(lines10, { 5, 0 }, 'J')
  check('n J = 下 4 行', c[1] == 9, c[1])
  _, c = run({ '    foo bar' }, { 1, 8 }, 'H')
  check('n H = ^', c[2] == 4, c[2])
  _, c = run({ 'foo bar' }, { 1, 0 }, 'L')
  check('n L = $', c[2] == 6, c[2])

  -- 插入
  local out = run({ 'abc' }, { 1, 1 }, 'kX<Esc>')
  check('n k = 插入', out[1] == 'aXbc', out[1])
  out = run({ '  abc' }, { 1, 4 }, 'KX<Esc>')
  check('n K = 行首插入', out[1] == '  Xabc', out[1])
  out = run({ 'abc' }, { 1, 0 }, 'kXjj')
  check('jj 退出插入', out[1] == 'Xabc' and vim.fn.mode() == 'n', out[1])

  -- 操作符后保持原生：yiw、di(、ci"；可视模式 k = inner
  out = run({ 'foo(bar, baz) end' }, { 1, 5 }, 'di(')
  check('o di( 删除括号内', out[1] == 'foo() end', out[1])
  out = run({ 'hello world' }, { 1, 1 }, 'ciwX<Esc>')
  check('o ciw 修改单词', out[1] == 'X world', out[1])
  out = run({ 'hello world' }, { 1, 1 }, 'yiwP')
  check('o yiw 复制单词', out[1] == 'hellohello world', out[1])
  out = run({ 'say "hi there" ok' }, { 1, 6 }, 'yi"P')
  check('o yi" 复制引号内', out[1] == 'say "hi therehi there" ok', out[1])
  out = run({ 'foo(bar) x' }, { 1, 5 }, 'da(')
  check('o da( 不变', out[1] == 'foo x', out[1])
  out = run(lines10, { 5, 0 }, 'dk')
  check('o dk 删当前行和上一行', #out == 8 and out[4] == 'line6', out[4])
  out = run({ 'hello world' }, { 1, 1 }, 'vkwd')
  check('x vkw 选中单词', out[1] == ' world', out[1])
  out = run({ 'f(a, b) z' }, { 1, 3 }, 'vk(d')
  check('x vk( 选中括号内', out[1] == 'f() z', out[1])

  -- 可视模式 i 向上
  out = run(lines10, { 5, 0 }, 'Vid')
  check('x i = 上', #out == 8 and out[4] == 'line6', out[4])

  -- 常用编辑
  out = run({ 'foo bar' }, { 1, 1 }, 'ccX<Esc>')
  check('cc = ciw', out[1] == 'X bar', out[1])
  out = run({ 'call(a, b)' }, { 1, 0 }, 'cdx<Esc>')
  check('cd 修改括号参数', out[1] == 'call(x)', out[1])
  out = run({ 'n = 5' }, { 1, 4 }, '+')
  check('+ 数字加', out[1] == 'n = 6', out[1])
  out = run({ 'n = 5' }, { 1, 4 }, '-')
  check('- 数字减', out[1] == 'n = 4', out[1])
  out = run({ 'x = true' }, { 1, 5 }, 'tt')
  check('tt true->false', out[1] == 'x = false', out[1])
  out = run({ 'getMaxWidth()' }, { 1, 3 }, 'tt')
  check('tt 驼峰 getMaxWidth->getMinWidth', out[1] == 'getMinWidth()', out[1])
  out = run({ 'var g GameObject' }, { 1, 8 }, 'tt')
  check('tt GameObject->TransForm', out[1] == 'var g TransForm', out[1])
  out = run({ 'ENABLE it' }, { 1, 0 }, 'tt')
  check('tt 大写 ENABLE->DISABLE', out[1] == 'DISABLE it', out[1])
  _, c = run({ 'a = (( foo' }, { 1, 0 }, 'W')
  check('W 跳到下一个字母数字', c[2] == 7, c[2])
  vim.fn.setreg('0', 'NEW')
  out = run({ 'old word' }, { 1, 1 }, 'rr')
  check('rr 用寄存器 0 替换', out[1] == 'NEW word', out[1])
  vim.fn.setreg('"', 'keep')
  out = run({ 'aaa bbb' }, { 1, 0 }, 'vkwp')
  check('x p 粘贴不覆盖寄存器', out[1] == 'keep bbb' and vim.fn.getreg('"') == 'keep', vim.fn.getreg('"'))

  -- 映射存在性
  local function has_map(mode, lhs)
    return vim.fn.maparg(lhs, mode) ~= ''
  end
  check('x kn 存在（treesitter inner 已迁移）', has_map('x', 'kn'), 'missing')
  check('x in 已删除', not has_map('x', 'in'), 'still mapped')
  check('o in 保留（原生写法）', has_map('o', 'in'), 'missing')
  for _, lhs in ipairs({
    '<leader>ff',
    '<leader>fw',
    '<leader>fb',
    '<leader>fo',
    '<leader>fz',
    '<leader>fh',
    '<leader>fp',
    '<leader>ma',
    '<leader>e',
    '<leader>fe',
    '<leader>x',
    '<leader>u',
    '<C-f>',
    'S',
    '<leader>h',
    '<leader>i',
  }) do
    check('映射 ' .. lhs, has_map('n', lhs), 'missing')
  end
  check('q 普通模式', has_map('n', 'q'), 'missing')
  check('<leader>q 录宏', vim.fn.maparg('<leader>q', 'n') == 'q', vim.fn.maparg('<leader>q', 'n'))

  -- 选项
  check('undofile', vim.o.undofile, vim.o.undofile)
  check('clipboard 隔离', vim.o.clipboard == '', vim.o.clipboard)
  check('cmdheight=1', vim.o.cmdheight == 1, vim.o.cmdheight)
  check('colorscheme nord', vim.g.colors_name == 'nord', vim.g.colors_name)
  check(
    'Normal 透明',
    vim.api.nvim_get_hl(0, { name = 'Normal' }).bg == nil,
    vim.api.nvim_get_hl(0, { name = 'Normal' }).bg
  )
  check('NormalFloat 实色', vim.api.nvim_get_hl(0, { name = 'NormalFloat' }).bg ~= nil, 'nil')
  check('filetype plugin on', vim.fn.exists('did_load_ftplugin') == 1, 'off')
  check('syntax on', vim.fn.exists('syntax_on') == 1, 'off')
  check('matchit 已加载', vim.fn.exists('loaded_matchit') == 1, 'off')

  -- treesitter
  vim.cmd('enew')
  vim.bo.filetype = 'lua'
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local x = { a = 1 }' })
  check('lua treesitter 高亮', vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] ~= nil, 'inactive')

  -- 回车扩选（普通文件中）
  local function sel(cursor, keys)
    vim.api.nvim_win_set_cursor(0, cursor)
    vim.fn.setreg('s', '')
    vim.api.nvim_feedkeys(vim.keycode(keys .. '"sy'), 'mx', false)
    return vim.fn.getreg('s')
  end
  vim.bo.buftype = ''
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local x = { a = 1, b = foo(2) }' })
  vim.treesitter.get_parser(0):parse()
  local s1 = sel({ 1, 25 }, '<CR>')
  local s2 = sel({ 1, 25 }, '<CR><CR>')
  local s3 = sel({ 1, 25 }, '<CR><CR><BS>')
  check('<CR> 扩选一次', s1 == 'foo', s1)
  check('<CR><CR> 继续扩大', #s2 > #s1, s2)
  check('<BS> 缩小', s3 == s1, s3)

  -- 特殊 buffer 中 <CR> 保持原样（quickfix）
  vim.fn.setqflist({ { filename = 'a.txt', lnum = 1, text = 'x' } })
  vim.cmd('copen')
  check(
    'quickfix 中 <CR> 不被扩选占用',
    vim.bo.buftype == 'quickfix' and vim.fn.maparg('<CR>', 'n') ~= '',
    'n/a'
  )
  vim.api.nvim_feedkeys(vim.keycode('q'), 'mx', false)
  check('quickfix 中 q 关闭窗口', vim.bo.buftype ~= 'quickfix', vim.bo.buftype)

  -- 启动消息中的错误
  local msgs = vim.api.nvim_exec2('messages', { output = true }).output
  check('启动无报错', not msgs:match('E%d+:') and not msgs:match('Error'), msgs)

  io.stdout:write(table.concat(results, '\n') .. '\n' .. string.format('\n%d checks, %d failed\n', #results, failed))
  vim.cmd(failed == 0 and 'qa!' or 'cq!')
end)
