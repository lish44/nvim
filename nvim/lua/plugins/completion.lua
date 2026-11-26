-- blink.cmp 补全：打字自动弹出，不预选；Tab / 方向键选择并直接写入；
-- 只有选中某一项后 <CR> 才确认（会带上自动 import 等附加修改），否则 <CR> 是普通换行。
return {
  tier = 2,
  specs = { { src = 'https://github.com/saghen/blink.cmp', version = vim.version.range('1.*') } },
  setup = function()
    require('blink.cmp').setup({
      keymap = {
        preset = 'none',
        ['<Tab>'] = { 'select_next', 'snippet_forward', 'fallback' },
        ['<S-Tab>'] = { 'select_prev', 'snippet_backward', 'fallback' },
        ['<Down>'] = { 'select_next', 'fallback' },
        ['<Up>'] = { 'select_prev', 'fallback' },
        ['<CR>'] = { 'accept', 'fallback' },
        ['<C-Space>'] = { 'show', 'show_documentation', 'hide_documentation' },
        ['<C-e>'] = { 'cancel', 'fallback' }, -- 菜单打开时取消并撤销预览，否则仍是行尾
      },
      completion = {
        list = { selection = { preselect = false, auto_insert = true } },
        documentation = { auto_show = true, auto_show_delay_ms = 200 },
        menu = { border = 'rounded' },
      },
      signature = { enabled = true, window = { border = 'rounded' } },
      sources = { default = { 'lsp', 'path', 'snippets', 'buffer' } },
      fuzzy = { implementation = 'prefer_rust_with_warning' },
    })
  end,
}
