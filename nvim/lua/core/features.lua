-- 小功能：tt 切换反义词、W 跳到下一个字母数字、q 智能关闭
local M = {}

-- ── tt：切换反义词 ────────────────────────────────────────────────

local pairs_list = {
  { '!', '！' },
  { ',', '，' },
  { '.', '。' },
  { 'from', 'to' },
  { 'yes', 'no' },
  { 'on', 'off' },
  { 'down', 'up' },
  { 'left', 'right' },
  { 'top', 'bottom' },
  { 'this', 'base' },
  { 'read', 'write' },
  { 'row', 'column' },
  { 'rows', 'columns' },
  { 'focus', 'blur' },
  { 'lower', 'upper' },
  { 'odd', 'even' },
  { 'before', 'after' },
  { 'max', 'min' },
  { 'prev', 'next' },
  { 'true', 'false' },
  { 'enable', 'disable' },
  { 'enabled', 'disabled' },
  { 'user', 'pwd' },
  { 'width', 'height' },
  { 'horizontal', 'vertical' },
  { 'username', 'password' },
  { 'public', 'private' },
  { 'int', 'integer' },
  { 'gameobject', 'transform' },
  { '左', '右' },
  { '上', '下' },
  { '水平', '垂直' },
  { '1', '0' },
}

local dict = {}
for _, p in ipairs(pairs_list) do
  dict[p[1]] = p[2]
  dict[p[2]] = p[1]
end

-- 大小写形态：lower / UPPER / Title / camel 片段首字母
local function case_of(s)
  if not s:match('%a') then
    return 'none'
  elseif s == s:lower() then
    return 'lower'
  elseif s == s:upper() and #s > 1 then
    return 'upper'
  elseif s:match('^%u') then
    return 'title'
  end
  return 'mixed'
end

local special_case = { gameobject = 'GameObject', transform = 'TransForm' }

local function apply_case(word, case)
  if special_case[word] and (case == 'title' or case == 'mixed') then
    return special_case[word]
  elseif case == 'upper' then
    return word:upper()
  elseif case == 'title' then
    return word:sub(1, 1):upper() .. word:sub(2)
  end
  return word
end

local function toggle_piece(piece)
  local case = case_of(piece)
  local key = case == 'none' and piece or piece:lower()
  local res = dict[key]
  return res and apply_case(res, case) or nil
end

--- 切换光标下的单词；驼峰写法时切换其中第一个能匹配的片段（getMaxWidth -> getMinWidth）。
function M.toggle_word()
  local line = vim.api.nvim_get_current_line()
  local col = vim.fn.col('.') -- 1-based
  -- 找到光标所在的单词范围（字母数字下划线或单个非空白符号/中文）
  local s, e
  local pos = 1
  while true do
    local a, b = line:find('[%w_]+', pos)
    if not a then
      break
    end
    if a <= col and col <= b then
      s, e = a, b
      break
    end
    pos = b + 1
  end
  if not s then
    -- 非单词字符（标点、中文）：按 <cword> 在光标附近匹配
    local cword = vim.fn.expand('<cword>')
    if cword == '' then
      return
    end
    local start = math.max(1, col - #cword + 1)
    local a = line:find(cword, start, true)
    if not a or a > col then
      return
    end
    s, e = a, a + #cword - 1
  end

  local word = line:sub(s, e)
  local new = toggle_piece(word)
  if not new and word:match('%u') then
    -- 驼峰：拆成片段逐个尝试
    local pieces = {}
    for piece in word:gsub('(%u)', '\1%1'):gmatch('[^\1]+') do
      pieces[#pieces + 1] = piece
    end
    for i, piece in ipairs(pieces) do
      local t = toggle_piece(piece)
      if t then
        if i > 1 and t:match('^%l') then
          t = t:sub(1, 1):upper() .. t:sub(2)
        end
        pieces[i] = t
        new = table.concat(pieces)
        break
      end
    end
  end
  if new then
    vim.api.nvim_set_current_line(line:sub(1, s - 1) .. new .. line:sub(e + 1))
  end
end

-- ── W：跳到下一个以字母数字开头的单词 ─────────────────────────────

function M.next_alnum_word()
  for _ = 1, vim.v.count1 do
    local last = vim.api.nvim_win_get_cursor(0)
    repeat
      vim.cmd('normal! w')
      local cur = vim.api.nvim_win_get_cursor(0)
      local ch = vim.api.nvim_get_current_line():sub(cur[2] + 1, cur[2] + 1)
      local stuck = cur[1] == last[1] and cur[2] == last[2]
      last = cur
    until ch:match('%w') or stuck
  end
end

-- ── q：智能关闭 ────────────────────────────────────────────────────

--- 特殊窗口（帮助、quickfix、插件面板）直接关闭窗口；
--- 普通文件关闭 buffer，只剩一个 buffer 时退出。
function M.smart_close()
  if vim.bo.buftype ~= '' then
    if #vim.api.nvim_list_wins() > 1 then
      vim.cmd('close')
    else
      vim.cmd('quit')
    end
    return
  end
  local listed = vim.fn.getbufinfo({ buflisted = 1 })
  if #listed > 1 then
    M.buf_delete()
  else
    vim.cmd('quit')
  end
end

--- 关闭当前 buffer 但保留窗口布局
function M.buf_delete()
  local ok, snacks = pcall(require, 'snacks')
  if ok then
    snacks.bufdelete()
  else
    vim.cmd('bdelete')
  end
end

return M
