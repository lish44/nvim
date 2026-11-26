-- 编辑增强：flash 跳转、自动补括号
return {
  tier = 1,
  specs = { { src = 'https://github.com/folke/flash.nvim', version = vim.version.range('*') } },
  setup = function()
    require('flash').setup({})
    local map = vim.keymap.set
    map({ 'n', 'x', 'o' }, '<C-f>', function()
      require('flash').jump()
    end, { desc = 'Flash 跳转' })
    map({ 'n', 'x', 'o' }, 'S', function()
      require('flash').treesitter()
    end, { desc = '按语法结构选择' })

    require('mini.pairs').setup()
  end,
}
