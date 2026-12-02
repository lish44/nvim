-- Markdown：render-markdown 在普通模式下渲染（光标所在行显示原文）；live-preview 浏览器实时预览（<leader>rr 开 / <leader>rs 关，
-- 纯 Lua 实现，不需要 node）；bullets.vim 列表自动续写和编号；沿用旧配置的 , 片段（只在 markdown buffer 里生效）。
local env = require('core.env')

-- bullets.vim 在加载时读取这个变量，必须在插件加载前设置
vim.g.bullets_enabled_file_types = { 'markdown', 'text', 'gitcommit' }

local M = {
  tier = 3,
  lang = 'markdown',
  specs = {
    { src = 'https://github.com/MeanderingProgrammer/render-markdown.nvim', version = vim.version.range('*') },
    { src = 'https://github.com/brianhuster/live-preview.nvim', version = vim.version.range('*') },
    'https://github.com/bullets-vim/bullets.vim',
  },
}

-- 插入模式片段：<++> 是占位符，,m 跳到下一个占位符
-- 右侧按原生按键解释（noremap），不受 i/k 对调影响
M.insert_snippets = {
  { ',m', '<Esc>/<++><CR>:nohlsearch<CR>c4l', '下一个占位符' },
  { ',n', '---<CR><CR>', '分隔线' },
  { ',b', '**** <++><Esc>F*hi', '粗体' },
  { ',s', '~~~~ <++><Esc>F~hi', '删除线' },
  { ',i', '** <++><Esc>F*i', '斜体' },
  { ',d', '`` <++><Esc>F`i', '行内代码' },
  { ',c', '```<CR><++><CR>```<CR><CR><++><Esc>4kA', '代码块' },
  { ',p', '![](../pic/<++>) <++><Esc>F[a', '图片' },
  { ',a', '[](<++>) <++><Esc>F[a', '链接' },
  { ',l', '--------<CR>', '横线' },
  { ',z', '[]()[<++>](<++>)<Esc>F(;a', '双链接' },
  { ',1', '#<Space><CR><++><Esc>kA', '一级标题' },
  { ',2', '##<Space><CR><++><Esc>kA', '二级标题' },
  { ',3', '###<Space><CR><++><Esc>kA', '三级标题' },
  { ',4', '####<Space><CR><++><Esc>kA', '四级标题' },
  { ',5', '#####<Space><CR><++><Esc>kA', '五级标题' },
  { ',6', '######<Space><CR><++><Esc>kA', '六级标题' },
  { ',R', '<font color=#bf616a></font><Space><++><Esc>2F<i', '红色' },
  { ',G', '<font color=#a3be8c></font><Space><++><Esc>2F<i', '绿色' },
  { ',B', '<font color=#81a1c1></font><Space><++><Esc>2F<i', '蓝色' },
  { ',Y', '<font color=#ebcb8b></font><Space><++><Esc>2F<i', '黄色' },
  { ',M', '<font color=#b48ead></font><Space><++><Esc>2F<i', '紫色' },
  { ',N', '<font color=#3b4252></font><Space><++><Esc>2F<i', '深灰' },
  { ',k', '<kbd></kbd><++><Esc>F<;i', '按键' },
  { ',r', '[return](./index.md)', '返回目录' },
  { ',t', ':-------:', '表格居中' },
}

-- 可视模式：给选中内容加标记
M.visual_snippets = {
  { ',b', 's**<Esc>pa**<Esc>', '粗体' },
  { ',s', 's~~<Esc>pa~~<Esc>', '删除线' },
  { ',i', 's*<Esc>pa*<Esc>', '斜体' },
  { ',d', 's`<Esc>pa`<Esc>', '行内代码' },
  { ',R', 's<font color=#bf616a><Esc>pa</font><Esc>', '红色' },
  { ',G', 's<font color=#a3be8c><Esc>pa</font><Esc>', '绿色' },
  { ',B', 's<font color=#81a1c1><Esc>pa</font><Esc>', '蓝色' },
  { ',Y', 's<font color=#ebcb8b><Esc>pa</font><Esc>', '黄色' },
  { ',M', 's<font color=#b48ead><Esc>pa</font><Esc>', '紫色' },
}

local function buffer_snippets(buf)
  for _, s in ipairs(M.insert_snippets) do
    vim.keymap.set('i', s[1], s[2], { buffer = buf, silent = true, desc = s[3] })
  end
  for _, s in ipairs(M.visual_snippets) do
    vim.keymap.set('x', s[1], s[2], { buffer = buf, silent = true, desc = s[3] })
  end
end

local function render_opts()
  local opts = { file_types = { 'markdown' } }
  if not env.icons then
    opts.heading = { icons = { '# ', '## ', '### ', '#### ', '##### ', '###### ' } }
    opts.bullet = { icons = { '*', '-', '+' } }
    opts.checkbox = { unchecked = { icon = '[ ] ' }, checked = { icon = '[x] ' } }
    opts.code = { style = 'normal' }
  end
  return opts
end

function M.setup()
  require('render-markdown').setup(render_opts())
  require('livepreview.config').set({ picker = 'snacks.picker' })

  require('plugins.runner').register('markdown', {
    run = function()
      vim.cmd('LivePreview start')
    end,
    stop = function()
      vim.cmd('LivePreview close')
    end,
  })

  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('nvim_env_markdown', { clear = true }),
    pattern = 'markdown',
    callback = function(ev)
      buffer_snippets(ev.buf)
    end,
  })
  -- 本模块在 FileType 之后才加载时（如启动时直接打开 .md），补上已打开的 buffer
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].filetype == 'markdown' then
      buffer_snippets(buf)
    end
  end
end

return M
