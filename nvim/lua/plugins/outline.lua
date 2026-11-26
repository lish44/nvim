-- aerial：代码大纲（<leader>o）。大纲窗口里 i 上 j 下（全局对调），H/L 收起 / 展开全部子节点。
return {
  tier = 2,
  specs = { { src = 'https://github.com/stevearc/aerial.nvim', version = vim.version.range('*') } },
  setup = function()
    require('aerial').setup({
      backends = { 'lsp', 'treesitter', 'markdown', 'man' },
      layout = { default_direction = 'right', min_width = 30 },
      attach_mode = 'window',
      show_guides = true,
      manage_folds = false,
      keymaps = { ['<C-k>'] = false, ['<C-i>'] = 'actions.up_and_scroll' },
    })
    vim.keymap.set('n', '<leader>o', '<Cmd>AerialToggle!<CR>', { desc = '大纲' })
    -- 符号搜索：有 LSP 用 LSP 符号，否则用 treesitter
    vim.keymap.set('n', '<leader>fm', function()
      local has_lsp = #vim.lsp.get_clients({ bufnr = 0, method = 'textDocument/documentSymbol' }) > 0
      if has_lsp then
        Snacks.picker.lsp_symbols()
      else
        Snacks.picker.treesitter()
      end
    end, { desc = '当前文件符号' })
  end,
}
