-- git：gitsigns 只在行号旁显示改动标记（pi 改文件后实时更新）；状态和提交记录用 snacks picker。
return {
  tier = 2,
  specs = { { src = 'https://github.com/lewis6991/gitsigns.nvim', version = vim.version.range('*') } },
  setup = function()
    require('gitsigns').setup({ attach_to_untracked = true })
    vim.keymap.set('n', '<leader>gt', function()
      Snacks.picker.git_status()
    end, { desc = 'git 状态' })
    vim.keymap.set('n', '<leader>cm', function()
      Snacks.picker.git_log()
    end, { desc = 'git 提交记录' })
  end,
}
