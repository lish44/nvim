local group = vim.api.nvim_create_augroup('nvim_env', { clear = true })
local au = function(event, opts)
  opts.group = group
  vim.api.nvim_create_autocmd(event, opts)
end

-- 外部修改（如 pi 改了文件）自动重新加载。
-- tmux 需要 focus-events on 才能在切回 pane 时触发 FocusGained。
-- buffer 有未保存修改且文件被外部改动时，nvim 会提示冲突（W12），不会自动覆盖。
au({ 'FocusGained', 'BufEnter', 'CursorHold', 'TermLeave' }, {
  callback = function()
    if vim.fn.mode() ~= 'c' and vim.fn.getcmdwintype() == '' then
      vim.cmd('silent! checktime')
    end
  end,
})
au('FileChangedShellPost', {
  callback = function(ev)
    vim.notify(
      '文件已被外部修改，已重新加载：' .. vim.fn.fnamemodify(ev.file, ':~:.'),
      vim.log.levels.INFO
    )
  end,
})

-- 打开文件时回到上次的光标位置
au('BufReadPost', {
  callback = function(ev)
    local ft = vim.bo[ev.buf].filetype
    if ft == 'gitcommit' or ft == 'gitrebase' or vim.b[ev.buf].nvim_env_restored then
      return
    end
    vim.b[ev.buf].nvim_env_restored = true
    local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
    if mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(ev.buf) then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- 复制时短暂高亮
au('TextYankPost', {
  callback = function()
    vim.hl.on_yank({ timeout = 150 })
  end,
})

-- 启动时切换工作目录：参数是目录就进入它；是文件就进入它所在的项目根目录。
-- 之后跳转（包括 gd 进依赖）不再切换，只有 <leader>fp 选项目时切换。
au('VimEnter', {
  once = true,
  callback = function()
    local arg = vim.fn.argv(0)
    if type(arg) ~= 'string' or arg == '' then
      return
    end
    local path = vim.fs.normalize(vim.fn.fnamemodify(arg, ':p'))
    local dir
    if vim.fn.isdirectory(path) == 1 then
      dir = path
    else
      -- go.work 优先；其次最近的 go.mod / .git / *.sln
      local marker = function(name)
        return name == 'go.mod' or name == '.git' or name:match('%.slnx?$') ~= nil
      end
      dir = vim.fs.root(path, { 'go.work', marker })
    end
    if dir then
      vim.fn.chdir(dir)
    end
  end,
})

-- 窗口大小变化时均分
au('VimResized', { command = 'wincmd =' })
