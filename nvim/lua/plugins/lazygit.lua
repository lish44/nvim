-- lazygit：<C-g> 在浮动窗口里打开（snacks.lazygit，自动套用当前配色；你自己的 lazygit 配置照常生效）。
return {
  tier = 3,
  specs = {},
  setup = function()
    vim.keymap.set('n', '<C-g>', function()
      Snacks.lazygit()
    end, { desc = 'lazygit' })
  end,
}
